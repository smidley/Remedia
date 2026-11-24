import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readHash, codeId, codeNumber, packageText, lock, base64 } from '../../public/lock.js';
import { pairFrom, freshPair, unlock, unhex, sha256hex } from '../tv.js';
import { A, B } from './vectors.js';

test('the vectors: the link, the id, the number, and the same 8,285 bytes', async () => {
  for (const v of [A, B]) {
    const key = unhex(v.tvPublic);
    assert.deepEqual(await readHash(new URL(v.link).hash), { kind: 'code', version: 1, key });
    assert.equal(await codeId(key), v.id);
    assert.equal(await codeNumber(key), v.number);
    const sent = await lock(v.package, key, await pairFrom(v.senderPrivate, v.senderPublic), unhex(v.nonce));
    assert.equal(sent.length, 8285);
    assert.equal(await sha256hex(sent), v.sha256);
    assert.equal(base64(sent).length, 11048);
    assert.equal(await unlock(sent, await pairFrom(v.tvPrivate, v.tvPublic)), v.package);
  }
});

test('what is typed becomes the package, with the spaces at the ends of the address and the name taken off', () => {
  assert.deepEqual(packageText({ address: ' jellyfin.example.com ', username: 'Pat ', password: ' p"\\ü🎬 ' }),
    { json: '{"v":1,"jellyfin":{"address":"jellyfin.example.com","username":"Pat","password":" p\\"\\\\ü🎬 "}}' });
  for (const address of ['192.168.1.100:8096', 'https://jellyfin.example.com/', 'http://192.168.1.100:8096'])
    assert.equal(JSON.parse(packageText({ address, username: 'Pat Smith', password: '' }).json).jellyfin.address, address);
  const pasted = JSON.parse(packageText({ address: '\tjellyfin.example.com\u00a0', username: 'Pat\n', password: ' x ' }).json).jellyfin;
  assert.deepEqual(pasted, { address: 'jellyfin.example.com', username: 'Pat', password: ' x ' });
});

test('what the page locks, that Apple TV opens, byte for byte', async () => {
  const json = packageText({ address: 'jellyfin.example.com', username: 'Pat', password: ' p"\\ü🎬 ' }).json;
  const tv = await freshPair();
  const sent = await lock(json, tv.publicKey);
  assert.equal(await unlock(sent, tv), json);
  assert.notEqual(base64(await lock(json, tv.publicKey)), base64(sent));
  await assert.rejects(unlock(sent, await freshPair()));
  for (const at of [0, 66, 4000, 8284]) {
    const bad = sent.slice();
    bad[at] ^= 1;
    await assert.rejects(unlock(bad, tv), `byte ${at}`);
  }
});

test('a package is at most 8,190 bytes', async () => {
  const tv = await freshPair();
  assert.equal((await lock('x'.repeat(8190), tv.publicKey)).length, 8285);
  await assert.rejects(lock('x'.repeat(8191), tv.publicKey));
});

test('what cannot be sent is said before it is locked', () => {
  const ok = { address: 'jellyfin.example.com', username: 'Pat', password: 'x' };
  const problem = (change) => packageText({ ...ok, ...change }).problem;
  assert.equal(problem({ address: '' }), 'addressEmpty');
  assert.equal(problem({ address: '   ' }), 'addressEmpty');
  assert.equal(problem({ address: 'a'.repeat(301) }), 'addressLong');
  for (const address of ['my server.example.com', 'pat@jellyfin.example.com', 'jellyfin.example.com\u200b', 'a\u00a0b.example.com'])
    assert.equal(problem({ address }), 'addressCharacter', address);
  assert.equal(problem({ username: '' }), 'usernameEmpty');
  assert.equal(problem({ username: 'u'.repeat(101) }), 'usernameLong');
  assert.equal(problem({ username: 'Pat\u202e' }), 'usernameCharacter');
  assert.equal(problem({ password: 'p'.repeat(201) }), 'passwordLong');
  assert.equal(problem({ address: '', username: '', password: 'p'.repeat(201) }), 'addressEmpty');
  assert.equal(problem({ username: '', password: 'p'.repeat(201) }), 'usernameEmpty');
});

test('a link is read from what follows the #', async () => {
  const good = new URL(A.link).hash.slice(3);
  const kind = async (h) => (await readHash(h)).kind;
  assert.equal(await kind(''), 'none');
  assert.equal(await kind('#'), 'none');
  const broken = [
    '#1.abc', '#1.' + good.slice(0, 86), '#1.' + good + 'A', '#1.' + good.slice(0, 86) + '!',
    '#hello', '#01.' + good, '#0.' + good,
    '#1.' + btoa(String.fromCharCode(4, ...new Uint8Array(64))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, ''),
  ];
  // the last character carries four bits only: change it to another that decodes to the same bytes
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
  const last = alphabet.indexOf(good[86]);
  broken.push('#1.' + good.slice(0, 86) + alphabet[last ^ 1]);
  for (const h of broken) assert.equal(await kind(h), 'broken', h);
  assert.equal(await kind('#2.'), 'newer');
  assert.equal(await kind('#2.anything at all'), 'newer');
  assert.equal(await kind('#12.x'), 'newer');
  assert.equal(await kind('#1.' + good), 'code');
});

test('nothing is locked to a key that is no point', async () => {
  await assert.rejects(lock('{}', new Uint8Array([4, ...new Uint8Array(64)])));
});
