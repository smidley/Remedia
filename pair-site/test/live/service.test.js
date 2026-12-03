// The tests of this file run in order and are not meant to be run one by one.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { start, post, code, somePackage } from './service.js';

let svc, url;
const used = [];   // everything these tests sent that must never be written out
before(async () => { svc = await start(); url = svc.url; });
after(async () => { if (svc) await svc.stop(); });

const only = ({ status, answer }) => {
  const { now, expires, ...rest } = answer ?? {};
  return { status, ...rest };
};

test('a code from open to close, over HTTP', async () => {
  const tv = await code(), sent = somePackage();
  used.push(tv.id, tv.proof, tv.secret, sent);
  assert.equal((await post(url, 'open', { id: tv.id, proof: tv.proof })).status, 400);   // no key
  const made = await post(url, 'open', { id: tv.id, proof: tv.proof, key: tv.key });
  assert.equal(made.status, 201);
  assert.equal(made.answer.expires - made.answer.now, 86400);
  assert.deepEqual(only(await post(url, 'look', { id: tv.id })), { status: 200, state: 'open', taken: 0 });
  assert.deepEqual(only(await post(url, 'put', { id: tv.id, package: sent })), { status: 201 });
  const taken = await post(url, 'take', { id: tv.id, secret: tv.secret, have: 0 });
  assert.equal(taken.answer.package, sent);
  assert.deepEqual(only(await post(url, 'put', { id: tv.id, package: somePackage() })), { status: 409, error: 'sent' });   // the first is kept
  assert.equal(taken.headers.get('cache-control'), 'no-store');
  assert.deepEqual(only(await post(url, 'look', { id: tv.id })), { status: 200, state: 'sent', taken: 1 });
  assert.equal((await post(url, 'take', { id: tv.id, secret: 'f'.repeat(64), have: 0 })).status, 404);   // a wrong secret
  assert.equal((await post(url, 'close', { id: tv.id, secret: tv.secret })).status, 200);
  assert.equal((await post(url, 'look', { id: tv.id })).answer.state, 'closed');
  assert.deepEqual((await post(url, 'take', { id: tv.id, secret: tv.secret, have: 0 })).answer, { error: 'unavailable' });
});

test('the real Worker refuses what hear refuses', async () => {
  const get = await fetch(`${url}/api/look`);
  assert.equal(get.status, 405);
  assert.equal(get.headers.get('allow'), 'POST');
  const text = await fetch(`${url}/api/look`, { method: 'POST', headers: { 'Content-Type': 'text/plain' }, body: '{"v":1}' });
  assert.equal(text.status, 400);
  const big = await fetch(`${url}/api/look`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: 'x'.repeat(16385),
  });
  assert.equal(big.status, 400);
  assert.equal(await big.text(), '{"error":"bad"}');
  const other = await fetch(`${url}/api/else`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{"v":1}',
  });
  assert.equal(other.status, 404);
  assert.deepEqual(await other.json(), { error: 'unavailable' });
});

test('the files are served as files, without the Worker', async () => {
  const headers = readFileSync(new URL('../../public/_headers', import.meta.url), 'utf8');
  const policy = headers.match(/Content-Security-Policy: (.*)/)[1];
  const home = await fetch(`${url}/`);
  assert.equal(home.status, 200);
  assert.match(home.headers.get('content-type'), /^text\/html/);
  assert.equal(home.headers.get('content-security-policy'), policy);
  assert.match(home.headers.get('cache-control'), /no-transform/);
  const nope = await fetch(`${url}/nope`);
  assert.equal(nope.status, 404);
  assert.match(nope.headers.get('content-type'), /^text\/html/);
  const bare = await fetch(`${url}/api`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{"v":1}' });
  assert.equal(bare.status, 405);
  const bareText = await bare.text();
  assert.throws(() => JSON.parse(bareText));
});

test('nothing that was sent is written out', () => {
  const out = svc.output();
  assert.ok(used.length > 0);
  for (const secret of used) assert.ok(!out.includes(secret.slice(0, 40)), 'the service wrote out something it was sent');
});
