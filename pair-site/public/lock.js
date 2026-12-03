// Reads the link and locks what is typed to the Apple TV's key. Web APIs only. Never unlocks.
const enc = new TextEncoder();
const ecdh = { name: 'ECDH', namedCurve: 'P-256' };
const MAX_JSON = 8190;
const KEY_TEXT = /^[A-Za-z0-9_-]{87}$/;

const concat = (...parts) => {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) { out.set(p, at); at += p.length; }
  return out;
};
const sha256 = async (...parts) => new Uint8Array(await crypto.subtle.digest('SHA-256', concat(...parts)));

export const base64 = (bytes) => btoa(String.fromCharCode(...bytes));
const base64url = (bytes) => base64(bytes).replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '');
const fromBase64url = (text) => Uint8Array.from(atob(text.replaceAll('-', '+').replaceAll('_', '/') + '='), (c) => c.charCodeAt(0));
const importPoint = (key) => crypto.subtle.importKey('raw', key, ecdh, false, []);

export async function readHash(hash) {
  if (hash === '' || hash === '#') return { kind: 'none' };
  const dot = hash.indexOf('.');
  const version = dot < 0 ? '' : hash.slice(1, dot);
  if (!/^[1-9][0-9]*$/.test(version)) return { kind: 'broken' };
  if (version !== '1') return { kind: 'newer' };
  const text = hash.slice(dot + 1);
  if (!KEY_TEXT.test(text)) return { kind: 'broken' };
  const key = fromBase64url(text);
  // the last character holds four bits only: a spelling that decodes to the same bytes is no code
  if (key.length !== 65 || base64url(key) !== text) return { kind: 'broken' };
  try { await importPoint(key); } catch { return { kind: 'broken' }; }
  return { kind: 'code', version: 1, key };
}

const hex = (b) => [...b].map((x) => x.toString(16).padStart(2, '0')).join('');

export async function codeId(key) {
  return hex((await sha256(enc.encode('remedia-pairing/v1/request'), key)).slice(0, 16));
}

// Eight digits in two groups, so a key made to show another Apple TV's number takes about 10^8
// tries, where four took 10^4. The last group is the four digits builds before showed.
// ponytail: still a hash of the key alone; a slow hash would make each try cost more
export async function codeNumber(key) {
  const h = await sha256(enc.encode('remedia-pairing/v1/number'), key);
  const n = ((h[0] << 24) | (h[1] << 16) | (h[2] << 8) | h[3]) >>> 0;
  const digits = String(n % 100000000).padStart(8, '0');
  return `${digits.slice(0, 4)}\u00a0${digits.slice(4)}`;
}

// Cc, Cf, Zl, Zp, and any space but the plain one
const UNUSABLE = /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]|(?! )\p{Zs}/u;

// Whether an address reads as a server's: after http or https and its marks, which the Apple TV
// mends when they slip, a name or a bracketed number, and at most one port. A name needs no
// percent escape, and holds none of the marks a URL has no place for in a name. A colon is
// followed by a port: a colon alone is what another scheme leaves (rtsp, say, with its marks),
// which the Apple TV would read as a machine of the scheme's name. What does not read here the
// Apple TV could not read, would read as another machine, or no server could answer at, and
// there nobody could correct it. Nothing is asked of the address: it is only read.
const reads = (address) => {
  const [, server] = /^(?:https?[:;/\\|]+)?([^/?#]*)/i.exec(address);
  const at = /^(?:\[[0-9a-f:.]+\]|[^:[\]%\\"<>^`{|}]+)(?::(\d+))?$/i.exec(server);
  return at !== null && Number(at[1] ?? 0) <= 65535;
};

// An IPv4 address, as a number, that is this machine (0/8, 127/8) or its local link (169.254/16).
const localV4 = (a) => a < 0x01000000 || (a >>> 24) === 127 || (a >>> 16) === 0xa9fe;

// An IPv4 address as a resolver reads one: one to four parts, each decimal, octal (a leading 0)
// or hex (0x), the last filling what the others leave. Null for anything else.
const v4 = (host) => {
  const parts = host.split('.');
  if (parts.length > 4) return null;
  const n = parts.map((p) => /^0x[0-9a-f]*$/.test(p) ? parseInt(p.slice(2) || '0', 16)
    : /^0[0-7]*$/.test(p) ? parseInt(p, 8) : /^[1-9][0-9]*$/.test(p) ? Number(p) : NaN);
  const last = n.pop();
  if (n.some((x) => !(x <= 255)) || !(last < 256 ** (4 - n.length))) return null;
  return n.reduce((a, x, i) => a + x * 256 ** (3 - i), 0) + last;
};

// The eight 16-bit words of an IPv6 address, a dotted IPv4 tail included, or null.
const v6 = (host) => {
  const [head, tail, more] = host.split('::');
  if (more !== undefined) return null;
  const words = (part) => (part ? part.split(':') : []).flatMap((w) => {
    if (w.includes('.')) { const a = v4(w); return a === null ? [NaN] : [a >>> 16, a & 0xffff]; }
    return /^[0-9a-f]{1,4}$/.test(w) ? [parseInt(w, 16)] : [NaN];
  });
  const left = words(head);
  const right = tail === undefined ? [] : words(tail);
  const gap = 8 - left.length - right.length;
  if ((tail === undefined ? gap !== 0 : gap < 1) || [...left, ...right].some(Number.isNaN)) return null;
  return [...left, ...Array(gap).fill(0), ...right];
};

// Whether an address that reads names this machine or its local link, which the Apple TV must not
// be aimed at: localhost, 0/8, 127/8, 169.254/16, :: and ::1, fe80::/10, and IPv4 inside IPv6.
const isLocal = (address) => {
  const [, server] = /^(?:https?[:;/\\|]+)?([^/?#]*)/i.exec(address);
  const host = /^(\[[^\]]*\]|[^:]*)/.exec(server)[1].toLowerCase().replace(/\.+$/, '');
  if (host === 'localhost' || host.endsWith('.localhost')) return true;
  const a = v4(host);
  if (a !== null) return localV4(a);
  const w = host.startsWith('[') ? v6(host.slice(1, -1)) : null;
  if (w === null) return false;
  if (w.slice(0, 7).every((x) => x === 0) && w[7] <= 1) return true;
  if ((w[0] & 0xffc0) === 0xfe80) return true;
  return w.slice(0, 5).every((x) => x === 0) && w[5] === 0xffff && localV4(w[6] * 65536 + w[7]);
};

// What is wrong with an address, the Jellyfin server's, Seerr's or a Live TV source's alike.
const addressProblem = (address) => address.length > 300 ? 'addressLong'
  : UNUSABLE.test(address) || /[ @]/.test(address) ? 'addressCharacter'
    : !reads(address) ? 'addressShape' : isLocal(address) ? 'addressLocal' : null;

// The package's text, or the first problem with the id of the field it is about. Seerr and Live TV
// are in the package only when they are typed.
export function packageText({ address, username, password, seerr = '', tvAddress = '', tvUsername = '', tvPassword = '' }) {
  [address, username, seerr, tvAddress, tvUsername] = [address, username, seerr, tvAddress, tvUsername].map((text) => text.trim());
  const at = (field, problem) => ({ problem, field });
  if (address === '') return at('address', 'addressEmpty');
  if (addressProblem(address)) return at('address', addressProblem(address));
  if (username === '') return at('username', 'usernameEmpty');
  if (username.length > 100) return at('username', 'usernameLong');
  if (UNUSABLE.test(username)) return at('username', 'usernameCharacter');
  if (password.length > 200) return at('password', 'passwordLong');
  const body = { v: 1, jellyfin: { address, username, password } };
  if (seerr !== '') {
    if (addressProblem(seerr)) return at('seerr', addressProblem(seerr));
    body.seerr = { address: seerr };
  }
  if (tvAddress !== '' || tvUsername !== '' || tvPassword !== '') {
    if (tvAddress === '') return at('tv-address', 'liveTVAddressEmpty');
    if (addressProblem(tvAddress)) return at('tv-address', addressProblem(tvAddress));
    // a user name and a password, or neither: a Dispatcharr needs no login to watch
    if ((tvUsername === '') !== (tvPassword === '')) return at(tvUsername === '' ? 'tv-username' : 'tv-password', 'liveTVLogin');
    if (tvUsername.length > 100) return at('tv-username', 'usernameLong');
    if (UNUSABLE.test(tvUsername)) return at('tv-username', 'usernameCharacter');
    if (tvPassword.length > 200) return at('tv-password', 'passwordLong');
    body.liveTV = { address: tvAddress, username: tvUsername, password: tvPassword };
  }
  const json = JSON.stringify(body);
  if (enc.encode(json).length > MAX_JSON) return { problem: 'tooLong' };
  return { json };
}

export async function lock(json, key, sender, nonce) {
  const body = enc.encode(json);
  if (body.length > MAX_JSON) throw new Error('package too long');
  const tvKey = await importPoint(key);
  if (!sender) {
    const k = await crypto.subtle.generateKey(ecdh, false, ['deriveBits']);
    sender = { privateKey: k.privateKey, publicKey: new Uint8Array(await crypto.subtle.exportKey('raw', k.publicKey)) };
  }
  nonce ??= crypto.getRandomValues(new Uint8Array(12));
  const secret = await crypto.subtle.deriveBits({ name: 'ECDH', public: tvKey }, sender.privateKey, 256);
  const base = await crypto.subtle.importKey('raw', secret, 'HKDF', false, ['deriveBits']);
  const packageKey = await crypto.subtle.importKey('raw', await crypto.subtle.deriveBits({
    name: 'HKDF', hash: 'SHA-256', salt: enc.encode('remedia-pairing/v1'),
    info: concat(enc.encode('package'), sender.publicKey, key),
  }, base, 256), 'AES-GCM', false, ['encrypt']);
  const padded = new Uint8Array(8192);
  padded[0] = body.length >> 8;
  padded[1] = body.length & 255;
  padded.set(body, 2);
  const id = (await sha256(enc.encode('remedia-pairing/v1/request'), key)).slice(0, 16);
  const locked = new Uint8Array(await crypto.subtle.encrypt({
    name: 'AES-GCM', iv: nonce, additionalData: concat(enc.encode('remedia-pairing/v1/package'), id),
  }, packageKey, padded)); // 8,192 bytes of lock, then the 16-byte tag
  return concat(sender.publicKey, nonce, locked);
}
