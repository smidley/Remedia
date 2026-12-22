#!/usr/bin/env python3
"""Builds the speech model's Apple-hosted asset pack: SpeechModel.aar.

    python3 Scripts/speech-model-pack.py [output folder]       default: build/speech-model-pack

It reads the fixed revision and the table of the 17 files (size and SHA-256 of each) from
Remedia/Remedia/RemediaSpeechModel.swift, the app's own source of truth, downloads each file from
Hugging Face at that revision, checks it against the table, lays the files out as
parakeet-tdt-ctc-110m/<path>, then runs `ba-package evaluate` and `ba-package package` on
Scripts/speech-model-pack.json. Nothing is uploaded: the result is
<output folder>/SpeechModel.aar, to upload with Apple's Transporter app (see the steps in the
rule on the speech model).

A file that is already in the folder and matches the table is not downloaded again. One that
differs from the table stops the script, and nothing is packaged. Only the standard library is used.
"""
import hashlib
import re
import shutil
import subprocess
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "Remedia/Remedia/RemediaSpeechModel.swift"
MANIFEST = ROOT / "Scripts/speech-model-pack.json"
REPOSITORY = "FluidInference/parakeet-tdt-ctc-110m-coreml"
FOLDER = "parakeet-tdt-ctc-110m"   # the folder the manifest packs, and the app looks in


def table():
    text = SOURCE.read_text()
    revision = re.search(r'static let revision = "([0-9a-f]{40})"', text)
    files = re.findall(r'"([^"]+)": \(([\d_]+), "([0-9a-f]{64})"\)', text)
    if not revision or not files:
        sys.exit("could not read the revision and the file table from " + str(SOURCE))
    return revision.group(1), {path: (int(size.replace("_", "")), sha) for path, size, sha in files}


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def matches(path, size, sha):
    return path.is_file() and path.stat().st_size == size and sha256(path) == sha


def fetch(revision, name, place, size, sha):
    place.parent.mkdir(parents=True, exist_ok=True)
    url = f"https://huggingface.co/{REPOSITORY}/resolve/{revision}/{name}"
    partial = place.with_name(place.name + ".part")
    with urllib.request.urlopen(url, timeout=60) as answer, open(partial, "wb") as out:
        shutil.copyfileobj(answer, out, 1 << 20)
    if not matches(partial, size, sha):
        partial.unlink(missing_ok=True)
        sys.exit(f"{name} is not the fixed revision's file (size or SHA-256 differs): nothing is packaged")
    partial.replace(place)


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / "build/speech-model-pack").resolve()
    revision, files = table()
    model = out / FOLDER
    print(f"revision {revision[:12]}, {len(files)} files, {sum(s for s, _ in files.values()) / 1e6:.0f} MB")
    for index, (name, (size, sha)) in enumerate(sorted(files.items()), 1):
        place = model / name
        if matches(place, size, sha):
            print(f"[{index}/{len(files)}] {name}: already there")
            continue
        print(f"[{index}/{len(files)}] {name}: downloading {size / 1e6:.1f} MB")
        fetch(revision, name, place, size, sha)
    # The folder holds exactly the table's files: a file the model does not load from is left out.
    wanted = {model / name for name in files}
    for found in sorted(model.rglob("*")):
        if found.is_file() and found not in wanted:
            sys.exit(f"{found.relative_to(out)} is in the folder and not in the table: remove it and run again")
    archive = out / "SpeechModel.aar"
    subprocess.run(["xcrun", "ba-package", "evaluate", str(MANIFEST)], cwd=out, check=True, stdout=subprocess.DEVNULL)
    subprocess.run(["xcrun", "ba-package", "package", str(MANIFEST), "-o", str(archive)], cwd=out, check=True)
    print(f"\nPackaged {archive} ({archive.stat().st_size / 1e6:.0f} MB). Upload it with Transporter.")


if __name__ == "__main__":
    main()
