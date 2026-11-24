import { lock } from '/public/lock.js';
import { pairFrom, unhex, sha256hex } from '/test/tv.js';
import { A, B } from '/test/unit/vectors.js';

export async function sameBytes(v) {
  const sent = await lock(v.package, unhex(v.tvPublic), await pairFrom(v.senderPrivate, v.senderPublic), unhex(v.nonce));
  return (await sha256hex(sent)) === v.sha256;
}

if (typeof document !== 'undefined') {
  const out = document.getElementById('out');
  try {
    if (!globalThis.crypto?.subtle) throw new Error('crypto.subtle is missing');
    out.replaceChildren();
    for (const [name, v] of [['A', A], ['B', B]]) {
      const line = document.createElement('p');
      line.textContent = `Vector ${name}: ${(await sameBytes(v)) ? 'the same bytes' : 'different'}`;
      out.append(line);
    }
  } catch (e) {
    out.textContent = `Failed: ${e.message}`;
  }
}
