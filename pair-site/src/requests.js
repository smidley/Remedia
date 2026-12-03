// The five requests: what each must be before any code is asked, and how a request is heard.
// Runs in the Workers runtime: only web globals here, no Node.
export const NAMES = ['open', 'look', 'put', 'take', 'close'];

const MAX = 16384;
const HEX32 = /^[0-9a-f]{32}$/, HEX64 = /^[0-9a-f]{64}$/, POINT = /^04[0-9a-f]{128}$/;   // an uncompressed P-256 key
const PACKAGE = /^[A-Za-z0-9+/]{11046}[AEIMQUYcgkosw048]=$/;   // 8,285 bytes, written one way only; never decoded

// Each request's fields, by the checks they must pass. Fields not named here are ignored.
const SHAPES = {
  open: { id: HEX32, proof: HEX64, key: POINT },
  look: { id: HEX32 },
  put: { id: HEX32, package: PACKAGE },
  take: { id: HEX32, secret: HEX64, have: Number.isSafeInteger },
  close: { id: HEX32, secret: HEX64 },
};

export function read(name, body) {
  const shape = Object.hasOwn(SHAPES, name) ? SHAPES[name] : null;
  if (!shape || body === null || typeof body !== 'object' || Array.isArray(body) || body.v !== 1) return null;
  const fields = {};
  for (const [key, check] of Object.entries(shape)) {
    const value = body[key];
    const ok = typeof check === 'function' ? check(value) && value >= 0 : typeof value === 'string' && check.test(value);
    if (!ok) return null;
    fields[key] = value;
  }
  return fields;
}

const reply = (status, answer, more) => new Response(JSON.stringify(answer), {
  status,
  headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', ...more },
});
const bad = () => reply(400, { error: 'bad' });

// The body, a piece at a time, stopping at the first byte past the limit; null when too long or absent.
async function bytes(request) {
  if (!request.body) return null;
  const reader = request.body.getReader(), pieces = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.length;
    if (size > MAX) { await reader.cancel(); return null; }
    pieces.push(value);
  }
  const all = new Uint8Array(size);
  let at = 0;
  for (const piece of pieces) { all.set(piece, at); at += piece.length; }
  return all;
}

const unhex = hex => Uint8Array.from(hex.match(/../g), pair => parseInt(pair, 16));
const hex = bytes => Array.from(bytes, byte => byte.toString(16).padStart(2, '0')).join('');
async function hashed(secret) {
  return hex(new Uint8Array(await crypto.subtle.digest('SHA-256', unhex(secret))));
}

// A code is opened only with the Apple TV's key, which its id is the hash of, as the page reads it
// from the link: an id nobody holds a key for is never made, and no code is asked about one.
const LABEL = new TextEncoder().encode('remedia-pairing/v1/request');
async function keyMakes(id, key) {
  const point = unhex(key);
  try { await crypto.subtle.importKey('raw', point, { name: 'ECDH', namedCurve: 'P-256' }, false, []); } catch { return false; }
  const all = new Uint8Array(LABEL.length + point.length);
  all.set(LABEL); all.set(point, LABEL.length);
  return hex(new Uint8Array(await crypto.subtle.digest('SHA-256', all)).slice(0, 16)) === id;
}

export async function hear(request, object) {
  const name = new URL(request.url).pathname.match(/^\/api\/([a-z]+)$/)?.[1];
  if (!NAMES.includes(name)) return reply(404, { error: 'unavailable' });
  if (request.method !== 'POST') return reply(405, { error: 'bad' }, { Allow: 'POST' });
  const type = (request.headers.get('content-type') ?? '').split(';')[0].trim().toLowerCase();
  if (type !== 'application/json') return bad();
  const raw = await bytes(request);
  if (raw === null) return bad();
  let fields;
  try { fields = read(name, JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(raw))); } catch { return bad(); }
  if (fields === null) return bad();
  const { id, secret, key, ...rest } = fields;
  if (key !== undefined && !(await keyMakes(id, key))) return bad();
  if (secret !== undefined) rest.shown = await hashed(secret);
  try {
    const { status, answer } = await object(id, name, rest);
    return reply(status, answer);
  } catch {
    return reply(503, { error: 'busy' });
  }
}
