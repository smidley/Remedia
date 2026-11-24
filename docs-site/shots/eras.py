#!/usr/bin/env python3
"""Adds older made-up films to the docs' library for the pictures of the Time Machine, and takes them away again.

    python3 docs-site/shots/eras.py <work>            # writes the films, asks the server to scan, waits
    python3 docs-site/shots/eras.py <work> --remove   # takes them out and scans again

The library's own films are all from the 2020s, so its Time Machine has one decade and Blu-ray cases only.
These seventeen are dated from 1958 to 2014: a film reel before 1977, a VHS tape through 1996, a DVD case
through 2005, a Blu-ray case after. The 1990s, where the Time Machine opens, hold three tapes and two DVDs.

One film is dated on today's month and day, so the screen has its line for a film released on this day.
Run it on the day the pictures are taken. The films are filed as added in January, so they do not lead
Recently Added, but they are in the library's lists: take them out again afterwards.
"""
import datetime
import pathlib
import random
import re
import shutil
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import art  # noqa: E402
import library  # noqa: E402
import server  # noqa: E402

# title, year, scene, palette, font, genres, rating, minutes, score, tagline, plot
FILMS = [
    ("The Clockwork Meadow", 1958, "fields", "noon", "copperplate", "Fantasy,Family", "G", 88, 7.2, "Wind the spring. Wake the summer", "A clockmaker's niece finds that the meadow behind the workshop keeps time of its own."),
    ("The Orchard Line", 1961, "fields", "dawn", "baskerville", "Drama,Romance", "PG", 104, 7.4, "One stop past the last one", "A signalman and a fruit picker write to each other by way of the morning freight."),
    ("Salt and Cinder", 1964, "canyon", "ember", "rockwell", "Western,Drama", "PG", 112, 7.6, "Nobody owns the river", "Two brothers hold a dry ranch together through the summer the wells give out."),
    ("A Lamp for Marguerite", 1966, "city", "night", "didot-italic", "Drama,Mystery", "PG", 97, 7.9, "Somebody keeps it lit", "A night nurse follows the one window in the city that never goes dark."),
    ("Last Train to Vessel Bay", 1969, "sea", "dusk", "bodoni", "Thriller,Mystery", "PG-13", 109, 8.0, "It leaves at eleven. It always has", "A conductor counts one passenger more than he has tickets for."),
    ("Dust Radio", 1974, "dunes", "sand", "typewriter", "Drama", "PG", 101, 7.5, "Good evening to whoever is left", "A desert station keeps broadcasting to a town that has moved away."),
    ("The Harbor Wolves", 1978, "island", "storm", "condensed", "Crime,Thriller", "R", 116, 7.3, "The tide keeps their secrets", "A customs clerk learns which boats come home lighter than they left."),
    ("Neon Tide", 1984, "city", "teal", "futura", "Science Fiction,Action", "PG-13", 106, 7.4, "High water at midnight", "A courier rides the flooded avenues of a city that sells its daylight."),
    ("The Long Arcade", 1987, "city", "violet", "gill", "Comedy,Family", "PG", 94, 7.1, "One more coin", "Three cousins have a week to save their uncle's arcade from the mall next door."),
    ("The Copper Mile", 1992, "canyon", "dusk", "rockwell", "Western,Drama", "PG-13", 121, 7.5, "The last mile is the long one", "A telegraph crew races the winter to join a line across the high desert."),
    ("The Glass Tide", 1994, "sea", "ice", "didot", "Drama,Romance", "PG", 113, 7.7, "What the cold water keeps", "A glassblower and a lighthouse keeper's son meet each year when the harbour freezes."),
    ("Tin Rocket", 1996, "space", "rose", "rounded", "Family,Science Fiction", "G", 91, 7.8, "Built in a barn. Bound for the moon", "A girl and her grandfather finish the rocket he began as a boy."),
    ("Static Bloom", 1997, "forest", "teal", "avenir", "Science Fiction,Thriller", "PG-13", 118, 7.6, "It grows where the signal is strongest", "A forest ranger maps a patch of woods that every radio goes quiet in."),
    ("Moth Hours", 1999, "city", "violet", "futura-light", "Mystery,Drama", "PG-13", 124, 8.1, "The city has a second shift", "A night bus driver starts returning what her passengers leave behind."),
    ("Harbour of Small Lights", 2003, "island", "dusk", "baskerville", "Drama", "PG", 107, 7.4, "Every boat gets a lantern", "A fishing village lights the bay for one crew that has not come back."),
    ("Paper Satellites", 2008, "space", "night", "avenir-thin", "Science Fiction,Drama", "PG-13", 129, 7.9, "Somebody has to answer", "A tracking station's last engineer keeps talking to a probe everyone else has written off."),
    ("Winterline", 2014, "snow", "ice", "futura-light", "Adventure,Thriller", "PG-13", 115, 7.7, "Above it, nothing answers", "A rescue pilot goes after a survey team past the line the maps stop at."),
]
TODAY = "Moth Hours"  # released on this day, some years ago


def main(work, remove=False):
    work = pathlib.Path(work)
    token = (work / "token").read_text().strip()
    user = server.call("GET", "/Users/Me", token=token)["Id"]
    for i, (title, year, kind, pal, fnt, genres, rating, minutes, score, tagline, plot) in enumerate(FILMS):
        folder = work / "library" / "movies" / f"{title} ({year})"
        if remove:
            shutil.rmtree(folder, ignore_errors=True)
            continue
        folder.mkdir(parents=True, exist_ok=True)
        if not (folder / "logo.png").exists():
            art.poster(title, tagline, fnt, kind, pal, i + 200).save(folder / "poster.png")
            art.scene(kind, pal, i + 200, 1920, 1080).save(folder / "fanart.png")
            art.logo(title, fnt).save(folder / "logo.png")
        text = library.nfo("movie", title, year, plot, genres, rating, minutes, score, random.Random(title),
                           f"2026-01-{i + 2:02d} 12:00:00", f"  <tagline>{tagline}</tagline>\n")
        if title == TODAY:
            text = re.sub(r"<premiered>.*?</premiered>", f"<premiered>{year}-{datetime.date.today():%m-%d}</premiered>", text)
        (folder / "movie.nfo").write_text(text)
        library.clip(folder / "fanart.png", folder / f"{folder.name}.mp4", minutes, None)
    server.call("POST", "/Library/Refresh", token=token)

    def there():
        found = server.call("GET", f"/Items?userId={user}&recursive=true&includeItemTypes=Movie&limit=500", token=token)["Items"]
        return {i["Name"] for i in found if i.get("ProductionYear") and i.get("ImageTags", {}).get("Primary")}

    names = {film[0] for film in FILMS}
    server.wait("the scan", lambda: not names & there() if remove else names <= there())
    print(f"{'took away' if remove else 'added'} {len(FILMS)} films from {FILMS[0][1]} to {FILMS[-1][1]}")


if __name__ == "__main__":
    main(sys.argv[1], "--remove" in sys.argv[2:])
