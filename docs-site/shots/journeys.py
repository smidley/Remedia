#!/usr/bin/env python3
"""Files the made-up films under themes, so the docs' library has journeys.

    python3 docs-site/shots/journeys.py <work>            # tags the films the server has
    python3 docs-site/shots/journeys.py <work> --remove   # takes the tags off again

A journey is a theme in the app: four films or more, scored 6.5 or better, that carry one of the
theme's words as a tag, the way a Jellyfin server files a film database's keywords. The made-up
library has no tags, so this gives its films the invented ones below. It sets them through the
server, since the library's .nfo files are read once and never again.

The library's own films make five journeys: Leaving Earth, Against the Odds, Swords and Sorcery,
On the High Seas and Growing Up. With the older films of eras.py there are seven, and Leaving Earth
runs from 1996 to 2025. Those films are new to the server each time eras.py adds them: run this
again after it. No word below is one a mood goes by, so the Search page's Moods row stays as it is.
"""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import server  # noqa: E402

TAGS = {
    # Leaving Earth
    "Meridian": ["space exploration", "spacecraft"],
    "Meridian: Low Orbit": ["spacecraft", "astronaut"],
    "Meridian: Homecoming": ["space travel", "astronaut"],
    "Halcyon": ["space station"],
    "Tin Rocket": ["spacecraft", "moon landing", "coming of age"],
    "Paper Satellites": ["space exploration"],
    # Against the Odds
    "The Long Way Down": ["mountaineering"],
    "Low Tide": ["shipwreck"],
    "Saltline": ["shipwreck", "ship"],
    "Ember & Ash": ["stranded", "cowboy"],
    "Winterline": ["mountaineering", "stranded"],
    "Harbour of Small Lights": ["lost at sea"],
    # Swords and Sorcery
    "Glass Orchard": ["magic"],
    "The Snow Clock": ["magic", "coming of age"],
    "The Lantern Maker's Christmas": ["magic"],
    "The Cartographer's Daughter": ["quest", "coming of age"],
    "The Clockwork Meadow": ["magic"],
    # On the High Seas
    "Second Summer": ["sailor"],
    "Christmas on the Night Ferry": ["ship"],
    "Milo & the Lantern Sea": ["sailing", "coming of age"],
    "The Harbor Wolves": ["ship", "detective"],
    # Growing Up
    "The Kite Season": ["coming of age"],
    "The Long Arcade": ["coming of age"],
    # Out West, with the older films
    "Salt and Cinder": ["cowboy"],
    "The Copper Mile": ["wild west"],
    "Iron Meadow": ["wild west"],
    # Whodunit, with the older films
    "Blackwater Signal": ["detective"],
    "A Lamp for Marguerite": ["detective"],
    "Last Train to Vessel Bay": ["detective"],
    "Moth Hours": ["detective"],
}


def main(work, remove=False):
    token = (pathlib.Path(work) / "token").read_text().strip()
    user = server.call("GET", "/Users/Me", token=token)["Id"]
    films = server.call("GET", f"/Items?userId={user}&recursive=true&includeItemTypes=Movie&fields=Tags&limit=500", token=token)["Items"]
    changed = 0
    for film in films:
        tags = [] if remove else TAGS.get(film["Name"], [])
        if sorted(film.get("Tags", [])) == sorted(tags):
            continue
        # A film's own body, with its tags changed: the server takes it whole.
        body = server.call("GET", f"/Items/{film['Id']}?userId={user}", token=token)
        server.call("POST", f"/Items/{film['Id']}", {**body, "Tags": tags}, token=token)
        changed += 1
    print(f"{'took the tags off' if remove else 'tagged'} {changed} of {len(films)} films")


if __name__ == "__main__":
    main(sys.argv[1], "--remove" in sys.argv[2:])
