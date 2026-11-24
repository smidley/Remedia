#!/usr/bin/env python3
"""Lists what each video file on the Jellyfin server is made of, to pick titles for playback tests.

    Scripts/media-formats.py             one line per video file
    Scripts/media-formats.py --formats   each format found, how many files have it, and a few to try
    Scripts/media-formats.py --sheet     the titles to try for a playback test, and what each should show
    Scripts/media-formats.py --trickplay how many films and episodes have trickplay pictures, by library: counts only
    Scripts/media-formats.py --collections how many collections the server holds twice, by library: counts only
    Scripts/media-formats.py --check     checks the script against a made-up answer; asks no server

It reads the server's address and an API key from the Keychain, as Scripts/fetch-log.sh does
(the commands that store them are at the top of that script), and prints neither. It only reads:
every request is a GET of `Items` for item metadata. It asks for no stream, no download, no
picture and no playback information, and it changes nothing on the server.

What it prints names the titles in the library, so keep its output out of the repository:
`build/` is ignored by git.

A line reads:

    title | minutes, size, bitrate | container | video | range | audio tracks | subtitle tracks

The range is as Jellyfin names it (VideoRange/VideoRangeType), then for Dolby Vision the profile,
the level, the base layer's compatibility id and whether an enhancement layer is present. The
audio track that plays by default is marked with a star.
"""
import itertools
import json
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request

PAGE = 200
QUERY = {
    "Recursive": "true",
    "IncludeItemTypes": "Movie,Episode,Video,MusicVideo",
    "Fields": "MediaSources",
    "EnableUserData": "false",
    "EnableImages": "false",
    "SortBy": "SeriesSortName,SortName",
}


def fail(message):
    sys.exit(f"media-formats: {message}")


def keychain(name):
    found = subprocess.run(["security", "find-generic-password", "-a", "remedia", "-s", name, "-w"],
                           capture_output=True, text=True)
    if found.returncode != 0 or not found.stdout.strip():
        fail(f"nothing is stored as {name} in the Keychain. The commands are at the top of Scripts/fetch-log.sh.")
    return found.stdout.strip()


class StayHere(urllib.request.HTTPRedirectHandler):
    """The key goes to the stored address only: a redirect is an answer, never followed."""

    def redirect_request(self, *args, **kwargs):
        return None


def pages(asked=QUERY):
    """Every item, a page at a time. No error text is printed: it can hold the address."""
    server, key = keychain("remedia-jellyfin-url").rstrip("/"), keychain("remedia-jellyfin-key")
    ask = urllib.request.build_opener(StayHere)
    start = 0
    while True:
        query = urllib.parse.urlencode({**asked, "StartIndex": start, "Limit": PAGE})
        request = urllib.request.Request(f"{server}/Items?{query}", method="GET",
                                         headers={"Authorization": f'MediaBrowser Token="{key}"'})
        try:
            with ask.open(request, timeout=120) as answer:
                body = json.load(answer)
        except urllib.error.HTTPError as error:
            fail(f"the server answered HTTP {error.code}." + (
                " It refused the API key." if error.code in (401, 403) else
                " It sends the request to another address, which this script does not follow." if 300 <= error.code < 400 else ""))
        except Exception:
            fail("the server did not answer, or its answer was not what Jellyfin sends.")
        items = body.get("Items") or []
        yield from items
        start += len(items)
        if not items or start >= body.get("TotalRecordCount", 0):
            return


# What a file is made of

def title(item):
    if item.get("Type") == "Episode":
        number = "S%02dE%02d" % (item.get("ParentIndexNumber") or 0, item.get("IndexNumber") or 0)
        return f'{item.get("SeriesName") or "?"} {number} {item.get("Name") or ""}'.strip()
    year = item.get("ProductionYear")
    return (item.get("Name") or "?") + (f" ({year})" if year else "")


def video(stream):
    """(what it is, its tags)"""
    codec = (stream.get("Codec") or "?").lower()
    depth = stream.get("BitDepth")
    rate = stream.get("RealFrameRate") or stream.get("AverageFrameRate")
    scan = "i" if stream.get("IsInterlaced") else "p"
    parts = [codec, stream.get("Profile"), f"{depth}-bit" if depth else None,
             f'{stream.get("Width")}x{stream.get("Height")}{scan}', f"{rate:.3f} fps" if rate else None]
    # One tag for the codec: the plain one, or the form that is played another way.
    if stream.get("IsInterlaced"):
        tags = [f"video {codec} interlaced"]
    elif depth and (depth > 10 or (depth > 8 and codec == "h264")):
        tags = [f"video {codec} {depth}-bit"]
    else:
        tags = ["video " + codec]
    if (stream.get("Height") or 0) > 1100 or (stream.get("Width") or 0) > 2000:
        tags.append("video 4K")
    if rate and rate > 49 and not stream.get("IsInterlaced"):
        tags.append("video 50 or 60 fps")
    return " ".join(p for p in parts if p), tags


def plays_as_81(stream):
    """Whether a Dolby Vision record the server calls invalid is the one the engine plays as 8.1: HEVC
    profile 8 with base layer kind 6 ("P8.6", `classifyDVVariant` in its CodecRoutePolicy.swift).
    Remedia says DV for it (`JellyfinMediaMapper.videoTrack`); any other keeps its base layer's range."""
    return (stream.get("VideoRangeType") == "DOVIInvalid" and (stream.get("Codec") or "").lower() == "hevc"
            and (stream.get("DvProfile"), stream.get("DvBlSignalCompatibilityId")) == (8, 6))


def video_range(stream):
    """(as Jellyfin names it, its tag)"""
    kind = stream.get("VideoRangeType") or "?"
    said = f'{stream.get("VideoRange") or "?"}/{kind}'
    profile = stream.get("DvProfile")
    if profile is None:
        return said, "range " + {"HDR10Plus": "HDR10+"}.get(kind, kind)
    compat = stream.get("DvBlSignalCompatibilityId")
    layer = stream.get("ElPresentFlag")
    said += f' DV p{profile} level {stream.get("DvLevel")} compat {compat} el {"yes" if layer else "no"}'
    if stream.get("Hdr10PlusPresentFlag") or kind.endswith("HDR10Plus"):
        said += " +HDR10+"
    tag = f"range Dolby Vision {profile}"
    if profile in (8, 10) and compat is not None:
        tag += f".{compat}"
    if profile == 7:
        tag += " (FEL or MEL: the server does not say)"
    if (stream.get("Codec") or "").lower() == "av1":
        tag = "range Dolby Vision in AV1"
    if kind == "DOVIInvalid":
        tag = "range Dolby Vision the server calls invalid"
        if plays_as_81(stream):
            tag = "range Dolby Vision 8.6, which the server calls invalid"
    return said, tag


def audio(stream):
    """(what it is, its tag)"""
    codec = (stream.get("Codec") or "?").lower()
    profile = stream.get("Profile") or ""
    channels = stream.get("Channels") or 0
    layout = stream.get("ChannelLayout")
    spatial = stream.get("AudioSpatialFormat") or "None"
    atmos = spatial == "DolbyAtmos" or "atmos" in profile.lower()
    if codec == "aac":
        tag = "AAC stereo" if channels <= 2 else "AAC multichannel"
        if channels > 2 and not layout:
            tag += ", no layout (the kind Apple's player refuses)"
        if "HE" in profile:
            tag = "HE-" + tag
    elif codec == "ac3":
        tag = "AC-3"
    elif codec == "eac3":
        tag = "E-AC-3 Atmos" if atmos else "E-AC-3"
    elif codec in ("truehd", "mlp"):
        tag = "TrueHD Atmos" if atmos else "TrueHD"
    elif codec in ("dts", "dca"):
        if spatial == "DTSX" or "DTS:X" in profile:
            tag = "DTS:X"
        elif "MA" in profile:
            tag = "DTS-HD MA"
        elif "HRA" in profile or "HD" in profile:
            tag = "DTS-HD HRA"
        else:
            tag = "DTS"
    elif codec.startswith("pcm"):
        tag = "PCM"
    else:
        tag = {"flac": "FLAC", "opus": "Opus", "mp3": "MP3", "mp2": "MP2", "vorbis": "Vorbis",
               "alac": "ALAC"}.get(codec, codec)
    parts = [codec, profile or None, f"{channels}ch", layout or "no layout",
             None if spatial == "None" else spatial, stream.get("Language")]
    return " ".join(p for p in parts if p), "audio " + tag


SUBTITLES = {"subrip": "SRT", "srt": "SRT", "ass": "ASS", "ssa": "ASS", "webvtt": "WebVTT", "vtt": "WebVTT",
             "mov_text": "mov_text", "pgssub": "PGS", "hdmv_pgs_subtitle": "PGS", "dvdsub": "VobSub",
             "dvd_subtitle": "VobSub", "vobsub": "VobSub", "dvbsub": "DVB", "dvb_subtitle": "DVB",
             "eia_608": "CEA-608", "cc_dec": "CEA-608"}


def subtitle(stream):
    codec = (stream.get("Codec") or "?").lower()
    kind = SUBTITLES.get(codec, codec)
    return kind + (" beside the file" if stream.get("IsExternal") else "")


def badges(picture, default, sounds, texts):
    """The badges Remedia shows under the title on its page, by the app's own rules
    (`MediaSource.detailBadges`, `JellyfinMediaMapper`): made from this same metadata, never
    from what plays. The Atmos badge follows the file's default sound track."""
    height = picture.get("Height") or 0
    shown = ["4K"] if height >= 1600 else ["HD"] if height >= 620 else []
    kind = picture.get("VideoRangeType") or ""
    transfer = picture.get("ColorTransfer")
    if kind == "DOVIInvalid" and not plays_as_81(picture):
        shown += ["HDR"] if transfer == "smpte2084" else ["HLG"] if transfer == "arib-std-b67" else []
    elif kind.startswith("DOVI"):
        shown += ["DV", "HDR10+"] if kind.endswith("HDR10Plus") else ["DV"]
    else:
        shown += {"HDR10": ["HDR"], "HDR10Plus": ["HDR10+"], "HLG": ["HLG"]}.get(kind, [])
    if default and default.get("AudioSpatialFormat") == "DolbyAtmos":
        shown.append("Atmos")
    if any((s.get("Codec") or "").lower() in ("eia_608", "eia_708") for s in texts):
        shown.append("CC")
    if any(s.get("IsHearingImpaired") for s in texts):
        shown.append("SDH")
    if any("descri" in (s.get("Title") or s.get("DisplayTitle") or "").lower() for s in sounds):
        shown.append("AD")
    return shown


def files(item):
    """One record per file of the item: its line, its tags, and what a pick is ranked by."""
    sources = item.get("MediaSources") or []
    for source in sources:
        streams = source.get("MediaStreams") or []
        pictures = [s for s in streams if s.get("Type") == "Video"]
        if not pictures:
            continue
        sounds = [s for s in streams if s.get("Type") == "Audio" and not s.get("IsExternal")]
        texts = [s for s in streams if s.get("Type") == "Subtitle"]
        name = title(item)
        if len(sources) > 1:
            name += f' [version: {source.get("Name") or "?"}]'
        minutes = round((source.get("RunTimeTicks") or item.get("RunTimeTicks") or 0) / 600_000_000)
        size = (source.get("Size") or 0) / 1e9
        bitrate = (source.get("Bitrate") or 0) / 1e6
        container = (source.get("Container") or "?").lower()
        shape = source.get("VideoType") or "VideoFile"

        picture, tags = video(pictures[0])
        said_range, range_tag = video_range(pictures[0])
        tags += [range_tag, "container " + container]
        if shape != "VideoFile":
            tags.append("a disc, not a file: " + shape)
        if source.get("Video3DFormat"):
            tags.append("3D " + source["Video3DFormat"])

        chosen = source.get("DefaultAudioStreamIndex")
        default = next((s for s in sounds if s.get("Index") == chosen), sounds[0] if sounds else None)
        heard, leading, wide = [], set(), {}
        for sound in sounds:
            what, tag = audio(sound)
            heard.append(("*" if sound is default else "") + what)
            tags.append(tag)
            wide.setdefault(tag, sound.get("Channels") or 0)
            if sound is default:
                leading.add(tag)
                wide[tag] = sound.get("Channels") or 0
        kinds = [subtitle(s) for s in texts]
        tags += ["subtitles " + kind for kind in kinds]
        counted = ", ".join(f"{kind} x{kinds.count(kind)}" if kinds.count(kind) > 1 else kind
                            for kind in dict.fromkeys(kinds))
        made = [f"{minutes} min, {size:.1f} GB, {bitrate:.1f} Mbps", container, picture,
                said_range, "; ".join(heard) or "no sound", counted or "no subtitles"]
        spoken = {s.get("Language") for s in sounds if s.get("Language")}
        yield {"line": " | ".join([name] + made), "name": name, "made": " | ".join(made[1:]),
               "group": item.get("SeriesName") or item.get("Name") or "?", "film": item.get("Type") == "Movie",
               "mixed": len(spoken) > 1, "wide": wide,
               "tags": list(dict.fromkeys(tags)), "leading": leading, "minutes": minutes, "versions": len(sources),
               "badges": badges(pictures[0], default, sounds, texts), "channels": (default or {}).get("Channels") or 0,
               "width": pictures[0].get("Width") or 0, "height": pictures[0].get("Height") or 0}


def formats(records, shown=4):
    """For each format: how many files have it, then the ones to try first. A title where the
    format is the sound that plays by default comes first, then one file per title, then the shortest."""
    by_tag = {}
    for record in records:
        for tag in record["tags"]:
            by_tag.setdefault(tag, []).append(record)
    lines = []
    for tag in sorted(by_tag):
        found = by_tag[tag]
        found.sort(key=lambda r: (tag.startswith("audio ") and tag not in r["leading"], r["versions"] > 1,
                                  r["minutes"] < 3, r["minutes"]))
        lines.append(f"{tag}: {len(found)}")
        lines += ["    " + record["line"] for record in found[:shown]]
    return lines


# The sheet: the titles to try, and what each should show

COPIED = "Audio Bridge: Stream-copy (…); Audio Delivery: Stream copy"
REMADE = "Audio Bridge: … → FLAC bridge; Audio Delivery: Bridged"
SOFTWARE = "Backend: a name ending in (SW)"
DECODED = "Audio Bridge: libavcodec … → CoreAudio; Audio Delivery: Decoded"
HARDWARE = "Backend: VideoToolbox, with (HW)"
PROGRESSIVE = "where the pictures are whole after all, the engine can hand them to Apple's decoder: Backend then says (HW)"
DOLBY = "Dolby Vision: Profile %s; Playing As: Dolby Vision"
# Where a free file of a format is. Jellyfin's test videos were read on 2026-11-12: SDR in H.264,
# HEVC and AV1, HDR10 in HEVC and AV1, Dolby Vision 5, 8.1 and 8.4. Kodi's list of sample clips
# could not be opened from here; a search's copy of it named the formats it stands by below.
TESTS = "repo.jellyfin.org/test-videos (CC BY-SA 4.0)"
KODI = "kodi.wiki/view/Samples"

# (tag, what it is called, what the player's Details should say, what the TV or the receiver
#  should show, what on screen is known to say something else, where a free file is)
WANTED = [
    ("range SDR", "SDR", "no HDR row and no Dolby Vision row", "the TV stays in SDR", "", TESTS),
    ("range HDR10", "HDR10", "HDR: HDR10", "the TV shows HDR", "", TESTS),
    ("range HDR10+", "HDR10+", "HDR: HDR10", "the TV shows HDR10+ if it has HDR10+, else HDR",
     "Details cannot say HDR10+; the badge can", KODI),
    ("range HLG", "HLG", "HDR: HDR10", "the TV shows HLG or HDR", "Details says HDR10 for an HLG title", ""),
    ("range Dolby Vision 5", "Dolby Vision 5", DOLBY % 5, "the TV shows Dolby Vision", "", TESTS),
    ("range Dolby Vision 7 (FEL or MEL: the server does not say)", "Dolby Vision 7 (UHD discs)",
     "Dolby Vision: Profile 7; Enhancement Layer: Full (FEL) or Minimal (MEL), a moment after the start; "
     "Playing As: Profile 8.1 (converted)", "the TV shows Dolby Vision",
     "with a full layer (FEL) its brightness is folded in and its fine detail and grain are left out", KODI),
    ("range Dolby Vision 8.1", "Dolby Vision 8.1", DOLBY % 8, "the TV shows Dolby Vision", "", TESTS),
    ("range Dolby Vision 8.4", "Dolby Vision 8.4 (iPhone video)", DOLBY % 8, "the TV shows Dolby Vision", "", TESTS),
    ("range Dolby Vision 8.2", "Dolby Vision 8.2", "Dolby Vision: Profile 8; Playing As: SDR", "the TV stays in SDR",
     "the DV badge: this kind has an SDR base layer, and that is all an Apple TV can show of it", ""),
    ("range Dolby Vision in AV1", "Dolby Vision in AV1", "Dolby Vision: the profile the server reads; Playing As: Dolby Vision",
     "the TV shows Dolby Vision", "", ""),
    ("range Dolby Vision 8.6, which the server calls invalid", "Dolby Vision 8.6, which the server calls invalid",
     DOLBY % 8, "the TV shows Dolby Vision",
     "a build made before 2026-11-13 says HDR in the badge and HDR10 in Details: the server calls the file's record "
     "(profile 8, base layer kind 6) out of rule, and the engine plays it as 8.1", ""),
    ("range Dolby Vision the server calls invalid", "Dolby Vision the server calls invalid, of another kind",
     "no Dolby Vision row; an HDR row only where the base layer is HDR10 or HLG",
     "say what the TV shows: Dolby Vision, HDR, HLG or SDR",
     "the server finds the file's Dolby Vision record out of rule, so the badge is the base layer's; what the engine "
     "makes of the record is not known", ""),
    ("video h264", "H.264", HARDWARE, "", "", TESTS),
    ("video hevc", "HEVC", HARDWARE, "", "", TESTS),
    ("video av1", "AV1", SOFTWARE + ", or (HW) on an Apple TV with an AV1 chip", "",
     "an Apple TV 4K up to the third generation has no AV1 chip (the engine's notes): the engine decodes the picture "
     "itself there, and at 4K it can stutter", TESTS),
    ("video vp9", "VP9", SOFTWARE, "", "", ""),
    ("video mpeg2video", "MPEG-2 (DVD, broadcast)", SOFTWARE, "", "", ""),
    ("video vc1", "VC-1 (some Blu-rays)", SOFTWARE, "", "", ""),
    ("video mpeg4", "MPEG-4 part 2 (DivX, Xvid)", SOFTWARE, "", "", ""),
    ("video h264 10-bit", "H.264 in 10 bits (anime)", SOFTWARE, "", "", ""),
    ("video h264 interlaced", "H.264 the server calls interlaced", SOFTWARE, "no combing on movement", PROGRESSIVE, ""),
    ("video hevc interlaced", "HEVC the server calls interlaced", SOFTWARE, "no combing on movement", PROGRESSIVE, ""),
    ("video mpeg2video interlaced", "interlaced MPEG-2", SOFTWARE, "no combing on movement", "", ""),
    ("video vc1 interlaced", "interlaced VC-1", SOFTWARE, "no combing on movement", "", ""),
    ("video rawvideo", "AVI video the server cannot name", "", "say whether it plays at all",
     "the server names no codec for it; the engine reads the file itself", ""),
    ("video 50 or 60 fps", "50 or 60 frames a second", "", "smooth movement; the TV at 50 or 60 Hz", "", ""),
    ("audio AAC stereo", "AAC stereo", COPIED, "", "", ""),
    ("audio AAC multichannel", "AAC 5.1 or 7.1", COPIED, "", "", ""),
    ("audio HE-AAC stereo", "HE-AAC stereo", COPIED, "", "", ""),
    ("audio HE-AAC multichannel", "HE-AAC 5.1", COPIED, "", "", ""),
    ("audio AAC multichannel, no layout (the kind Apple's player refuses)", "AAC 5.1 that Apple's player refuses",
     "after a start that fails unseen (about three seconds), Audio Bridge: AAC → FLAC bridge (shaped); Audio Delivery: Bridged",
     "", "AUDIO Mode still reads Direct Play", ""),
    ("audio AC-3", "Dolby Digital (AC-3)", COPIED, "", "", ""),
    ("audio E-AC-3", "Dolby Digital Plus (E-AC-3)", COPIED, "", "", ""),
    ("audio E-AC-3 Atmos", "Dolby Digital Plus with Atmos", "Audio Bridge: Stream-copy (EAC3+JOC Atmos); Audio Delivery: Stream copy",
     "", "", KODI),
    ("audio TrueHD", "Dolby TrueHD", REMADE, "", "", ""),
    ("audio TrueHD Atmos", "Dolby TrueHD with Atmos", REMADE, "",
     "the Atmos badge and the words TrueHD 7.1 Atmos: this build plays the 7.1 without Atmos", KODI),
    ("audio DTS", "DTS", REMADE, "", "", ""),
    ("audio DTS-HD HRA", "DTS-HD High Resolution", REMADE, "", "", KODI),
    ("audio DTS-HD MA", "DTS-HD Master Audio", REMADE, "", "", KODI),
    ("audio DTS:X", "DTS:X", REMADE, "", "no DTS:X badge anywhere, and the height speakers stay silent", KODI),
    ("audio FLAC", "FLAC", COPIED, "", "", ""),
    ("audio ALAC", "ALAC", COPIED, "", "", ""),
    ("audio Opus", "Opus", REMADE, "", "", ""),
    ("audio Vorbis", "Vorbis", REMADE, "", "", ""),
    ("audio MP3", "MP3", REMADE, "", "", ""),
    ("audio MP2", "MP2", REMADE, "", "", ""),
    ("audio PCM", "PCM", REMADE, "", "", ""),
    ("subtitles SRT", "SRT subtitles", "", "", "", ""),
    ("subtitles SRT beside the file", "SRT subtitles in a file beside the film", "", "", "", ""),
    ("subtitles ASS", "ASS subtitles (styled, anime)", "", "styled and placed as the file sets them", "", ""),
    ("subtitles ASS beside the file", "ASS subtitles in a file beside the film", "", "", "", ""),
    ("subtitles WebVTT", "WebVTT subtitles", "", "", "", ""),
    ("subtitles mov_text", "MP4's own subtitles", "", "", "", ""),
    ("subtitles PGS", "PGS subtitles (Blu-ray pictures)", "", "", "", ""),
    ("subtitles VobSub", "VobSub subtitles (DVD pictures)", "", "", "", ""),
    ("subtitles DVB", "DVB subtitles (broadcast pictures)", "", "", "", ""),
    ("subtitles PGS beside the file", "PGS subtitles in a file beside the film", "", "",
     "not listed in the player: picture subtitles beside a file are left out", ""),
    ("subtitles CEA-608", "closed captions (CEA-608)", "", "", "", ""),
    ("container mkv", "an MKV file", "", "", "", ""),
    ("container mp4", "an MP4 file", "", "", "", ""),
    ("container avi", "an AVI file", "", "", "", ""),
    ("container ts", "an MPEG-TS file", "", "", "", ""),
]

# The server cannot say which enhancement layer a Profile 7 file has, and the two play differently.
SEVEN, SEVENS = "range Dolby Vision 7 (FEL or MEL: the server does not say)", 3


def engine_decodes(record):
    """Whether the engine decodes the picture itself, and then the sound too: every codec but H.264
    and HEVC, and those two when interlaced or in a depth Apple's decoder does not take (H.264 in
    10 bits, anything in 12). `video` tags those forms apart."""
    return not {"video h264", "video hevc"} & set(record["tags"])


def receiver(record, sound):
    """What an AV receiver should show for the sound track `sound` (its tag). tvOS sends sound as
    PCM, or as Dolby Atmos for Atmos it was handed whole; it never sends a codec's own bitstream."""
    if not sound:
        return "no sound: the file has none"
    if sound == "audio E-AC-3 Atmos" and not engine_decodes(record):
        return "the receiver shows Dolby Atmos"
    count = record["wide"].get(sound, 0)
    layout = {1: "mono", 2: "stereo", 6: "5.1", 8: "7.1"}.get(count, f"{count} channels")
    said = f"the receiver shows PCM, {layout}" if count > 2 else f"the receiver shows PCM or stereo ({layout})"
    if sound == "audio E-AC-3 Atmos":
        said += ", without Atmos: the engine decodes this picture itself, and then the sound too"
    return said


def cell(text):
    return text.replace("|", "/")


def hindrance(record, tag):
    """Why one play of the file is not a plain try of the format, or "" when it is. A sound is tried
    where it is the track that plays by default, in a file of one language, beside a picture Apple's
    decoder takes: the engine decodes the sound itself when it decodes the picture. A range and a
    frame rate are tried on such a picture too. A kind of subtitles is tried where the file has no other."""
    if tag.startswith("audio "):
        if tag not in record["leading"]:
            return " (not the track that plays by default: choose it in the player's audio menu)"
        if record["mixed"]:
            return " (the file has sound in several languages: see in the player's audio menu that this track plays)"
        return " (beside a picture the engine decodes itself, and then the sound too)" if engine_decodes(record) else ""
    if tag.startswith("subtitles "):
        return " (the file has other kinds of subtitles too)" if sum(t.startswith("subtitles ") for t in record["tags"]) > 1 else ""
    if tag == "video 50 or 60 fps" or (tag.startswith("range ") and tag not in ("range SDR", "range Dolby Vision in AV1")):
        return " (in a picture the engine decodes itself)" if engine_decodes(record) else ""
    return ""


def sheet(records):
    """The titles to try, as Markdown: as few as stand for every format, each with what it should show."""
    wanted = [tag for tag, *_ in WANTED]
    names = {tag: name for tag, name, *_ in WANTED}
    have = {tag: [i for i, r in enumerate(records) if tag in r["tags"]] for tag in wanted}
    cover = [frozenset(tag for tag in r["tags"] if tag in names and not hindrance(r, tag)) for r in records]

    def ease(i):  # one file a title, long enough to look at, and then the shortest
        return (records[i]["versions"] > 1, records[i]["minutes"] < 3, records[i]["minutes"])

    # tried[i] is what title i is there for: (tag, a note on how to get it to play)
    picked, tried, left = [], {}, {tag for tag in wanted if have[tag]}
    while left:
        best = min(range(len(records)), key=lambda i: (-len(cover[i] & left), ease(i)), default=None)
        if best is None or not cover[best] & left:
            break
        picked.append(best)
        tried[best] = [(tag, "") for tag in wanted if tag in cover[best] & left]
        left -= cover[best]
    for tag in [tag for tag in wanted if tag in left]:  # no file is a plain try of it: the nearest one
        sound = tag.startswith("audio ")
        best = min(have[tag], key=lambda i: (sound and tag not in records[i]["leading"], sound and records[i]["mixed"],
                                             i not in picked, ease(i)))
        picked += [best] if best not in picked else []
        tried.setdefault(best, []).append((tag, hindrance(records[best], tag)))
    # More Profile 7 titles, each from another film or show, films first: UHD discs of films are
    # where a full enhancement layer is found.
    groups = {records[i]["group"] for i in picked if SEVEN in cover[i]}
    for i in sorted((i for i in have.get(SEVEN, []) if i not in picked), key=lambda i: (not records[i]["film"], ease(i))):
        if len(groups) >= SEVENS:
            break
        if records[i]["group"] not in groups:
            groups.add(records[i]["group"])
            picked.append(i)
            tried[i] = [(SEVEN, ", once more, to meet both kinds of enhancement layer")]

    # In the table's order: the ranges first, then the picture's codecs, the sounds, the subtitles.
    picked.sort(key=lambda i: min(wanted.index(tag) for tag, _ in tried[i]))

    lines = ["# Titles to try", "",
             f"Made by `Scripts/media-formats.py --sheet` from the server's own account of {len(records)} video files. "
             "It names titles of the library: keep it out of the repository.", "",
             "A star marks the sound track the file names as its default, which is the one that plays unless the "
             "Jellyfin account is set not to play default tracks. Badges are the ones under the title on its page. "
             "Details is the player's Details tab, while the title plays.", "", "## The titles", ""]
    for number, i in enumerate(picked, 1):
        record, mine = records[i], dict(tried[i])
        # The sound the title is played with: the one it is tried for, else its default.
        sound = next((tag for tag in mine if tag.startswith("audio ")), next(iter(record["leading"]), None))
        software = engine_decodes(record)
        details, shows, known = [], [], []
        for tag, name, detail, show, gap, _ in WANTED:
            if tag not in record["tags"] or (tag.startswith("audio ") and tag != sound) \
                    or (tag.startswith("subtitles ") and tag not in mine):
                continue
            if software and tag.startswith("audio "):
                detail = DECODED
            details += [detail] if detail and detail not in details else []
            shows += [show] if show and show not in shows else []
            known += [gap] if gap else []
        if record["width"] >= 3800 and record["height"] < 1600:
            known.append(f'the badge says HD: the picture is {record["width"]} wide and only {record["height"]} high')
        elif record["width"] >= 1900 and 620 <= record["height"] < 800:
            known.append(f'Details under More says 720p: the picture is {record["width"]} wide and only {record["height"]} high')
        shows.append(receiver(record, sound))
        tests = [names[tag] + note + (": turn them on in the player" if tag.startswith("subtitles ") else "")
                 for tag, note in tried[i]]
        lines += [f'### {number}. {record["name"]} ({record["minutes"]} min)',
                  "- Tests: " + "; ".join(tests),
                  "- The file: " + record["made"],
                  "- Badges: " + (" ".join(record["badges"]) or "none"),
                  "- Details: " + ("; ".join(details) or "nothing particular"),
                  "- TV and receiver: " + "; ".join(shows)]
        lines += ["- Known: " + "; ".join(known)] if known else []
        lines.append("")

    lines += ["## By format", "", "| Format | Files | Try | Or |", "|---|---|---|---|"]
    missing = []
    for tag, name, _, _, _, where in WANTED:
        if not have[tag]:
            missing.append(f"- {name}" + (f": a free file is at {where}" if where else ""))
            continue
        tries = [str(n) for n, i in enumerate(picked, 1) if tag in dict(tried[i])]
        spare = sorted((i for i in have[tag] if i not in picked), key=lambda i: (bool(hindrance(records[i], tag)), ease(i)))[:1]
        lines.append(f"| {cell(name)} | {len(have[tag])} | {', '.join(tries)} | "
                     + (cell(records[spare[0]]["name"]) if spare else "") + " |")
    lines += ["", "## Not on the server", ""] + (missing or ["Every format above has a title."])
    others = {}
    for record in records:
        for tag in record["tags"]:
            if tag not in names:
                others[tag] = others.get(tag, 0) + 1
    lines += ["", "## Also on the server, with nothing particular to check", ""]
    lines += [f"- {tag}: {count}" for tag, count in sorted(others.items())] or ["Nothing else."]
    return lines


# Trickplay: the pictures a Jellyfin server cuts ahead of time, which the player shows while scrubbing.
# Counts only. No title is printed, and no picture is asked for: the field says what the server holds.

TRICKPLAY = {"Recursive": "true", "IncludeItemTypes": "Movie,Episode", "Fields": "Trickplay",
             "EnableUserData": "false", "EnableImages": "false"}
USABLE = ("Width", "Height", "TileWidth", "TileHeight", "ThumbnailCount", "Interval")


def trickplay_counted(items):
    """One library's counts: its films and episodes, how many have pictures, and at which widths.
    A width counts where the app could use it (`JFTrickplayInfo.isUsable`), once a title."""
    counted = {"films": 0, "episodes": 0, "with": 0, "widths": {}, "cuts": {}}
    for item in items:
        kind = {"Movie": "films", "Episode": "episodes"}.get(item.get("Type"))
        if not kind:
            continue
        counted[kind] += 1
        cuts = {}
        for widths in (item.get("Trickplay") or {}).values():
            for info in (widths or {}).values():
                if all((info.get(field) or 0) > 0 for field in USABLE):
                    cuts[info["Width"]] = (info["Width"], info["Interval"], info["TileWidth"], info["TileHeight"])
        counted["with"] += bool(cuts)
        for width, cut in cuts.items():
            counted["widths"][width] = counted["widths"].get(width, 0) + 1
            counted["cuts"][cut] = counted["cuts"].get(cut, 0) + 1
    return counted


def trickplay_lines(libraries):
    """What is printed for [(library name, its counts)]: a line a library, their sum, and how the pictures are cut."""
    def line(name, c):
        widths = ", ".join(f"{width}: {c['widths'][width]}" for width in sorted(c["widths"]))
        return f"{name} | {c['films']} | {c['episodes']} | {c['with']} of {c['films'] + c['episodes']} | {widths}".rstrip()

    libraries = [(name, c) for name, c in libraries if c["films"] + c["episodes"]]
    total = {"films": 0, "episodes": 0, "with": 0, "widths": {}, "cuts": {}}
    for _, c in libraries:
        for field in ("films", "episodes", "with"):
            total[field] += c[field]
        for field in ("widths", "cuts"):
            for key, n in c[field].items():
                total[field][key] = total[field].get(key, 0) + n
    lines = ["library | films | episodes | with trickplay pictures | titles at each width"]
    lines += [line(name, c) for name, c in libraries] + [line("all", total)]
    for (width, interval, across, down), n in sorted(total["cuts"].items()):
        lines.append(f"{width} wide, one every {interval / 1000:g} s, {across} x {down} to a sheet: {n}")
    if not total["with"]:
        lines.append("no trickplay pictures: the server has made none for these libraries")
    return lines


def trickplay_read():
    """[(library name, its counts)]. Two kinds of request, both a GET of Items: the server's top folders,
    then each folder's films and episodes with the one field Trickplay."""
    folders = [folder for folder in pages({"EnableUserData": "false", "EnableImages": "false"}) if folder.get("Id")]
    return [(folder.get("Name") or "?", trickplay_counted(pages({**TRICKPLAY, "ParentId": folder["Id"]})))
            for folder in folders]


# Collections: a server can hold one collection twice, as two box sets with the same titles, and the app
# lists such doubles once where it can tell (`RemediaCollectionTwins.single`). This counts them, by library,
# as the app asks for a library's box sets. Counts only: no collection's name is printed.

COLLECTIONS = {"Recursive": "true", "IncludeItemTypes": "BoxSet", "Fields": "ProviderIds",
               "EnableUserData": "false", "EnableImages": "false"}
# A box set's own titles: with no seasons or episodes, a series in it is one title, however the server walks it.
MEMBERS = {"Recursive": "true", "ExcludeItemTypes": "Season,Episode", "Fields": "ProviderIds",
           "EnableUserData": "false", "EnableImages": "false"}
MOST = 1000  # titles read of one box set. A longer answer is taken for some other question's, and dropped.


def named(box):
    """A box set's name as the app compares two: capitals and outer spaces aside."""
    return (box.get("Name") or "").strip().lower()


def tmdb(item):
    return next((str(value) for key, value in (item.get("ProviderIds") or {}).items() if key.lower() == "tmdb" and value), "")


def same_title(item):
    """What makes two of the server's items one title: a kind and a TMDB id, else the server's own id."""
    return (item.get("Type"), tmdb(item)) if tmdb(item) else item.get("Id")


def collections_counted(boxes, members):
    """One library's counts. `members` is {box set id: its titles, or None where they were cut short}.
    `doubles` is the tiles too many: box sets that hold the same titles as another. A rule lists box sets as
    one when they hold as many titles and share a name (`name`, the app's rule), or a name or a TMDB id
    (`either`): for each, (the doubles it takes away, the box sets it joins though their titles differ).
    `apart` is the box sets that share a name with another but not its size."""
    held = {box["Id"]: frozenset(members.get(box["Id"]) or [("like no other", box["Id"])]) for box in boxes}
    sizes = {box["Id"]: len(members.get(box["Id"]) or ()) for box in boxes}

    def fewer(*keys):
        parent = {box["Id"]: box["Id"] for box in boxes}

        def root(i):
            while parent[i] != i:
                i = parent[i]
            return i
        for key in keys:
            first = {}
            for box in boxes:
                if key(box):
                    parent[root(box["Id"])] = root(first.setdefault((key(box), sizes[box["Id"]]), box["Id"]))
        joined = {}
        for box in boxes:
            joined.setdefault(root(box["Id"]), []).append(held[box["Id"]])
        return (sum(len(group) - len(set(group)) for group in joined.values()),
                sum(len(set(group)) - 1 for group in joined.values()))

    names = {}
    for box in boxes:
        if named(box):
            names.setdefault(named(box), []).append(sizes[box["Id"]])
    return {"boxes": len(boxes), "doubles": len(boxes) - len(set(held.values())),
            "name": fewer(named), "either": fewer(named, tmdb),
            "apart": sum(found.count(size) == 1 for found in names.values() if len(found) > 1 for size in found),
            "empty": sum(members.get(box["Id"]) is not None and not members[box["Id"]] for box in boxes),
            "cut": sum(members.get(box["Id"]) is None for box in boxes)}


def collections_lines(libraries):
    """What is printed for [(library name, its counts)]: a line for each library that has box sets."""
    lines = ["library | box sets | tiles too many: a box set with the same titles as another"
             " | taken away by one name and as many titles, the app's rule | by one name or one TMDB id"
             " | joined though the titles differ, by the name | by the name or the id | one name, not as many titles"]
    for name, c in libraries:
        if c["boxes"]:
            lines.append(f"{name} | {c['boxes']} | {c['doubles']} | {c['name'][0]} | {c['either'][0]}"
                         f" | {c['name'][1]} | {c['either'][1]} | {c['apart']}")
            lines += [f"  {c[kind]} of its box sets {said}, and count as like no other" for kind, said in
                      (("empty", "list no titles"), ("cut", f"were cut short at {MOST} titles")) if c[kind]]
    return lines if len(lines) > 1 else lines + ["no box sets: the server listed none"]


def collections_read():
    """[(library name, its counts)]. Three kinds of request, each a GET of Items: the server's top folders,
    each folder's box sets as the app asks for them, and each box set's titles."""
    folders = [folder for folder in pages({"EnableUserData": "false", "EnableImages": "false"}) if folder.get("Id")]
    members, libraries = {}, []
    for folder in folders:
        boxes = [box for box in pages({**COLLECTIONS, "ParentId": folder["Id"]}) if box.get("Id")]
        for box in boxes:
            if box["Id"] not in members:
                titles = list(itertools.islice(pages({**MEMBERS, "ParentId": box["Id"]}), MOST + 1))
                members[box["Id"]] = None if len(titles) > MOST else {same_title(title) for title in titles}
        libraries.append((folder.get("Name") or "?", collections_counted(boxes, members)))
    return libraries


# The check

CHECK = {"Items": [
    {"Type": "Movie", "Name": "A Film", "ProductionYear": 2020, "RunTimeTicks": 72_000_000_000, "MediaSources": [{
        "Container": "mkv", "Size": 50_000_000_000, "Bitrate": 55_000_000, "DefaultAudioStreamIndex": 1,
        "Path": "/never/printed/A Film.mkv",
        "MediaStreams": [
            {"Type": "Video", "Index": 0, "Codec": "hevc", "Profile": "Main 10", "BitDepth": 10, "Width": 3840,
             "Height": 2160, "RealFrameRate": 23.976, "VideoRange": "HDR", "VideoRangeType": "DOVIWithHDR10",
             "DvProfile": 7, "DvLevel": 6, "DvBlSignalCompatibilityId": 6, "ElPresentFlag": True},
            {"Type": "Audio", "Index": 1, "Codec": "truehd", "Profile": "Dolby TrueHD + Dolby Atmos", "Channels": 8,
             "ChannelLayout": "7.1", "AudioSpatialFormat": "DolbyAtmos", "Language": "eng"},
            {"Type": "Audio", "Index": 2, "Codec": "ac3", "Channels": 6, "ChannelLayout": "5.1", "Language": "eng"},
            {"Type": "Subtitle", "Index": 3, "Codec": "PGSSUB"},
            {"Type": "Subtitle", "Index": 4, "Codec": "PGSSUB"},
            {"Type": "Subtitle", "Index": 5, "Codec": "subrip", "IsExternal": True}]}]},
    {"Type": "Episode", "SeriesName": "A Show", "ParentIndexNumber": 1, "IndexNumber": 2, "Name": "Pilot",
     "RunTimeTicks": 13_200_000_000, "MediaSources": [{
         "Container": "mkv", "Size": 2_900_000_000, "Bitrate": 17_000_000,
         "MediaStreams": [
             {"Type": "Video", "Index": 0, "Codec": "h264", "Profile": "High", "BitDepth": 8, "Width": 1920,
              "Height": 1080, "RealFrameRate": 23.976, "VideoRange": "SDR", "VideoRangeType": "SDR"},
             {"Type": "Audio", "Index": 1, "Codec": "aac", "Profile": "LC", "Channels": 6}]}]},
    {"Type": "Movie", "Name": "No Picture", "MediaSources": [{"MediaStreams": [{"Type": "Audio", "Codec": "mp3"}]}]},
]}


def check():
    records = [record for item in CHECK["Items"] for record in files(item)]
    film, episode = records
    assert len(records) == 2, "a source with no video is no video file"
    assert film["line"] == (
        "A Film (2020) | 120 min, 50.0 GB, 55.0 Mbps | mkv | hevc Main 10 10-bit 3840x2160p 23.976 fps | "
        "HDR/DOVIWithHDR10 DV p7 level 6 compat 6 el yes | "
        "*truehd Dolby TrueHD + Dolby Atmos 8ch 7.1 DolbyAtmos eng; ac3 6ch 5.1 eng | "
        "PGS x2, SRT beside the file"), film["line"]
    assert "never" not in film["line"], "a file's path is not printed"
    assert film["leading"] == {"audio TrueHD Atmos"}
    assert "range Dolby Vision 7 (FEL or MEL: the server does not say)" in film["tags"]
    assert episode["name"] == "A Show S01E02 Pilot"
    assert "audio AAC multichannel, no layout (the kind Apple's player refuses)" in episode["tags"]
    listed = formats(records)
    assert listed[listed.index("audio AC-3: 1") + 1].strip() == film["line"]

    assert film["badges"] == ["4K", "DV", "Atmos"] and episode["badges"] == ["HD"], (film["badges"], episode["badges"])
    page = "\n".join(sheet(records))
    assert page.count("### ") == 2, "a title is listed once, however many formats it stands for"
    show = page[page.index("### 1. A Show S01E02 Pilot (22 min)"):page.index("### 2. A Film (2020) (120 min)")]
    disc = page[page.index("### 2. "):page.index("## By format")]
    assert "- Tests: SDR; H.264; AAC 5.1 that Apple's player refuses; an MKV file\n" in show, show
    assert "- Badges: HD\n" in show and "the receiver shows PCM, 5.1" in show, show
    assert ("- Tests: Dolby Vision 7 (UHD discs); HEVC; Dolby TrueHD with Atmos; Dolby Digital (AC-3) (not the track that "
            "plays by default: choose it in the player's audio menu); SRT subtitles in a file beside the film (the file has "
            "other kinds of subtitles too): turn them on in the player; PGS subtitles (Blu-ray pictures) (the file has other "
            "kinds of subtitles too): turn them on in the player\n") in disc, disc
    assert "- Badges: 4K DV Atmos\n" in disc and "Playing As: Profile 8.1 (converted)" in disc, disc
    assert "the receiver shows PCM, 7.1" in disc and "this build plays the 7.1 without Atmos" in disc, disc
    assert "Stream-copy" not in disc, "the sound that plays by default is TrueHD, which is not copied"
    assert "never" not in page, "a file's path is not printed"
    assert "| Dolby TrueHD with Atmos | 1 | 2 |  |" in page and "| AAC 5.1 that Apple's player refuses | 1 | 1 |  |" in page, page
    assert "| Dolby Digital (AC-3) | 1 | 2 |  |" in page, page
    assert "- Dolby Vision 5: a free file is at repo.jellyfin.org/test-videos" in page, page
    assert "- video 4K: 1" in page, page

    # A picture the engine decodes itself takes the sound with it: Atmos in E-AC-3 is lost there.
    stream = {"Type": "Video", "Index": 0, "Codec": "av1", "Width": 3840, "Height": 1588, "VideoRangeType": "HDR10",
              "BitDepth": 10, "RealFrameRate": 23.976}
    sound = {"Type": "Audio", "Index": 1, "Codec": "eac3", "Channels": 6, "ChannelLayout": "5.1",
             "AudioSpatialFormat": "DolbyAtmos"}

    def film_of(name, codec, minutes=10, sounds=(sound,), kind="HDR10"):
        return {"Type": "Movie", "Name": name, "RunTimeTicks": minutes * 600_000_000, "MediaSources": [{
            "Container": "mkv", "MediaStreams": [dict(stream, Codec=codec, VideoRangeType=kind), *sounds]}]}

    def made_of(*items):
        return [record for item in items for record in files(item)]

    both = "\n".join(sheet(made_of(film_of("An AV1 Film", "av1"), film_of("An HEVC Film", "hevc", minutes=11))))
    hardware = both[both.index("### 1. An HEVC Film"):both.index("### 2. An AV1 Film")]
    software = both[both.index("### 2. "):both.index("## By format")]
    assert "- Tests: HDR10; HEVC; Dolby Digital Plus with Atmos; an MKV file\n" in hardware, hardware
    assert "the receiver shows Dolby Atmos" in hardware and "Stream-copy (EAC3+JOC Atmos)" in hardware, hardware
    assert "- Tests: AV1\n" in software, "a range and a sound are tried beside a picture Apple's decoder takes: " + software
    assert "the receiver shows PCM, 5.1, without Atmos" in software and "Audio Delivery: Decoded" in software, software
    assert "Stream-copy" not in software, software
    assert "the badge says HD: the picture is 3840 wide and only 1588 high" in software, software
    assert "- Badges: HD HDR Atmos\n" in software, software
    alone = "\n".join(sheet(made_of(film_of("An AV1 Film", "av1"))))
    assert "HDR10 (in a picture the engine decodes itself)" in alone, "with no other file, the nearest one is tried: " + alone
    assert "Dolby Digital Plus with Atmos (beside a picture the engine decodes itself, and then the sound too)" in alone, alone

    # As few titles as stand for every format: the one that has more of them is tried first, however
    # long it is, and a sound counts only where it is the track that plays by default.
    ac3 = {"Type": "Audio", "Index": 1, "Codec": "ac3", "Channels": 6, "ChannelLayout": "5.1"}
    few = "\n".join(sheet(made_of(
        film_of("Sound Only By Choice", "hevc", minutes=5, sounds=(sound, dict(ac3, Index=2))),
        film_of("More At Once", "hevc", minutes=90, sounds=(ac3, {"Type": "Subtitle", "Index": 2, "Codec": "PGSSUB"})))))
    assert few.index("### 1. More At Once") < few.index("### 2. Sound Only By Choice"), few
    assert "| Dolby Digital (AC-3) | 2 | 1 |  |" in few and "| Dolby Digital Plus with Atmos | 1 | 2 |  |" in few, few
    assert "Dolby Digital (AC-3) (not the track" not in few, few

    # The server cannot tell a full enhancement layer from a minimal one: three Profile 7 titles are tried.
    seven = dict(stream, Codec="hevc", DvProfile=7, DvBlSignalCompatibilityId=6, ElPresentFlag=True)
    sevens = "\n".join(sheet([record for n in range(5) for record in files({
        "Type": "Movie", "Name": f"Disc {n}", "RunTimeTicks": (100 + n) * 600_000_000, "MediaSources": [{
            "Container": "mkv", "MediaStreams": [dict(seven, VideoRangeType="DOVIWithHDR10"), ac3]}]})]))
    assert sevens.count("### ") == 3 and "| Dolby Vision 7 (UHD discs) | 5 | 1, 2, 3 | Disc 3 |" in sevens, sevens
    ordered = "\n".join(sheet(made_of(film_of("Plain", "h264", minutes=5, sounds=(), kind="SDR") | {"Name": "Plain"},
                                       film_of("Bright", "hevc", minutes=50, sounds=(), kind="HLG"))))
    assert ordered.index("### 1. Plain") < ordered.index("### 2. Bright"), "SDR is the table's first row: " + ordered
    assert "- Tests: Dolby Vision 7 (UHD discs), once more, to meet both kinds of enhancement layer\n" in sevens, sevens
    series = [{"Type": "Episode", "SeriesName": "One Show", "ParentIndexNumber": 1, "IndexNumber": n, "Name": "Part",
               "RunTimeTicks": (20 + n) * 600_000_000, "MediaSources": [{"Container": "mkv", "MediaStreams": [
                   dict(seven, VideoRangeType="DOVIWithHDR10"), ac3]}]} for n in range(1, 5)]
    assert "\n".join(sheet(made_of(*series))).count("### ") == 1, "episodes of one show have one kind of layer"

    # What the picture's one codec tag is, and what goes with it.
    def tags_of(**changes):
        picture = {**stream, "Codec": "hevc", "VideoRangeType": "SDR", **changes}
        return next(files({"Type": "Movie", "Name": "A", "MediaSources": [{"Container": "mkv", "MediaStreams": [picture]}]}))["tags"]
    assert "video hevc" in tags_of() and "video hevc interlaced" not in tags_of()
    assert "video hevc interlaced" in tags_of(IsInterlaced=True) and "video hevc" not in tags_of(IsInterlaced=True)
    assert "video 50 or 60 fps" in tags_of(RealFrameRate=59.94), "sixty whole pictures a second"
    assert "video 50 or 60 fps" not in tags_of(RealFrameRate=59.94, IsInterlaced=True), "sixty fields are thirty pictures"
    assert "video h264 10-bit" in tags_of(Codec="h264") and "video hevc 12-bit" in tags_of(BitDepth=12)
    assert "range Dolby Vision in AV1" in tags_of(Codec="av1", DvProfile=8, DvBlSignalCompatibilityId=1,
                                                  VideoRangeType="DOVIWithHDR10")
    assert "range Dolby Vision 8.1" in tags_of(DvProfile=8, DvBlSignalCompatibilityId=1, VideoRangeType="DOVIWithHDR10")

    # A record the server calls invalid. The one kind the engine names (profile 8 with base layer kind 6)
    # plays as Dolby Vision 8.1, and Remedia says DV for it; any other keeps its base layer's range.
    invalid = dict(stream, Codec="hevc", Height=2160, DvProfile=8, VideoRangeType="DOVIInvalid")
    assert "range Dolby Vision 8.6, which the server calls invalid" in tags_of(**invalid, DvBlSignalCompatibilityId=6)
    assert "range Dolby Vision the server calls invalid" in tags_of(**invalid, DvBlSignalCompatibilityId=4)
    assert "range Dolby Vision the server calls invalid" in tags_of(**{**invalid, "Codec": "av1"}, DvBlSignalCompatibilityId=6), \
        "the engine's rule for that record is for HEVC"

    def out_of_rule(**record):
        return "\n".join(sheet(made_of({"Type": "Movie", "Name": "Out Of Rule", "RunTimeTicks": 6_000_000_000, "MediaSources": [{
            "Container": "mp4", "MediaStreams": [dict(invalid, **record)]}]})))
    odd = out_of_rule(DvBlSignalCompatibilityId=6, ColorTransfer="smpte2084")
    assert "- Tests: Dolby Vision 8.6, which the server calls invalid; HEVC; an MP4 file\n" in odd, odd
    assert "- Badges: 4K DV\n" in odd and "- Details: Dolby Vision: Profile 8; Playing As: Dolby Vision;" in odd, odd
    assert "the TV shows Dolby Vision" in odd and "a build made before 2026-11-13 says HDR" in odd, odd
    other = out_of_rule(DvBlSignalCompatibilityId=4, ColorTransfer="bt2020-10")
    assert "- Badges: 4K\n" in other and "no Dolby Vision row" in other, other
    assert "- Badges: 4K HDR\n" in out_of_rule(Codec="av1", DvBlSignalCompatibilityId=6, ColorTransfer="smpte2084")

    # A file that speaks two languages is not tried for its sound while another file has that sound alone,
    # and a file with no sound says so.
    german = dict(ac3, Language="deu")
    spoken = "\n".join(sheet(made_of(
        film_of("Two Tongues", "hevc", minutes=5, sounds=(german, dict(sound, Index=2, Language="eng"))),
        film_of("One Tongue", "hevc", minutes=50, sounds=(dict(ac3, Language="eng"),)),
        film_of("Silent", "h264", minutes=9, sounds=(), kind="SDR"))))
    assert "| Dolby Digital (AC-3) | 2 | 2 |  |" in spoken, "the file of one language is the one tried for it: " + spoken
    two = spoken[spoken.index("Two Tongues (5 min)"):spoken.index("## By format")]
    assert "- Tests: Dolby Digital Plus with Atmos (not the track that plays by default: choose it in the player's audio menu)\n" in two, two
    assert "the receiver shows Dolby Atmos" in two and "Stream-copy (EAC3+JOC Atmos)" in two, "as with that track chosen: " + two
    silent = spoken[spoken.index("Silent (9 min)"):spoken.index("One Tongue (50 min)")]
    assert "no sound: the file has none" in silent and "Audio" not in silent, silent

    # Trickplay: counts only, by library. A title counts once, whichever of its versions has the pictures,
    # and a width the app could not use (a record with a zero in it) is no width.
    def cut(width, interval=10000, across=10, down=10, count=180):
        return {"Width": width, "Height": width * 9 // 16, "TileWidth": across, "TileHeight": down,
                "ThumbnailCount": count, "Interval": interval, "Bandwidth": 1}
    films = trickplay_counted([
        {"Type": "Movie", "Name": "Never Printed", "Trickplay": {"a": {"320": cut(320), "480": cut(480)}}},
        {"Type": "Movie", "Name": "Two Versions", "Trickplay": {"b": {"320": cut(320)}, "c": {"320": cut(320)}}},
        {"Type": "Movie", "Name": "None Made", "Trickplay": {}},
        {"Type": "Movie", "Name": "Field Left Out"},
        {"Type": "Movie", "Name": "A Broken Record", "Trickplay": {"d": {"320": cut(320, count=0)}}}])
    shows = trickplay_counted([{"Type": "Episode", "Trickplay": {"e": {"320": cut(320, interval=5000)}}},
                               {"Type": "Episode"}, {"Type": "Series"}])
    assert (films["films"], films["episodes"], films["with"]) == (5, 0, 2), films
    assert films["widths"] == {320: 2, 480: 1} and (shows["episodes"], shows["with"]) == (2, 1), (films, shows)
    counted = "\n".join(trickplay_lines([("Films", films), ("Shows", shows), ("Empty", trickplay_counted([]))]))
    assert "Films | 5 | 0 | 2 of 5 | 320: 2, 480: 1" in counted and "Shows | 0 | 2 | 1 of 2 | 320: 1" in counted, counted
    assert "all | 5 | 2 | 3 of 7 | 320: 3, 480: 1" in counted and "Empty" not in counted, counted
    assert "320 wide, one every 10 s, 10 x 10 to a sheet: 2" in counted and "320 wide, one every 5 s" in counted, counted
    assert "Printed" not in counted and "Versions" not in counted, "no title is printed: " + counted
    assert "no trickplay pictures" in "\n".join(trickplay_lines([("Films", trickplay_counted([{"Type": "Movie"}]))]))
    assert TRICKPLAY["Fields"] == "Trickplay" and "MediaSources" not in str(TRICKPLAY), "the count asks for that one field"

    # Collections: counts only, by library. Doubles are box sets with the same titles as another. The app's
    # rule lists as one the box sets of one name, capitals and outer spaces aside, that hold as many titles.
    def box(i, name, tmdb_id=None, key="Tmdb"):
        return {"Id": i, "Name": name, "Type": "BoxSet", **({"ProviderIds": {key: tmdb_id}} if tmdb_id else {})}
    boxes = [box("a1", "Twins"), box("a2", " twins "),                          # doubles of one name
             box("b1", "Namesakes"), box("b2", "Namesakes"),                    # one name and as many titles, but other titles
             box("c1", "Uneven"), box("c2", "Uneven"),                          # one name, two titles and three
             box("d1", "Trio"), box("d2", "Trio"), box("d3", "TRIO"),           # two doubles, and one larger
             box("e1", "Saga", "10"), box("e2", "The Saga", "10", key="TMDB"),  # doubles under two names, one TMDB id
             box("e3", "Other Saga", "12"), box("e4", "Unlike", "12"),          # one TMDB id, but other titles
             box("f1", ""), box("f2", ""),                                      # doubles with no name and no id
             box("g1", "Alone", "11"), box("h1", "Hollow"), box("h2", "Hollow")]  # two that list no titles
    titles = {"a1": {"a", "b"}, "a2": {"b", "a"}, "b1": {"c", "d"}, "b2": {"c", "e"}, "c1": {"f", "g"},
              "c2": {"f", "g", "h"}, "d1": {"i"}, "d2": {"i"}, "d3": {"i", "j"}, "e1": {"k", "l"}, "e2": {"k", "l"},
              "e3": {"m", "n"}, "e4": {"m", "o"}, "f1": {"p"}, "f2": {"p"}, "g1": {"q"}, "h1": set(), "h2": set()}
    held = collections_counted(boxes, titles)
    assert (held["boxes"], held["doubles"], held["apart"], held["empty"], held["cut"]) == (18, 4, 3, 2, 0), held
    assert held["name"] == (2, 2) and held["either"] == (3, 3), "(doubles a rule takes away, box sets it joins wrongly): " + str(held)
    shown = "\n".join(collections_lines([("Films", held), ("Shows", collections_counted([], {}))]))
    assert "Films | 18 | 4 | 2 | 3 | 2 | 3 | 3" in shown and "2 of its box sets list no titles" in shown, shown
    assert "Shows" not in shown and not any(name in shown.lower() for name in (
        "twins", "namesakes", "uneven", "trio", "saga", "unlike", "alone", "hollow")), "no name is printed: " + shown
    # A box set whose titles were cut short is like no other, and a film is the same film under another id of the server's.
    cut = collections_counted([box("i1", "Pair"), box("i2", "Pair")], {"i1": {"x"}, "i2": None})
    assert (cut["cut"], cut["doubles"], cut["name"], cut["apart"]) == (1, 0, (0, 0), 2), cut
    assert "no box sets" in "\n".join(collections_lines([("Films", collections_counted([], {}))]))
    assert same_title({"Id": "1", "Type": "Movie", "ProviderIds": {"Tmdb": "603"}}) == same_title({"Id": "2", "Type": "Movie", "ProviderIds": {"tmdb": 603}})
    assert same_title({"Id": "1", "Type": "Movie", "ProviderIds": {"Tmdb": "603"}}) != same_title({"Id": "1", "Type": "Series", "ProviderIds": {"Tmdb": "603"}})
    assert same_title({"Id": "1", "Type": "Movie"}) == "1"
    assert COLLECTIONS["IncludeItemTypes"] == "BoxSet" and "MediaSources" not in str(COLLECTIONS) + str(MEMBERS)
    print("media-formats: the check passed")


if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    if mode == "--check":
        check()
    elif mode == "--trickplay":
        print("\n".join(trickplay_lines(trickplay_read())))
    elif mode == "--collections":
        print("\n".join(collections_lines(collections_read())))
    elif mode in ("", "--formats", "--sheet"):
        records = [record for item in pages() for record in files(item)]
        made = {"": lambda: sorted(record["line"] for record in records), "--formats": lambda: formats(records),
                "--sheet": lambda: sheet(records)}[mode]
        print("\n".join(made()))
        print(f"{len(records)} video files", file=sys.stderr)
    else:
        fail("the modes are --formats, --sheet, --trickplay, --collections and --check; with none, it lists every video file.")
