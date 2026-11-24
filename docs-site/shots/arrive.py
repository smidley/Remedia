#!/usr/bin/env python3
"""Adds one more made-up film to the docs' library while the app is open, and takes it away again.

    python3 docs-site/shots/arrive.py <work>            # writes the film and asks the server to scan
    python3 docs-site/shots/arrive.py <work> --remove   # takes it out and scans again

It is for the picture of the card that says a title was added. The film is drawn by art.py like the
others, and is dated now, so it is the library's newest. It has no id from any film database, so the
app gives the server 45 seconds to read its details: the card comes a minute or two after the scan,
and stays six seconds.
"""
import datetime
import pathlib
import random
import shutil
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import art  # noqa: E402
import library  # noqa: E402
import server  # noqa: E402

TITLE, YEAR, KIND, PALETTE, FONT = "The Paper Lighthouse", 2026, "island", "dawn", "baskerville"
TAGLINE = "Fold it. Light it. Wait"
PLOT = "A girl folds a lighthouse out of paper for a harbour that has lost its own, and wakes to find ships following it home."


def main(work, remove=False):
    work = pathlib.Path(work)
    token = (work / "token").read_text().strip()
    folder = work / "library" / "movies" / f"{TITLE} ({YEAR})"
    if remove:
        shutil.rmtree(folder, ignore_errors=True)
    else:
        folder.mkdir(parents=True, exist_ok=True)
        art.poster(TITLE, TAGLINE, FONT, KIND, PALETTE, 77).save(folder / "poster.png")
        art.scene(KIND, PALETTE, 77, 1920, 1080).save(folder / "fanart.png")
        art.logo(TITLE, FONT).save(folder / "logo.png")
        added = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
        (folder / "movie.nfo").write_text(library.nfo("movie", TITLE, YEAR, PLOT, "Family,Adventure", "PG", 98, 7.8, random.Random(TITLE),
                                                      added, f"  <tagline>{TAGLINE}</tagline>\n"))
        library.clip(folder / "fanart.png", folder / f"{folder.name}.mp4", 98, None)
    server.call("POST", "/Library/Refresh", token=token)
    print(f"{'took away' if remove else 'added'} {TITLE} ({YEAR}); the server is scanning")


if __name__ == "__main__":
    main(sys.argv[1], "--remove" in sys.argv[2:])
