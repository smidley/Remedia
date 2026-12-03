import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { test } from 'node:test';
import { hear, read } from '../../src/requests.js';

import { createECDH } from 'node:crypto';

const ID = '60167df90017dfaecaf3eb8318884b64', H = 'c'.repeat(64);
// an Apple TV's key, and the id that is its hash
const KEY = (() => { const e = createECDH('prime256v1'); e.generateKeys(); return e.getPublicKey('hex'); })();
const KID = createHash('sha256').update('remedia-pairing/v1/request').update(Buffer.from(KEY, 'hex')).digest('hex').slice(0, 32);
const PACKAGE = Buffer.alloc(8285, 7).toString('base64');     // 11,048 characters, ending 'Bwc='

test('each request is read as its own fields, and nothing else', () => {
  assert.deepEqual(read('open', { v: 1, id: ID, proof: H, key: KEY }), { id: ID, proof: H, key: KEY });
  assert.deepEqual(read('look', { v: 1, id: ID, extra: 1 }), { id: ID });                  // a field it does not name is ignored
  assert.deepEqual(read('put', { v: 1, id: ID, package: PACKAGE }), { id: ID, package: PACKAGE });
  assert.deepEqual(read('take', { v: 1, id: ID, secret: H, have: 0 }), { id: ID, secret: H, have: 0 });
  assert.deepEqual(read('close', { v: 1, id: ID, secret: H }), { id: ID, secret: H });
});

test('a body that is no object', () => {
  for (const body of [null, [], 'x', 7]) assert.equal(read('look', body), null);
  for (const name of ['else', 'constructor', '__proto__', 'toString']) assert.equal(read(name, { v: 1, id: ID }), null);
});

test('another version', () => {
  for (const v of [undefined, 2, '1']) assert.equal(read('look', { v, id: ID }), null);
});

test('an id that is not 32 small hex characters', () => {
  for (const id of [ID.slice(1), ID.replace(/[a-f]/, 'A'), ID.replace(/^./, 'g')])
    assert.equal(read('look', { v: 1, id }), null);
  assert.equal(read('look', { v: 1, id: 'A'.repeat(32) }), null);
});

test('a proof or a secret that is not 64 small hex characters', () => {
  for (const bad of [H.slice(1), 'C'.repeat(64), undefined]) {
    assert.equal(read('open', { v: 1, id: ID, proof: bad, key: KEY }), null);
    assert.equal(read('take', { v: 1, id: ID, secret: bad, have: 0 }), null);
    assert.equal(read('close', { v: 1, id: ID, secret: bad }), null);
  }
});

test('a count that is no whole number from 0', () => {
  for (const have of [-1, 1.5, '0', 2 ** 53, undefined]) assert.equal(read('take', { v: 1, id: ID, secret: H, have }), null);
  assert.equal(read('take', { v: 1, id: ID, secret: H, have: 0 }).have, 0);
  assert.equal(read('take', { v: 1, id: ID, secret: H, have: 7 }).have, 7);
});

test('a package that is not 8,285 bytes of standard base64', () => {
  const put = p => read('put', { v: 1, id: ID, package: p });
  assert.notEqual(put(PACKAGE), null);
  assert.equal(put(Buffer.alloc(8284, 7).toString('base64')), null);
  assert.equal(put(Buffer.alloc(8286, 7).toString('base64')), null);
  assert.equal(put(PACKAGE.slice(0, -1)), null);                                  // without its =
  const fb = Buffer.alloc(8285, 0xfb).toString('base64');                         // all '+' and '/'
  assert.notEqual(put(fb), null);
  assert.equal(put(fb.replace(/[+/]/g, '-')), null);                              // url-safe letters
  assert.equal(put(PACKAGE.slice(0, 100) + ' ' + PACKAGE.slice(101)), null);
  assert.equal(put(PACKAGE.replace('c=', 'd=')), null);                           // same bytes, not how they are written
});

const url = name => 'https://pair.remediatv.com/api/' + name;
let told;
const object = (id, name, fields) => { told.push([id, name, fields]); return { status: 200, answer: { state: 'open' } }; };
const call = (name, body, more) => new Request(url(name), { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body), ...more });

test('a request is passed to its code, and the answer comes back as JSON that nothing keeps', async () => {
  told = [];
  const answer = await hear(call('look', { v: 1, id: ID }), object);
  assert.equal(answer.status, 200);
  assert.deepEqual(await answer.json(), { state: 'open' });
  assert.equal(answer.headers.get('content-type'), 'application/json');
  assert.equal(answer.headers.get('cache-control'), 'no-store');
  assert.equal(answer.headers.get('x-content-type-options'), 'nosniff');
  assert.equal(answer.headers.get('access-control-allow-origin'), null);
  assert.deepEqual(told, [[ID, 'look', {}]]);
});

test('a secret reaches the code only as its hash', async () => {
  told = [];
  const shown = createHash('sha256').update(Buffer.alloc(32)).digest('hex');     // of the 32 bytes and not of the text
  await hear(call('take', { v: 1, id: ID, secret: '00'.repeat(32), have: 3 }), object);
  await hear(call('close', { v: 1, id: ID, secret: '00'.repeat(32) }), object);
  await hear(call('open', { v: 1, id: KID, proof: H, key: KEY }), object);
  await hear(call('put', { v: 1, id: ID, package: PACKAGE }), object);
  assert.deepEqual(told, [[ID, 'take', { shown, have: 3 }], [ID, 'close', { shown }], [KID, 'open', { proof: H }], [ID, 'put', { package: PACKAGE }]]);
});

test('what is not one of the five requests is refused before any code is asked', async () => {
  told = [];
  const good = JSON.stringify({ v: 1, id: ID });
  const json = { 'Content-Type': 'application/json' };
  const check = async (request, status, error, allow) => {
    const answer = await hear(request, object);
    assert.equal(answer.status, status);
    assert.deepEqual(await answer.json(), { error });
    assert.equal(answer.headers.get('allow'), allow ?? null);
  };
  await check(new Request(url('look')), 405, 'bad', 'POST');
  await check(new Request(url('look'), { method: 'OPTIONS' }), 405, 'bad', 'POST');
  for (const path of ['/api/else', '/api/look/x', '/api', '/', '/api/look/'])
    await check(new Request('https://pair.remediatv.com' + path, { method: 'POST', headers: json, body: good }), 404, 'unavailable');
  await check(new Request('https://pair.remediatv.com/api/else'), 404, 'unavailable');   // 404 before 405
  await check(call('look', { v: 1, id: ID }, { headers: { 'Content-Type': 'text/plain' } }), 400, 'bad');
  await check(new Request(url('look'), { method: 'POST', body: good }), 400, 'bad');     // a string body is text/plain
  await check(new Request(url('look'), { method: 'POST', headers: json }), 400, 'bad');  // no body at all
  await check(new Request(url('look'), { method: 'POST', headers: json, body: good + ' '.repeat(16385 - good.length) }), 400, 'bad');
  await check(new Request(url('look'), { method: 'POST', headers: json, body: '{' }), 400, 'bad');
  await check(new Request(url('look'), { method: 'POST', headers: json, body: new Uint8Array([0xff, 0xfe]) }), 400, 'bad');
  await check(call('look', { v: 2, id: ID }), 400, 'bad');
  assert.deepEqual(told, []);

  const heard = await hear(new Request(url('look'), { method: 'POST', headers: { 'Content-Type': 'Application/JSON; charset=utf-8' }, body: good }), object);
  assert.equal(heard.status, 200);
  const edge = await hear(new Request(url('look'), { method: 'POST', headers: json, body: good + ' '.repeat(16384 - good.length) }), object);
  assert.equal(edge.status, 200);
  assert.equal(told.length, 2);
});

test('a code that cannot be asked is busy', async () => {
  const answer = await hear(call('look', { v: 1, id: ID }), () => { throw new Error('limit'); });
  assert.equal(answer.status, 503);
  assert.deepEqual(await answer.json(), { error: 'busy' });
});

test('a code is opened only with the key its id is the hash of', async () => {
  told = [];
  assert.equal(read('open', { v: 1, id: KID, proof: H }), null);                          // no key
  for (const key of [KEY.slice(2), '05' + KEY.slice(2), KEY.toUpperCase(), KEY + '00'])
    assert.equal(read('open', { v: 1, id: KID, proof: H, key }), null);
  const refused = async body => {
    const answer = await hear(call('open', { v: 1, proof: H, ...body }), object);
    assert.equal(answer.status, 400);
    assert.deepEqual(await answer.json(), { error: 'bad' });
  };
  await refused({ id: ID, key: KEY });                                                    // another id
  await refused({ id: KID.replace(/^./, KID[0] === '0' ? '1' : '0'), key: KEY });
  const offCurve = '04' + '11'.repeat(64);                                                 // no point of the curve
  await refused({ id: createHash('sha256').update('remedia-pairing/v1/request').update(Buffer.from(offCurve, 'hex')).digest('hex').slice(0, 32), key: offCurve });
  assert.deepEqual(told, []);
  assert.equal((await hear(call('open', { v: 1, id: KID, proof: H, key: KEY }), object)).status, 200);
  assert.deepEqual(told, [[KID, 'open', { proof: H }]]);
});
