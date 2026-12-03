// The local service for the live tests: wrangler dev on 127.0.0.1, in a process group of its own.
import { spawn } from 'node:child_process';
import { createServer } from 'node:net';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { randomBytes, createHash, createECDH } from 'node:crypto';

const site = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const wait = ms => new Promise(done => setTimeout(done, ms));

function freePort() {
  return new Promise((done, fail) => {
    const probe = createServer().once('error', fail);
    probe.listen(0, '127.0.0.1', () => { const { port } = probe.address(); probe.close(() => done(port)); });
  });
}

export async function start({ life } = {}) {
  const port = await freePort(), url = `http://127.0.0.1:${port}`;
  const folder = mkdtempSync(join(tmpdir(), 'remedia-pair-'));
  const args = ['wrangler.sh', 'dev', '--ip', '127.0.0.1', '--port', String(port), '--inspector-port', '0',
    '--persist-to', folder, '--show-interactive-dev-session=false'];
  if (life !== undefined) args.push('--var', `LIFETIME_SECONDS:${life}`);
  const child = spawn('sh', args, { cwd: site, detached: true, stdio: ['ignore', 'pipe', 'pipe'] });
  let printed = '', ended = false;
  for (const stream of [child.stdout, child.stderr]) stream.on('data', piece => { printed += piece; });
  child.on('exit', () => { ended = true; });
  const stop = async () => {
    try { process.kill(-child.pid); } catch { /* already gone */ }
    for (let i = 0; i < 100 && !ended; i++) await wait(100);
    if (!ended) { try { process.kill(-child.pid, 'SIGKILL'); } catch { /* gone */ } }
    rmSync(folder, { recursive: true, force: true });
  };
  const until = Date.now() + 60000;
  for (;;) {
    if (ended) { await stop(); throw new Error(`the service ended at once:\n${printed}`); }
    if (Date.now() > until) { await stop(); throw new Error(`the service did not answer in 60 s:\n${printed}`); }
    try { if ((await fetch(`${url}/`)).status === 200) break; } catch { /* not yet */ }
    await wait(250);
  }
  return { url, folder, output: () => printed, stop };
}

export async function post(url, name, body) {
  const response = await fetch(`${url}/api/${name}`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ v: 1, ...body }),
  });
  const text = await response.text();
  let answer = null;
  try { answer = JSON.parse(text); } catch { /* not JSON */ }
  return { status: response.status, answer, headers: response.headers };
}

// A code as the Apple TV opens one: a P-256 key, the id that is its hash, a secret and its proof.
export async function code() {
  const secret = randomBytes(32);
  const ecdh = createECDH('prime256v1');
  ecdh.generateKeys();
  const key = ecdh.getPublicKey();
  return {
    id: createHash('sha256').update('remedia-pairing/v1/request').update(key).digest().subarray(0, 16).toString('hex'),
    key: key.toString('hex'),
    secret: secret.toString('hex'),
    proof: createHash('sha256').update(secret).digest('hex'),
  };
}

export function somePackage() {
  return randomBytes(8285).toString('base64');
}
