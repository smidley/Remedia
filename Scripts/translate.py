#!/usr/bin/env python3
"""Remedia's translations, kept in files of our own and written into the String Catalogs.

    python3 Scripts/translate.py                      # fill the catalogs; safe to run again
    python3 Scripts/translate.py --check              # exit 1 when a string lacks a language
    python3 Scripts/translate.py --check --built DIR  # ... or the code holds a string no catalog has
    python3 Scripts/translate.py --missing es         # what is left to translate, as JSON
    python3 Scripts/translate.py --take es FILE       # take the answers: a JSON file, key -> text
    python3 Scripts/translate.py --adopt --built DIR  # list the code's new strings in en.json
    python3 Scripts/translate.py --prune              # drop translations of strings that are gone
    python3 Scripts/translate.py --selftest           # the script's own check; reads no file

Scripts/translations/<lang>.json holds, for a catalog key, what that language shows and the
English it was made from: {"en": ..., "<lang>": ...}. A text is a string, or for a plural the
catalog's own object for it (the English one's shape). en.json lists strings the code shows,
key -> the English shown, that the catalog did not hold when they were added.

A string a file holds is shown as the file has it. A string it does not hold is shown as the
catalog has it. The files of de, el and fr hold only what the catalog lacked when they were
written.

The Vision Pro app's catalogs share the files: a string its catalog holds under a key the Apple
TV app's catalogs also hold, with the same English, shows what the Apple TV app shows. Where its
English differs, its translations are its own, under "<catalog>#<key>" (as --missing names it).
en.json lists a Vision Pro string under that name too, and it is added to that catalog.

The English of a key can change under it: a catalog's English can be reworded, and en.json
can be edited. A translation made from other English than the string shows
now is a problem to --check, and --missing lists it again.

DIR is a build's intermediates (a DerivedData folder, or an archive's): the .stringsdata files
the compiler leaves there name every string in the code, and Apple's `xcstringstool` reads them.
A command-line build never adds a new string to a catalog, so --adopt does.

Translating is done by whoever makes the change, most often by machine: --missing prints
the English a user sees beside the German and French for context, and the answers go in the file.
Nobody who speaks es, it, nl or pt-BR has read them.
"""
import bisect
import glob
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIR = ROOT / "Scripts" / "translations"
SOURCE = "en"
LANGS = ["de", "el", "es", "fr", "it", "nl", "pt-BR"]
# The Apple TV app, its permission prompt and its Top Shelf rows, then the Vision Pro app and its
# prompts. The iPhone and Mac catalogs keep the German, French and Greek they have, and are not
# filled from these files.
APPLE_TV = ["Remedia/Localizable.xcstrings", "Remedia/InfoPlist.xcstrings", "TopShelfExtension/Localizable.xcstrings"]
VISION = ["RemediaVision/Localizable.xcstrings", "RemediaVision/InfoPlist.xcstrings"]
CATALOGS = APPLE_TV + VISION
OWN = CATALOGS[0]  # where en.json's strings go, but for those named "<catalog>#<key>"
# catalog -> the build folder of the target whose code it serves, and a word of its platform's folder
TARGETS = {"Remedia/Localizable.xcstrings": ("Remedia.build", "appletv"),
           "TopShelfExtension/Localizable.xcstrings": ("TopShelfExtension.build", "appletv"),
           "RemediaVision/Localizable.xcstrings": ("Remedia Vision.build", "xr")}
OTHERS = ["Plex", "Emby", "Rivulet"]

SPECIFIER = re.compile(r"%(?:\d+\$)?(?:#@\w+@|@|l{0,2}[du]|\.?\d*f|%)")


def specifiers(text):
    """The format specifiers of a string, whatever their order: "%2$@ of %1$lld" -> ["@", "lld"]."""
    return sorted(re.sub(r"^%(\d+\$)?", "", s) for s in SPECIFIER.findall(text) if s != "%%")


def leaves(shown):
    """Every string a localization shows: itself, or each form of a plural."""
    if isinstance(shown, str):
        return [shown]
    if isinstance(shown, dict):
        return [shown["value"]] if isinstance(shown.get("value"), str) else [t for v in shown.values() for t in leaves(v)]
    return []


def scoped(rel, key):
    """The name of a catalog's own string in the translation files: "<catalog>#<key>"."""
    return f"{rel}#{key}"


def owner(name):
    """The catalog a name in the files is scoped to, or None for a plain key."""
    return next((rel for rel in CATALOGS if name.startswith(rel + "#")), None)


def unit(shown):
    """A translation file's value as the catalog writes it."""
    return {"stringUnit": {"state": "translated", "value": shown}} if isinstance(shown, str) else shown


def english(key, entry):
    """What English shows for a key: its own en text when it has one, else the key."""
    en = entry.get("localizations", {}).get(SOURCE)
    if en is None:
        return key
    return text(en)


def text(shown):
    """A catalog's localization as a translation file writes it: a plain string where it is one."""
    return shown["stringUnit"]["value"] if set(shown) == {"stringUnit"} else shown


def fits(source, shown):
    """Whether a translation keeps the English string's specifiers. A plural's form may drop one."""
    wanted = [specifiers(t) for t in leaves(source)]
    whole = isinstance(source, str) and isinstance(shown, str)
    return all((specifiers(t) in wanted) if whole else any(set(specifiers(t)) <= set(w) for w in wanted)
               for t in leaves(shown)) and all(t.strip() for t in leaves(shown) or [""])


def load(lang):
    """A language's file as it is: key -> {"en": ..., lang: ...}, and for en.json key -> English."""
    path = DIR / f"{lang}.json"
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}


def save(lang, table):
    DIR.mkdir(exist_ok=True)
    (DIR / f"{lang}.json").write_text(
        json.dumps(dict(sorted(table.items())), indent=1, ensure_ascii=False) + "\n", encoding="utf-8")


def ours():
    """language -> key -> the text our files have."""
    return {lang: {key: row[lang] for key, row in load(lang).items()} for lang in LANGS}


def shown_now():
    """key -> the English each string of the catalogs shows now: the first catalog's that holds it.
    A later catalog that shows other English for the key has it as its own, under scoped()."""
    now = {}
    for rel in CATALOGS:
        for key, entry in read(rel)[1]["strings"].items():
            shown = now.setdefault(key, english(key, entry))
            if shown != english(key, entry):
                now[scoped(rel, key)] = english(key, entry)
    return now


def stale():
    """(language, key) for each translation made from other English than its string shows now."""
    now = shown_now()
    return [(lang, key) for lang in LANGS for key, row in load(lang).items() if key in now and row[SOURCE] != now[key]]


def read(rel):
    raw = (ROOT / rel).read_text(encoding="utf-8")
    return raw, json.loads(raw)


def write(rel, raw, catalog):
    # Xcode's own formatting, so a diff is only what changed.
    out = json.dumps(catalog, indent=2, ensure_ascii=False, separators=(",", " : "))
    (ROOT / rel).write_text(out + ("\n" if raw.endswith("\n") else ""), encoding="utf-8")


def fill(rel, catalog, tables, own, now=None, borrowed=None):
    """Add Remedia's own strings and write every translation our files hold; returns how many.
    now: shown_now(). borrowed: key -> lang -> text the Apple TV app's catalogs show."""
    strings, changed, now, borrowed = catalog["strings"], 0, now or {}, borrowed or {}
    own = {name.split("#", 1)[1]: shown for name, shown in own.items() if owner(name) == rel} if rel != OWN \
        else {name: shown for name, shown in own.items() if owner(name) is None}
    for key, shown in sorted(own.items()):
        if key not in strings:
            # Where the catalog's own order puts it (Xcode sorts by code point), moving nothing
            # else, so Xcode's next sort of the catalog changes nothing.
            entries = list(strings.items())
            at = bisect.bisect_left([name for name, _ in entries], key)
            catalog["strings"] = strings = dict(entries[:at] + [(key, {})] + entries[at:])
            changed += 1
        elif shown == key and SOURCE in strings[key].get("localizations", {}):
            del strings[key]["localizations"][SOURCE]  # en.json says the key is the English again
            changed += 1
    # The English of a string of Remedia's own is en.json's, where it is not the key itself.
    tables = {**tables, SOURCE: {key: shown for key, shown in own.items() if shown != key}}
    for key, entry in strings.items():
        shown_in = entry.get("localizations", {})
        # Plain rows were made from the English the first catalog holding the key shows.
        plain = now.get(key, english(key, entry)) == english(key, entry)
        found = {lang: table.get(scoped(rel, key), table.get(key) if plain or lang == SOURCE else None)
                 for lang, table in tables.items()}
        found = {lang: shown if shown is not None else borrowed.get(key, {}).get(lang) if plain else None
                 for lang, shown in {**{lang: None for lang in LANGS}, **found}.items()}
        new = {lang: unit(shown) for lang, shown in found.items()
               if shown is not None and shown_in.get(lang) != unit(shown)}
        if new:
            entry["localizations"] = dict(sorted({**shown_in, **new}.items()))
            changed += len(new)
    return changed


def apply():
    tables, own, total, now, borrowed = ours(), load(SOURCE), 0, shown_now(), {}
    for rel in CATALOGS:
        raw, catalog = read(rel)
        changed = fill(rel, catalog, tables, own, now, borrowed if rel in VISION else {})
        if changed:
            write(rel, raw, catalog)
        total += changed
        if rel in APPLE_TV:
            for key, entry in catalog["strings"].items():
                shown_in = entry.get("localizations", {})
                borrowed.setdefault(key, {lang: text(shown_in[lang]) for lang in LANGS if lang in shown_in})
    return total


def blank(key, entry):
    """A string that is only white space, as SwiftUI's Text(" "): every language shows it as it is."""
    return not str(english(key, entry)).strip()


def gaps():
    """(catalog, key, language) for every string a language lacks."""
    return [(rel, key, lang) for rel in CATALOGS for key, entry in read(rel)[1]["strings"].items()
            for lang in LANGS if lang not in entry.get("localizations", {}) and not blank(key, entry)]


def missing(lang):
    """What is left to translate into lang: key -> the English shown, with German and French for context."""
    todo, again, now = {}, {key for other, key in stale() if other == lang}, shown_now()
    for rel in CATALOGS:
        for key, entry in read(rel)[1]["strings"].items():
            shown_in = entry.get("localizations", {})
            name = key if now[key] == english(key, entry) else scoped(rel, key)
            if (lang not in shown_in or name in again) and not blank(key, entry):
                context = {other: leaves(shown_in[other]) for other in ("de", "fr") if other in shown_in and other != lang}
                todo[name] = {SOURCE: english(key, entry), **{k: v[0] if len(v) == 1 else v for k, v in context.items()}}
    return todo


def extracted(built):
    """catalog -> {key: English shown} for each string the built code holds and the catalog lacks.
    A target not built under DIR is passed over; DIR has to hold one."""
    found = {}
    for rel, (target, platform) in TARGETS.items():
        folders = [d for d in glob.glob(f"{built}/**/{target}/Objects-normal/*", recursive=True)
                   if platform in d and glob.glob(f"{d}/*.stringsdata")]
        if not folders:
            continue
        newest = max(folders, key=os.path.getmtime)
        with tempfile.TemporaryDirectory() as scratch:
            copy = Path(scratch) / Path(rel).name
            copy.write_bytes((ROOT / rel).read_bytes())
            subprocess.run(["xcrun", "xcstringstool", "sync", str(copy), "--stringsdata", *glob.glob(f"{newest}/*.stringsdata")],
                           check=True, capture_output=True)
            synced = json.loads(copy.read_text(encoding="utf-8"))["strings"]
        have = read(rel)[1]["strings"]
        found[rel] = {key: english(key, entry) for key, entry in synced.items() if key not in have}
    if not found:
        sys.exit(f"translate: no .stringsdata under {built}. Build the Apple TV or the Vision Pro app there first.")
    return found


def unknown():
    """(language, key) for each translation of a string no catalog holds."""
    known = set(shown_now()) | set(load(SOURCE))
    return [(lang, key) for lang in LANGS for key in load(lang) if key not in known]


def check(built=None):
    # The code's strings first: they are the fewest, and only the first forty problems are printed.
    problems = [f"{rel}: the code shows {key!r}, which the catalog lacks (--adopt adds it)"
                for rel, new in (extracted(built).items() if built else ()) for key in new]
    problems += [f"{rel}: no {lang} for {key!r}" for rel, key, lang in gaps()]
    problems += [f"{lang}.json: {key!r} is in no catalog (--prune drops it)" for lang, key in unknown()]
    problems += [f"{lang}.json: the English of {key!r} changed since it was translated (--missing {lang} lists it)"
                 for lang, key in stale()]
    for rel in CATALOGS:
        for key, entry in read(rel)[1]["strings"].items():
            source = english(key, entry)
            for lang, shown in entry.get("localizations", {}).items():
                # English may write a count's forms as substitutions where a translation writes it plainly.
                if lang in LANGS and not (fits(source, text(shown)) or fits(key, text(shown))):
                    problems.append(f"{rel}: the {lang} text of {key!r} has other placeholders than the English")
                # No language names a server or an app that the English a user sees does not.
                for name in OTHERS:
                    if lang in LANGS and name in " ".join(leaves(shown)) and name not in " ".join(leaves(source)):
                        problems.append(f"{rel}: the {lang} text of {key!r} names {name}, which the English does not")
    return problems


def selftest():
    assert specifiers("%2$@ of %1$lld, 100%%") == ["@", "lld"]
    assert fits("%lld of %@", "%2$@ von %1$lld") and not fits("%lld of %@", "%@ von %@")
    assert not fits("Play", "") and fits("Play", "Reproducir")
    plural = {"variations": {"plural": {"one": {"stringUnit": {"state": "translated", "value": "Un episodio"}},
                                        "other": {"stringUnit": {"state": "translated", "value": "%lld episodios"}}}}}
    assert blank(" ", {}) and blank("", {}) and not blank("Play", {})
    assert fits({"variations": {"plural": {"other": {"stringUnit": {"value": "%lld Episodes"}}}}}, plural)
    catalog = {"strings": {"Play": {"localizations": {"de": unit("Wiedergabe")}}, "Zebra": {}}}
    changed = fill(OWN, catalog, {"de": {"Play": "X", "Add": "Hinzufügen"}, "es": {"Play": "Reproducir"}}, {"Add": "Add", "k": "Shown"})
    strings = catalog["strings"]
    assert list(strings) == ["Add", "Play", "Zebra", "k"], list(strings)
    assert strings["Play"]["localizations"]["de"]["stringUnit"]["value"] == "X", "a string a file holds is the file's"
    assert list(strings["Play"]["localizations"]) == ["de", "es"] and strings["Add"]["localizations"]["de"]
    assert strings["k"]["localizations"][SOURCE]["stringUnit"]["value"] == "Shown" and changed == 6, changed
    assert fill(OWN, catalog, {"de": {"Play": "X"}}, {"Add": "Add"}) == 0, "a second run changes nothing"
    assert fill(OWN, catalog, {"de": {"Play": "Y"}}, {}) == 1, "a text written again replaces the one before"
    rel = VISION[0]
    vision = {"strings": {"Play": {}, "Ask": {"localizations": {SOURCE: unit("Ask me")}}}}
    tables = {"de": {"Play": "Y", "Ask": "Frag", scoped(rel, "Ask"): "Frag mich"}, "es": {}}
    fill(rel, vision, tables, {scoped(rel, "New"): "New one"}, {"Play": "Play", "Ask": "Ask"}, {"Play": {"es": "Reproducir"}})
    loc = {key: {lang: text(shown) for lang, shown in entry.get("localizations", {}).items()} for key, entry in vision["strings"].items()}
    assert loc["Play"] == {"de": "Y", "es": "Reproducir"}, "a shared string takes the files', then the Apple TV app's"
    assert loc["Ask"]["de"] == "Frag mich" and "es" not in loc["Ask"], "other English takes only its own rows"
    assert loc["New"] == {SOURCE: "New one"} and owner(scoped(rel, "New")) == rel and owner("New") is None
    print("translate: selftest passed")


def main(args):
    built = args[args.index("--built") + 1] if "--built" in args else None
    if "--selftest" in args:
        return selftest()
    if "--missing" in args:
        return print(json.dumps(missing(args[args.index("--missing") + 1]), indent=1, ensure_ascii=False))
    if "--take" in args:
        lang, answers = args[args.index("--take") + 1], Path(args[args.index("--take") + 2])
        now, taken = shown_now(), json.loads(answers.read_text(encoding="utf-8"))
        save(lang, {**load(lang), **{key: {SOURCE: now[key], lang: shown} for key, shown in taken.items() if key in now}})
        print(f"translate: {sum(key in now for key in taken)} of {len(taken)} answer(s) taken into {lang}.json")
    if "--adopt" in args:
        new = extracted(built or sys.exit("translate: --adopt needs --built DIR"))
        save(SOURCE, {**load(SOURCE), **{(scoped(rel, key) if rel != OWN else key): shown
                                         for rel, found in new.items() for key, shown in found.items()}})
        print(f"translate: {sum(map(len, new.values()))} new string(s) listed in en.json")
    if "--prune" in args:
        gone = unknown()
        for lang in {lang for lang, _ in gone}:
            save(lang, {key: shown for key, shown in load(lang).items() if (lang, key) not in gone})
        print(f"translate: {len(gone)} translation(s) dropped")
    if "--check" in args:
        problems = check(built)
        if problems:
            print(f"translate: {len(problems)} problem(s). Translate what is missing (--missing <lang>) "
                  "and run Scripts/translate.py.", *problems[:40], sep="\n  ")
            if len(problems) > 40:
                print(f"  ... and {len(problems) - 40} more")
            sys.exit(1)
        return print("translate: every string has every language")
    print(f"translate: {apply()} translation(s) written")


if __name__ == "__main__":
    main(sys.argv[1:])
