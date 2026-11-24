#!/usr/bin/env python3
"""A made-up Live TV source on this Mac's loopback, for the docs' pictures of Live TV.

    python3 docs-site/shots/livetv.py <port> <work folder>

  /list.m3u        14 made-up channels in five groups, each with a number and a logo
  /loft.m3u        a second source of three more channels, with no guide (for the Guide's note)
  /guide.xml       XMLTV for those channels, made at each request around the current hour
  /logo/<id>.png   a channel's logo
  /art/<n>.png     a wide picture for a programme (some programmes have one)
  /live/<id>.ts    an endless MPEG-TS stream of the channel's clip, at real time (one ffmpeg a viewer)

The clips are made once into <work folder>/live/clips: a scene drawn by art.py with a little grain,
so the stream has something to send, and silent sound (a simulator plays through the Mac's speakers).
Nothing here is real: every channel and programme is invented. Needs Pillow, numpy and ffmpeg.
It first served the session that built the Guide's mark; the docs' copy draws its pictures with art.py.
"""
import http.server
import os
import pathlib
import shutil
import subprocess
import sys
import time
from datetime import datetime, timedelta, timezone
from xml.sax.saxutils import escape

from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import art  # noqa: E402

PORT = int(sys.argv[1])
SCRATCH = os.path.join(sys.argv[2], "live")
CLIPS = os.path.join(SCRATCH, "clips")
PICS = os.path.join(SCRATCH, "pics")
FFMPEG = shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
HOST = f"http://127.0.0.1:{PORT}"

# id, number, name, group, the logo's colour, and the scene and palette of its picture. The colours are
# bright on purpose: the app turns a dark logo with a clear edge white, and the tile would show as a blank.
CHANNELS = [
    ("harbor", 2, "Harbor News", "News", (38, 110, 190), "sea", "noon"),
    ("meridian", 4, "Meridian 24", "News", (190, 70, 80), "city", "dusk"),
    ("northfield", 5, "Northfield", "Entertainment", (120, 90, 200), "fields", "dawn"),
    ("lumen", 7, "Lumen", "Entertainment", (210, 140, 50), "canyon", "ember"),
    ("quarry", 9, "Quarry Sports", "Sports", (40, 160, 110), "mountains", "moss"),
    ("pitch", 11, "Pitchside", "Sports", (50, 150, 185), "fields", "noon"),
    ("cinder", 14, "Cinder Movies", "Movies", (200, 90, 50), "dunes", "sand"),
    ("velvet", 15, "Velvet Screen", "Movies", (170, 70, 170), "city", "violet"),
    ("pebble", 18, "Pebble Kids", "Kids", (50, 170, 185), "island", "teal"),
    ("kite", 19, "Kite Jr", "Kids", (215, 175, 50), "fields", "rose"),
    ("atlas", 22, "Atlas Docs", "Entertainment", (80, 150, 100), "forest", "moss"),
    ("ember", 24, "Ember Food", "Entertainment", (215, 100, 60), "canyon", "sand"),
    ("halyard", 27, "Halyard Music", "Entertainment", (70, 95, 200), "sea", "night"),
    ("orbit", 31, "Orbit Science", "Entertainment", (120, 125, 150), "space", "violet"),
]

# The second source's channels: id, number, name, and the channel whose clip it plays.
LOFT = [("loft-one", 41, "Loft One", "lumen"), ("loft-two", 42, "Loft Two", "atlas"), ("loft-arts", 44, "Loft Arts", "halyard")]

SHOWS = {
    "News": ["Morning Ledger", "The Harbor Report", "World at Noon", "Market Minute", "Evening Dispatch",
             "The Long Read", "Weather Desk", "Night Edition"],
    "Entertainment": ["Paper Lanterns", "The Glass Orchard", "Lowtide", "Second Kitchen", "Field Notes",
                      "A Quiet Mile", "Signal Hill", "The Mapmakers", "House of Reeds"],
    "Sports": ["Matchday Live", "The Long Game", "Trackside", "Full Time", "Court Report", "Second Half",
               "Open Water", "The Climb"],
    "Movies": ["The Last Ferry", "Copper Sky", "A Winter Garden", "Nine Bridges", "Saltwater Road",
               "The Lighthouse Keepers", "Paper Moons"],
    "Kids": ["Pip and the Kite", "Moss Hollow", "Captain Button", "The Tiny Orchestra", "Rocket Snail",
             "Puddle Club"],
}
LENGTHS = [30, 60, 30, 90, 60, 120, 30, 60, 45, 75]
# A line about a programme, by its channel's group, so a news programme is not described as a drama.
SENTENCES = {
    "News": ["The day's stories from the harbour and beyond, with the people who were there.",
             "What changed overnight, what it means, and what to watch for tomorrow.",
             "The week's longest story, told from the beginning."],
    "Entertainment": ["Two neighbours find they have been tending the same garden from opposite sides of a wall.",
                      "A slow afternoon by the water turns into the longest night the town can remember.",
                      "An hour with the people who keep a small harbour town running through the winter."],
    "Sports": ["The team looks back at a season nobody saw coming, and ahead at the one they hope for.",
               "Every goal, every save and every argument from the weekend.",
               "Two old rivals meet again, with more than the points at stake."],
    "Movies": ["A ferry captain takes one last crossing, and a passenger who should not be aboard.",
               "Three friends drive a borrowed car to the coast to settle an old bet.",
               "A lighthouse keeper's daughter finds a letter that was never sent."],
    "Kids": ["Pip and friends build a kite big enough to carry a picnic.",
             "A very small snail sets out on a very big journey.",
             "The puddle club finds something shiny at the bottom of the pond."],
}


def font(size):
    for path in ("/System/Library/Fonts/SFNS.ttf", "/System/Library/Fonts/Helvetica.ttc"):
        try:
            return ImageFont.truetype(path, size)
        except OSError:
            continue
    return ImageFont.load_default()


def centred(draw, box, text, size, fill=(255, 255, 255)):
    f = font(size)
    left, top, right, bottom = draw.textbbox((0, 0), text, font=f)
    x = box[0] + (box[2] - box[0] - (right - left)) / 2 - left
    y = box[1] + (box[3] - box[1] - (bottom - top)) / 2 - top
    draw.text((x, y), text, font=f, fill=fill)


def gradient(size, colour):
    w, h = size
    img = Image.new("RGB", size)
    px = img.load()
    for y in range(h):
        for x in range(w):
            k = 0.55 + 0.75 * (x / w) * (1 - y / h)
            px[x, y] = tuple(min(255, int(c * k)) for c in colour)
    return img


def make_pictures():
    os.makedirs(CLIPS, exist_ok=True)
    os.makedirs(PICS, exist_ok=True)
    for seed, (cid, number, name, group, colour, kind, palette) in enumerate(CHANNELS):
        logo = os.path.join(PICS, f"logo-{cid}.png")
        if not os.path.exists(logo):
            img = Image.new("RGBA", (344, 248), (0, 0, 0, 0))
            draw = ImageDraw.Draw(img)
            draw.rounded_rectangle((8, 8, 336, 240), 40, fill=colour + (255,))
            words = name.split()
            centred(draw, (8, 8, 336, 240), words[0][:8].upper(), 64 if len(words[0]) < 7 else 50)
            img.save(logo)
        clip = os.path.join(CLIPS, f"{cid}.mp4")
        if not os.path.exists(clip):
            bg = os.path.join(PICS, f"bg-{cid}.png")
            art.scene(kind, palette, 300 + seed, 1280, 720).save(bg)
            subprocess.run([
                FFMPEG, "-y", "-loglevel", "error", "-loop", "1", "-i", bg,
                "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo",
                "-vf", "noise=alls=7:allf=t+u,format=yuv420p", "-t", "30", "-r", "30",
                "-c:v", "libx264", "-preset", "veryfast", "-profile:v", "main", "-g", "30", "-b:v", "1500k",
                "-c:a", "aac", "-b:a", "96k", clip], check=True)
    looks = [("sea", "dusk"), ("mountains", "dawn"), ("forest", "storm"), ("dunes", "ember"),
             ("island", "rose"), ("snow", "ice"), ("city", "teal"), ("canyon", "noon")]
    for n, (kind, palette) in enumerate(looks):
        picture = os.path.join(PICS, f"art-{n}.png")
        if not os.path.exists(picture):
            art.scene(kind, palette, 400 + n, 1280, 720).save(picture)


def programmes(index, cid, group, now):
    """The channel's programmes from two hours before the current hour to sixteen after."""
    start = now.replace(minute=0, second=0, microsecond=0) - timedelta(hours=2)
    end = start + timedelta(hours=18)
    shows = SHOWS[group]
    day = start.toordinal()
    out, at, n = [], start, index * 3 + day
    while at < end:
        length = LENGTHS[n % len(LENGTHS)]
        title = shows[n % len(shows)]
        out.append((at, at + timedelta(minutes=length), title, n))
        at += timedelta(minutes=length)
        n += 1
    return out


def guide():
    now = datetime.now(timezone.utc)
    stamp = lambda d: d.strftime("%Y%m%d%H%M%S +0000")
    parts = ['<?xml version="1.0" encoding="UTF-8"?>', '<tv generator-info-name="made-up">']
    for cid, number, name, group, *_ in CHANNELS:
        parts.append(f'<channel id="{cid}"><display-name>{escape(name)}</display-name>'
                     f'<icon src="{HOST}/logo/{cid}.png"/></channel>')
    for index, (cid, number, name, group, *_) in enumerate(CHANNELS):
        for start, stop, title, n in programmes(index, cid, group, now):
            extra = ""
            if group in ("Entertainment", "Kids"):
                extra += f'<sub-title>Part {n % 9 + 1}</sub-title><episode-num system="onscreen">S{n % 4 + 1} E{n % 9 + 1}</episode-num>'
            if n % 5 == 0:
                extra += "<new/>"
            if n % 3 != 0:
                extra += f'<icon src="{HOST}/art/{n % 8}.png" width="1280" height="720"/>'
            shown = f"Live: {title}" if group == "Sports" and n % 4 == 0 else title
            parts.append(
                f'<programme start="{stamp(start)}" stop="{stamp(stop)}" channel="{cid}">'
                f'<title>{escape(shown)}</title><desc>{escape(SENTENCES[group][n % len(SENTENCES[group])])}</desc>'
                f'<category>{escape(group)}</category>{extra}</programme>')
    parts.append("</tv>")
    return "\n".join(parts).encode()


def loft():
    """A second, small source for the picture of the Guide's note. It names no guide: the test gives it
    the guide link /loft-guide.xml, which is not served, so that link fails with a 404."""
    lines = ["#EXTM3U"]
    for cid, number, name, clip in LOFT:
        lines.append(f'#EXTINF:-1 tvg-id="{cid}" tvg-name="{name}" tvg-chno="{number}" group-title="Entertainment",{name}')
        lines.append(f"{HOST}/live/{clip}.ts")
    return ("\n".join(lines) + "\n").encode()


def playlist(groups=True):
    """With groups=False no channel names a group, so the Guide has one pill, All Channels,
    as a Jellyfin server's own Live TV has."""
    lines = [f'#EXTM3U url-tvg="{HOST}/guide.xml"']
    for cid, number, name, group, *_ in CHANNELS:
        named = f' group-title="{group}"' if groups else ""
        lines.append(f'#EXTINF:-1 tvg-id="{cid}" tvg-name="{name}" tvg-logo="{HOST}/logo/{cid}.png" '
                     f'tvg-chno="{number}"{named},{name}')
        lines.append(f"{HOST}/live/{cid}.ts")
    return ("\n".join(lines) + "\n").encode()


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        sys.stderr.write("%s %s\n" % (time.strftime("%H:%M:%S"), fmt % args))

    def send(self, body, kind):
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def file(self, path, kind):
        if not os.path.exists(path):
            self.send_error(404)
            return
        with open(path, "rb") as f:
            self.send(f.read(), kind)

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/list.m3u":
            self.send(playlist(), "audio/x-mpegurl")
        elif path == "/list-one.m3u":
            self.send(playlist(groups=False), "audio/x-mpegurl")
        elif path == "/loft.m3u":
            self.send(loft(), "audio/x-mpegurl")
        elif path == "/guide.xml":
            self.send(guide(), "application/xml")
        elif path.startswith("/logo/"):
            self.file(os.path.join(PICS, "logo-" + os.path.basename(path)), "image/png")
        elif path.startswith("/art/"):
            self.file(os.path.join(PICS, "art-" + os.path.basename(path)), "image/png")
        elif path.startswith("/live/") and path.endswith(".ts"):
            self.live(os.path.basename(path)[:-3])
        else:
            self.send_error(404)

    def live(self, cid):
        clip = os.path.join(CLIPS, f"{cid}.mp4")
        if not os.path.exists(clip):
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "video/mp2t")
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True
        if self.command == "HEAD":
            return
        proc = subprocess.Popen([FFMPEG, "-loglevel", "error", "-re", "-stream_loop", "-1", "-i", clip,
                                 "-c", "copy", "-f", "mpegts", "-"], stdout=subprocess.PIPE)
        try:
            while True:
                chunk = proc.stdout.read(188 * 64)
                if not chunk:
                    break
                self.wfile.write(chunk)
                self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError):
            pass
        finally:
            proc.kill()
            proc.wait()


if __name__ == "__main__":
    make_pictures()
    server = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    server.daemon_threads = True
    print(f"live tv stand-in on {HOST}", flush=True)
    server.serve_forever()
