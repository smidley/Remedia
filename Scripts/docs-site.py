#!/usr/bin/env python3
"""Checks the pages of docs.remediatv.com, and keeps their shared parts alike.

    python3 Scripts/docs-site.py          check; one line per fault, exit 1 on any
    python3 Scripts/docs-site.py --sync   copy the header, sidebar and footer of
                                          index.html into every other page, then check
    python3 Scripts/docs-site.py --live   read the published site back as a browser asks for it;
                                          one line per file that is not served as it is here, exit 1 on any

The shared parts sit between <!-- shell:top --> ... <!-- /shell:top --> and
<!-- shell:bottom --> ... <!-- /shell:bottom -->. They are written once, in index.html.
--root <folder> checks another folder (the script's own trial uses it), and --host <address>
reads another site back.
"""
import collections
import pathlib
import re
import sys
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent / "docs-site" / "public"
HOST = "https://docs.remediatv.com"
# What a browser sends. Cloudflare adds to a page only for a request whose Accept asks for HTML:
# on 2026-11-15 it added its Web Analytics script, and a plain request never showed it.
# The User-Agent is needed too: asked with Python's own, the site answers 403 for every file.
ASKS = {"Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
        "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"}
PARTS = ("top", "bottom")
# Words no page may hold: the fork rules name them only where the license requires.
KEPT_OUT = ("rivulet", "gurley")
CURRENT = ' aria-current="page"'


def part(html, name):
    found = re.search(rf"<!-- shell:{name} -->(.*?)<!-- /shell:{name} -->", html, re.S)
    return found.group(1) if found else None


def marked(shell, page):
    """The shared part as `page` shows it: its own sidebar link is the current one."""
    shell = shell.replace(CURRENT, "")
    href = "/" if page == "index" else "/" + page
    return shell.replace(f'<a href="{href}">', f'<a href="{href}"{CURRENT}>')


def sync(root):
    index = (root / "index.html").read_text()
    for path in sorted(root.glob("*.html")):
        if path.name == "index.html":
            continue
        html = path.read_text()
        for name in PARTS:
            new = marked(part(index, name), path.stem)
            html = re.sub(rf"(<!-- shell:{name} -->).*?(<!-- /shell:{name} -->)",
                          lambda m: m.group(1) + new + m.group(2), html, flags=re.S)
        path.write_text(html)


def faults(root):
    pages = {p.stem: p.read_text() for p in sorted(root.glob("*.html"))}
    index = pages.get("index", "")
    for name, html in pages.items():
        say = lambda what: f"{name}.html: {what}"
        for which in PARTS:
            if part(html, which) is None:
                yield say(f"no shell:{which} marks")
            elif part(index, which) is not None and part(html, which) != marked(part(index, which), name):
                yield say(f"its shell:{which} differs from index.html (run --sync)")
        if not re.search(r"<title>[^<]+</title>", html):
            yield say("no title")
        if not re.search(r'<meta name="description" content="[^"]+">', html):
            yield say("no description")
        if len(re.findall(r"<h1[ >]", html)) != 1:
            yield say("wants exactly one h1")
        if re.search(r'<figure class="shot[^"]*"><img [^>]*alt=""', html):
            yield say("a picture has no description (alt)")
        if "<script" in html.lower():
            yield say("has a script")
        for tag, url in re.findall(r'<(link(?! rel="canonical")|img|source|iframe)\b[^>]*?(?:href|src)="([^"]+)"', html):
            if re.match(r"(https?:)?//", url):
                yield say(f"loads {url} from another host")
        for url in re.findall(r'(?:href|src)="([^"]+)"', html):
            if re.match(r"(https?:|mailto:|#)", url):
                continue
            if not url.startswith("/"):
                yield say(f"link {url} is not from the root")
                continue
            target = url.split("#")[0].lstrip("/")
            if not ((root / target).is_file() or (root / (target or "index")).with_suffix(".html").is_file()):
                yield say(f"link {url} leads nowhere")
        for anchor in re.findall(r'href="#([^"]+)"', html):
            if f'id="{anchor}"' not in html:
                yield say(f"link #{anchor} leads nowhere")
        low = html.lower()
        for word in KEPT_OUT:
            if word in low:
                yield say(f'holds "{word}"')
    css = (root / "styles.css").read_text() if (root / "styles.css").is_file() else ""
    if re.search(r"url\(['\"]?(https?:)?//", css):
        yield "styles.css: loads from another host"


def promised(root):
    """The headers that _headers gives every address. One of them is what stops a browser
    running a script that was added on the way out, so they are read back too."""
    # ponytail: reads each header line as if it were under /*, the one block there is.
    # Teach it paths when _headers gets a second block.
    path = root / "_headers"
    lines = path.read_text().splitlines() if path.is_file() else []
    return dict(line.strip().split(": ", 1) for line in lines if line[:1].isspace() and ": " in line)


def served(root, host):
    """Each file as `host` serves it to a browser, against the file: a line for each that differs."""
    files = sorted(p for p in root.rglob("*") if p.is_file() and not p.name.startswith((".", "_")))
    headers, without = promised(root), collections.Counter()
    for path in files:
        name = path.relative_to(root).as_posix()
        url, wanted = "/" + name, 200
        # ponytail: only the root has an index.html. One in a sub-folder would be asked for as
        # /<folder>/index: give it /<folder>/ here when the site gets one.
        if name == "index.html":
            url = "/"
        elif name == "404.html":  # the body of any address that is no page
            url, wanted = "/no-such-page", 404
        elif name.endswith(".html"):
            url = "/" + name[:-5]
        try:
            with urllib.request.urlopen(urllib.request.Request(host + url, headers=ASKS), timeout=30) as answer:
                status, body, sent = answer.status, answer.read(), answer.headers
        except urllib.error.HTTPError as answer:
            status, body, sent = answer.code, answer.read(), answer.headers
        except OSError as error:
            yield f"{url}: not read ({error})"
            continue
        without.update(header for header, value in headers.items() if sent.get(header) != value)
        here = path.read_bytes()
        if status != wanted:
            yield f"{url}: status {status}, not {wanted}"
        elif body != here:
            added = b"<script" in body.lower() and b"<script" not in here.lower()
            what = "with a script the file does not have" if added else f"as {len(body)} bytes, where the file is {len(here)}"
            yield f"{url}: is served {what} ({name})"
    for header, count in without.items():
        yield f"{header}: {count} of {len(files)} files are not served with it as _headers has it (missing, or changed on the way)"
    if not files:
        yield f"{root}: no files to compare"


def main(argv):
    root = pathlib.Path(argv[argv.index("--root") + 1]) if "--root" in argv else ROOT
    if "--live" in argv:
        host = argv[argv.index("--host") + 1] if "--host" in argv else HOST
        found = list(served(root, host))
        print("\n".join(found) if found else f"{host}: every file is served as it is here")
        return 1 if found else 0
    if "--sync" in argv:
        sync(root)
    found = list(faults(root))
    print("\n".join(found) if found else f"{len(list(root.glob('*.html')))} pages, no faults")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
