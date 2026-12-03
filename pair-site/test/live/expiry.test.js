// The tests of this file run in order and are not meant to be run one by one.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readdirSync } from 'node:fs';
import { join } from 'node:path';
import { start, post, code, somePackage } from './service.js';

let svc, url;
before(async () => { svc = await start({ life: 3 }); url = svc.url; });
after(async () => { if (svc) await svc.stop(); });

const wait = ms => new Promise(done => setTimeout(done, ms));

// The number of rows in each object's file under the local tool's storage; a missing table counts as no row.
function rows() {
  const dir = join(svc.folder, 'v3', 'do', 'remedia-pair-Code');
  let files = [];
  try { files = readdirSync(dir).filter(f => f.endsWith('.sqlite') && f !== 'metadata.sqlite'); } catch { /* none yet */ }
  return files.map(f => {
    try { return Number(execFileSync('/usr/bin/sqlite3', [join(dir, f), 'SELECT count(*) FROM _cf_KV'], { stdio: ['ignore', 'pipe', 'ignore'] }).toString()); }
    catch { return 0; }
  });
}

test('a code is no code once its time is over', async () => {
  const tv = await code();
  const made = await post(url, 'open', { id: tv.id, proof: tv.proof, key: tv.key });
  assert.equal(made.answer.expires - made.answer.now, 3);
  await wait(4000);
  assert.equal((await post(url, 'look', { id: tv.id })).status, 404);
  const again = await code();
  assert.equal((await post(url, 'open', { id: tv.id, proof: again.proof, key: tv.key })).status, 201);
});

test('the alarm empties a code nobody asks about', async () => {
  const tv = await code();
  await post(url, 'open', { id: tv.id, proof: tv.proof, key: tv.key });
  await post(url, 'put', { id: tv.id, package: somePackage() });
  assert.ok(rows().some(n => n === 2), 'the code and its package are stored');
  await wait(6000);
  assert.ok(rows().every(n => n === 0), 'nothing is left in any object');
});
