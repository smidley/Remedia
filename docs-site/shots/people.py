#!/usr/bin/env python3
"""The made-up household for the profile pictures: two more users on the throwaway server.

    python3 docs-site/shots/people.py <work folder>                  makes sam and mia if they are not there
    python3 docs-site/shots/people.py <work folder> <name> <code>    enters a Quick Connect code as that user
    python3 docs-site/shots/people.py <work folder> <name> --picture gives that user a made-up picture on the server

Remedia adds a user by a code that the user enters in Jellyfin (Settings, Jellyfin Server, Add User),
so a picture of a second profile needs somebody to enter it: the second form does, as sam or mia.
Their passwords are made here and kept in <work>/people.json, outside the repository.

A user who has a picture on the server that was not chosen in Remedia is asked before it is replaced:
--picture gives one such a picture, drawn by art.py, for the picture of that card.
"""
import base64
import io
import json
import pathlib
import secrets
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import art  # noqa: E402
import server  # noqa: E402

NAMES = ("sam", "mia")


def main(work, name=None, code=None):
    work = pathlib.Path(work).resolve()
    kept = work / "people.json"
    people = json.loads(kept.read_text()) if kept.exists() else {}
    admin = (work / "token").read_text().strip()
    there = {u["Name"] for u in server.call("GET", "/Users", token=admin)}
    for n in NAMES:
        if n not in there:
            people[n] = secrets.token_urlsafe(12)
            server.call("POST", "/Users/New", {"Name": n, "Password": people[n]}, token=admin)
    kept.write_text(json.dumps(people))
    if not name:
        return print(", ".join(NAMES), "are on the server")
    # A device of the user's own, so the sign-in ends nobody else's.
    server.AUTH = server.AUTH.replace('DeviceId="docs-shots"', f'DeviceId="docs-shots-{name}"')
    token = server.call("POST", "/Users/AuthenticateByName", {"Username": name, "Pw": people[name]})["AccessToken"]
    if code == "--picture":
        buffer = io.BytesIO()
        art.scene("sea", "dusk", 5, 512, 512).save(buffer, "PNG")
        server.call("POST", "/UserImage", raw=base64.b64encode(buffer.getvalue()), token=token, kind="image/png")
        return print(f"{name} has a picture on the server")
    taken = server.call("POST", f"/QuickConnect/Authorize?code={code}", token=token)
    print("entered" if str(taken).strip().lower() == "true" else f"not taken: {taken}")


if __name__ == "__main__":
    main(*sys.argv[1:4])
