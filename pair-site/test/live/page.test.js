// The page in a real browser, against the local service. The tests of this file run in order and
// carry state from one to the next (the first test's page and code are the next two's): they are not
// meant to be run one by one. One service and one Chrome for the whole file.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { randomBytes } from 'node:crypto';
import { start, post, somePackage } from './service.js';
import { chrome } from './chrome.js';
import { freshPair, unlock, hex, sha256hex } from '../tv.js';
import { codeId, codeNumber } from '../../public/lock.js';
import { words, fill } from '../../public/words.js';

const shots = process.env.PAIR_SHOTS;
if (shots) mkdirSync(shots, { recursive: true });
const shoot = (page, name) => shots ? page.shot(join(shots, name)) : undefined;

let svc, url, browser;
before(async () => { svc = await start(); url = svc.url; browser = await chrome(); });
after(async () => { if (browser) await browser.close(); if (svc) await svc.stop(); });

const base64url = bytes => Buffer.from(bytes).toString('base64url');
const unbase64 = text => new Uint8Array(Buffer.from(text, 'base64'));

// A code as the Apple TV makes one: its pair, its id, a secret, opened on the service, and its link.
async function opened() {
  const pair = await freshPair();
  const id = await codeId(pair.publicKey);
  const secret = randomBytes(32);
  assert.equal((await post(url, 'open', { id, proof: await sha256hex(secret), key: hex(pair.publicKey) })).status, 201);
  return { pair, id, secret: hex(secret), link: `${url}/#1.${base64url(pair.publicKey)}` };
}

const type = (page, id, text) => page.evaluate(`(() => {
  const field = document.getElementById(${JSON.stringify(id)});
  field.value = ${JSON.stringify(text)};
  field.dispatchEvent(new Event('input', { bubbles: true }));
})()`);
const text = id => `document.getElementById(${JSON.stringify(id)}).textContent`;
const shown = id => `(document.getElementById(${JSON.stringify(id)}).getClientRects().length > 0)`;
const says = (id, words) => `${text(id)} === ${JSON.stringify(words)}`;
const click = id => `document.getElementById(${JSON.stringify(id)}).click()`;

async function fillIn(page) {
  await type(page, 'address', 'jellyfin.example.com');
  await type(page, 'username', 'Pat');
  await type(page, 'password', 'secret');
}

const PASSWORD = ' p"\\ü🎬 ';
const JSON_OF_TASK_4 = '{"v":1,"jellyfin":{"address":"jellyfin.example.com","username":"Pat","password":" p\\"\\\\ü🎬 "}}';

let first, firstPage, later, laterCode;

test('the page names the Apple TV, and what it sends only that Apple TV opens', async () => {
  first = await opened();
  firstPage = await browser.page(`${url}/?fbclid=abc${first.link.slice(url.length + 1)}`);
  const number = await codeNumber(first.pair.publicKey);
  await firstPage.until(`${says('heading', fill(words.en.heading, { number }))} && ${shown('form')}`);
  await type(firstPage, 'address', ' jellyfin.example.com ');
  await type(firstPage, 'username', 'Pat ');
  await type(firstPage, 'password', PASSWORD);
  await shoot(firstPage, '1-form.png');
  if (shots) {
    const wide = await browser.page(first.link, { width: 1280, height: 800 });
    await wide.until(shown('form'));
    await type(wide, 'address', ' jellyfin.example.com ');
    await type(wide, 'username', 'Pat ');
    await type(wide, 'password', PASSWORD);
    await shoot(wide, '6-form-wide.png');
    await wide.close();
  }
  await firstPage.evaluate(`${click('send')}; ${click('send')}`);
  await firstPage.until(says('result', words.en.sent));
  const taken = await post(url, 'take', { id: first.id, secret: first.secret, have: 0 });
  assert.equal(taken.answer.count, 1);
  assert.equal(await unlock(unbase64(taken.answer.package), first.pair), JSON_OF_TASK_4);
  await firstPage.until(says('result', words.en.pickedUp), 8);
  await shoot(firstPage, '2-picked-up.png');
});

test('a second send to the same code is refused, and the first is kept', async () => {
  await type(firstPage, 'password', 'correct horse battery');
  await firstPage.evaluate(click('send'));
  await firstPage.until(says('result', words.en.alreadySent));
  const taken = await post(url, 'take', { id: first.id, secret: first.secret, have: 1 });
  assert.equal(taken.answer.count, 1);
  assert.equal(taken.answer.package, undefined);
});

test('the same fields sent again, as after an answer that was lost, are taken as the same send', async () => {
  const code = await opened();
  const page = await browser.page(code.link);
  await page.until(shown('form'));
  await fillIn(page);
  await page.evaluate(click('send'));
  await page.until(says('result', words.en.sent));
  await page.evaluate(`document.getElementById('result').textContent = ''`);
  await page.evaluate(click('send'));
  await page.until(says('result', words.en.sent));
  const taken = await post(url, 'take', { id: code.id, secret: code.secret, have: 0 });
  assert.equal(taken.answer.count, 1);
  await page.close();
});

test('a code that was used, or was never made, says so', async () => {
  assert.equal((await post(url, 'close', { id: first.id, secret: first.secret })).status, 200);
  await firstPage.evaluate('location.reload()');
  await firstPage.until(says('state', words.en.used));
  assert.equal(await firstPage.evaluate(shown('form')), false);
  await shoot(firstPage, '3-used.png');
  await firstPage.close();
  const nobody = await freshPair();
  const page = await browser.page(`${url}/#1.${base64url(nobody.publicKey)}`);
  await page.until(says('state', words.en.ranOut));
  await page.close();
});

test('no link, a broken link and a newer one each say so', async () => {
  for (const [address, said, shot] of [[`${url}/`, words.en.none, '4-no-link.png'], [`${url}/#1.abc`, words.en.broken],
    [`${url}/#2.abc`, words.en.newer]]) {
    const page = await browser.page(address);
    await page.until(says('state', said));
    assert.equal(await page.evaluate(text('heading')), words.en.title, address);
    assert.equal(await page.evaluate(shown('form')), false, address);
    if (shot) await shoot(page, shot);
    await page.close();
  }
});

test('a request that is never answered ends in "not available"', async () => {
  const code = await opened();
  const page = await browser.page(code.link);
  await page.until(shown('form'));
  await page.hold('/api/put');
  await fillIn(page);
  await page.evaluate(click('send'));
  await page.until(`${says('result', words.en.unavailable)} && !document.getElementById('send').disabled`, 17);
  await page.close();
});

test('an answer that is not the service\'s own is "not available"', async () => {
  const code = await opened();
  const page = await browser.page(code.link);
  await page.until(shown('form'));
  await page.hold('/api/put', { status: 429, type: 'text/html', body: '<h1>Error 1027</h1>' });
  await fillIn(page);
  await page.evaluate(click('send'));
  await page.until(says('result', words.en.unavailable));
  await page.close();
});

test('what cannot be sent is said, and nothing is sent', async () => {
  laterCode = await opened();
  later = await browser.page(laterCode.link);
  await later.until(shown('form'));
  await type(later, 'username', 'Pat');
  await later.evaluate(click('send'));
  await later.until(says('problem', words.en.addressEmpty));
  await new Promise(done => setTimeout(done, 1000));
  assert.ok(!later.requests.some(address => address.includes('/api/put')));
  assert.equal((await post(url, 'look', { id: laterCode.id })).answer.state, 'open');
});

test('the page can be sent on', async () => {
  await later.evaluate(click('share'));
  await later.until(`${shown('link')} && document.getElementById('link').value === location.href`);
  await later.close();
});

test('a German browser reads German', async () => {
  const page = await browser.page(laterCode.link, { language: 'de-DE' });
  await page.until(shown('form'));
  assert.equal(await page.evaluate('document.documentElement.lang'), 'de');
  assert.equal(await page.evaluate(text('send')), words.de.send);
  await shoot(page, '5-form-german.png');
  await page.close();
});

test('a Greek browser\'s time ends in one full stop', async () => {
  const page = await browser.page(laterCode.link, { language: 'el-GR' });
  await page.until(`${text('until')} !== ''`);
  assert.ok(!(await page.evaluate(text('until'))).endsWith('..'));
  assert.equal(await page.evaluate('document.documentElement.lang'), 'el');
  await page.close();
});

test('the page keeps nothing and asks nobody else', async () => {
  const code = await opened();
  later = await browser.page(code.link);
  await later.until(shown('form'));
  await fillIn(later);
  await later.evaluate(click('send'));
  await later.until(says('result', words.en.sent));
  assert.equal(await later.evaluate('localStorage.length'), 0);
  assert.equal(await later.evaluate('sessionStorage.length'), 0);
  assert.equal(await later.evaluate('document.cookie'), '');
  assert.equal(await later.evaluate(`document.getElementById('privacy').target`), '_blank');
  assert.ok(later.requests.length > 0);
  for (const address of later.requests) assert.ok(address.startsWith(`${url}/`), address);
});

test('it fits a phone', async () => {
  assert.equal(await later.evaluate('innerWidth'), 390);
  assert.ok(await later.evaluate('document.documentElement.scrollWidth') <= 390);
  for (const id of ['address', 'username', 'password', 'seerr', 'tv-address', 'tv-username', 'tv-password'])
    assert.ok(parseFloat(await later.evaluate(`getComputedStyle(document.getElementById('${id}')).fontSize`)) >= 16, id);
  await later.close();
});

test('a code somebody else sent to first refuses the page, and keeps what came first', async () => {
  const code = await opened();
  const page = await browser.page(code.link);
  await page.until(shown('form'));
  const theirs = somePackage();
  assert.equal((await post(url, 'put', { id: code.id, package: theirs })).status, 201);
  await fillIn(page);
  await page.evaluate(click('send'));
  await page.until(says('result', words.en.alreadySent));
  const taken = await post(url, 'take', { id: code.id, secret: code.secret, have: 0 });
  assert.equal(taken.answer.count, 1);
  assert.equal(taken.answer.package, theirs);
  await page.close();
});

test('a code that ran out after it was sent says so', async () => {
  const code = await opened();
  const page = await browser.page(code.link);
  await page.until(shown('form'));
  await fillIn(page);
  await page.evaluate(click('send'));
  await page.until(says('result', words.en.sent));
  await page.hold('/api/look', { status: 404, type: 'application/json', body: '{"error":"unavailable"}' });
  await page.until(says('result', words.en.refused), 8);
  await page.close();
});

test('an answer with no time the page can use is "not available"', async () => {
  const code = await opened();
  const page = await browser.page(`${url}/`);
  await page.until(says('state', words.en.none));
  await page.hold('/api/look', { status: 200, type: 'application/json', body: '{"state":"open","count":0,"taken":0,"now":0,"expires":"soon"}' });
  await page.evaluate(`location.hash = ${JSON.stringify(code.link.slice(url.length + 1))}`);
  await page.until(says('state', words.en.unavailable));
  assert.equal(await page.evaluate(shown('form')), false);
  await page.close();
});

test('a code that was used while its page was open refuses what is sent', async () => {
  const code = await opened();
  const page = await browser.page(code.link);
  await page.until(shown('form'));
  assert.equal((await post(url, 'close', { id: code.id, secret: code.secret })).status, 200);
  await fillIn(page);
  await page.evaluate(click('send'));
  await page.until(says('result', words.en.refused));
  await page.close();
});

test('a link changed in the open page is read again', async () => {
  const page = await browser.page(`${url}/`);
  await page.until(says('state', words.en.none));
  await page.evaluate(`location.hash = '#2.abc'`);
  await page.until(says('state', words.en.newer));
  await page.close();
});

test('Seerr and Live TV travel in the same locked package', async () => {
  const code = await opened();
  const page = await browser.page(code.link);
  await page.until(shown('form'));
  // the part is closed as the page opens; a closed part keeps its boxes, so the browser is asked what is seen
  const seen = `(document.getElementById('more').open && document.getElementById('seerr').checkVisibility())`;
  assert.equal(await page.evaluate(seen), false);
  await page.evaluate(`document.querySelector('#more summary').click()`);
  await page.until(seen);
  // a line under the Live TV address says how a server with no https is written
  assert.equal(await page.evaluate(`document.getElementById('tv-address-hint').textContent`), words.en.liveTVAddressHint);
  assert.equal(words.en.liveTVAddressHint, 'Start with http:// if the server has no https.');
  assert.equal(await page.evaluate(`document.getElementById('tv-address').getAttribute('aria-describedby')`), 'tv-note tv-address-hint');
  await fillIn(page);
  await type(page, 'seerr', ' requests.example.com ');
  await type(page, 'tv-address', 'http://tv.example.com:9191');
  await type(page, 'tv-username', 'pat ');
  await type(page, 'tv-password', 'xc pass');
  assert.ok(await page.evaluate('document.documentElement.scrollWidth') <= 390);
  await shoot(page, '7-more.png');
  await page.evaluate(click('send'));
  await page.until(says('result', words.en.sent));
  const taken = await post(url, 'take', { id: code.id, secret: code.secret, have: 0 });
  assert.deepEqual(JSON.parse(await unlock(unbase64(taken.answer.package), code.pair)), {
    v: 1,
    jellyfin: { address: 'jellyfin.example.com', username: 'Pat', password: 'secret' },
    seerr: { address: 'requests.example.com' },
    liveTV: { address: 'http://tv.example.com:9191', username: 'pat', password: 'xc pass' },
  });
  await page.close();
});

test('an address that does not read as a server\'s is said on the phone, and nothing is sent', async () => {
  const code = await opened();
  const page = await browser.page(code.link);
  await page.until(shown('form'));
  await fillIn(page);
  await type(page, 'seerr', 'requests.example.com:5O55');   // a letter where a number of the port should be
  await page.evaluate(click('send'));
  await page.until(says('problem', words.en.addressShape));
  assert.equal(await page.evaluate(`document.getElementById('more').open`), true);
  assert.equal(await page.evaluate(`document.getElementById('seerr').getAttribute('aria-invalid')`), 'true');
  assert.equal(await page.evaluate(`document.getElementById('address').getAttribute('aria-invalid')`), null);
  await new Promise(done => setTimeout(done, 500));
  assert.ok(!page.requests.some(address => address.includes('/api/put')));
  assert.equal((await post(url, 'look', { id: code.id })).answer.state, 'open');
  await page.close();
});

test('a problem in the optional part opens it and marks its field', async () => {
  const code = await opened();
  const page = await browser.page(code.link);
  await page.until(shown('form'));
  await fillIn(page);
  await type(page, 'tv-password', 'x');   // a value needs no open part
  await page.evaluate(click('send'));
  await page.until(says('problem', words.en.liveTVAddressEmpty));
  assert.equal(await page.evaluate(`document.getElementById('more').open`), true);
  assert.equal(await page.evaluate(`document.getElementById('tv-address').getAttribute('aria-invalid')`), 'true');
  assert.equal(await page.evaluate(`document.getElementById('address').getAttribute('aria-invalid')`), null);
  assert.ok((await page.evaluate(`document.getElementById('tv-address').getAttribute('aria-describedby')`)).split(' ').includes('problem'));
  await new Promise(done => setTimeout(done, 500));
  assert.ok(!page.requests.some(address => address.includes('/api/put')));
  assert.equal((await post(url, 'look', { id: code.id })).answer.state, 'open');
  // the second Show password shows the Live TV password, and that one alone
  await page.evaluate(click('tv-show'));
  assert.equal(await page.evaluate(`document.getElementById('tv-password').type`), 'text');
  assert.equal(await page.evaluate(`document.getElementById('password').type`), 'password');
  await page.close();
});
