// The search box of these pages. What is typed is matched here, in the browser, against
// /search.json: one entry for each section of each page, written by
// `python3 Scripts/docs-site.py --sync`. Nothing that is typed is sent anywhere.
(function () {
  "use strict";

  function words(typed) {
    return typed.toLowerCase().split(/\s+/).filter(Boolean);
  }

  // The sections that hold every word, best first. A word in the section's heading counts
  // most, then one in its page's name, then one in its text; ties stay in the pages' order.
  // ponytail: a plain scan of every section at each key, which a few hundred sections bear.
  // Build an index of words when the pages are many times what they are.
  function find(entries, typed, limit) {
    const wanted = words(typed);
    if (!wanted.length) return [];
    const found = [];
    entries.forEach((entry, place) => {
      const heading = entry.h.toLowerCase(), page = entry.p.toLowerCase(), text = entry.t.toLowerCase();
      let score = 0;
      for (const word of wanted) {
        if (heading.includes(word)) score += 8;
        else if (page.includes(word)) score += 4;
        else if (text.includes(word)) score += 1;
        else return;
      }
      found.push({ entry, score, place });
    });
    found.sort((a, b) => b.score - a.score || a.place - b.place);
    return found.slice(0, limit).map((one) => one.entry);
  }

  // The section's text around the first word found in it, or its beginning.
  function snippet(entry, typed) {
    const text = entry.t, low = text.toLowerCase();
    let at = -1;
    for (const word of words(typed)) {
      const here = low.indexOf(word);
      if (here >= 0 && (at < 0 || here < at)) at = here;
    }
    let from = Math.max(0, at - 40);
    if (from) {  // begin at a whole word
      const space = text.indexOf(" ", from);
      if (space >= 0 && space < at) from = space + 1;
    }
    const to = from + 140;
    return (from ? "…" : "") + text.slice(from, to).trim() + (to < text.length ? "…" : "");
  }

  if (typeof module !== "undefined") {  // the tests, in Node
    module.exports = { find, snippet };
    return;
  }

  const box = document.querySelector(".search");
  if (!box) return;
  const input = box.querySelector("input"), list = box.querySelector("ol");
  let entries = null, asked = false;
  box.hidden = false;

  function load() {
    if (asked) return;
    asked = true;
    fetch("/search.json")
      .then((answer) => answer.json())
      .then((read) => { entries = read; show(); })
      .catch(() => { asked = false; say("Search could not load."); });
  }

  function say(what) {
    const line = document.createElement("li");
    line.className = "none";
    line.textContent = what;
    list.replaceChildren(line);
  }

  function show() {
    const typed = input.value;
    list.textContent = "";
    list.hidden = !words(typed).length || !entries;  // nothing is said until the list is read
    if (list.hidden) return;
    const found = find(entries, typed, 8);
    if (!found.length) say("No section has those words.");
    for (const entry of found) {
      const item = document.createElement("li"), link = document.createElement("a");
      const name = document.createElement("strong"), cut = document.createElement("span");
      link.href = entry.u;
      name.textContent = entry.h === entry.p ? entry.p : entry.p + " › " + entry.h;
      cut.textContent = snippet(entry, typed);
      link.append(name, cut);
      item.append(link);
      list.append(item);
    }
  }

  input.addEventListener("focus", () => { load(); show(); });
  input.addEventListener("input", () => { load(); show(); });
  input.addEventListener("keydown", (event) => {
    if (event.key === "Escape") { input.value = ""; show(); }
    if (event.key === "Enter") { const first = list.hidden ? null : list.querySelector("a"); if (first) first.click(); }
  });
  // A result on the page that is open only moves the page, so the list is put away by hand.
  list.addEventListener("click", () => { list.hidden = true; });
  document.addEventListener("click", (event) => { if (!box.contains(event.target)) list.hidden = true; });
  document.addEventListener("keydown", (event) => {
    if (event.key === "/" && document.activeElement !== input) { event.preventDefault(); input.focus(); }
  });
})();
