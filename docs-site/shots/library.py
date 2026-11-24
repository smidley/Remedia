#!/usr/bin/env python3
"""Writes the made-up library the docs' screenshots are taken from.

    python3 docs-site/shots/library.py <folder>

Every title, person, plot and picture is invented. Twenty films and eight shows are drawn by
art.py; four more films are the fictional ones of tools/screenshots/demo/remedia, with their own
painted artwork. Each title gets a Jellyfin-style folder: the video (a still picture that lasts as
long as the title claims to), an .nfo with its details, poster.png, fanart.png and logo.png.
Needs Pillow, numpy and ffmpeg. Writing it again skips the pictures and videos that are already there.
"""
import concurrent.futures
import pathlib
import random
import shutil
import subprocess
import sys
from xml.sax.saxutils import escape

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import art  # noqa: E402
from PIL import Image, ImageFilter  # noqa: E402

REPO = pathlib.Path(__file__).resolve().parents[2]
PAINTED = REPO / "tools/screenshots/demo/remedia/movies"

# Three moods need eight titles each for the Search page's Moods row: Glass Orchard, Featherweight and
# Sandglass are filed under Family as well, which brings Family Night to eight.
# title, year, scene, palette, font, genres, rating, minutes, score, tagline, plot
FILMS = [
    ("The Long Way Down", 2024, "mountains", "dusk", "futura", "Adventure,Drama", "PG-13", 124, 7.9, "Every summit has a far side", "Two estranged climbing partners are roped together again for one last descent, with a storm coming in and a decade of silence between them."),
    ("Paper Lanterns", 2023, "forest", "dawn", "futura-light", "Drama,Romance", "PG", 108, 7.4, "Light one for someone", "A widowed lantern maker and a travelling photographer spend one festival week rebuilding the tradition a mountain town has nearly forgotten."),
    ("Saltline", 2025, "dunes", "night", "avenir", "Thriller,Mystery", "R", 113, 7.7, "The tide keeps its own records", "A harbour pilot finds a logbook that predicts every wreck on her coast, including one that has not happened yet."),
    ("Afterglow County", 2022, "sea", "ember", "avenir-thin", "Drama", "PG-13", 131, 8.1, "Home is a long exposure", "Three siblings inherit a failing drive-in cinema and one summer to decide whether it is worth saving."),
    ("North of Nowhere", 2024, "city", "teal", "condensed", "Science Fiction,Thriller", "PG-13", 119, 7.2, "The map ends. The road doesn't", "A night courier in a city that redraws itself every midnight is hired to deliver a package to an address that does not exist yet."),
    ("Quiet Engines", 2025, "canyon", "noon", "didot", "Science Fiction,Drama", "PG", 127, 8.3, "The last flight is the gentlest", "The final crew of a retiring airship line makes its last crossing, carrying a stowaway with a claim on the ship."),
    ("Halcyon", 2023, "space", "rose", "didot-italic", "Science Fiction,Romance", "PG-13", 116, 7.6, "Some orbits are chosen", "Two station keepers on opposite shifts fall in love through the notes they leave each other, and have one eclipse to meet."),
    ("The Cartographer's Daughter", 2021, "snow", "moss", "baskerville", "Adventure,Family", "PG", 104, 7.8, "The world is bigger than its edges", "A mapmaker's daughter sets out to chart the one valley her father always left blank."),
    ("Low Tide", 2022, "island", "sand", "bodoni", "Mystery,Drama", "PG-13", 111, 7.1, "What the sea gives back", "When the water drops farther than it ever has, an island's residents walk out to the wreck that made their town."),
    ("Glass Orchard", 2024, "fields", "ice", "copperplate", "Fantasy,Family,Drama", "PG", 122, 7.5, "Winter grows things too", "A glassblower inherits an orchard that only fruits in the frost, and a neighbour who wants it cut down."),
    ("Meridian", 2021, "space", "violet", "futura-light", "Science Fiction,Adventure", "PG-13", 128, 8.0, "Cross the line", "A survey crew sent to map a silent moon finds the line it was sent to draw already there."),
    ("Meridian: Low Orbit", 2023, "space", "night", "futura-light", "Science Fiction,Adventure", "PG-13", 134, 7.8, "Hold the line", "With the survey ship crippled, its youngest officer has ninety minutes of orbit to decide who goes home."),
    ("Meridian: Homecoming", 2025, "space", "dusk", "futura-light", "Science Fiction,Adventure", "PG-13", 141, 8.4, "Follow the line home", "Years later, the crew's last survivor returns to the moon with the one question the first voyage never asked."),
    ("Ember & Ash", 2023, "canyon", "ember", "rockwell", "Western,Drama", "R", 118, 7.3, "The fire remembers", "A wildfire lookout and the rancher she once testified against have to cross a burning valley together."),
    ("Small Hours", 2022, "city", "violet", "gill", "Comedy,Drama", "PG-13", 97, 7.0, "Nothing good starts before 3 a.m.", "Four night-shift strangers keep meeting at the same all-night diner and slowly become each other's daytime."),
    ("The Kite Season", 2024, "fields", "dawn", "rounded", "Family,Comedy", "G", 92, 7.2, "Hold on. Let go", "A shy boy and his grandmother enter a seaside kite festival with a kite that refuses to fly in a straight line."),
    ("Blackwater Signal", 2025, "forest", "storm", "typewriter", "Thriller,Mystery", "R", 109, 7.6, "Someone is still broadcasting", "A radio repairman in a flooded valley picks up a station that went off the air forty years ago."),
    ("Second Summer", 2021, "island", "rose", "didot-italic", "Romance,Comedy", "PG-13", 101, 6.9, "The best ones come back around", "Two rival ferry captains are forced to share one boat for a season, and one very small island."),
    ("Iron Meadow", 2022, "mountains", "moss", "bodoni", "Drama,History", "PG-13", 137, 7.9, "They built a line through the sky", "The untold story of the crew that laid a railway over a pass every engineer called impossible."),
    ("The Snow Clock", 2023, "snow", "ice", "copperplate", "Fantasy,Family", "PG", 99, 7.5, "Wind it before the thaw", "A clockmaker's apprentice discovers that her village's great clock is the only thing keeping winter from ending."),
    # Two films of a holiday, for the Search page's section while one is near. They are filed as added in
    # September (ADDED, below), so they do not lead the pictures at the top of Home and of the library.
    ("The Lantern Maker's Christmas", 2024, "snow", "night", "baskerville", "Family,Fantasy", "PG", 96, 7.9, "One light for every window", "On the longest night of the year, a lantern maker's apprentice has until morning to light a village that has forgotten how."),
    ("Christmas on the Night Ferry", 2023, "sea", "ice", "didot-italic", "Romance,Comedy", "PG-13", 102, 7.3, "Last sailing before midnight", "Two strangers stranded on the last ferry of Christmas Eve agree to pretend they know each other, just until the far shore."),
]

# When the two holiday films were added, and the episodes that are named for the holiday: one a show, so the
# row under the section's large card holds a film and five episodes. "Santa" counts in an episode's name alone.
ADDED = {"The Lantern Maker's Christmas": "2026-09-05 12:00:00", "Christmas on the Night Ferry": "2026-09-06 12:00:00"}
EPISODE_TITLES = {("Tiny Giants", 1, 8): "The Christmas Lighthouse", ("Featherweight", 2, 4): "The Christmas Bake-Off",
                  ("Sandglass", 1, 6): "A Caravan Christmas", ("Pine Hollow", 1, 7): "Christmas in the Hollow",
                  ("The Night Desk", 1, 5): "Secret Santa"}

# The four painted films: folder, font for the logo, score.
PAINTED_FILMS = [
    ("Signal at the Edge (2026)", "condensed", 8.2),
    ("The Velvet Switch (2025)", "didot", 7.9),
    ("Where the Pines Remember (2025)", "baskerville", 8.0),
    ("Milo & the Lantern Sea (2026)", "rounded", 7.7),
]

# title, year, scene, palette, font, genres, rating, minutes, score, seasons, plot
SHOWS = [
    ("Harbor Lights", 2023, "sea", "dusk", "didot", "Drama,Mystery", "TV-14", 52, 8.4, 2, "A harbourmaster's family keeps a failing port alive, and keeps its oldest secret from the insurers."),
    ("The Night Desk", 2024, "city", "night", "condensed", "Drama,Thriller", "TV-MA", 48, 8.1, 1, "The overnight staff of a city newspaper chase one story a night, in the last year the paper prints."),
    ("Featherweight", 2022, "fields", "noon", "rounded", "Comedy,Family", "TV-PG", 26, 7.6, 2, "A retired boxer opens a bakery next to her old gym, and cannot stop coaching the customers."),
    ("Outpost Nine", 2025, "space", "violet", "futura-light", "Science Fiction,Adventure", "TV-14", 44, 8.6, 1, "The smallest relay station in the system becomes the only one still answering."),
    ("Pine Hollow", 2021, "forest", "moss", "baskerville", "Mystery,Drama", "TV-14", 55, 7.9, 1, "A park ranger returns to the valley she grew up in to find the trails no longer go where they did."),
    ("Sandglass", 2024, "dunes", "sand", "bodoni", "Adventure,Fantasy,Family", "TV-PG", 42, 7.7, 1, "A caravan guide who can read tomorrow's dunes takes one last convoy across a desert that is waking up."),
    ("Cold Front", 2023, "snow", "storm", "avenir", "Crime,Drama", "TV-MA", 58, 8.2, 1, "A weather forecaster in a northern town realises the storms are covering for someone."),
    ("Tiny Giants", 2022, "island", "teal", "rounded", "Family,Animation", "TV-Y7", 22, 7.4, 1, "Four tide-pool friends run the smallest lighthouse in the world."),
]

EPISODES = ["Pilot", "The Long Tide", "Dead Reckoning", "Small Craft Warning", "What the Night Keeps", "Slack Water", "The Second Bell",
            "Paper Trail", "Low Visibility", "Signal Fires", "A Fair Wind", "Borrowed Time", "The Far Shore", "Undertow", "First Light", "Open Water"]
EPISODE_PLOTS = ["A late arrival forces a decision nobody wanted to make this week.", "An old favour is called in at the worst possible moment.",
                 "What looked like an accident starts to look like a plan.", "Everyone agrees to tell the truth, for exactly one evening.",
                 "A missing page changes what the whole town thinks it knows.", "The quietest person in the room finally says what they saw.",
                 "A long night ends with one more name on the list.", "The plan works. That turns out to be the problem."]
PEOPLE = ["Mara Ellison", "Tobias Renn", "Ines Okafor", "Callum Whitlock", "Priya Vasan", "Jonah Achterberg", "Lucía Benavides", "Emeka Solberg",
          "Hana Morikawa", "Declan Ferreira", "Saoirse Lindqvist", "Theo Marchetti", "Amara Kowalczyk", "Rafael Dunmore", "Yuki Brennan", "Odette Varga"]
ROLES = ["Wren", "Captain Arlo", "June", "The Stranger", "Marlow", "Dr. Vale", "Pilot", "Tess", "Old Finn", "Nadia"]


def nfo_people(rng):
    cast = rng.sample(PEOPLE, 7)
    out = "".join(f"  <actor><name>{escape(n)}</name><role>{rng.choice(ROLES)}</role><type>Actor</type></actor>\n" for n in cast[:5])
    return out + f"  <director>{escape(cast[5])}</director>\n  <credits>{escape(cast[6])}</credits>\n"


def nfo(tag, title, year, plot, genres, rating, minutes, score, rng, added, extra=""):
    genre_lines = "".join(f"  <genre>{g}</genre>\n" for g in genres.split(","))
    return (f"<?xml version='1.0' encoding='utf-8'?>\n<{tag}>\n  <title>{escape(title)}</title>\n  <year>{year}</year>\n"
            f"  <premiered>{year}-{rng.randint(1, 12):02d}-{rng.randint(1, 28):02d}</premiered>\n  <plot>{escape(plot)}</plot>\n"
            f"  <mpaa>{rating}</mpaa>\n  <runtime>{minutes}</runtime>\n  <rating>{score}</rating>\n  <dateadded>{added}</dateadded>\n"
            f"{genre_lines}{extra}{nfo_people(rng)}  <lockdata>true</lockdata>\n</{tag}>\n")


def clip(picture, out, minutes, sound):
    """A video of one still picture, as long as the title says it is.

    64 seconds are encoded once and then repeated without encoding again, which takes a second
    and a few megabytes where encoding two hours took minutes and 400 MB (the grain in the
    picture makes every key frame large). 64 s is a whole number of audio frames, so the
    repeats join cleanly. sound is "full" (Dolby Digital Plus 5.1 in English and a second track
    in Spanish, for a title a picture is taken of while it plays), "plain" (one stereo track) or None.
    """
    if out.exists():
        return
    full = sound == "full"
    size, fps, gop = ((1920, 1080), 4, 16) if full else ((1280, 720), 1, 64)
    still, base = out.with_suffix(".still.png"), out.with_suffix(".base.mp4")
    Image.open(picture).convert("RGB").resize(size, Image.LANCZOS).filter(ImageFilter.GaussianBlur(0.7)).save(still)
    cmd = ["ffmpeg", "-v", "error", "-y", "-loop", "1", "-framerate", str(fps), "-i", str(still)]
    maps, audio = ["-map", "0:v"], ["-an"]
    if full:
        cmd += ["-f", "lavfi", "-i", "anullsrc=r=48000:cl=5.1", "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo"]
        maps += ["-map", "1:a", "-map", "2:a"]
        audio = ["-c:a:0", "eac3", "-b:a:0", "96k", "-metadata:s:a:0", "language=eng", "-metadata:s:a:0", "title=English",
                 "-c:a:1", "aac", "-b:a:1", "32k", "-metadata:s:a:1", "language=spa", "-metadata:s:a:1", "title=Spanish"]
    elif sound == "plain":
        cmd += ["-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo"]
        maps += ["-map", "1:a"]
        audio = ["-c:a:0", "aac", "-b:a:0", "32k", "-metadata:s:a:0", "language=eng"]
    subprocess.run(cmd + maps + ["-t", "64", "-r", str(fps), "-g", str(gop * fps), "-keyint_min", str(gop * fps), "-sc_threshold", "0",
                                 "-c:v", "libx264", "-tune", "stillimage", "-preset", "veryfast", "-crf", "28" if full else "34",
                                 "-pix_fmt", "yuv420p", *audio, str(base)], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-stream_loop", str(minutes * 60 // 64), "-i", str(base), "-map", "0", "-c", "copy",
                    "-t", str(minutes * 60), "-movflags", "+faststart", str(out)], check=True)
    still.unlink()
    base.unlink()


def srt(path, language, minutes):
    lines = {"en": ["I thought you'd gone back.", "Not without telling you.", "Then tell me now.", "It was never about the map.", "Listen. Do you hear that?"],
             "es": ["Pensé que habías vuelto.", "No sin decírtelo.", "Entonces dímelo ahora.", "Nunca se trató del mapa.", "Escucha. ¿Oyes eso?"]}[language]
    out, n = [], 1
    for start in range(4, minutes * 60 - 8, 9):
        stamp = lambda s: f"{s // 3600:02d}:{s % 3600 // 60:02d}:{s % 60:02d},000"
        out.append(f"{n}\n{stamp(start)} --> {stamp(start + 7)}\n{lines[n % len(lines)]}\n")
        n += 1
    path.write_text("\n".join(out))


def main(root):
    root = pathlib.Path(root)
    jobs = []
    for i, (title, year, kind, pal, fnt, genres, rating, minutes, score, tagline, plot) in enumerate(FILMS):
        d = root / "movies" / f"{title.replace(':', ' -')} ({year})"
        d.mkdir(parents=True, exist_ok=True)
        rng = random.Random(title)
        if not (d / "logo.png").exists():
            art.poster(title, tagline, fnt, kind, pal, i + 3).save(d / "poster.png")
            art.scene(kind, pal, i + 3, 1920, 1080).save(d / "fanart.png")
            art.logo(title, fnt).save(d / "logo.png")
        (d / "movie.nfo").write_text(nfo("movie", title, year, plot, genres, rating, minutes, score, rng,
                                         ADDED.get(title, f"2026-{9 + i // 10:02d}-{1 + i * 2 % 27:02d} 12:00:00"), f"  <tagline>{escape(tagline)}</tagline>\n"))
        jobs.append((d / "fanart.png", d / f"{d.name}.mp4", minutes, "full" if title.startswith("Quiet") else None))
    for j, (folder, fnt, score) in enumerate(PAINTED_FILMS):
        src, d = PAINTED / folder, root / "movies" / folder
        d.mkdir(parents=True, exist_ok=True)
        for name in ("poster.png", "fanart.png"):
            shutil.copy(src / name, d / name)
        title = folder.rsplit(" (", 1)[0]
        art.logo(title, fnt).save(d / "logo.png")
        text = (src / "movie.nfo").read_text()
        minutes = int(text.split("<runtime>")[1].split("<")[0])
        extra = f"  <rating>{score}</rating>\n  <dateadded>2026-11-{9 + j:02d} 12:00:00</dateadded>\n" + nfo_people(random.Random(title))
        (d / "movie.nfo").write_text(text.replace("</movie>", extra + "</movie>").replace("<tag>Remedia Demo — Fictional</tag>\n", ""))
        jobs.append((d / "fanart.png", d / f"{folder}.mp4", minutes, "full"))
        for language in ("en", "es"):
            srt(d / f"{folder}.{language}.srt", language, minutes)
    for i, (title, year, kind, pal, fnt, genres, rating, minutes, score, seasons, plot) in enumerate(SHOWS):
        d = root / "shows" / f"{title} ({year})"
        d.mkdir(parents=True, exist_ok=True)
        rng = random.Random(title)
        if not (d / "logo.png").exists():
            art.poster(title, "a made-up series", fnt, kind, pal, i + 40).save(d / "poster.png")
            art.scene(kind, pal, i + 40, 1920, 1080).save(d / "fanart.png")
            art.logo(title, fnt).save(d / "logo.png")
        (d / "tvshow.nfo").write_text(nfo("tvshow", title, year, plot, genres, rating, minutes, score, rng, f"2026-10-{3 + i * 3:02d} 12:00:00"))
        names = rng.sample(EPISODES, len(EPISODES))
        for s in range(1, seasons + 1):
            sd = d / f"Season {s:02d}"
            sd.mkdir(exist_ok=True)
            if not (d / f"season{s:02d}-poster.png").exists():
                art.poster(title, f"season {s}", fnt, kind, pal, i + 40 + s * 7).save(d / f"season{s:02d}-poster.png")
            for e in range(1, 9):
                stem = f"{title} S{s:02d}E{e:02d}"
                if not (sd / f"{stem}-thumb.png").exists():
                    art.scene(kind, pal, i * 100 + s * 10 + e, 1280, 720, light_x=0.2 + 0.08 * e, horizon=0.5 + 0.03 * (e % 4)).save(sd / f"{stem}-thumb.png")
                (sd / f"{stem}.nfo").write_text(
                    f"<?xml version='1.0' encoding='utf-8'?>\n<episodedetails>\n  <title>{EPISODE_TITLES.get((title, s, e), names[(s * 8 + e) % len(names)])}</title>\n  <season>{s}</season>\n"
                    f"  <episode>{e}</episode>\n  <plot>{EPISODE_PLOTS[(i + e) % len(EPISODE_PLOTS)]}</plot>\n  <aired>{year + s - 1}-03-{e * 3:02d}</aired>\n"
                    f"  <runtime>{minutes}</runtime>\n  <dateadded>2026-11-{1 + (i + e) % 12:02d} 12:00:00</dateadded>\n</episodedetails>\n")
                jobs.append((sd / f"{stem}-thumb.png", sd / f"{stem}.mp4", minutes, "plain" if title == "Harbor Lights" else None))
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        list(pool.map(lambda j: clip(*j), jobs))
    films, episodes = len(FILMS) + len(PAINTED_FILMS), sum(s[9] for s in SHOWS) * 8
    print(f"{films} films, {len(SHOWS)} shows, {episodes} episodes in {root}")


if __name__ == "__main__":
    main(sys.argv[1])
