import assert from 'node:assert/strict';
import { test } from 'node:test';
import { LANGUAGES, words, pick, fill } from '../../public/words.js';

const holes = (text) => (text.match(/\{(number|time)\}/g) ?? []).sort().join();

test('every language has every word', () => {
  assert.deepEqual(LANGUAGES, ['en', 'de', 'fr', 'el', 'es', 'it', 'nl', 'pt-BR']);
  const keys = Object.keys(words.en);
  for (const lang of LANGUAGES) {
    assert.deepEqual(Object.keys(words[lang]), keys, lang);
    for (const key of keys) {
      const text = words[lang][key];
      assert.equal(typeof text, 'string', `${lang}.${key}`);
      assert.ok(text.trim().length > 0, `${lang}.${key} is empty`);
      assert.equal(holes(text), holes(words.en[key]), `${lang}.${key} placeholders`);
    }
  }
});

test('English is the table above', () => {
  assert.equal(words.en.heading, 'Set up Apple TV {number}');
  assert.equal(words.en.until, 'This code is good until {time}.');
  assert.equal(words.en.send, 'Send to the Apple TV');
  assert.equal(words.en.pickedUp, 'The Apple TV has it. If the sign-in fails there, show a new code on the Apple TV and send again.');
  assert.equal(words.en.unavailable, "Setting up with a phone isn't available right now. Try again later, or set up on the Apple TV itself.");
});

test("the language is the browser's own", () => {
  assert.equal(pick(['de-AT', 'en']), 'de');
  assert.equal(pick(['pt-PT']), 'pt-BR');
  assert.equal(pick(['ja', 'fr-CA']), 'fr');
  assert.equal(pick(['PT-pt']), 'pt-BR');
  assert.equal(pick(['ja']), 'en');
  assert.equal(pick([]), 'en');
  assert.equal(pick(undefined), 'en');
});

test('a number and a time are filled in', () => {
  assert.equal(fill('Set up Apple TV {number}', { number: '0715' }), 'Set up Apple TV 0715');
  assert.equal(fill('good until {time}. {time}', { time: 'Tuesday 14:05' }), 'good until Tuesday 14:05. Tuesday 14:05');
  assert.equal(fill('Sending… {other}', { number: '1' }), 'Sending… {other}');
});

test("an example's address is the same in every language, and so are http:// and https", () => {
  for (const lang of LANGUAGES) {
    assert.ok(words[lang].addressHint.endsWith(' jellyfin.example.com'), lang);
    assert.ok(words[lang].seerrHint.endsWith(' requests.example.com'), lang);
    assert.match(words[lang].liveTVAddressHint ?? '', /http:\/\/[ ,].* https\b/, lang);
  }
});
