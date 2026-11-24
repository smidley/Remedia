#!/usr/bin/env python3
"""Adds four more made-up collections to the docs' library, and takes them away again.

    python3 docs-site/shots/boxes.py <work>            # makes the collections, each with a poster
    python3 docs-site/shots/boxes.py <work> --remove   # takes them out again

The library has one collection, so a row of collections is one poster. These four make it a row of
five, for the picture of the covers that show behind a collection's poster. Each holds three or four
of the library's own films and has a poster and a wide picture drawn by art.py. Take them out again
afterwards: a film of one has its collection first in its Related row, and the library's Collections
row and Collections page hold five where the other pictures show one.
"""
import base64
import io
import pathlib
import sys
import urllib.parse

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import art  # noqa: E402
import server  # noqa: E402

# name, line on the poster, font, scene, palette, films
BOXES = [
    ("Tales of the Coast", "four films", "didot", "sea", "dusk", ["Saltline", "Low Tide", "Second Summer", "Christmas on the Night Ferry"]),
    ("Winter Tales", "three films", "copperplate", "snow", "ice", ["Glass Orchard", "The Snow Clock", "The Lantern Maker's Christmas"]),
    ("High Country", "three films", "bodoni", "mountains", "moss", ["The Long Way Down", "Iron Meadow", "Ember & Ash"]),
    ("After Dark", "three films", "gill", "city", "night", ["Small Hours", "Blackwater Signal", "North of Nowhere"]),
]


def main(work, remove=False):
    token = (pathlib.Path(work) / "token").read_text().strip()
    user = server.call("GET", "/Users/Me", token=token)["Id"]

    def items(kind):
        return server.call("GET", f"/Items?userId={user}&recursive=true&includeItemTypes={kind}&limit=500", token=token)["Items"]

    names = {box[0] for box in BOXES}
    for box in items("BoxSet"):
        if box["Name"] in names:  # also before making them, so a second run leaves no twin
            server.call("DELETE", f"/Items/{box['Id']}", token=token)
    if remove:
        return print(f"took away {len(BOXES)} collections")
    films = {film["Name"]: film["Id"] for film in items("Movie")}
    for i, (name, line, fnt, kind, palette, members) in enumerate(BOXES):
        ids = ",".join(films[m] for m in members)
        box = server.call("POST", f"/Collections?name={urllib.parse.quote(name)}&ids={ids}", token=token)
        for image, picture in (("Primary", art.poster(name, line, fnt, kind, palette, 300 + i)),
                               ("Backdrop", art.scene(kind, palette, 300 + i, 1920, 1080))):
            buffer = io.BytesIO()
            picture.save(buffer, "PNG")
            server.call("POST", f"/Items/{box['Id']}/Images/{image}", raw=base64.b64encode(buffer.getvalue()), token=token, kind="image/png")
    print(f"added {len(BOXES)} collections")


if __name__ == "__main__":
    main(sys.argv[1], "--remove" in sys.argv[2:])
