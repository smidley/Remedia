// A headless Chrome for the page's tests, spoken to over its DevTools protocol with Node's own WebSocket.
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const BINARY = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const wait = ms => new Promise(done => setTimeout(done, ms));

// One tab's connection: send(method, params) answers with the result; on(method, listener) hears events.
async function connect(address) {
  const socket = new WebSocket(address);
  await new Promise((done, fail) => { socket.onopen = done; socket.onerror = () => fail(new Error(`no connection to ${address}`)); });
  let next = 0;
  const waiting = new Map(), listeners = new Map();
  socket.onmessage = ({ data }) => {
    const message = JSON.parse(data);
    if (message.id !== undefined) {
      const { done, fail } = waiting.get(message.id);
      waiting.delete(message.id);
      if (message.error) fail(new Error(`${message.error.message} ${message.error.data ?? ''}`));
      else done(message.result);
    } else for (const listener of listeners.get(message.method) ?? []) listener(message.params);
  };
  return {
    send: (method, params = {}) => new Promise((done, fail) => {
      const id = ++next;
      waiting.set(id, { done, fail });
      socket.send(JSON.stringify({ id, method, params }));
    }),
    on: (method, listener) => listeners.set(method, [...(listeners.get(method) ?? []), listener]),
    close: () => socket.close(),
  };
}

export async function chrome() {
  const folder = mkdtempSync(join(tmpdir(), 'remedia-chrome-'));
  const child = spawn(BINARY, ['--headless=new', '--remote-debugging-port=0', `--user-data-dir=${folder}`,
    '--no-first-run', '--no-default-browser-check', 'about:blank'], { detached: true, stdio: ['ignore', 'ignore', 'pipe'] });
  let ended = false, printed = '';
  child.on('exit', () => { ended = true; });
  const port = await new Promise((done, fail) => {
    const timer = setTimeout(() => fail(new Error(`Chrome did not start:\n${printed}`)), 30000);
    child.stderr.on('data', piece => {
      printed += piece;
      const found = printed.match(/DevTools listening on ws:\/\/127\.0\.0\.1:(\d+)\//);
      if (found) { clearTimeout(timer); done(found[1]); }
    });
  });
  const base = `http://127.0.0.1:${port}`;
  const userAgent = (await (await fetch(`${base}/json/version`)).json())['User-Agent'];   // the browser's own

  async function page(url, { width = 390, height = 844, language = 'en-US' } = {}) {
    const phone = width === 390 && height === 844;
    const tab = await (await fetch(`${base}/json/new?about:blank`, { method: 'PUT' })).json();
    const cdp = await connect(tab.webSocketDebuggerUrl);
    const requests = [], holds = [];
    cdp.on('Network.requestWillBeSent', ({ request }) => requests.push(request.url));
    cdp.on('Fetch.requestPaused', ({ requestId, request }) => {
      const held = holds.findLast(h => request.url.includes(h.part));
      if (!held) return cdp.send('Fetch.continueRequest', { requestId }).catch(() => {});
      if (!held.reply) return;   // never answered
      const { status, type, body } = held.reply;
      cdp.send('Fetch.fulfillRequest', {
        requestId, responseCode: status, responseHeaders: [{ name: 'Content-Type', value: type }],
        body: Buffer.from(body).toString('base64'),
      }).catch(() => {});
    });
    await cdp.send('Network.enable');
    await cdp.send('Page.enable');
    await cdp.send('Runtime.enable');
    await cdp.send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: phone ? 3 : 1, mobile: phone });
    await cdp.send('Emulation.setUserAgentOverride', { userAgent, acceptLanguage: language });
    await cdp.send('Page.navigate', { url });

    const evaluate = async expression => {
      const { result, exceptionDetails } = await cdp.send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
      if (exceptionDetails) throw new Error(`${expression}: ${exceptionDetails.exception?.description ?? exceptionDetails.text}`);
      return result.value;
    };
    return {
      evaluate,
      requests,
      async until(expression, seconds = 10) {
        const end = Date.now() + seconds * 1000;
        for (;;) {
          try { if (await evaluate(expression)) return; } catch { /* the page is loading: ask again */ }
          if (Date.now() > end) throw new Error(`not so after ${seconds} s: ${expression}`);
          await wait(100);
        }
      },
      async hold(part, reply) {
        holds.push({ part, reply });
        await cdp.send('Fetch.enable', { patterns: holds.map(h => ({ urlPattern: `*${h.part}*`, requestStage: 'Request' })) });
      },
      async shot(file) {
        const { contentSize } = await cdp.send('Page.getLayoutMetrics');
        const { data } = await cdp.send('Page.captureScreenshot', {
          format: 'png', captureBeyondViewport: true,
          clip: { x: 0, y: 0, width, height: Math.max(height, Math.ceil(contentSize.height)), scale: 1 },
        });
        writeFileSync(file, Buffer.from(data, 'base64'));
      },
      async close() {
        cdp.close();
        await fetch(`${base}/json/close/${tab.id}`).catch(() => {});
      },
    };
  }

  async function close() {
    try { process.kill(-child.pid); } catch { /* already gone */ }
    for (let i = 0; i < 100 && !ended; i++) await wait(100);
    if (!ended) { try { process.kill(-child.pid, 'SIGKILL'); } catch { /* gone */ } }
    rmSync(folder, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 });
  }
  return { page, close };
}
