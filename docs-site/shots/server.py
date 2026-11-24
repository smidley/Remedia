#!/usr/bin/env python3
"""Starts a throwaway Jellyfin server on this Mac's loopback and fills it with the made-up library.

    python3 docs-site/shots/server.py <work folder>      (the folder library.py wrote is <work>/library)
    python3 docs-site/shots/server.py <work folder> --remove

It is the official Jellyfin image in Docker, reachable from this Mac only (127.0.0.1:18496) and cut
off from the internet (--dns 127.0.0.1), so it looks nothing up and matches no title to a real one.
The account's password is made here and kept in <work>/password, outside the repository.
It then marks a few titles as watched, half-watched or favourite, so the app has something to show.
"""
import json
import pathlib
import secrets
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

NAME, PORT, USER, SERVER_NAME = "docs-jellyfin", 18496, "alex", "Home Server"
BASE = f"http://127.0.0.1:{PORT}"
AUTH = 'MediaBrowser Client="docs-shots", Device="Mac", DeviceId="docs-shots", Version="1"'
TICKS = 10_000_000 * 60  # one minute


def call(method, path, body=None, token=None, raw=None, kind="application/json"):
    data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
    headers = {"Authorization": AUTH + (f', Token="{token}"' if token else ""), "Content-Type": kind}
    req = urllib.request.Request(BASE + path, data=data, method=method, headers=headers)
    with urllib.request.urlopen(req, timeout=60) as r:
        text = r.read().decode()
        return json.loads(text) if text.strip().startswith(("{", "[")) else text


def wait(what, check, seconds=180):
    end = time.time() + seconds
    while time.time() < end:
        try:
            if check():
                return
        except (urllib.error.URLError, ConnectionError, OSError):
            pass
        time.sleep(2)
    sys.exit(f"gave up waiting for {what}")


def library_options(kind):
    return {"LibraryOptions": {"EnableInternetProviders": False, "SaveLocalMetadata": False, "EnableRealtimeMonitor": False,
                               "PathInfos": [{"Path": f"/media/{kind}"}], "MetadataSavers": [], "DisabledLocalMetadataReaders": [],
                               "TypeOptions": [{"Type": t, "MetadataFetchers": [], "ImageFetchers": []} for t in ("Movie", "Series", "Season", "Episode")]}}


def main(work, remove=False):
    work = pathlib.Path(work).resolve()
    subprocess.run(["docker", "rm", "-f", NAME], capture_output=True)
    if remove:
        return print("removed")
    for d in ("config", "cache"):
        subprocess.run(["rm", "-rf", str(work / d)])
        (work / d).mkdir(parents=True)
    subprocess.run(["docker", "run", "-d", "--name", NAME, "--dns", "127.0.0.1", "-p", f"127.0.0.1:{PORT}:8096",
                    "-v", f"{work / 'library'}:/media:ro", "-v", f"{work / 'config'}:/config", "-v", f"{work / 'cache'}:/cache",
                    "jellyfin/jellyfin:latest"], check=True, capture_output=True)
    wait("the server", lambda: call("GET", "/Startup/Configuration") is not None)
    password = secrets.token_urlsafe(12)
    (work / "password").write_text(password)
    call("POST", "/Startup/Configuration", {"UICulture": "en-US", "MetadataCountryCode": "US", "PreferredMetadataLanguage": "en"})
    call("GET", "/Startup/User")
    call("POST", "/Startup/User", {"Name": USER, "Password": password})
    call("POST", "/Library/VirtualFolders?name=Movies&collectionType=movies&refreshLibrary=false", library_options("movies"))
    call("POST", "/Library/VirtualFolders?name=TV%20Shows&collectionType=tvshows&refreshLibrary=false", library_options("shows"))
    call("POST", "/Startup/RemoteAccess", {"EnableRemoteAccess": False, "EnableAutomaticPortMapping": False})
    call("POST", "/Startup/Complete")
    session = call("POST", "/Users/AuthenticateByName", {"Username": USER, "Pw": password})
    token, user = session["AccessToken"], session["User"]["Id"]
    (work / "token").write_text(token)
    config = call("GET", "/System/Configuration", token=token)
    config["ServerName"] = SERVER_NAME
    call("POST", "/System/Configuration", config, token=token)
    call("POST", "/Library/Refresh", token=token)

    def items(kinds, fields=""):
        return call("GET", f"/Items?userId={user}&recursive=true&includeItemTypes={kinds}&fields={fields}&limit=500", token=token)["Items"]
    wait("the scan", lambda: len(items("Movie")) >= 24 and len(items("Episode")) >= 80
         and not [t for t in call("GET", "/ScheduledTasks", token=token) if t["State"] != "Idle"], 900)

    films = {i["Name"]: i for i in items("Movie")}
    shows = {i["Name"]: i for i in items("Series")}
    episodes = sorted(items("Episode", "ParentId"), key=lambda e: (e["SeriesName"], e.get("ParentIndexNumber", 0), e.get("IndexNumber", 0)))

    def progress(item, minutes, days_ago):
        when = time.strftime("%Y-%m-%dT%H:%M:%S.000Z", time.gmtime(time.time() - days_ago * 86400))
        call("POST", f"/UserItems/{item['Id']}/UserData?userId={user}", {"PlaybackPositionTicks": int(minutes * TICKS), "LastPlayedDate": when}, token=token)

    def played(item):
        call("POST", f"/UserPlayedItems/{item['Id']}?userId={user}", token=token)

    def favourite(item):
        call("POST", f"/UserFavoriteItems/{item['Id']}?userId={user}", token=token)

    def episode(show, season, number):
        return next(e for e in episodes if e["SeriesName"] == show and e.get("ParentIndexNumber") == season and e.get("IndexNumber") == number)

    # Half-watched, newest first: what Continue Watching and Top Shelf will show.
    progress(films["Quiet Engines"], 47, 0.05)
    progress(episode("Harbor Lights", 2, 3), 21, 0.3)
    progress(films["Signal at the Edge"], 63, 1)
    progress(episode("Outpost Nine", 1, 5), 12, 2)
    progress(films["The Velvet Switch"], 25, 3)
    progress(episode("Featherweight", 1, 7), 9, 4)
    # Watched: the episodes before those, a whole show, and a few films.
    for show, season, upto in (("Harbor Lights", 1, 8), ("Harbor Lights", 2, 2), ("Outpost Nine", 1, 4), ("Featherweight", 1, 6), ("Tiny Giants", 1, 8), ("Cold Front", 1, 3)):
        for n in range(1, upto + 1):
            played(episode(show, season, n))
    for name in ("Meridian", "Meridian: Low Orbit", "Paper Lanterns", "Low Tide", "The Kite Season", "Where the Pines Remember"):
        played(films[name])
    for name in ("Quiet Engines", "Afterglow County", "Milo & the Lantern Sea"):
        favourite(films[name])
    favourite(shows["Harbor Lights"])
    favourite(shows["Outpost Nine"])

    # A collection, with a picture of its own.
    ids = ",".join(films[n]["Id"] for n in ("Meridian", "Meridian: Low Orbit", "Meridian: Homecoming"))
    box = call("POST", f"/Collections?name={urllib.parse.quote('The Meridian Trilogy')}&ids={ids}", token=token)
    import base64
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    import art
    import io
    for kind, picture in (("Primary", art.poster("The Meridian Trilogy", "three films", "futura-light", "space", "violet", 77)),
                          ("Backdrop", art.scene("space", "violet", 77, 1920, 1080))):
        buffer = io.BytesIO()
        picture.save(buffer, "PNG")
        call("POST", f"/Items/{box['Id']}/Images/{kind}", raw=base64.b64encode(buffer.getvalue()), token=token, kind="image/png")
    call("POST", f"/Items/{box['Id']}", {**call("GET", f"/Items/{box['Id']}?userId={user}", token=token),
                                         "Overview": "A survey crew, a silent moon, and the line that was waiting for them. All three films, in order."}, token=token)
    # The films go in last: saving the collection's description above leaves it empty.
    call("POST", f"/Collections/{box['Id']}/Items?ids={ids}", token=token)
    print(f"{len(films)} films, {len(shows)} shows, {len(episodes)} episodes at {BASE} (user {USER}, password in {work / 'password'})")


if __name__ == "__main__":
    main(sys.argv[1], "--remove" in sys.argv)
