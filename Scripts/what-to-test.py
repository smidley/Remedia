#!/usr/bin/env python3
"""Print what to test in a build: its section of WHAT_TO_TEST.md.

    python3 Scripts/what-to-test.py 19

That text is what TestFlight shows for the build, so it is what is entered there once Apple
has processed the upload. Apple takes 4,000 characters at most. A build with no section, an
empty one, or one that is too long exits 1, and Scripts/testflight.sh runs this before it
builds anything.

`--check` runs the script's own check and reads no file.
"""
import re
import sys
from pathlib import Path

LIMIT = 4000
REPORTED = "**Reported**"


def text(build, source):
    """The build's lines, up to what was reported about it. None when it has no section."""
    found = re.search(rf"^## Build {build} [^\n]*\n(.*?)(?=^## |\Z)", source, flags=re.M | re.S)
    return found.group(1).split(REPORTED)[0].strip() if found else None


def check():
    source = "# What to test\n\n## Build 12 (a day)\n\nTry this.\n- And that.\n\n**Reported**\n\n- A report.\n\n## Build 1 (x)\n\nOld.\n"
    assert text(12, source) == "Try this.\n- And that.", text(12, source)
    assert text(1, source) == "Old."
    assert text(2, source) is None, "build 2 is not build 12"
    print("ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--check"]:
        check()
        sys.exit(0)
    if len(sys.argv) != 2 or not sys.argv[1].isdigit():
        sys.exit(__doc__)
    build = sys.argv[1]
    section = text(build, (Path(__file__).resolve().parent.parent / "WHAT_TO_TEST.md").read_text())
    if not section:
        sys.exit(f"WHAT_TO_TEST.md has nothing for build {build}. Write it first: what to try, and what should happen.")
    if len(section) > LIMIT:
        sys.exit(f"Build {build}'s text is {len(section)} characters. TestFlight takes {LIMIT}.")
    print(section)
