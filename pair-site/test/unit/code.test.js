import assert from 'node:assert/strict';
import { test } from 'node:test';
import { DAY, due, turn } from '../../src/code.js';

const P = 'a'.repeat(64), Q = 'b'.repeat(64);          // a proof, and another
const X = 'x'.repeat(11048), Y = 'y'.repeat(11048);    // two packages, as the service keeps them
function store() {                                     // stands in for ctx.storage.kv, and counts its writes
  const rows = new Map();
  const kv = { writes: 0, rows, get: key => rows.get(key),
    put: (key, value) => { kv.writes++; rows.set(key, value); },
    delete: key => { kv.writes++; return rows.delete(key); } };
  return kv;
}
const go = (kv, name, fields, now, life) => turn(kv, name, fields, now, (a, b) => a === b, life);
const opened = () => { const kv = store(); go(kv, 'open', { proof: P }, 1000); return kv; };   // made at 1000, ends at 87400
const about = more => ({ ...more, now: 2000, expires: 87400 });
const gone = { status: 404, answer: { error: 'unavailable' } };

test('open makes a code that lasts a day', () => {
  const kv = store();
  assert.equal(DAY, 86400);
  assert.deepEqual(go(kv, 'open', { proof: P }, 1000), { status: 201, answer: { now: 1000, expires: 87400 }, alarm: 87400 });
  assert.deepEqual(kv.get('record'), { proof: P, state: 'open', count: 0, taken: 0, expires: 87400 });
});

test('the same open again is the same code; another proof is refused', () => {
  const kv = opened(), writes = kv.writes;
  assert.deepEqual(go(kv, 'open', { proof: P }, 2000), { status: 201, answer: about({}), alarm: 87400 });
  assert.deepEqual(go(kv, 'open', { proof: Q }, 2000), { status: 409, answer: { error: 'taken' } });
  assert.equal(kv.writes, writes);
  go(kv, 'put', { package: X }, 2000);                                                      // and the same once something was sent
  assert.equal(go(kv, 'open', { proof: P }, 2000).status, 201);
  assert.equal(go(kv, 'open', { proof: Q }, 2000).status, 409);
});

test('look says what is there', () => {
  assert.deepEqual(go(store(), 'look', {}, 2000), gone);
  assert.deepEqual(go(opened(), 'look', {}, 2000), { status: 200, answer: about({ state: 'open', taken: 0 }) });
});

test('put keeps the first package, and refuses another', () => {
  const kv = opened();
  assert.deepEqual(go(store(), 'put', { package: X }, 2000), gone);
  assert.deepEqual(go(kv, 'put', { package: X }, 2000), { status: 201, answer: about({}) });
  assert.equal(go(kv, 'look', {}, 2000).answer.state, 'sent');
  const writes = kv.writes;
  assert.deepEqual(go(kv, 'put', { package: X }, 2000), { status: 201, answer: about({}) });   // the very bytes again
  assert.deepEqual(go(kv, 'put', { package: Y }, 2000), { status: 409, answer: { error: 'sent' } });
  assert.equal(kv.writes, writes);
  assert.equal(kv.get('package'), X);
  assert.equal(kv.get('record').count, 1);
});

test('look says nothing of how many were sent', () => {
  const kv = opened();
  go(kv, 'put', { package: X }, 2000);
  assert.deepEqual(go(kv, 'look', {}, 2000), { status: 200, answer: about({ state: 'sent', taken: 0 }) });
});

test('take hands a package over when it is newer than what the Apple TV has', () => {
  const kv = opened(), take = have => go(kv, 'take', { shown: P, have }, 2000);
  assert.deepEqual(go(store(), 'take', { shown: P, have: 0 }, 2000), gone);
  assert.deepEqual(take(0), { status: 200, answer: about({ state: 'open', count: 0 }) });
  go(kv, 'put', { package: X }, 2000);
  assert.deepEqual(take(0), { status: 200, answer: about({ state: 'sent', count: 1, package: X }) });
  assert.equal(go(kv, 'look', {}, 2000).answer.taken, 1);
  assert.deepEqual(take(1), { status: 200, answer: about({ state: 'sent', count: 1 }) });
  assert.deepEqual(take(9), { status: 200, answer: about({ state: 'sent', count: 1 }) });   // above the count: like equal
  go(kv, 'put', { package: Y }, 2000);                                                      // refused: nothing new to take
  assert.deepEqual(take(1), { status: 200, answer: about({ state: 'sent', count: 1 }) });
});

test('a wrong secret is no code, in every state', () => {
  const kv = opened();
  for (const step of [() => {}, () => go(kv, 'put', { package: X }, 2000), () => go(kv, 'close', { shown: P }, 2000)]) {
    step();
    const before = structuredClone(kv.rows), writes = kv.writes;
    assert.deepEqual(go(kv, 'take', { shown: Q, have: 0 }, 2000), gone);
    assert.deepEqual(go(kv, 'close', { shown: Q }, 2000), gone);
    assert.deepEqual(kv.rows, before);
    assert.equal(kv.writes, writes);
  }
});

test('close deletes the package and leaves a marker until the code ends', () => {
  const kv = opened();
  assert.deepEqual(go(store(), 'close', { shown: P }, 2000), gone);
  go(kv, 'put', { package: X }, 2000);
  assert.deepEqual(go(kv, 'close', { shown: P }, 2000), { status: 200, answer: about({}) });
  assert.equal(kv.get('package'), undefined);
  assert.deepEqual(go(kv, 'look', {}, 2000), { status: 200, answer: about({ state: 'closed', taken: 0 }) });
  assert.deepEqual(go(kv, 'open', { proof: P }, 2000), { status: 409, answer: { error: 'taken' } });   // its first requests again
  for (const [name, fields] of [['put', { package: Y }], ['take', { shown: P, have: 0 }], ['close', { shown: P }]])
    assert.deepEqual(go(kv, name, fields, 2000), gone);
  const never = opened();                                                                             // closed before anything was sent
  assert.equal(go(never, 'close', { shown: P }, 2000).status, 200);
  assert.equal(go(never, 'look', {}, 2000).answer.state, 'closed');
});

test('a code ends at its time and not before', () => {
  const kv = opened();
  go(kv, 'put', { package: X }, 2000);
  assert.equal(go(kv, 'look', {}, 87399).status, 200);
  assert.deepEqual(go(kv, 'look', {}, 87400), gone);
  assert.equal(kv.rows.size, 0);                                                                      // both rows went
  assert.deepEqual(go(kv, 'open', { proof: Q }, 87400), { status: 201, answer: { now: 87400, expires: 173800 }, alarm: 173800 });
});

test('a look, and a take with nothing new, write nothing', () => {
  const kv = opened();
  let writes = kv.writes;
  go(kv, 'look', {}, 2000); go(kv, 'take', { shown: P, have: 0 }, 2000);
  assert.equal(kv.writes, writes);
  go(kv, 'put', { package: X }, 2000);
  go(kv, 'take', { shown: P, have: 0 }, 2000);                                                        // the first hand-over notes what was taken
  writes = kv.writes;
  go(kv, 'take', { shown: P, have: 0 }, 2000); go(kv, 'take', { shown: P, have: 1 }, 2000); go(kv, 'look', {}, 2000);
  assert.equal(kv.writes, writes);
});

test('the alarm leaves a code that has not run out', () => {
  const kv = opened();
  assert.equal(due(kv, 87399), 87400);
  assert.equal(due(kv, 87400), null);
  assert.equal(due(store(), 2000), null);
});

test('a shorter life can be asked for', () => {
  assert.equal(go(store(), 'open', { proof: P }, 1000, 3).answer.expires, 1003);
});
