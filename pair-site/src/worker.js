// The Worker: glue between the requests and one Durable Object for each code. No rule lives here.
import { DurableObject } from 'cloudflare:workers';
import { DAY, turn, due } from './code.js';
import { hear } from './requests.js';

const seconds = () => Math.floor(Date.now() / 1000);

// Both strings are hex of a known length; a length that differs is a difference.
function same(a, b) {
  const x = new TextEncoder().encode(a), y = new TextEncoder().encode(b);
  return x.length === y.length && crypto.subtle.timingSafeEqual(x, y);
}

export class Code extends DurableObject {
  // Only the tests set it, and it can only shorten the 24 hours.
  life() {
    const n = Number(this.env.LIFETIME_SECONDS);
    return Number.isInteger(n) && n > 0 && n < DAY ? n : DAY;
  }

  async ask(name, fields) {
    const done = turn(this.ctx.storage.kv, name, fields, seconds(), same, this.life());
    if (done.alarm) await this.ctx.storage.setAlarm(done.alarm * 1000);   // seconds to milliseconds
    return { status: done.status, answer: done.answer };
  }

  // May run twice, or late, after a new code was made under the same id.
  async alarm() {
    const at = due(this.ctx.storage.kv, seconds());
    if (at === null) await this.ctx.storage.deleteAll();
    else await this.ctx.storage.setAlarm(at * 1000);
  }
}

export default { fetch: (request, env) => hear(request, (id, name, fields) => env.CODES.getByName(id).ask(name, fields)) };
