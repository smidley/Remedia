// The pairing page: reads the code from the link, asks the service about it, and sends what is
// typed, locked to that Apple TV's key. Keeps nothing and talks only to its own address.
import { readHash, codeId, codeNumber, packageText, lock, base64 } from './lock.js';
import { words, pick, fill } from './words.js';

const $ = id => document.getElementById(id);
const language = pick(navigator.languages);
const said = words[language];
const WAIT = 15000;          // a request gives up after this
const LOOKS = [5, 15, 30];   // seconds after a send

document.documentElement.lang = language;
document.title = said.title;
for (const element of document.querySelectorAll('[data-w]')) element.textContent = said[element.dataset.w];
addEventListener('hashchange', () => location.reload());

const say = (id, key) => { $(id).textContent = key ? said[key] : ''; };

// A POST of JSON to the service: { status, answer } for an answer of its own, or null.
async function ask(name, body) {
  const stop = new AbortController();
  const timer = setTimeout(() => stop.abort(), WAIT);
  try {
    const response = await fetch(`/api/${name}`, {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ v: 1, ...body }), signal: stop.signal,
    });
    if (!(response.headers.get('content-type') ?? '').startsWith('application/json')) return null;
    const answer = await response.json();
    return answer && typeof answer === 'object' ? { status: response.status, answer } : null;
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

async function begin() {
  if (!globalThis.crypto?.subtle) return say('state', 'unsupported');
  const link = await readHash(location.hash);
  if (link.kind !== 'code') return say('state', link.kind);
  const id = await codeId(link.key);
  $('heading').textContent = fill(said.heading, { number: await codeNumber(link.key) });
  say('state', 'checking');
  const look = await ask('look', { id });
  const good = look?.status === 200 && ['open', 'sent'].includes(look.answer.state);
  if (!good) {
    if (look?.status === 200 && look.answer.state === 'closed') return say('state', 'used');
    if (look?.status === 404 && look.answer.error === 'unavailable') return say('state', 'ranOut');
    return say('state', 'unavailable');
  }
  const left = look.answer.expires - look.answer.now;   // seconds; the service never gives more than a day
  if (!(left > 0 && left <= 86400)) return say('state', 'unavailable');
  say('state');
  const end = new Date(Date.now() + left * 1000);
  const time = new Intl.DateTimeFormat(language, { weekday: 'long', hour: 'numeric', minute: '2-digit' })
    .format(end).replace(/\.$/, '');   // the sentence has a full stop of its own
  $('until').textContent = fill(said.until, { time });
  $('form').hidden = false;
  ready(id, link.key);
}

function ready(id, key) {
  const send = $('send'), more = $('more');
  const fields = ['address', 'username', 'password', 'seerr', 'tv-address', 'tv-username', 'tv-password'].map($);
  const hints = { address: 'address-hint', seerr: 'seerr-hint', 'tv-address': 'tv-note tv-address-hint' };
  let timers = [], round = 0, last = null;

  for (const [box, field] of [['show', 'password'], ['tv-show', 'tv-password']])
    $(box).addEventListener('change', () => { $(field).type = $(box).checked ? 'text' : 'password'; });
  for (const field of fields) field.addEventListener('keydown', event => {
    if (event.key === 'Enter' && !event.isComposing && event.keyCode !== 229) { event.preventDefault(); send.click(); }
  });

  $('share').addEventListener('click', async () => {
    say('shared');
    $('link').hidden = true;
    try {
      if (!navigator.share) throw new Error('no share');
      await navigator.share({ url: location.href });
      return;
    } catch (error) {
      if (error?.name === 'AbortError') return;   // the person's own cancel
    }
    try {
      await navigator.clipboard.writeText(location.href);
      say('shared', 'copied');
    } catch {
      say('shared', 'copyByHand');
      $('link').value = location.href;
      $('link').hidden = false;
      $('link').select();
    }
  });

  // the field a problem is about is marked, and names the problem, for a screen reader too
  const mark = id => {
    for (const field of fields) {
      const wrong = field.id === id;
      if (wrong) field.setAttribute('aria-invalid', 'true'); else field.removeAttribute('aria-invalid');
      const described = [...(hints[field.id] ? [hints[field.id]] : []), ...(wrong ? ['problem'] : [])].join(' ');
      if (described) field.setAttribute('aria-describedby', described); else field.removeAttribute('aria-describedby');
      if (wrong && more.contains(field)) more.open = true;   // a field that is wrong is never left folded away
    }
  };

  send.addEventListener('click', async () => {
    const made = packageText({
      address: $('address').value, username: $('username').value, password: $('password').value,
      seerr: $('seerr').value, tvAddress: $('tv-address').value, tvUsername: $('tv-username').value, tvPassword: $('tv-password').value,
    });
    mark(made.field);
    if (made.problem) return say('problem', made.problem);
    send.disabled = true;   // the one guard against a second send, set before anything is awaited
    say('problem');
    say('result', 'sending');
    for (const timer of timers) clearTimeout(timer);
    timers = [];
    const mine = ++round;
    let put = null;
    try {
      // the same fields are sent as the same bytes, so a send whose answer was lost can be sent again
      if (last?.json !== made.json) last = { json: made.json, package: base64(await lock(made.json, key)) };
      put = await ask('put', { id, package: last.package });
    } catch { /* it could not be locked: said as not available */ }
    send.disabled = false;
    if (mine !== round) return;
    if (put?.status === 201) {
      say('result', 'sent');
      follow(mine);
    } else say('result', put?.status === 404 ? 'refused'
      : put?.status === 409 && put.answer.error === 'sent' ? 'alreadySent' : 'unavailable');
  });

  // Look again after a send, and say the first of what it finds; stop at the first.
  function follow(mine) {
    LOOKS.forEach((seconds, at) => timers.push(setTimeout(async () => {
      const look = await ask('look', { id });
      if (mine !== round) return;
      const found = look?.status === 404 && look.answer.error === 'unavailable' ? 'refused'
        : look?.status !== 200 ? null
          : look.answer.state === 'closed' ? 'used'
            : look.answer.taken > 0 ? 'pickedUp' : null;
      if (found) {
        round++;   // drops what is left of the looks
        for (const timer of timers) clearTimeout(timer);
        return say('result', found);
      }
      if (at === LOOKS.length - 1) say('result', 'later');
    }, seconds * 1000)));
  }
}

begin().catch(() => say('state', 'unavailable'));
