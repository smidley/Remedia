#!/usr/bin/env python3
"""Gives every made-up film and show a made-up trailer, so a large picture has a clip to play, and takes them away again.

    python3 docs-site/shots/clips.py <work>            # makes the clips, asks the server to scan, waits
    python3 docs-site/shots/clips.py <work> --remove   # takes them out and scans again

Each clip is the title's own fanart drifting for 40 seconds, under the 45 at which the app cuts a
trailer, as `trailers/trailer.mp4` in the title's folder. Its sound track is silence: a simulator
plays a clip's sound through the Mac's speakers, and with these a press of the sound button is heard
by nobody. Take them out again afterwards, or every later picture of a large picture has a clip in it.
"""
import pathlib
import shutil
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import server  # noqa: E402

DRIFT = "scale=2048:1152,crop=1920:1080:x='64*t/40':y='36*t/40'"


def make(folder):
    art, out = folder / "fanart.png", folder / "trailers" / "trailer.mp4"
    if out.exists() or not art.exists():
        return out.exists()
    out.parent.mkdir(exist_ok=True)
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-loop", "1", "-framerate", "30", "-i", str(art),
                    "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo", "-t", "40", "-vf", DRIFT,
                    "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "veryfast", "-crf", "21",
                    "-c:a", "aac", "-b:a", "64k", "-movflags", "+faststart", str(out)], check=True)
    return True


def main(work, remove=False):
    work = pathlib.Path(work)
    token = (work / "token").read_text().strip()
    user = server.call("GET", "/Users/Me", token=token)["Id"]
    folders = sorted(p for kind in ("movies", "shows") for p in (work / "library" / kind).iterdir() if p.is_dir())

    def with_a_trailer():
        found = server.call("GET", f"/Items?userId={user}&recursive=true&includeItemTypes=Movie,Series"
                                   "&fields=LocalTrailerCount&limit=500", token=token)["Items"]
        return sum(1 for item in found if item.get("LocalTrailerCount"))

    if remove:
        for folder in folders:
            shutil.rmtree(folder / "trailers", ignore_errors=True)
        server.call("POST", "/Library/Refresh", token=token)
        server.wait("the clips to leave the server", lambda: with_a_trailer() == 0, 300)
        return print("took the clips away")

    made = sum(make(folder) for folder in folders)
    server.call("POST", "/Library/Refresh", token=token)
    server.wait("the server to list the clips", lambda: with_a_trailer() >= made, 300)
    print(f"{made} titles have a clip")


if __name__ == "__main__":
    main(sys.argv[1], "--remove" in sys.argv[2:])
