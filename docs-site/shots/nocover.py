#!/usr/bin/env python3
"""Adds one made-up film that has no poster to the docs' library, and takes it away again.

    python3 docs-site/shots/nocover.py <work>            # writes the film, asks the server to scan, waits
    python3 docs-site/shots/nocover.py <work> --remove   # takes it out and scans again

Where a server has no poster for a film, Remedia sets a cover in type: the film's name and its year
on a muted colour taken from its wide picture. Every film of the library has a poster, so this one
has a wide picture and none: the throwaway server fetches no pictures and grabs none from a video.
Its name puts it second in the library's list from A to Z. It is filed as added in January, so it
does not lead Recently Added, but it is in the library's lists: take it out again afterwards.
"""
import pathlib
import random
import shutil
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import art  # noqa: E402
import library  # noqa: E402
import server  # noqa: E402

TITLE, YEAR, KIND, PALETTE = "Almanac of Small Storms", 2019, "island", "storm"
TAGLINE = "Fair, then less so"
PLOT = "A lighthouse keeper's daughter keeps her father's weather diary going for one more year, and finds the entries answering back."


def main(work, remove=False):
    work = pathlib.Path(work)
    token = (work / "token").read_text().strip()
    user = server.call("GET", "/Users/Me", token=token)["Id"]
    folder = work / "library" / "movies" / f"{TITLE} ({YEAR})"
    if remove:
        shutil.rmtree(folder, ignore_errors=True)
    else:
        folder.mkdir(parents=True, exist_ok=True)
        art.scene(KIND, PALETTE, 400, 1920, 1080).save(folder / "fanart.png")
        (folder / "movie.nfo").write_text(library.nfo("movie", TITLE, YEAR, PLOT, "Drama,Mystery", "PG", 103, 7.3, random.Random(TITLE),
                                                      "2026-01-20 12:00:00", f"  <tagline>{TAGLINE}</tagline>\n"))
        library.clip(folder / "fanart.png", folder / f"{folder.name}.mp4", 103, None)
    server.call("POST", "/Library/Refresh", token=token)

    def film():
        found = server.call("GET", f"/Items?userId={user}&recursive=true&includeItemTypes=Movie&limit=500", token=token)["Items"]
        return next((i for i in found if i["Name"] == TITLE), None)

    server.wait("the scan", lambda: film() is None if remove else bool((film() or {}).get("BackdropImageTags")))
    if not remove and film().get("ImageTags", {}).get("Primary"):
        sys.exit("the server gave the film a poster after all: the picture would show it")
    print(f"{'took away' if remove else 'added'} {TITLE} ({YEAR}), which has no poster")


if __name__ == "__main__":
    main(sys.argv[1], "--remove" in sys.argv[2:])
