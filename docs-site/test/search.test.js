// node --test docs-site/test/search.test.js
const test = require("node:test");
const assert = require("node:assert");
const { find, snippet } = require("../public/search.js");

const entries = [
  { u: "/player", p: "The player", h: "The player", t: "Press Play to start a title. Subtitles are chosen from the rail." },
  { u: "/subtitles#styled", p: "Subtitles", h: "Styled subtitles", t: "A styled track keeps its fonts and its places on the picture." },
  { u: "/settings#playback", p: "Settings", h: "Playback", t: "Skip Back, Autoplay Limit and subtitles while muted." },
];

test("a section is found only when it holds every word", () => {
  assert.deepStrictEqual(find(entries, "styled fonts", 8).map((e) => e.u), ["/subtitles#styled"]);
  assert.deepStrictEqual(find(entries, "styled autoplay", 8), []);
});

test("a word in the heading comes before one in the page's name, and that before the text", () => {
  assert.deepStrictEqual(find(entries, "SUBTITLES", 8).map((e) => e.u),
    ["/subtitles#styled", "/player", "/settings#playback"]);
});

test("nothing typed finds nothing, and no more is listed than asked for", () => {
  assert.deepStrictEqual(find(entries, "   ", 8), []);
  assert.strictEqual(find(entries, "s", 2).length, 2);
});

test("the snippet is the text around the first word found", () => {
  const long = { u: "/x", p: "X", h: "X", t: "a ".repeat(100) + "needle" + " b".repeat(100) };
  const cut = snippet(long, "needle");
  assert.ok(cut.includes("needle") && cut.startsWith("…") && cut.endsWith("…") && cut.length < 160, cut);
  assert.strictEqual(snippet(entries[2], "nowhere"), entries[2].t);
});
