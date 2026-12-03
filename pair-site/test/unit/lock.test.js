import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readHash, codeId, codeNumber, packageText, lock, base64 } from '../../public/lock.js';
import { pairFrom, freshPair, unlock, unhex, sha256hex } from '../tv.js';
import { A, B, FULL, ADDRESSES } from './vectors.js';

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

test('Seerr and Live TV are in the package only when they are typed', () => {
  const jellyfin = { address: 'jellyfin.example.com', username: 'Pat', password: 'correct horse battery' };
  assert.deepEqual(packageText({ ...jellyfin, seerr: ' requests.example.com ', tvAddress: ' http://tv.example.com:9191 ',
    tvUsername: 'pat ', tvPassword: 'xc pass' }), { json: FULL });
  assert.deepEqual(packageText({ ...jellyfin, seerr: '  ', tvAddress: '', tvUsername: ' ', tvPassword: '' }), { json: A.package });
  assert.deepEqual(packageText(jellyfin), { json: A.package });
  assert.deepEqual(Object.keys(JSON.parse(packageText({ ...jellyfin, seerr: 'requests.example.com' }).json)), ['v', 'jellyfin', 'seerr']);
  // a Dispatcharr needs no login to watch
  assert.deepEqual(JSON.parse(packageText({ ...jellyfin, tvAddress: 'tv.example.com' }).json).liveTV,
    { address: 'tv.example.com', username: '', password: '' });
  assert.deepEqual(Object.keys(JSON.parse(packageText({ ...jellyfin, tvAddress: 'tv.example.com' }).json)), ['v', 'jellyfin', 'liveTV']);
});

test('what cannot be sent of Seerr or Live TV names its field', () => {
  const ok = { address: 'jellyfin.example.com', username: 'Pat', password: 'x' };
  const said = (change) => { const { problem, field } = packageText({ ...ok, ...change }); return [problem, field]; };
  assert.deepEqual(said({ seerr: 'a'.repeat(301) }), ['addressLong', 'seerr']);
  for (const seerr of ['my seerr.example.com', 'pat@requests.example.com', 'requests.example.com\u200b'])
    assert.deepEqual(said({ seerr }), ['addressCharacter', 'seerr'], seerr);
  assert.deepEqual(said({ tvUsername: 'pat', tvPassword: 'x' }), ['liveTVAddressEmpty', 'tv-address']);
  assert.deepEqual(said({ tvPassword: 'x' }), ['liveTVAddressEmpty', 'tv-address']);
  assert.deepEqual(said({ tvAddress: 'a'.repeat(301) }), ['addressLong', 'tv-address']);
  for (const tvAddress of ['tv .example.com', 'pat@tv.example.com', 'tv.example.com\u202e'])
    assert.deepEqual(said({ tvAddress }), ['addressCharacter', 'tv-address'], tvAddress);
  assert.deepEqual(said({ tvAddress: 'tv.example.com', tvUsername: 'pat' }), ['liveTVLogin', 'tv-password']);
  assert.deepEqual(said({ tvAddress: 'tv.example.com', tvPassword: 'x' }), ['liveTVLogin', 'tv-username']);
  assert.deepEqual(said({ tvAddress: 'tv.example.com', tvUsername: 'u'.repeat(101), tvPassword: 'x' }), ['usernameLong', 'tv-username']);
  assert.deepEqual(said({ tvAddress: 'tv.example.com', tvUsername: 'pat\u202e', tvPassword: 'x' }), ['usernameCharacter', 'tv-username']);
  assert.deepEqual(said({ tvAddress: 'tv.example.com', tvUsername: 'pat', tvPassword: 'p'.repeat(201) }), ['passwordLong', 'tv-password']);
  // the Jellyfin fields are said first, and name theirs
  assert.deepEqual(said({ address: '', seerr: 'a b' }), ['addressEmpty', 'address']);
  assert.deepEqual(said({ username: '' }), ['usernameEmpty', 'username']);
  assert.deepEqual(said({ password: 'p'.repeat(201), seerr: 'a b' }), ['passwordLong', 'password']);
  // Seerr before Live TV, as they stand on the page
  assert.deepEqual(said({ seerr: 'a b', tvPassword: 'x' }), ['addressCharacter', 'seerr']);
});

test('an address the Apple TV could not read is said on the phone, in each of the three fields', () => {
  const ok = { address: 'jellyfin.example.com', username: 'Pat', password: 'x' };
  const said = (change) => { const { problem, field } = packageText({ ...ok, ...change }); return [problem, field]; };
  for (const address of ADDRESSES.refused) {
    assert.deepEqual(said({ address }), ['addressShape', 'address'], address);
    assert.deepEqual(said({ seerr: address }), ['addressShape', 'seerr'], address);
    assert.deepEqual(said({ tvAddress: address }), ['addressShape', 'tv-address'], address);
  }
  // more that a slip of the thumb makes: a port no server has, a letter in one, a colon and no port,
  // and another scheme, which the Apple TV would read as a machine of the scheme's name
  for (const address of ['jellyfin.example.com:99999', 'tv.example.com:91x91', '[fd00::1', 'tv.example.com\\\\x:1',
    'jellyfin.example.com:', 'rtsp://tv.example.com', 'ftp://nas.local', 'htpp://jellyfin.example.com'])
    assert.deepEqual(said({ address }), ['addressShape', 'address'], address);
  for (const address of ADDRESSES.sent) {
    const made = packageText({ ...ok, address, seerr: address, tvAddress: address });
    assert.ok(made.json, `${address}: ${made.problem}`);
    const parts = JSON.parse(made.json);
    assert.deepEqual([parts.jellyfin.address, parts.seerr.address, parts.liveTV.address], [address, address, address]);
  }
  // this machine or its local link, in each field, said as such
  for (const address of ADDRESSES.local) {
    assert.deepEqual(said({ address }), ['addressLocal', 'address'], address);
    assert.deepEqual(said({ seerr: address }), ['addressLocal', 'seerr'], address);
    assert.deepEqual(said({ tvAddress: address }), ['addressLocal', 'tv-address'], address);
  }
  // a space and an @ are said as before, and first
  assert.deepEqual(said({ seerr: 'requests example.com:5O55' }), ['addressCharacter', 'seerr']);
});

test('a package with every field at its longest is still one package', () => {
  const long = { address: 'a'.repeat(300), username: 'ü'.repeat(100), password: '\u0001'.repeat(200),
    seerr: 'b'.repeat(300), tvAddress: 'c'.repeat(300), tvUsername: 'ü'.repeat(100), tvPassword: '\u0001'.repeat(200) };
  const made = packageText(long);
  assert.ok(made.json, made.problem);
  assert.ok(new TextEncoder().encode(made.json).length <= 8190);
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
