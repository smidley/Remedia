#!/usr/bin/env python3
"""A made-up year of watching on the throwaway server, for the picture of "Your 2026".

    python3 docs-site/shots/year.py <work folder>          plays twelve films and two shows through 2026
    python3 docs-site/shots/year.py <work folder> clear    marks them unplayed again

Remedia shows the section from 26 December to 15 January, for an account with ten hours watched in
the year. The library's own watched marks do not count: server.py makes them in one go, and Remedia
takes titles dated within two minutes of each other for marks. So this plays titles nobody has
started, each on an evening of its own, and writes their ids to <work>/year.json. `clear` marks
those unplayed, which puts each back as it was, with no date.

Start the app on a named day to see the section: SIMCTL_CHILD_REMEDIA_SEASON_DAY=2026-12-28.
"""
import json
import pathlib
import sys
from datetime import date, timedelta

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import server  # noqa: E402

FILMS = ["Afterglow County", "Iron Meadow", "The Long Way Down", "Small Hours", "Halcyon", "Meridian: Homecoming",
         "North of Nowhere", "Blackwater Signal", "Saltline", "Glass Orchard", "Milo & the Lantern Sea",
         "The Cartographer's Daughter"]
SHOWS = {"Pine Hollow": date(2026, 9, 1), "The Night Desk": date(2026, 10, 1)}  # an episode an evening from that day


def main(work, clear=None):
    work = pathlib.Path(work).resolve()
    kept = work / "year.json"
    token = (work / "token").read_text().strip()
    user = server.call("GET", "/Users/Me", token=token)["Id"]
    if clear:
        ids = json.loads(kept.read_text()) if kept.exists() else []
        for i in ids:
            server.call("DELETE", f"/UserPlayedItems/{i}?userId={user}", token=token)
        kept.unlink(missing_ok=True)
        return print(len(ids), "titles marked unplayed again")
    if kept.exists():
        sys.exit("a year is there already: clear it first")

    def items(kinds):
        found = server.call("GET", f"/Items?userId={user}&recursive=true&includeItemTypes={kinds}&limit=500", token=token)["Items"]
        return sorted(found, key=lambda i: (i.get("SeriesName", ""), i.get("ParentIndexNumber", 0), i.get("IndexNumber", 0)))

    def untouched(item):
        data = item.get("UserData", {})
        return not data.get("Played") and not data.get("PlaybackPositionTicks") and not data.get("LastPlayedDate")

    films = {i["Name"]: i for i in items("Movie")}
    plays = [(films[name], date(2026, 1, 10) + timedelta(days=20 * n)) for n, name in enumerate(FILMS)]
    for show, first in SHOWS.items():
        plays += [(e, first + timedelta(days=n)) for n, e in enumerate(e for e in items("Episode") if e["SeriesName"] == show)]
    started = [item["Name"] for item, _ in plays if not untouched(item)]
    if started:
        sys.exit(f"already started, so clear could not put them back: {started}")
    for item, day in plays:
        server.call("POST", f"/UserPlayedItems/{item['Id']}?userId={user}&datePlayed={day}T20:15:00Z", token=token)
    kept.write_text(json.dumps([item["Id"] for item, _ in plays]))
    minutes = sum((item.get("RunTimeTicks") or 0) for item, _ in plays) / server.TICKS
    print(len(plays), "titles played through 2026, about", round(minutes / 60), "hours")


if __name__ == "__main__":
    main(*sys.argv[1:3])
