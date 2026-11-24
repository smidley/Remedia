#!/usr/bin/env python3
"""A loopback pass-through in front of the throwaway server, which marks an intro and the credits.

    python3 docs-site/shots/marks.py <work folder>

A Jellyfin server has media segments only with a plugin that makes them, so a plain one offers no
Skip Intro and opens no Up Next card at the credits. For those pictures the app is signed in through
this instead: 127.0.0.1:18498 passes every request on to the server on 18496, and answers
GET /MediaSegments/<item id> itself from <work folder>/segments.json, read again at each request:

    { "<item id>": [["Intro", 0, 70], ["Outro", 2792, 2882]] }      (seconds; Outro is the credits)

It first served the session that built the skip button's rule; this is that pass-through, cut down.
"""
import http.client
import http.server
import json
import pathlib
import re
import socketserver
import sys

LISTEN, UPSTREAM = 18498, 18496
SEGMENTS = re.compile(r"^/MediaSegments/([0-9a-f]{32})", re.I)
MARKS = pathlib.Path(sys.argv[1]).resolve() / "segments.json"


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def marks(self, item):
        try:
            marked = json.loads(MARKS.read_text()).get(item.lower(), [])
        except (OSError, ValueError):
            marked = []
        items = [{"Id": f"{i:032x}", "ItemId": item, "Type": kind, "StartTicks": int(a * 10_000_000), "EndTicks": int(b * 10_000_000)}
                 for i, (kind, a, b) in enumerate(marked, 1)]
        body = json.dumps({"Items": items, "TotalRecordCount": len(items), "StartIndex": 0}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def handle_any(self):
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length) if length else None
        marked = SEGMENTS.match(self.path) if self.command == "GET" else None
        if marked:
            return self.marks(marked.group(1))
        try:
            up = http.client.HTTPConnection("127.0.0.1", UPSTREAM, timeout=120)
            headers = {k: v for k, v in self.headers.items() if k.lower() not in ("host", "connection", "accept-encoding")}
            headers["Host"] = f"127.0.0.1:{UPSTREAM}"
            up.request(self.command, self.path, body=body, headers=headers)
            answer = up.getresponse()
            self.send_response(answer.status)
            sized = False
            for k, v in answer.getheaders():
                if k.lower() in ("transfer-encoding", "connection", "keep-alive"):
                    continue
                sized = sized or k.lower() == "content-length"
                self.send_header(k, v)
            if not sized and self.command != "HEAD" and answer.status not in (204, 304):
                self.send_header("Connection", "close")
                self.close_connection = True
            self.end_headers()
            while self.command != "HEAD" and (chunk := answer.read(65536)):
                self.wfile.write(chunk)
            up.close()
        except OSError:  # the app left mid-answer, or the server is not up
            self.close_connection = True

    do_GET = do_POST = do_DELETE = do_HEAD = do_PUT = handle_any


class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


if __name__ == "__main__":
    print(f"marks from {MARKS} on http://127.0.0.1:{LISTEN}", flush=True)
    Server(("127.0.0.1", LISTEN), Handler).serve_forever()
