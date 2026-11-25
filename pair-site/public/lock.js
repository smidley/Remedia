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

export async function codeNumber(key) {
  const h = await sha256(enc.encode('remedia-pairing/v1/number'), key);
  const n = ((h[0] << 24) | (h[1] << 16) | (h[2] << 8) | h[3]) >>> 0;
  return String(n % 10000).padStart(4, '0');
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

// What is wrong with an address, the Jellyfin server's, Seerr's or a Live TV source's alike.
const addressProblem = (address) => address.length > 300 ? 'addressLong'
  : UNUSABLE.test(address) || /[ @]/.test(address) ? 'addressCharacter'
    : reads(address) ? null : 'addressShape';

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
