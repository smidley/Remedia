#!/usr/bin/env python3
"""Checks the pairing service and its page (pair-site/), which take passwords.

    python3 Scripts/pair-site.py          check the tree; one line per fault, exit 1 on any
    python3 Scripts/pair-site.py --live   read the published site back as a browser asks for it,
                                          and ask the service once for a code nobody made;
                                          one line per difference, exit 1 on any

Only --live touches the network. --host <address> reads another site back (the local service,
when this script is tried).
"""
import importlib.util
import json
import pathlib
import re
import sys
import urllib.error
import urllib.request

REPO = pathlib.Path(__file__).resolve().parent.parent
SITE = REPO / "pair-site"
PUBLIC = SITE / "public"
DOCS = REPO / "docs-site" / "public"
HOST = "https://pair.remediatv.com"

# The docs' check, for served() and KEPT_OUT. Its name has a hyphen, so it is loaded by its path.
_spec = importlib.util.spec_from_file_location("docs_site", REPO / "Scripts" / "docs-site.py")
docs = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(docs)

FILES = {"404.html", "_headers", "favicon.png", "index.html", "lock.js", "pair.css", "pair.js",
         "words.js", "assets/manrope.ttf", "assets/manrope-license.txt", "assets/mark.png"}
COPIED = ("favicon.png", "assets/manrope.ttf", "assets/manrope-license.txt", "assets/mark.png")
LINK = "https://docs.remediatv.com/privacy#pairing"   # the one address the page may name
POLICY = ("default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self'; "
          "font-src 'self'; form-action 'none'; base-uri 'none'; frame-ancestors 'none'")
HEADERS = ("/*\n"
           f"  Content-Security-Policy: {POLICY}\n"
           "  X-Content-Type-Options: nosniff\n"
           "  Referrer-Policy: no-referrer\n"
           "  Strict-Transport-Security: max-age=31536000; includeSubDomains\n"
           "  Cache-Control: public, max-age=0, must-revalidate, no-transform\n")
SCRATCH = {".wrangler", "node_modules"}   # wrangler's own, which git ignores
NOBODY = "0" * 32


def walk(folder):
    return sorted(p for p in folder.rglob("*") if p.is_file()
                  and not SCRATCH & set(p.relative_to(SITE).parts))


def faults():
    say = lambda path, what: f"{path.relative_to(SITE).as_posix()}: {what}"
    here = {p.relative_to(PUBLIC).as_posix() for p in walk(PUBLIC)}
    for name in sorted(here - FILES):
        yield f"public/{name}: is not one of the page's files"
    for name in sorted(FILES - here):
        yield f"public/{name}: is missing"
    for name in COPIED:
        mine, theirs = PUBLIC / name, DOCS / name
        if mine.is_file() and (not theirs.is_file() or mine.read_bytes() != theirs.read_bytes()):
            yield f"public/{name}: is not the docs' file, byte for byte"

    text = {p: p.read_text(errors="replace") for p in walk(SITE) if p.suffix in (".html", ".css", ".js")}
    for path, body in text.items():
        public, src = PUBLIC in path.parents, SITE / "src" in path.parents
        if public or src:
            for found in re.finditer(r"[a-z][a-z0-9+.-]*://[^\s\"'`<>()\\]*", body, re.I):
                url = found.group()
                # A scheme with nothing after it but a sentence's own mark names nobody, in a sentence:
                # before a quote it is the start of an address that code puts together.
                alone = not url.split("://", 1)[1].strip(".,;:!?") and body[found.end():found.end() + 1].isspace()
                if url != LINK and not alone:
                    yield say(path, f"names {url}")
        if public:
            for url in re.findall(r"(?<![:\w/\\])//[a-z0-9-]+(?:\.[a-z0-9-]+)+", body, re.I):
                yield say(path, f"names {url}")
            for word in ("localStorage", "sessionStorage", "indexedDB", "document.cookie"):
                if word.lower() in body.lower():
                    yield say(path, f"uses {word}")
        if path.suffix == ".js" and (public or src) and "console." in body:
            yield say(path, "writes to the console")
        if src and re.search(r"\bfetch\b(?!\s*:)", body):
            yield say(path, "asks somebody (fetch): the service asks nobody")

    for name in ("index.html", "404.html"):
        path = PUBLIC / name
        if path not in text:
            continue
        for tag in re.findall(r"<[a-z][^>]*>", text[path], re.I | re.S):
            if re.match(r"<script\b", tag, re.I) and not re.search(r"\ssrc\s*=", tag, re.I):
                yield say(path, "a script without src")
            if re.match(r"<form\b", tag, re.I):
                yield say(path, "a <form>")
            if re.search(r"\sstyle\s*=", tag, re.I):
                yield say(path, "a style= attribute")
            if re.search(r"\son[a-z]+\s*=", tag, re.I):
                yield say(path, "an on…= attribute")

    headers = PUBLIC / "_headers"
    if not headers.is_file() or headers.read_text() != HEADERS:
        yield "public/_headers: is not the page's five headers under /*, character for character"

    config = SITE / "wrangler.jsonc"
    try:
        # ponytail: drops whole-line // comments only; a comment after a value fails to parse, loudly.
        wrangler = json.loads(re.sub(r"(?m)^\s*//.*$", "", config.read_text()))
    except (OSError, ValueError) as error:
        yield f"wrangler.jsonc: not read ({error})"
    else:
        if wrangler.get("observability", {}).get("enabled") is not False:
            yield "wrangler.jsonc: observability.enabled is not false"
        for key in ("workers_dev", "preview_urls"):
            if wrangler.get(key) is not False:
                yield f"wrangler.jsonc: {key} is not false"
        if wrangler.get("assets", {}).get("run_worker_first") != ["/api/*"]:
            yield 'wrangler.jsonc: assets.run_worker_first is not ["/api/*"]'
        if not any(r.get("pattern") == "pair.remediatv.com" for r in wrangler.get("routes", [])):
            yield "wrangler.jsonc: no route pair.remediatv.com"

    for path in walk(SITE):
        low = path.read_bytes().lower()
        for word in docs.KEPT_OUT:
            if word.encode() in low:
                yield say(path, f'holds "{word}"')


def looked(host):
    """One look for a code nobody made: the service's own 404, as JSON that nobody keeps."""
    asks = dict(docs.ASKS, **{"Content-Type": "application/json"})
    request = urllib.request.Request(f"{host}/api/look", data=json.dumps({"v": 1, "id": NOBODY}).encode(),
                                     headers=asks, method="POST")
    try:
        with urllib.request.urlopen(request, timeout=30) as answer:
            status, body, sent = answer.status, answer.read(), answer.headers
    except urllib.error.HTTPError as answer:
        status, body, sent = answer.code, answer.read(), answer.headers
    except OSError as error:
        yield f"/api/look: not read ({error})"
        return
    try:
        said = json.loads(body)
    except ValueError:
        said = None
    if status != 404 or said != {"error": "unavailable"}:
        yield f"/api/look: status {status} with {body[:80]!r}, not 404 with {{\"error\":\"unavailable\"}}"
    if (sent.get("Content-Type") or "").split(";")[0].strip() != "application/json":
        yield f"/api/look: Content-Type {sent.get('Content-Type')}, not application/json"
    if sent.get("Cache-Control") != "no-store":
        yield f"/api/look: Cache-Control {sent.get('Cache-Control')}, not no-store"


def main(argv):
    stray = [a for i, a in enumerate(argv) if a not in ("--live", "--host") and (i == 0 or argv[i - 1] != "--host")]
    if stray or argv[-1:] == ["--host"] or ("--host" in argv and "--live" not in argv):
        print("usage: pair-site.py [--live [--host <address>]]")
        return 2
    if "--live" in argv:
        host = argv[argv.index("--host") + 1] if "--host" in argv else HOST
        found = list(docs.served(PUBLIC, host)) + list(looked(host))
    else:
        found = list(faults())
    for line in found:   # silent when all is well
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
