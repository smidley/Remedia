#!/usr/bin/env python3
"""Checks the pages of docs.remediatv.com, and keeps their shared parts alike.

    python3 Scripts/docs-site.py          check; one line per fault, exit 1 on any
    python3 Scripts/docs-site.py --sync   copy the header, sidebar and footer of
                                          index.html into every other page, give every
                                          section heading an id and a link to itself, write
                                          search.json, then check
    python3 Scripts/docs-site.py --trial  the script's own check of --sync, on two made-up pages
    python3 Scripts/docs-site.py --live   read the published site back as a browser asks for it;
                                          one line per file that is not served as it is here, exit 1 on any

The shared parts sit between <!-- shell:top --> ... <!-- /shell:top --> and
<!-- shell:bottom --> ... <!-- /shell:bottom -->. They are written once, in index.html.
--root <folder> checks another folder (the script's own trial uses it), and --host <address>
reads another site back.

A section heading is an <h2> or <h3> that starts a line inside <main>. search.json is what the
search box (search.js, the one script a page may load) looks through: one entry for each
section of each page, with its address, its page's name, its heading and its text.
"""
import collections
import html as entities
import json
import pathlib
import re
import sys
import tempfile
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
# The one script a page may load, and the link a section heading ends in.
SCRIPT = '<script src="/search.js" defer></script>'
HEADING = re.compile(r'^<h([23])((?: [^>]*)?)>(.*?)</h\1>$', re.M)
ANCHOR = re.compile(r' <a class="anchor" href="#[^"]*" aria-label="Link to this section">#</a>')


def part(html, name):
    found = re.search(rf"<!-- shell:{name} -->(.*?)<!-- /shell:{name} -->", html, re.S)
    return found.group(1) if found else None


def marked(shell, page):
    """The shared part as `page` shows it: its own sidebar link is the current one."""
    shell = shell.replace(CURRENT, "")
    href = "/" if page == "index" else "/" + page
    return shell.replace(f'<a href="{href}">', f'<a href="{href}"{CURRENT}>')


def plain(html):
    """The words of a piece of a page, with no tags."""
    return " ".join(entities.unescape(re.sub(r"<[^>]+>", " ", html)).split())


def main_span(html):
    """Where <main> starts and ends in a page, or an empty stretch at its end."""
    found = re.search(r'<main id="main">.*?</main>', html, re.S)
    return found.span() if found else (len(html), len(html))


def linked(html):
    """The page with an id on every section heading and, in the heading, a link to it.
    An id a heading has is kept, since other pages and other sites link to it."""
    start, end = main_span(html)
    taken = set(re.findall(r'\bid="([^"]+)"', html))

    def one(match):
        level, attributes, inner = match.groups()
        inner = ANCHOR.sub("", inner)
        has = re.search(r'(?:^|\s)id="([^"]+)"', attributes)
        if has:
            name = has.group(1)
        else:
            base = name = re.sub(r"[^a-z0-9]+", "-", plain(inner).lower()).strip("-") or "section"
            count = 1
            while name in taken:
                count += 1
                name = f"{base}-{count}"
            taken.add(name)
            attributes = f' id="{name}"' + attributes
        return (f'<h{level}{attributes}>{inner} <a class="anchor" href="#{name}" '
                f'aria-label="Link to this section">#</a></h{level}>')

    return html[:start] + HEADING.sub(one, html[start:end]) + html[end:]


def sections(name, html):
    """What search.json says of a page: its opening, then each section under its heading."""
    start, end = main_span(html)
    main = html[start:end]
    title = plain((re.search(r"<h1[^>]*>(.*?)</h1>", main, re.S) or [None, name])[1])
    address = "/" if name == "index" else "/" + name
    link, heading, at = address, title, 0
    for match in [*HEADING.finditer(main), None]:
        piece = main[at:match.start() if match else len(main)]
        # The page's name and the line over it are what `p` says already.
        text = plain(re.sub(r'<h1[^>]*>.*?</h1>|<p class="kicker">.*?</p>', " ", piece, flags=re.S))
        if text:
            yield {"u": link, "p": title, "h": heading, "t": text}
        if match:
            has = re.search(r'(?:^|\s)id="([^"]+)"', match.group(2))
            link = address + ("#" + has.group(1) if has else "")
            heading, at = plain(ANCHOR.sub("", match.group(3))), match.end()


def search_index(root):
    """search.json as the pages say it. The page for an address that is no page is left out."""
    pages = sorted(p for p in root.glob("*.html") if p.stem != "404")
    found = [entry for p in pages for entry in sections(p.stem, p.read_text())]
    return json.dumps(found, ensure_ascii=False, separators=(",", ":")) + "\n"


def sync(root):
    shell = (root / "index.html").read_text()
    for path in sorted(root.glob("*.html")):
        html = path.read_text()
        for name in PARTS if path.name != "index.html" else ():
            new = marked(part(shell, name), path.stem)
            html = re.sub(rf"(<!-- shell:{name} -->).*?(<!-- /shell:{name} -->)",
                          lambda m: m.group(1) + new + m.group(2), html, flags=re.S)
        path.write_text(linked(html))
    (root / "search.json").write_text(search_index(root))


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
        if '<main id="main">' not in html:
            yield say("no main")
        if len(re.findall(r"<h1[ >]", html)) != 1:
            yield say("wants exactly one h1")
        if re.search(r'<figure class="shot[^"]*"><img [^>]*alt=""', html):
            yield say("a picture has no description (alt)")
        if html.lower().count("<script") != html.count(SCRIPT):
            yield say("has a script that is not the search box's")
        if linked(html) != html:
            yield say("a section heading has no id, or no link to itself (run --sync)")
        ids = collections.Counter(re.findall(r'\bid="([^"]+)"', html))
        for twice in sorted(i for i, count in ids.items() if count > 1):
            yield say(f'id "{twice}" is on two things')
        for tag, url in re.findall(r'<(link(?! rel="canonical")|img|source|iframe)\b[^>]*?(?:href|src)="([^"]+)"', html):
            if re.match(r"(https?:)?//", url):
                yield say(f"loads {url} from another host")
        for url in re.findall(r'(?:href|src)="([^"]+)"', html):
            if re.match(r"(https?:|mailto:|#)", url):
                continue
            if not url.startswith("/"):
                yield say(f"link {url} is not from the root")
                continue
            target, _, anchor = url.partition("#")
            target = target.lstrip("/")
            if not ((root / target).is_file() or (root / (target or "index")).with_suffix(".html").is_file()):
                yield say(f"link {url} leads nowhere")
            elif anchor and f'id="{anchor}"' not in pages.get(target or "index", ""):
                yield say(f"link {url} leads to no section of that page")
        for anchor in re.findall(r'href="#([^"]+)"', html):
            if f'id="{anchor}"' not in html:
                yield say(f"link #{anchor} leads nowhere")
        low = html.lower()
        for word in KEPT_OUT:
            if word in low:
                yield say(f'holds "{word}"')
    kept = root / "search.json"
    if (kept.read_text() if kept.is_file() else "") != search_index(root):
        yield "search.json: is not what the pages say (run --sync)"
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
            added = body.lower().count(b"<script") > here.lower().count(b"<script")
            what = "with a script the file does not have" if added else f"as {len(body)} bytes, where the file is {len(here)}"
            yield f"{url}: is served {what} ({name})"
    for header, count in without.items():
        yield f"{header}: {count} of {len(files)} files are not served with it as _headers has it (missing, or changed on the way)"
    if not files:
        yield f"{root}: no files to compare"


def trial():
    """--sync on two made-up pages: ids, links, what is kept, the index, and that a second run changes nothing."""
    page = ('<!-- shell:top -->{top}<!-- /shell:top -->\n<main id="main">\n<title>T</title>'
            '<meta name="description" content="d">\n<h1>{name}</h1>\n<p>Opening &amp; more.</p>\n{rest}</main>\n'
            '<!-- shell:bottom -->' + SCRIPT + '<!-- /shell:bottom -->\n')
    with tempfile.TemporaryDirectory() as folder:
        root = pathlib.Path(folder)
        (root / "search.js").write_text("")
        (root / "index.html").write_text(page.format(top='<a href="/" aria-current="page">Home</a><a href="/other">Other</a>', name="Home", rest=(
            '<h2>First part</h2>\n<p>One.</p>\n<h2>First part</h2>\n<p>Two.</p>\n'
            '<h3 id="kept" class="x">Kept <em>id</em></h3>\n<p>Three <a href="/other#first-part">there</a>.</p>\n'
            '<a class="card" href="/other"><h2>A card</h2></a>\n')))
        (root / "other.html").write_text(page.format(top="", name="Other", rest="<h2>First part</h2>\n<p>Four.</p>\n"))
        (root / "404.html").write_text(page.format(top="", name="No page", rest=""))
        sync(root)
        home, again = (root / "index.html").read_text(), None
        assert '<h2 id="first-part">First part <a class="anchor" href="#first-part"' in home, home
        assert '<h2 id="first-part-2">First part <a class="anchor" href="#first-part-2"' in home, home
        assert '<h3 id="kept" class="x">Kept <em>id</em> <a class="anchor" href="#kept"' in home, home
        assert '<a class="card" href="/other"><h2>A card</h2></a>' in home, home
        assert 'aria-current="page">Other' in (root / "other.html").read_text()
        read = json.loads((root / "search.json").read_text())
        assert [e["u"] for e in read] == ["/", "/#first-part", "/#first-part-2", "/#kept", "/other", "/other#first-part"], read
        assert read[0] == {"u": "/", "p": "Home", "h": "Home", "t": "T Opening & more."}, read[0]
        assert read[3]["h"] == "Kept id" and read[3]["t"].startswith("Three there"), read[3]
        assert list(faults(root)) == [], list(faults(root))
        sync(root)
        assert (root / "index.html").read_text() == home, "a second --sync changed a page"
        (root / "other.html").write_text((root / "other.html").read_text().replace(' id="first-part"', ""))
        said = "\n".join(faults(root))
        for wanted in ("other.html: a section heading has no id", "index.html: link /other#first-part leads to no section", "search.json: is not what"):
            assert wanted in said, (wanted, said)
        (root / "other.html").write_text((root / "other.html").read_text() + "<script>1</script>")
        assert "has a script that is not the search box's" in "\n".join(faults(root))
    print("trial: ok")
    return 0


def main(argv):
    if "--trial" in argv:
        return trial()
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
