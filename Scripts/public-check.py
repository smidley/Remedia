#!/usr/bin/env python3
"""Stops a file that reads like a private conversation from reaching the public repository.

The repository is public. Comments, documents, commit messages and issue text say what the code does
and why. They do not say who asked for it, when, or in which working session, and they quote nobody.

    python3 Scripts/public-check.py              every tracked file; exit 1 when a line is caught
    python3 Scripts/public-check.py <paths>      the tracked files at or under those paths
    python3 Scripts/public-check.py --all ...    also the wider patterns used for a first clean-up
    python3 Scripts/public-check.py --summary    counts by pattern, with a few lines of each
    python3 Scripts/public-check.py --push <remote>   what a push would publish, read as a pre-push hook
                                                 reads it (Scripts/hooks/pre-push): the commits' messages
                                                 and addresses, and the files they change
    python3 Scripts/public-check.py --check      the script's own check; reads no file of the tree
"""
import re
import subprocess
import sys

# A pattern's name, its expression, and whether it is part of every run (True) or of --all only.
PATTERNS = [
    ("name", r"Scott", True),
    ("he-said", r"\b[Hh]e (chose|typed|answered|picked|was (shown|told|asked|linked|pointed))\b", True),
    ("his-word", r"\b[Hh]is (own )?(word|words|say-so|go-ahead|other tool|box|click)\b|\bon his say\b", True),
    ("overrule", r"\bto overrule\b", True),
    ("session", r"(?<![-\w])(main|side|docs|search|profiles|card|coordinating|languages|rename|review) session\b"
                r"|\bsession'?s? (record|window|box|walk|closing message)\b"
                r"|\b(its|that|this) session (built|found|read|ran|proposed|measured|asked|told|saw|walked|wrote|mended)\b"
                r"|\bby (its|that) session\b|\bin (that|its) session\b", True),
    ("agent", r"\bsub[- ]agents?\b|\bfresh review(er|ers)?\b", True),
    ("asked", r"\bwith the buttons \"|\basked (there|by the main)\b|\bput to him\b|\b(asked|told|shown) him\b", True),
    ("offer", r"\bunless he raises\b|\b[Dd]o not offer (it|them|this|that) again\b", True),
    ("private-path", r"Docs/(rules|superpowers)/|Docs/APP_STORE\.md|side-session-notes", True),
    ("quote", r"\b\d{4}-\d\d-\d\d[^.\n\"]{0,60}: \"", False),
    ("reading", r"\bour reading\b|\bnot his words\b|\b(builder|session)'s calls?\b|\bhis (own )?(choice|call|calls|answer|report)\b", False),
    ("his-things", r"\b[Hh]is (own |real )?(server|library|Apple TV|simulator|Mac|Seerr|TV|receiver|trailers?|account|iPhone|phone|home network)\b", False),
    ("he-did", r"\b[Hh]e (asked|said|saw|wrote|sent|gave|started|answered|reported|tried|pressed|clicked)\b", False),
    ("other-tool", r"\bCodex\b|\bClaude\b(?! Code\b)", False),
    ("old-number", r"\b([Ii]ssues?|[Pp]ull [Rr]equests?|PRs?) #?\d+\b|\(#\d+\)", False),
    ("rule-pointer", r"\bthe rule (on |\"|“|after |before )|\bpart 1\b|\b(profiles|languages|changelog|limits) rule\b", False),
    ("session-wide", r"\bsession'?s? (of its own|report|reading|notes)\b", False),
    ("repo-link", r"github\.com/smidley/Remedia/(issues|pull)/\d+|\[#\d+\]", False),
]

# Where his name has to stand: the license's notice, the screen that shows it, and the sites' own footers.
ALLOWED = [
    (r".*", r"Copyright \(C\) 2026 Scott Brant|© 2026 Scott Brant"),
    (r"^Scripts/public-check\.py$", r".*"),
]
OWNER = "Scott Brant"       # the maintainer's commits carry GitHub's noreply address and no other
SKIPPED = re.compile(r"\.(png|jpe?g|webp|gif|icns|car|pdf|mp4|m4a|mov|ttf|otf|xcstrings|pbxproj|resolved|lock)$|^Scripts/translations/")


def caught(path, text, wide):
    """The lines of `text` a pattern catches: (line number, pattern name, the line)."""
    out = []
    for number, line in enumerate(text.split("\n"), 1):
        for name, expression, always in PATTERNS:
            if not (always or wide) or not re.search(expression, line):
                continue
            if any(re.search(file, path) and re.search(lines, line) for file, lines in ALLOWED):
                continue
            out.append((number, name, line.strip()))
    return out


def pushed(lines, remote):
    """What a push would publish that it should not, as sentences. `lines` is a pre-push hook's input."""
    def git(*arguments):
        return subprocess.run(["git"] + list(arguments), capture_output=True, text=True, check=True).stdout
    problems = []
    for line in lines:
        parts = line.split()
        if len(parts) != 4 or set(parts[1]) == {"0"}:
            continue                                    # nothing to read, or a branch being deleted
        local, there = parts[1], parts[3]
        span = [local, "--not", f"--remotes={remote}"] if set(there) == {"0"} else [f"{there}..{local}"]
        paths = set()
        for commit in [c for c in git("rev-list", *span).split("\n") if c]:
            name, mail, committer, committer_mail, message = git(
                "show", "-s", "--format=%an%x00%ae%x00%cn%x00%ce%x00%B", commit).split("\x00", 4)
            for who, address in ((name, mail), (committer, committer_mail)):
                if who == OWNER and not address.endswith("@users.noreply.github.com"):
                    problems.append(f"commit {commit[:8]}: the maintainer's address is not GitHub's noreply address")
            problems += [f"commit {commit[:8]}, its message: [{kind}] {text[:120]}"
                         for _, kind, text in caught("a commit message", message, False)]
            paths.update(p for p in git("diff-tree", "--root", "--no-commit-id", "--name-only", "-r", "-m", commit).split("\n") if p)
        for path in sorted(paths):
            if SKIPPED.search(path):
                continue
            shown = subprocess.run(["git", "show", f"{local}:{path}"], capture_output=True)
            if shown.returncode:
                continue                                # the push deletes the file
            try:
                text = shown.stdout.decode("utf-8")
            except UnicodeDecodeError:
                continue
            problems += [f"{path}:{number}: [{kind}] {found[:120]}" for number, kind, found in caught(path, text, False)]
    return problems


def check():
    def names(line, wide=False, path="Remedia/A.swift"):
        return sorted({name for _, name, _ in caught(path, line, wide)})
    assert names('/// The row lists ten titles (Scott, on a day: "ten is plenty").') == ["name"]
    assert names("// Asked where it goes, he chose the second.") == ["he-said"]
    assert names("// Landed on his word; the main session read it.") == ["his-word", "session"]
    assert names("// A sub agent built it; the size is his to overrule.") == ["agent", "overrule"]
    assert names("// See Docs/rules/a-rule.md.") == ["private-path"]
    assert names("Required Notice: Copyright (C) 2026 Scott Brant", path="LICENSE") == []
    assert names("// The play session reports its stop; the Seerr session is each user's own.") == []
    assert names("// Skips the provider-side session set-up.") == []
    assert names("// Reads it once (#415).", wide=True) == ["old-number"]
    assert names("// A next episode of a show he is in the middle of.") == []
    assert names("// Mends issue 113.") == [] and names("// Mends issue 113.", wide=True) == ["old-number"]
    assert names("//  Issue 54: a track is built once.", wide=True) == ["old-number"]
    assert names('// (2026-01-02, of a page: "make it wider")', wide=True) == ["quote"]
    print("public-check: its own check passed")


def main(arguments):
    if "--check" in arguments:
        return check()
    if "--push" in arguments:
        problems = pushed(sys.stdin.read().split("\n"), arguments[arguments.index("--push") + 1])
        for problem in sorted(set(problems))[:40]:
            print(problem, file=sys.stderr)
        if problems:
            print(f"public-check: this push is stopped: {len(set(problems))} things in it read like a private "
                  "conversation or carry a private address.", file=sys.stderr)
            sys.exit(1)
        return
    wide, summary = "--all" in arguments, "--summary" in arguments
    asked = [a for a in arguments if not a.startswith("--")]
    paths = subprocess.run(["git", "ls-files", "--"] + asked, capture_output=True, text=True, check=True).stdout.split("\n")
    found = []
    for path in paths:
        if not path or SKIPPED.search(path):
            continue
        try:
            with open(path, encoding="utf-8") as file:
                text = file.read()
        except (OSError, UnicodeDecodeError):
            continue
        found += [(path, number, name, line) for number, name, line in caught(path, text, wide)]
    if summary:
        for name, _, _ in PATTERNS:
            lines = [f for f in found if f[2] == name]
            if lines:
                print(f"{name}: {len(lines)} lines in {len({f[0] for f in lines})} files")
                for path, number, _, line in lines[:: max(1, len(lines) // 4)][:4]:
                    print(f"    {path}:{number}: {line[:150]}")
    else:
        for path, number, name, line in found:
            print(f"{path}:{number}: [{name}] {line[:160]}")
    if found:
        print(f"public-check: {len(found)} lines in {len({f[0] for f in found})} files read like a private conversation.",
              file=sys.stderr)
        sys.exit(1)
    print("public-check: nothing caught")


if __name__ == "__main__":
    main(sys.argv[1:])
