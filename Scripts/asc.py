#!/usr/bin/env python3
"""One request to the App Store Connect API, for Remedia's record.

    python3 Scripts/asc.py GET /v1/apps
    python3 Scripts/asc.py PATCH /v1/appStoreVersionLocalizations/<id> body.json

It prints the HTTP status, then the answer. It needs an App Store Connect API key (Users and
Access, Integrations, Team Keys): the file in ~/.appstoreconnect/private_keys/AuthKey_<key id>.p8,
and ~/.appstoreconnect/remedia.json holding {"key_id": "...", "issuer_id": "..."}. Neither the
key nor a token is printed.

The key reaches every app on the team, so pass only ids read from Remedia's own record
(/v1/apps/6833260562). It sends whatever it is given: nothing here stops a request that submits
a version for review.
"""
import json
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

import jwt

HOME = Path.home() / ".appstoreconnect"


def token():
    """A token good for ten minutes, the longest Apple takes being twenty."""
    who = json.loads((HOME / "remedia.json").read_text())
    key = (HOME / "private_keys" / f"AuthKey_{who['key_id']}.p8").read_text()
    now = int(time.time())
    claims = {"iss": who["issuer_id"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}
    return jwt.encode(claims, key, algorithm="ES256", headers={"kid": who["key_id"]})


def request(method, path, body=None):
    """(status, answer). An error answer from Apple is returned, not raised."""
    data = json.dumps(body).encode() if body is not None else None
    headers = {"Authorization": "Bearer " + token(), "Content-Type": "application/json"}
    call = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(call, timeout=60) as answer:
            raw, status = answer.read(), answer.status
    except urllib.error.HTTPError as error:
        raw, status = error.read(), error.code
    return status, json.loads(raw) if raw else None


if __name__ == "__main__":
    body = json.loads(Path(sys.argv[3]).read_text()) if len(sys.argv) > 3 else None
    status, answer = request(sys.argv[1], sys.argv[2], body)
    print(status)
    print(json.dumps(answer, indent=2))
