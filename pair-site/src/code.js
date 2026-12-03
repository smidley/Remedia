// One pairing code's states. Pure and synchronous: it reads, decides and writes with no await,
// so a Durable Object running it never lets two requests for one code interleave.
export const DAY = 86400;

const gone = { status: 404, answer: { error: 'unavailable' } };

export function turn(kv, name, fields, now, same, life = DAY) {
  let record = kv.get('record');
  if (record && record.expires <= now) {          // a late code is no code
    kv.delete('record');
    kv.delete('package');
    record = undefined;
  }
  const about = more => ({ status: 200, answer: { ...more, now, expires: record.expires } });

  if (name === 'open') {
    if (!record) {
      record = { proof: fields.proof, state: 'open', count: 0, taken: 0, expires: now + life };
      kv.put('record', record);
    } else if (record.state === 'closed' || record.proof !== fields.proof) {
      return { status: 409, answer: { error: 'taken' } };
    }
    return { status: 201, answer: { now, expires: record.expires }, alarm: record.expires };
  }

  if (!record) return gone;
  // how many were sent is the Apple TV's to know, not a stranger's
  if (name === 'look') return about({ state: record.state, taken: record.taken });

  // The first package a code holds is the one it keeps: anybody with the link could send another.
  // The very bytes again are the same send, answered once more.
  if (name === 'put') {
    if (record.state === 'closed') return gone;
    const held = kv.get('package');
    if (held !== undefined && held !== fields.package) return { status: 409, answer: { error: 'sent' } };
    if (held === undefined) {
      kv.put('package', fields.package);
      record = { ...record, state: 'sent', count: record.count + 1 };
      kv.put('record', record);
    }
    return { status: 201, answer: about({}).answer };
  }

  // take and close are the Apple TV's: they need the secret, and a closed code is gone to it
  if (record.state === 'closed' || !same(record.proof, fields.shown)) return gone;

  if (name === 'close') {
    kv.delete('package');
    record = { ...record, state: 'closed' };
    kv.put('record', record);
    return about({});
  }

  // take
  const more = { state: record.state, count: record.count };
  if (record.count > fields.have) {
    more.package = kv.get('package');
    if (record.taken !== record.count) kv.put('record', { ...record, taken: record.count });
  }
  return about(more);
}

// The alarm: when the code ends, or null if it has already run out and everything may go.
export function due(kv, now) {
  const record = kv.get('record');
  return record && record.expires > now ? record.expires : null;
}
