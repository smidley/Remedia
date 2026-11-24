// Stands for the Apple TV: its own derivation, nothing imported from public/lock.js.
const enc = new TextEncoder();

export const hex = (b) => [...b].map((x) => x.toString(16).padStart(2, '0')).join('');
export const unhex = (s) => Uint8Array.from(s.match(/../g) ?? [], (h) => parseInt(h, 16));
export async function sha256hex(b) {
  return hex(new Uint8Array(await crypto.subtle.digest('SHA-256', b)));
}

const concat = (...parts) => {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) { out.set(p, at); at += p.length; }
  return out;
};
const b64u = (b) => btoa(String.fromCharCode(...b)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const ecdh = { name: 'ECDH', namedCurve: 'P-256' };

export async function pairFrom(privateHex, publicHex) {
  const pub = unhex(publicHex);
  const jwk = { kty: 'EC', crv: 'P-256', x: b64u(pub.slice(1, 33)), y: b64u(pub.slice(33)), d: b64u(unhex(privateHex)) };
  return { privateKey: await crypto.subtle.importKey('jwk', jwk, ecdh, false, ['deriveBits']), publicKey: pub };
}

export async function freshPair() {
  const k = await crypto.subtle.generateKey(ecdh, true, ['deriveBits']);
  return { privateKey: k.privateKey, publicKey: new Uint8Array(await crypto.subtle.exportKey('raw', k.publicKey)) };
}

export async function unlock(envelope, pair) {
  if (envelope.length !== 8285) throw new Error('size');
  const sender = envelope.slice(0, 65);
  const nonce = envelope.slice(65, 77);
  const locked = envelope.slice(77);
  const senderKey = await crypto.subtle.importKey('raw', sender, ecdh, false, []); // throws for a non-point
  const secret = await crypto.subtle.deriveBits({ name: 'ECDH', public: senderKey }, pair.privateKey, 256);
  const id = (await crypto.subtle.digest('SHA-256', concat(enc.encode('remedia-pairing/v1/request'), pair.publicKey))).slice(0, 16);
  const base = await crypto.subtle.importKey('raw', secret, 'HKDF', false, ['deriveBits']);
  const key = await crypto.subtle.importKey('raw', await crypto.subtle.deriveBits({
    name: 'HKDF', hash: 'SHA-256', salt: enc.encode('remedia-pairing/v1'),
    info: concat(enc.encode('package'), sender, pair.publicKey),
  }, base, 256), 'AES-GCM', false, ['decrypt']);
  const padded = new Uint8Array(await crypto.subtle.decrypt({
    name: 'AES-GCM', iv: nonce, additionalData: concat(enc.encode('remedia-pairing/v1/package'), new Uint8Array(id)),
  }, key, locked)); // throws when the tag does not match
  const length = padded[0] * 256 + padded[1];
  if (length > 8190) throw new Error('length');
  return new TextDecoder('utf-8', { fatal: true }).decode(padded.slice(2, 2 + length));
}
