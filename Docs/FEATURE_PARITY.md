# Feature parity

Where Remedia stands against the four apps it has to beat on Apple TV: **Infuse, Moonfin, Neptune and Zuno**. The video player comes first, then everything else.

Last checked: **2026-11-10**. Update this page when a feature lands here, or when one of the four ships something that changes a row. Remedia's own column was brought up to TestFlight build 0.1.0 (33) on 2026-11-22, from the project's guide and changelog; the four were not read again then.

## How to read this

**The yardstick is Jellyfin on an Apple TV.** Every row asks one question: can someone with a Jellyfin server do this on an Apple TV? iPhone, iPad and Mac are mentioned where they differ. A feature that an app has only for Plex counts as missing, and the row says "Plex only".

| Mark | Meaning |
|---|---|
| ✅ | Yes |
| 🟡 | Partly. The note under the table says what is there and what is not |
| ❌ | No: the maker says so, or its feature documentation was read in full and does not mention it |
| 💤 | Built in Remedia but switched off until Remedia has a backend of its own |
| 💲 | Needs that app's paid tier |
| ❔ | The sources read do not say |

**What each column rests on**

| Column | Basis | Tested? |
|---|---|---|
| Remedia | A read of this repository's code as it stood when this page last changed, plus the old app's own description of the player | In part. TestFlight builds run on an Apple TV against a real Jellyfin server, and a note says so where something was tried there. Not released |
| Moonfin | Its wiki as of 2026-11-04 (version 2.8.0), read in full for features and playback | No |
| Infuse | Firecore's product page, release notes, support articles and forum, version 8.5.10 (2026-11-09). This research was cut short, so Infuse has the most ❔ | No |
| Neptune | Its documentation site and newsroom read in full, App Store listing, developer statements, version 1.4.3 (2026-11-01) | No |
| Zuno | Its documentation (45 pages) and all 24 App Store release notes, developer statements, version 2026.11.3 (2026-11-09) | No |

Three things to keep in mind:

- A ✅ for a competitor means its maker says so. A ❔ is not a "no".
- Moonfin's wiki describes every platform at once. Where it says a feature is not on Apple TV, the row says so; where it is silent about Apple TV, the mark is for Moonfin in general.
- On Apple TV, **Moonfin plays through AetherEngine, the same engine as Remedia**. Its wiki does not list containers, codecs, Dolby Vision profiles or subtitle formats for that engine, so those Moonfin cells in section 1 are marked from the engine, not from Moonfin's own words. Which engine version Moonfin ships is not stated.

## The short version

**Where Remedia is already ahead, on Jellyfin**

1. **Live TV.** Infuse, Neptune and Zuno cannot play Jellyfin Live TV at all. Remedia has the guide, recording, pause and rewind, captions, IPTV sources and four channels at once. Only Moonfin comes close, and it has no multiview or IPTV.
2. **Free, with nothing held back.** No paid tier can exist under Remedia's license. Infuse charges for Dolby Vision, Atmos and lossless audio. Neptune charges for downloads and subtitle search; Zuno for downloads, requests and its live channels. All three are closed source.
3. **Dolby Vision Profile 7.** Infuse plays only the HDR10 layer. Neptune and Zuno play it as Dolby Vision but throw the enhancement layer away. Remedia keeps most of that layer's picture.
4. **Things none of the other four describe:** muting language and skipping scenes on the device, subtitles written from speech on the device, teletext, Tvheadend and Dispatcharr sources. The Cinematic library and Cinematic Browse, which only Remedia had, are left out since 2026-11-12.

**Where Remedia is behind, biggest first**

1. **Getting connected.** One Jellyfin server. A server on the home network is found by a search since 2026-11-13; any other address is typed by hand. No second address for away from home. Each person can have a profile on that server, with a "Who's Watching?" screen, since 2026-11-14.
2. **Finding something new.** Discover and a search that lists what can be requested are in since 2026-11-13, and are one page, Search, with Discover's rows under the keys while nothing is typed. Titles the library lacks come from the user's own Seerr, so without one Discover is the library's unwatched titles and its networks. A row of genres on that page opens a page for each genre (2026-11-13), and a row of moods a page for each mood (2026-11-14). While a holiday is near, the page also features his own titles of it in a section of large cards (2026-11-14). At the turn of the year, from 26 December to 15 January, that page and Home have a section of what he watched most that year, "Your 2026" (2026-11-16). Home has Find something to watch: three questions, then up to three unwatched picks. A movie library has a Time Machine, its films by decade and by year, and Journeys, a theme's best films in the order they were made. A film's or a show's page has a map of its related titles, and a film that nothing follows ends on one title he may also like. Still missing: rows of the user's own choosing, a row of recommendations from what was watched, a release calendar, a list of his requests, and a watchlist on Jellyfin.
3. **Extras that came from the old app's servers.** More review scores, trending titles and trivia are dark until Remedia has a backend.
4. **Player comforts.** No subtitle style settings in the app, no zoom or aspect modes, no chapter marks on the bar, no disc images, and audio and subtitle choices are not remembered per series.
5. **Reach.** Needs tvOS 26 where the others run on tvOS 18. Eight languages, four of them (Spanish, Italian, Dutch, Portuguese) translated by machine and not yet read by a speaker. It is on the App Store for Apple TV, with new builds going to TestFlight first, and little of this page is recorded as tried on an Apple TV.

**Left out on purpose**

Remedia has no Plex or Emby support, no music and no photo libraries. Plex's and Emby's code was taken out on 2026-11-17. Music and photos are still in the code, switched off in one place: `RemediaCore/Remedia/RemediaScope.swift`. They are marked ❌ in section 8 for that reason. They are a choice, not missing work, and no screen names Plex or Emby.

The full list of what to build is in [What to build, in order](#what-to-build-in-order).

## The six apps

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Maker | One developer | Moonfin project | Firecore, LLC | NEED4SWEDE LLC, one developer | Ellisn Ltd, one developer |
| Version checked | 0.1.0 (33); on the App Store since 0.1.0 (35) | 2.8.0 | 8.5.10 | 1.4.3 | 2026.11.3 |
| Price | Free | Free | Free; Pro $1.99 a month, $16.99 a year, $99.99 lifetime | Free; Pro $1.99 a month, $16.99 a year, $129.99 lifetime | Free; Pro $1.99 a month, $14.99 a year, $99.99 lifetime |
| Source code | Source available, PolyForm Noncommercial | Open source, GPL-2.0 | Closed | Closed (server plugins are GPL-3.0) | Closed |
| Servers | Jellyfin and IPTV. No Plex or Emby sign-in | Jellyfin, Emby, Plex | Plex, Emby, Jellyfin, file shares, cloud drives | Jellyfin only (Plex and Emby announced) | Plex, Jellyfin, Emby, SMB shares, IPTV |
| Apple TV | tvOS 26 | tvOS 18 | tvOS 18.5 | tvOS 18.5 | tvOS 18 |
| iPhone and iPad | iOS 26 | iOS 18 | iOS 18 | TestFlight only | iOS 18 |
| Mac | macOS 26 | macOS 15 | macOS 15 | No | macOS 15, Apple silicon |
| Elsewhere | No | Android, Android TV, Fire TV, Windows, Linux, web | Vision Pro | No | Vision Pro as the iPad app |
| Player on Apple TV | AetherEngine 7.78.0 | AetherEngine | Its own | Its own, called Trident | Its own |

Each app has one player. Remedia's is AetherEngine, the same engine Moonfin uses on Apple TV. The other names you may see are parts, not players. Inside the engine, FFmpeg opens the file and decodes what Apple's hardware cannot, Apple's AVPlayer puts the picture on the TV for most files, and libdovi rewrites Dolby Vision metadata. libass draws styled subtitles and sits in the app, beside the engine. Infuse, Neptune and Zuno each built their own player, also on FFmpeg.

## 1. Video player

### 1.1 Containers and video codecs

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| MKV, MP4, AVI, WebM, MPEG-TS | ✅ | ✅ | ✅ | ✅ | ✅ |
| WMV / ASF | ✅ | ✅ | ✅ | ❔ | ❔ |
| FLV | ✅ | ✅ | ✅ | ✅ | ❔ |
| OGG / OGM | ✅ | ✅ | ✅ | ❔ | ❔ |
| Blu-ray and DVD images (ISO, BDMV, VIDEO_TS) | ❌ | ❔ | ✅ | 🟡 | ❔ |
| `.strm` link files | ❔ | ❔ | ✅ | 🟡 | ❔ |
| H.264 and HEVC, 10-bit, 4K, in hardware | ✅ | ✅ | ✅ | ✅ | ✅ |
| AV1 | ✅ | ✅ | 🟡 | 🟡 | ✅ |
| VP9 | ✅ | ✅ | ✅ | ✅ | ✅ |
| MPEG-2, MPEG-4 Part 2, VC-1 | ✅ | ✅ | ✅ | ✅ | 🟡 |
| VVC (H.266) | ❔ | ❔ | ✅ | ❔ | ❔ |
| Deinterlacing | ✅ | ✅ | ✅ | ✅ | ✅ |
| Upscaling of low-resolution video | ✅ | ❔ | 🟡 | ❔ | ❔ |

- **Remedia's list**, in the old app's own words: "MKV, MP4, WebM, MPEG-TS, AVI, WMV, OGG, FLV, and more". AV1 (dav1d), VP9, MPEG-2, VC-1 and MPEG-4 Part 2 decode in software, "and almost anything else FFmpeg can decode". No ceiling is stated. A note in the code records that software decoding of 4K 60 fps HEVC dropped about 14 frames a second on a second-generation Apple TV 4K.
- **AV1 is software on every app** on today's Apple TVs; the Apple TV 4K announced on 2026-10-13 has an AV1 decoder. Infuse: AV1 with HDR or Dolby Vision comes out as SDR on current models. Neptune: "1080p is the reliable target", 4K at 60 is not expected to be smooth. Zuno: software, with its own HDR tone mapping. Remedia: one 4K AV1 title at 24 frames a second played without stutter on an Apple TV (2026-11-12); which model it was, and which decoder the title took, is not known.
- **Disc images.** Infuse plays ISO, BDMV and VIDEO_TS. Neptune plays the main title of a decrypted Blu-ray or DVD ISO with chapters (since 1.4). Zuno's developer advises remuxing ISOs to MKV. Remedia has no disc code.
- **`.strm`.** Neptune plays them but routes the stream through the server. Remedia has no code of its own for them and has not been tried with one.
- **Zuno** names MPEG-2 and MPEG-4 but not VC-1.
- **Upscaling.** Remedia: a setting, "Upscale SD and 720p", for SDR below 1080p, not for HDR or Live TV. Infuse: AI upscaling, limited on the Apple TV 4K.
- **Stated limits.** Neptune: 4K, 60 fps, 200 Mbps. The others state none.

### 1.2 HDR and Dolby Vision

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| HDR10 | ✅ | ✅ | ✅ | ✅ | ✅ |
| HDR10+ | ✅ | ✅ | ✅ | 🟡 | ✅ |
| HLG | ✅ | ✅ | ✅ | ✅ | ❔ |
| Dolby Vision Profile 5 | ✅ | ✅ | ✅💲 | ✅ | ✅ |
| Dolby Vision Profile 8.1 | ✅ | ✅ | ✅💲 | ✅ | ✅ |
| Dolby Vision Profile 8.4 | ✅ | ✅ | ✅💲 | ❔ | ❔ |
| Profile 7 with a minimal enhancement layer (MEL) | ✅ | ✅ | ❌ | ✅ | ✅ |
| Profile 7 with a full enhancement layer (FEL) | 🟡 | 🟡 | ❌ | 🟡 | 🟡 |
| AV1 Dolby Vision (profile 10) | ✅ | 🟡 | ❌ | ❔ | ❔ |
| Follows the Apple TV's Match Frame Rate and Match Dynamic Range | ✅ | ❔ | ✅ | 🟡 | ✅ |

- **Profile 7 is where the apps differ most.** These are UHD Blu-ray remuxes.
  - Remedia converts it to Profile 8.1 as it plays. For FEL it also folds the enhancement layer's brightness detail into the tone curves (the engine option `DolbyVisionFelCurves`), so most of that layer's picture survives; fine detail and grain do not.
  - Moonfin converts to 8.1. Its wiki does not say what happens to the enhancement layer.
  - Neptune rewrites it into a playable Dolby Vision stream and drops the enhancement layer.
  - Zuno: "plays Profile 7 as Dolby Vision automatically, but it drops the FEL layer on purpose", to "stay compliant with current patents".
  - Infuse plays the HDR10 layer only. Its users name this as the reason to use other apps.
- **Full FEL was removed for legal reasons, not technical ones.** The old app's release 1.2.0 (122), before Remedia began: "I removed Dolby Vision FEL and Height Speakers because of licensing uncertainty." The engine still has that option (`DualLayerDolbyVision`) and Remedia leaves it off. Turning it back on is a legal question before it is an engineering one. Decided on 2026-11-10: it stays off.
- **Without a Dolby Vision TV.** Remedia: Profile 7 and 8.1 play their HDR10 layer, 8.4 its HLG layer, 8.2 its SDR layer. Infuse tone-maps Profile 5. Neptune falls back from Dolby Vision to HDR10 to SDR with tone mapping. Zuno plays "standard HDR" and tone-maps to SDR on the device.
- **Real Dolby Vision needs the TV in the right mode.** Every app relies on the Apple TV's own Match Dynamic Range setting, or output locked to Dolby Vision. None has a switch of its own. Neptune documents range matching; frame rate matching is not stated.
- **HDR10+.** Infuse and Zuno say it needs a third-generation Apple TV 4K or later. Neptune lists it but does not say whether the dynamic part reaches the TV.
- **AV1 Dolby Vision.** Remedia: one 4K title showed Dolby Vision on an Apple TV (2026-11-12). Moonfin plays the HDR10 layer. Infuse outputs SDR on current Apple TVs.
- **Tried on an Apple TV with a real Jellyfin server** (2026-11-12, a TestFlight build, eleven titles from the server's library; the report is the tester's, and no log was read). Reported good: HDR10, HDR10+, HLG, Dolby Vision 5, Dolby Vision 8.1, Dolby Vision in AV1, and Profile 7 with a full layer (two titles) and with a minimal one, each of the three shown by the player as "Profile 8.1 (converted)". One word on screen was wrong: a title whose Dolby Vision record the server calls invalid (profile 8 with a base layer of kind 6) plays as Dolby Vision, because the engine plays that record as 8.1, while its badge said HDR and the player's Details said HDR10, which is the server's word. Since 2026-11-13 such a title says DV (see "Only in Remedia"). Not tried: Dolby Vision 8.4 and 8.2. The server reads no title of that library as either.

### 1.3 Audio

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Dolby Digital and Dolby Digital Plus | ✅ | ✅ | ✅ | ✅ | ✅ |
| Atmos carried in Dolby Digital Plus | ✅ | ✅ | ✅💲 | ✅ | ✅ |
| TrueHD and DTS-HD MA, lossless up to 7.1 | ✅ | ✅ | ✅💲 | ✅ | ✅ |
| TrueHD Atmos objects or height speakers | ❌ | ❔ | ❌ | ❌ | ❌ |
| DTS:X objects | ❌ | ❔ | ❌ | ❔ | ❔ |
| FLAC, Opus, Vorbis, PCM | ✅ | ✅ | ✅ | ✅ | ✅ |
| Sends TrueHD or DTS to the receiver untouched | ❌ | ❌ | ❌ | ❌ | ❌ |
| Audio delay | ✅ | ✅ | ✅ | ✅ | ❔ |
| Dialogue boost and night mode | 🟡 | ❔ | 🟡 | ✅ | ✅ |
| Server converts only the audio codecs you pick | ❌ | ✅ | ❔ | ❔ | ❔ |

- **No Apple TV app can pass TrueHD or DTS through untouched.** tvOS does not allow it. Every app decodes them and sends multichannel PCM, so the receiver shows "PCM" instead of the format name.
- **Remedia.** AAC, AC3, E-AC3, FLAC and ALAC are handed to tvOS as they are; Atmos in E-AC3 reaches an Atmos receiver as Dolby MAT. TrueHD, DTS, DTS-HD MA, Opus, Vorbis and PCM are decoded in the app and stay lossless up to 7.1. A track handed over as it is that the Apple TV then refuses is decoded in the app on a second start, up to 5.1 ("When direct play fails", below).
- **Height speakers.** The old app could play TrueHD Atmos height channels and removed that in 1.2.0 (122) for the same licensing reason as FEL. Remedia inherits the removal. Decided on 2026-11-10: they stay off in Remedia. Infuse and Neptune play the 7.1 bed. Zuno's developer has said both that lossless tracks play "7.1 with height speakers where the track has them" and that Zuno will not decode the Atmos layer because of Dolby's patents; marked ❌.
- **Tried on an Apple TV with a real Jellyfin server** (2026-11-12, the eleven titles of the note under 1.2). The tracks that played beside those pictures were reported good: AAC 5.1 of the kind Apple's player refuses, Dolby Digital, Dolby Digital Plus with Atmos, TrueHD, TrueHD with Atmos, DTS, DTS-HD MA and DTS:X. What the receiver showed for each was not reported.
- **Infuse** decodes everything to PCM, up to 7.1, 24-bit, 48 kHz. Dolby Vision, Atmos and lossless audio are in its paid tier. DTS:X is not supported.
- **Neptune.** Atmos passthrough is a setting, off by default. DTS:X is a badge in the library; whether objects play is not stated.
- **Zuno** sends Atmos as raw E-AC-3, and has a second "Dynamic engine" for soundbars that need Dolby MAT.
- **Audio delay.** Remedia: plus or minus 2 seconds in 10 ms steps, one value for everything; not offered during a server transcode. Neptune: plus or minus 0.5 seconds in 20 ms steps.
- **Dialogue and night mode.** Remedia shows the Apple TV's own Enhance Dialogue and Reduce Loud Sounds. Infuse has a volume boost and downmix choices. Neptune has Bass and Voice presets and a scheduled Night Mode. Zuno has Enhanced Dialogue, a scheduled Night Mode, a boost to 300% and a speaker layout choice.

### 1.4 Subtitles

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| SRT and WebVTT | ✅ | ✅ | ✅ | ✅ | ✅ |
| ASS / SSA with its own styling and fonts | ✅ | ✅ | ✅ | ✅ | ✅ |
| PGS (Blu-ray) and VobSub (DVD) | ✅ | ✅ | ✅ | ✅ | ✅ |
| DVB subtitles | ✅ | ✅ | ✅ | ✅ | ❔ |
| Closed captions (CEA-608 / 708) | 🟡 | ✅ | ❔ | ❔ | ❔ |
| Teletext | ✅ | ❔ | ❔ | ❔ | ❔ |
| Separate subtitle files from the server | 🟡 | ✅ | ✅ | ✅ | ✅ |
| Style settings in the app (size, colour, background) | ❌ | ✅ | ✅ | ✅ | ✅ |
| Brightness control for HDR | 🟡 | ✅ | ✅ | ✅ | ✅ |
| Move subtitles up or down | ✅ | ✅ | ✅ | ✅ | ✅ |
| Timing offset | ✅ | ✅ | ✅ | ✅ | ✅ |
| Two subtitle tracks at once | ❌ | ✅ | ❌ | ❌ | ❌ |
| Search for and download subtitles while playing | ✅ | ❔ | ✅ | ✅💲 | ✅ |
| Subtitles written on the device from the speech | ✅ | ❌ | ❌ | ❌ | ❌ |
| Shown briefly after a skip back | ✅ | ❔ | ❔ | ✅ | ✅ |
| Preferred audio and subtitle languages | ✅ | ✅ | ✅ | ✅ | ✅ |

- **ASS / SSA.** Remedia renders through libass 0.17.5 with the file's fonts on Apple TV and iPhone. The Mac app has no libass and shows plain text. Neptune does not say whether animated effects render.
- **Styling is Remedia's weakest subtitle row.** It uses the Apple TV's caption style from the system settings; the player can switch between the system's styles and move the text, nothing more. Moonfin has fifteen colours for text, outline and background and a separate HDR style. Infuse has font, size, colour and position. Neptune has size, colour, background, brightness and position. Zuno has font, colour, size, weight, border, shadow, background, position and HDR dimming, changeable while playing.
- **HDR.** Remedia dims subtitle colours on an HDR picture by itself, with no control.
- **Timing.** Remedia: plus or minus 15 seconds in 0.1 s steps, saved per title. Neptune: plus or minus 5 seconds, current file only.
- **Captions.** Remedia reads CEA-608 and DVB teletext, with a teletext page picker; CEA-708 is not named anywhere in its documentation.
- **Separate files.** On Jellyfin, Remedia takes text files (ASS stays ASS, VTT stays VTT, the rest arrive as SRT) and drops image files (`.sup`, `.sub`).
- **Two tracks.** Only Moonfin, and its second track has to be SRT or WebVTT.
- **Audio language.** With no language chosen in Remedia, a title starts on the audio track the Jellyfin server picks for the account. That setting reads "Jellyfin Account".
- **Download.** Remedia asks the Jellyfin server's subtitle providers, so the server needs a provider plugin and the user needs the right. Infuse uses OpenSubtitles for free. Neptune's is paid and syncs the subtitle to the file. Zuno needs the Open Subtitles plugin on Jellyfin.
- **While muted.** tvOS has a setting, Show when Muted (Accessibility, Subtitles and Captioning), and Apple's own player follows it by itself. Remedia has the inherited version for its own player: at a mute it turns on a full subtitle track, the saved subtitle language first and then the sound's, and at the unmute it puts back what was on before. Direct play only: a title playing as the server's conversion does not follow the mute, and a title with no full subtitle track has nothing to show. In the simulator it works when the mute is marked the way tvOS marks it: during a title, before one starts, and across Up Next. On an Apple TV, build 6 showed no subtitles at a mute (2026-11-12), and why is not known: the title may have had no full subtitle track, or the mark may not reach the app there. Each mute is now written to the log, and Send Log says whether the app can read the sound settings tvOS keeps the mark in. The other four were not checked for this, so the table has no row for it.
- **Written from speech.** Remedia only: English, direct play only, a 230 MB model. Remedia's App Store record has no asset pack for it, so the app fetches the model from Hugging Face at one fixed revision and checks each file.

### 1.5 Direct play and transcoding

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Plays the original file by default | ✅ | ✅ | ✅ | ✅ | ✅ |
| Can ask the server for a smaller stream | ✅ | ✅ | ✅ | ✅ | ✅ |
| Change quality while playing | ❌ | ❔ | 🟡 | ✅ | ❌ |
| Separate quality for home and away | ✅ | ❔ | ❔ | ❔ | 🟡 |
| Steps down by itself on a slow connection | ✅ | ❔ | ❔ | ❔ | ✅ |
| Falls back to the server if direct play fails | ✅ | ❔ | ❔ | 🟡 | ✅ |
| During a transcode, subtitles are drawn by the app, not burned in | ❌ | ❔ | ❔ | ❔ | ✅ |
| Shows direct play or transcode, with live figures | ✅ | ✅ | ✅ | ✅ | ✅ |
| Says why the server transcoded | ❌ | ✅ | ❔ | ❔ | ❔ |

- **Remedia on Jellyfin.** It tells the server it can play every container and codec, so the server offers direct play whenever the account is allowed it. Remedia asks for a transcode when the server refuses, when a chosen quality step is below the file's bitrate, or when Auto measures a connection that is too slow. The transcode is HLS with H.264 or HEVC video and AAC, AC3 or E-AC3 audio up to 5.1, played by the system player. Quality steps: Original, Auto, 20, 12 and 8 Mbps at 1080p, 4 and 2 Mbps at 720p, 1.5 Mbps at 480p, 720 kbps. Defaults: Original at home, Auto away.
- **Quality while playing.** Remedia's player on Apple TV has no Quality button (2026-11-12). A title plays at the quality set in Settings, Playback, one for home and one for away, and Auto still steps down by itself on a slow connection. The old app's player also has a Quality menu with every step, kept until the player closes.
- **What Remedia loses on a transcode.** The chosen subtitle is burned in by the server and a change restarts the stream. There is no HDR or Atmos, no subtitles from speech, no audio delay, no ASS styling and no live engine figures. Scrub pictures are the server's trickplay where it has made them (2026-11-13) and none otherwise: the engine, which makes them for a file that plays directly, never sees a transcode's file. The old app shows none on a transcode.
- **When direct play fails.** When the Apple TV's own player refuses a file before its first frame, Remedia starts it once more with its sound decoded and encoded anew on the Apple TV: the picture is untouched and no server is asked. One such file: AAC 5.1 written with a program config element, which FFmpeg's AAC encoder does for a 5.1 side layout. Infuse and Zuno play that file, because they always decode the sound themselves. From engine 7.66.0 Remedia's engine does the same for a record of that kind, on the first start, so that file no longer fails once (seen with the engine's own tool on the Mac, not yet on an Apple TV). For any other file the second start keeps up to 5.1 (7.1 is folded to 5.1, and Atmos in E-AC3 would lose its objects), costs one failed start first (about three seconds on an Apple TV that changes its display mode), and the rest of the show starts that way at once. If that fails too, or the engine cannot load the file at all, Remedia moves to the server's transcode, once. The old app goes to the transcode only when the engine cannot load a file; when Apple's player refuses one it shows a failure, or buffers until its stall check gives up after 40 seconds. A failure after the first frame is shown by both. That transcode is asked for in MP4 segments with the sound made again as AAC, and the picture copied when the server can: the old app's request (MPEG-TS, sound copied) plays an HEVC file as sound without picture on Apple's player. Dolby sound is lost on a transcode. A server that answers with one continuous file where a playlist was asked for is given up on at once; the old app reads such an answer into memory without limit. The second start played that file on an Apple TV in build 0.1.0 (7).
- **Infuse** always direct plays on Play; since 8.5 a long press on Play offers transcoded versions. Audio and subtitle switching during a transcode came in 8.5.4.
- **Neptune**: a ladder from 120 down to 1 Mbps, switchable mid-playback. Codecs its engine cannot play are handed to the server.
- **Zuno**: Adaptive Streaming, Direct Play Only or Transcoding Only, with a ceiling of Original, 20, 12, 8, 4 or 2 Mbps set per device. Its developer says an in-player switch is "not possible, yet". Subtitles are always drawn on the device.
- **Moonfin** names who declined direct play in its playback report. On Apple TV its default is the "Native Apple style" system player rather than its own controls; its wiki does not say which of its player options apply in that mode.

### 1.6 Controls

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Playback speed | ✅ | ✅ | ✅ | ❌ | 🟡 |
| Skip length you can set | ✅ | ❔ | ❔ | ❔ | ✅ |
| Pictures while scrubbing | ✅ | ✅ | 🟡 | ✅ | ✅ |
| Chapter list | ✅ | ✅ | ✅ | ✅ | ✅ |
| Chapter marks on the progress bar | ❌ | ✅ | ❔ | ✅ | 🟡 |
| Episode list inside the player | ✅ | ✅ | ✅ | ❔ | ❔ |
| Zoom, aspect ratio or crop | ❌ | 🟡 | ✅ | ❔ | ✅ |
| Picture in Picture on Apple TV | ❌ | ❔ | ✅ | ❌ | ❌ |
| Pause screen with the title's details | ✅ | ❔ | ❔ | ❌ | ✅ |
| Clock time and "ends at" | ✅ | ✅ | ❔ | ❔ | 🟡 |
| Sleep timer | ❌ | ❔ | ❔ | ❔ | ✅ |
| Rearrange or hide the player's buttons | ❌ | ✅ | ❔ | ❔ | ❔ |
| Choose between versions of a title | ✅ | ❔ | ✅ | ✅ | ✅ |
| Pick audio and subtitles before pressing Play | ❌ | ✅ | ❔ | ❔ | ❔ |
| Remembers your audio and subtitle choices | 🟡 | ❔ | ✅ | ✅ | ✅ |
| Mutes language and skips scenes on the device | ✅ | ❌ | ❌ | ❌ | ❌ |
| Trivia and cast while playing | 🟡 | ❌ | ❌ | ❌ | 🟡 |

- **Speed.** Remedia: 0.5x, 1x, 1.25x, 1.5x, 2x. Zuno's documentation only mentions faster speeds. Neptune has none.
- **Skip length.** Remedia: 5, 10, 15, 30 or 60 seconds, set separately for forward and back; holding the button shuttles from 8x up. Zuno: 3 to 30 seconds. Infuse lets an edge click skip by time, chapter or video; a settable length is not described.
- **Scrub pictures.** Remedia uses Jellyfin's trickplay sheets and falls back to a frame decoded by the engine, as one thumbnail with the chapter name. The server makes trickplay only for a library that has it switched on (Dashboard, Libraries, a library's "Enable trickplay image extraction"), which is off for a new library; `Scripts/media-formats.py --trickplay` counts how many titles of a server have it. Since 2026-11-13 Remedia asks for one sheet at a time and for the newest scrub step next, downloads a sheet once, shows a picture when it lands (a paused title too), and has the server's pictures on a transcode as well. No box stands over the needle until a scrub's first picture has come: the box then unfolds from the needle and keeps its size, and a title with no scrub pictures raises none. The chapter's name over the picture is kept on screen at either end of the bar, on two lines at most. The old app starts a request for every scrub step and shows whichever lands last: against a server whose sheets took two seconds, one three-second hold downloaded the same sheet 32 times, the first picture was from half a minute behind the bar, and later it jumped back by fifty seconds. Moonfin offers a thumbnail, a filmstrip or full screen. Infuse makes its own and ignores Jellyfin's trickplay; users report black tiles.
- **Chapter marks.** Remedia tints the intro, credits and ad ranges on the bar but draws no chapter ticks. In its Chapters pane, the chapter that is playing wears a thin line that says how far through it you are. Zuno shows intro and credits positions.
- **Episode list.** Remedia shows the current season as cards, and the next season's first episode on a finale. Moonfin adds season tabs.
- **Zoom.** Infuse has eight zoom modes. Zuno has aspect presets and a zoom from 100 to 200%. Moonfin has Zoom to Fill; its black-bar crop is hidden on Apple devices.
- **Picture in Picture.** Remedia has it on iPhone, iPad and Mac, not Apple TV. Infuse lists it for Apple TV.
- **Pause screen.** Remedia: details after 10 seconds, the title's art at 30, dimmed at 2 minutes. Zuno: after about 20 seconds, with facts about the title.
- **Clock time.** Remedia: a tap switches the bar between elapsed and remaining, and the clock time now and at the end. Moonfin has six configurable slots.
- **Remembered choices.** Remedia keeps one last choice for everything plus language settings; nothing per series, and the choice is not written to Jellyfin. Infuse remembers per file. Neptune has rules by language, original or dubbed, forced and SDH; learning per series is paid. Zuno remembers per series.
- **Audio and subtitle lists.** In Remedia's player a track's row says its language, under it only what tells it from another track of that language (Commentary, Forced, SDH, what its own name adds), and its format in small badges: [Dolby Digital+] [5.1], [DTS-HD MA] [5.1] or [Dolby Atmos] [7.1] for sound, [SRT], [PGS] or [ASS] for subtitles. The badges are words, not the makers' logos. What the other four show in theirs was not looked up.
- **Trivia.** The old app's Insights pane came from its own servers, so it is off in Remedia. Zuno shows facts on its pause screen. With the Jellyfin X-Ray plugin on the server, Remedia's paused screen names the actors in the current scene, and each opens to a biography and films; there is no trivia. Tried with made-up actors in a simulator, and on one real server for the row alone.

### 1.7 Skipping and what plays next

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Skip intro | ✅ | ✅ | ✅ | ✅ | ✅ |
| Skip credits | ✅ | ✅ | ✅ | ✅ | ✅ |
| Skip recap | ✅ | ✅ | ✅ | ✅ | ❔ |
| Skip ad breaks | ✅ | ✅ | ❔ | ❔ | ❔ |
| Skip previews | ❌ | ✅ | ✅ | ✅ | ❔ |
| Skips automatically if you want | ✅ | ✅ | ✅ | ✅ | ✅ |
| Markers from a public database when the server has none | ❌ | ❔ | ✅ | ✅ | ❔ |
| Next-episode card with a countdown | ✅ | ✅ | 🟡 | ✅ | ✅ |
| Waits for scenes during or after the credits | ❌ | ❔ | ❔ | ✅ | ❔ |
| Limit on episodes in a row, or "still watching?" | ✅ | ✅ | ❔ | ❔ | ❔ |
| Trailers and pre-rolls before a movie | ❌ | ✅ | ❔ | ❔ | ❌ |

- **Where markers come from.** Remedia reads Jellyfin's media segments (server 10.10 and later): intro, credits, recap and commercial. A recap marked as ending past the middle of a title is taken for a mistake and gets no button. Zuno needs a plugin on the server.
- **Previews.** Remedia reads Jellyfin's preview segments and tints them on the bar but offers no button.
- **Automatic.** Remedia: intro, ads and recap each choose Off, Manual or Automatic (a five second countdown that Menu cancels). Credits never skip by themselves; they open the next-episode card. Infuse: after 3 seconds or at once. Zuno: after 5 seconds.
- **Public databases.** Infuse uses IntroDB.app and TheIntroDB.org for any source. Neptune uses TheIntroDB. **Remedia has no client for one: the inherited introdb.app client ran only for Plex titles and went with Plex's code.**
- **Next episode.** Remedia: a card with a countdown of 5, 10 or 20 seconds at the credits marker, and a limit of 1 to 20 more episodes. After a film that nothing follows, and after a show's last episode, the same card offers one title he may also like and waits for the remote (under Only in Remedia). Neptune shrinks the video over the next episode's art and detects scenes during and after the credits. Moonfin has a "still watching" prompt. Infuse plays on; a card is not described.
- **Before a movie.** Remedia plays nothing before a movie: it makes no call to Jellyfin's intros. Zuno lists pre-rolls on its roadmap.

## 2. Servers, sign-in and users

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Username and password | ✅ | ✅ | ✅ | ✅ | ✅ |
| Quick Connect | ✅ | ✅ | ❌ | ✅ | ✅ |
| Finds servers on your network | ✅ | ✅ | ❔ | ✅ | ✅ |
| Set up from a phone, with nothing typed on the TV | ✅ | ❔ | ❔ | ❔ | ❔ |
| Second address for away from home, with failover | ❌ | ❔ | ✅ | ✅ | ✅ |
| Sign-in through a proxy (custom headers, Basic Auth) | ❌ | ❔ | ❔ | ❔ | ✅ |
| Client certificates (mTLS) | ❌ | ✅ | ❔ | ❔ | ❔ |
| More than one Jellyfin server | ❌ | ✅ | ✅ | ✅ | ✅ |
| One library merged across servers | ❌ | ✅ | ✅ | ❔ | ✅ |
| Switch Jellyfin user without signing out | ✅ | ❔ | ❌ | ✅ | 🟡 |
| "Who's watching?" when the app opens | ✅ | ❔ | 🟡 | ✅ | ✅ |
| Follows the Apple TV's own user profiles | ❌ | ❔ | ✅ | ✅ | ❔ |

- **Setup leads with Jellyfin.** On Apple TV the setup screen offers the Jellyfin server, and beside it the sign-in you already have in iCloud when it finds one there and the Apple TV is new to Remedia (one press signs in and turns iCloud Sync on; an Apple TV that keeps a trace of an earlier sign-in, also after Remedia was deleted from it, signs in by hand); a Live TV source of your own (M3U, Xtream Codes, Dispatcharr) is added in Settings. On iPhone and Mac an empty app asks for a Jellyfin sign-in. No screen offers a Plex or an Emby sign-in, and iCloud Sync does not bring one across from another device.
- **Remedia signs in to one Jellyfin server.** Adding a server starts with a search of the home network (on `main` since 2026-11-13): the app asks the network which devices are Jellyfin servers, lists each one that answers by its name over its address, and choosing one opens the sign-in form with the address filled in. A server that does not hear the question is added by typing its address, as before: one on another VLAN or away from home, and usually one in a Docker container without host networking. The search has run against stand-ins only, never on a real network. More users of that server are added as profiles, below. Jellyfin 10.10 is the oldest server it accepts. A self-signed or expired HTTPS certificate is refused; plain HTTP works.
- **Set up from a phone.** The setup screen's QR Code card shows a code. A phone that scans it opens a page where the server's address, a user name and a password are entered, by the viewer or by whoever runs the server and was sent the page. The page can also take a Seerr address and a Live TV address with its login (a Dispatcharr server or an Xtream Codes login), which the Apple TV connects once it has signed in, saying so when one could not be added. What is entered is locked in the browser to that Apple TV, a small service passes it on without being able to read it, and the Apple TV asks before it connects. A code is good for 24 hours. This differs from Quick Connect, which needs the server's address on the TV first and someone signed in to Jellyfin at the same moment. The four were not read again for this row.
- **Remedia never merges libraries**, by design: each server's libraries show under that server's name. Continue Watching and Search are the two things that span servers. With one Jellyfin server allowed, this matters little today.
- **Profiles.** Since 2026-11-14 each person can have one. A profile is a user of the one Jellyfin server, saved on the Apple TV: Settings, Jellyfin Server has Add User. A user is added by signing in as that user, and the server's users are not listed (since 2026-11-14): a card shows a Quick Connect code, which whoever is being added enters in Jellyfin on a phone or computer, or Use Password takes the user's name and password, which go to the server once and are not kept. Nobody adds a user for somebody else, an administrator neither. With two or more users the app asks "Who's Watching?" each time it opens and when it comes back after half a minute or more away, and the sidebar's top row opens the same screen. So does Play/Pause held for a moment, on any page (since 2026-11-15). In a player the button pauses and plays as before, and on a keyboard or a PIN screen it stays the keyboard's. On the Search page the hold works, on its keys too. With two or more users a short press on a poster plays as the button is let go. When the App Opens can name one user with no PIN to open as, without asking. A profile can have a four-digit PIN and a picture, both kept on the Apple TV. Since 2026-11-16 a picture is also set as that user's picture on the Jellyfin server, so other Jellyfin apps show it, when it is chosen right after the user was added or after the profile's PIN was typed (a picture chosen for a profile with no PIN stays on the Apple TV); where the user already has a picture there that was not chosen on this Apple TV, the app asks before it replaces it. The PIN is typed on tvOS's own digit entry, which takes text from the Apple TV's keyboard and so from a phone that offers its keyboard for the Apple TV: typing from a phone has not been seen, since a simulator has none. The picture is one of 57 in the app, the user's Jellyfin picture or its initial, chosen when the user is added or from Who's Watching (hold Select on a face, Change Picture). A forgotten PIN is taken off with the user's Jellyfin password, and five wrong tries make the screen wait half a minute. On Who's Watching a soft light in the colour of the face in focus fades in behind it, and the closed side menu shows the picture of whoever is watching. Each profile has its own Home with its rows and their order, its libraries, its recent searches and its sign-in to Seerr; playback, appearance and the other settings are the Apple TV's. Top Shelf shows the titles of whoever watched last. A profile is held to its Jellyfin user's limits (section 10). Remedia does not follow the Apple TV's own users. Seen in tests and with the remote in the simulator, against a test Jellyfin server and a test Seerr: not on an Apple TV. Neptune keeps separate accounts per Apple TV user, has a "Who's watching?" picker and account PINs. Zuno has local profiles with no PIN. Infuse follows the Apple TV's users; its in-app switch is Plex only.
- **Infuse and Quick Connect.** Requested since May 2024, not answered.
- **Zuno** also keeps sign-ins in iCloud Keychain, so one device signs in the others. Remedia's iCloud Sync keeps the sign-in in iCloud too, but signs no Apple TV in by itself: a new Apple TV offers it on a card, one press, and any other signs in by hand.
- **Other sources.** Infuse adds SMB, NFS, WebDAV, FTP, DLNA and twelve cloud drives. Zuno adds SMB shares as a plain folder browser. Remedia and Neptune have neither.

## 3. Home

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Hero carousel | ✅ | ✅ | ❌ | ✅ | ✅ |
| You choose what feeds it | ✅ | ✅ | ❌ | ✅ | ✅ |
| Trending titles in it | 💤 | ✅ | ❌ | ❔ | ✅ |
| Video playing behind it | ✅ | ✅ | ❌ | ❔ | ✅ |
| Continue Watching with Next Up | ✅ | ✅ | ✅ | ✅ | ✅ |
| Recently added, per library | ✅ | ✅ | 🟡 | ✅ | ✅ |
| Reorder and hide rows | ✅ | ✅ | ✅ | ✅ | ✅ |
| Favorites row | ✅ | ❔ | ✅ | ✅ | ✅ |
| Rows you define (genre, person, collection, lists) | ❌ | ✅ | 🟡 | ✅ | ✅💲 |
| Browse by network or studio | ✅ | ❔ | ❔ | ❔ | ✅💲 |
| Recommendations from what you watched | 🟡 | ❔ | 🟡 | ✅ | ✅ |
| A Continue Watching card resumes at once | ✅ | ✅ | ❔ | ❔ | ❔ |
| Top Shelf | ✅ | ✅ | 🟡 | ✅ | ✅ |

- **Hero.** Remedia mixes Continue Watching, Recently Added, Favorite Movies, Favorite TV Shows and chosen playlists, about ten slides changing every 8 seconds, with a title logo, genres, rating badge and a one-sentence overview; while he pages through it a title's name shows at once, and its facts and overview once paging stops. Its lower edge dissolves into the artwork behind the rows (Remedia only). The Trending source came from the old app's servers and is off. Moonfin has six layouts. Neptune's "Spotlight" shows 4 to 12 items. Infuse has no hero, and its users ask for one.
- **Continue Watching.** Remedia lists the ten titles watched last and a series once, by its episode watched last, on Home and on Top Shelf. A library's own page lists fifteen the same way. A card's line says "Next · S1, E2" for an episode not started, and what is left of a title in progress ("S1, E2 · 35m left", "1h 19m left"). The old app lists every episode in progress, so several episodes of one show can fill the row. Remedia's cards are four across (410 by 279 pt), one size up from the old app's five (320 by 228), so the row is no longer the smallest on Home.
- **Video.** Remedia plays Jellyfin's theme videos, muted, behind the hero and detail pages; direct play clips only. In a top picture, a title rested on for three seconds plays its trailer first, where the server has one as a file (cut at 45 seconds), then each of its theme videos once, and the top picture then moves on to the next title (build 24, 2026-11-18; an HEVC trailer tagged hev1 is passed over). A sound button in the top picture's row switches those clips' sound on and off: every clip starts muted, and sound goes back off when focus leaves the top picture (build 26, 2026-11-19). A film's or a show's own page plays the same clips behind it: the trailer first, three seconds after the page opens, then each theme video once, and then the page is back on its picture (builds 27 and 29). While a clip plays there, a sound button stands last on the page's row of buttons, after More: every clip starts muted, and sound goes back off when focus leaves that row or the last clip ends. A season's and an episode's page loop one theme video, muted, with no button. Settings, Appearance has a switch for each place under Teasers, Hero Rotation and Backdrop, both on. Moonfin and Zuno play trailers.
- **Networks.** Remedia has a Networks row on Home, as Home's last row (since build 20; it stood under Continue Watching until then): a tile for each network or service the library has three titles of, most titles first, named in type beside its three newest posters, or shown by its white logo once Seerr is connected (the logo is at the top of its page too). Film studios are a row of their own, Studios, on Discover only, after Discover's Networks row (since build 12). Every one with three titles is listed: one row held both until then, twelve tiles at most with eight services at most, so a service could be left without a tile. Home's row shows from three networks and can be hidden with the Networks switch under Settings, Appearance, Rows; Discover's rows show from one tile and are not switched. A tile opens that network's page over Home: the library page on its titles alone, with a top picture of its newest, Continue Watching, Top Rated and genre rows, then every title under All Titles, with a sort and letters. It lists no Recently Added row under that picture, which shows those titles, as on the movie and show pages; a page with no top picture keeps the row. It reads the studios the Jellyfin server already lists, one request for each film and TV library the sidebar shows, and needs no service of Remedia's. With Seerr connected the page's rows are Seerr's: Popular, New and Top Rated on the network, or from a film studio. A title the library has is the server's own item and plays. A title it lacks carries a plus, and the page's top line counts both ("4 in your library, 381 in all"). All Titles is then every title Seerr lists for the network together with the library's own, from A to Z. The library's titles stand among the rest as the server's own items, each other title carries the plus and opens its page with Request, and the sort button, the letters and the fast scroll work on the whole list. The page opens on its rows and the list comes in under them once Seerr's whole list is read: at once for most networks, and within four seconds for the largest (2,938 titles) on the test Seerr. A streaming service's rows hold series only, a film studio's films only, as Seerr files them. The top picture stays on titles the library has. With Seerr off, or its rows not ready in two seconds, or a server that cannot say what it has, the page shows the library's rows and lists the library's titles, and arrives whole. A whole list that cannot be read, or is not made in thirty seconds, leaves Seerr's rows over the library's list for that visit. Seerr's rows were seen in the simulator only, against a test Seerr and a test Jellyfin. Zuno's Networks is a section of its Discover, in its paid tier and fed by Zuno's own service: popular titles, originals and genre rows for the services in your country, with a filter for what is in your library.
- **Your own rows.** Remedia offers favorites and playlists only. Neptune's Custom Sections filter by library, type, genre, person, collection, year, watched and favorites. Zuno's Home Builder (paid) adds hubs, numbered rows and lists from MDBList and Trakt. Infuse can pin any category or folder. Moonfin's custom rows need its server plugin.
- **Find something to watch.** Remedia's Home has a bar of that name after Continue Watching and the holiday's section. It asks three things, Movie or Show, a length (up to 90 or 120 minutes for a film, up to 30 or 60 for a show's first episode, or Any length) and a mood (Feel-Good, Edge of Your Seat or Surprise me), and answers with up to three unwatched titles from the libraries the sidebar shows, the best rated first. Select or Play/Pause plays a pick, and Another three goes on without repeating a title. Every step has a Home button, and a question that comes back shows the answer it was given. What the other four have of this kind was not looked up, so the table has no row for it.
- **Recommendations.** Remedia has no recommendations row. It has one smaller thing: at the end of a film that nothing follows, or of a show's last episode, one title he may also like, picked from the titles the server calls similar to the one that ended (under Only in Remedia). Find something to watch, above, goes by the answers given and by rating, not by what was watched. Neptune has Recommended, and Because You Watched through a plugin. Infuse has twenty random picks a day, and not in its default mode.
- **Infuse's default "Direct Mode"** shows only what the server lists: no Recently Added of its own, and Top Shelf shows Continue Watching only.
- **Top Shelf.** Remedia: Cards (every title a large 16:9 card, two across, each the title's wide picture with its logo or its name: Continue Watching with a progress bar, then Recently Added) or Full Screen (five titles with backdrop and logo), from every server, with Play and Open links back into the app. The old app's first style is posters for both. Neptune's carousel style is paid. Zuno has three styles.

## 4. Libraries

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Poster grid | ✅ | ✅ | ✅ | ✅ | ✅ |
| List view | ❌ | ❔ | ✅ | ❔ | ❔ |
| One title per screen | ❌ | ❔ | ❔ | ❔ | ❔ |
| A to Z jump | ✅ | 🟡 | ✅ | ❔ | ✅ |
| Search inside one library | ❌ | ✅ | ❔ | ❔ | ❔ |
| Group by decade, genre or rating | 🟡 | ✅ | ❔ | ❔ | 🟡 |
| Browse by person, studio, network or tag | 🟡 | 🟡 | ❔ | ✅ | 🟡 |
| Collections | ✅ | ✅ | ✅ | ✅ | ✅ |
| Shows what is missing from a collection or a season | ❌ | ✅ | ❔ | ✅ | ✅ |
| Folder view | 🟡 | ✅ | ✅ | ❔ | ❔ |
| Playlists: browse, play, edit | ✅ | ✅ | ✅ | ❌ | 🟡 |
| Shuffle a show or a library | ✅ | ❔ | ❔ | 🟡 | 🟡 |
| Hide and reorder libraries | ✅ | ✅ | ✅ | ✅ | ✅ |

| | Sorts | Filters |
|---|---|---|
| Remedia | Recently Added, Oldest Added, Title A-Z, Title Z-A, Newest Releases, Oldest Releases, Highest Rated; shows add New Episodes | Genre, Decade, Unwatched Only. Kept for the session only |
| Moonfin | Date Added, Date Episode Added, Premiere Date, Rating, Runtime, Critic Rating, Community Rating, Last Played, Play Count, Artist, Track Number, Genre, Folders First | In Progress, Unreleased, Trailers, Extras, Theme Songs, Theme Videos, picture quality, disc source, year ranges, audio language, subtitle language |
| Infuse | A default sort order setting; choices not itemised | Genre, rating, resolution, watched |
| Neptune | Name, date added, release date, community rating, critic rating, runtime, random | Watched state, library, genres, year, minimum rating |
| Zuno | Title, Date Added, Release Year, Rating | Unwatched, Genre, Content Rating, Quality (8K, 4K, HD, SD) |

- **List view and one title per screen** were the Cinematic theme (full-height artwork beside a title list) and Cinematic Browse (a single title filling the screen, moved with Up and Down, from a library's View menu). Remedia leaves both out since 2026-11-12. Infuse has a plain list view.
- **A to Z.** Remedia shows it under a title sort with no filter, which is how a library opens, and a fast scroll through such a list (Up or Down held about a second and a half) lands on the letters: each step is a letter, and Select, Left or Menu go back to the list at that letter. While Up or Down is held on the letters, the strip widens beside itself to show the letter in focus, large, between the one before and the one after. The old app hides the letters for a fast scroll and scrolls faster. Moonfin has it on phones.
- **Sort.** A Remedia library opens from A to Z, and a sort chosen for it is the one it opens in from then on, after the app is started again too. The old app opens a library on Recently Added, and a chosen sort is gone at the next launch for every Jellyfin user.
- **The page.** A library's page is a hero, its rows, then the whole library as a list. On Jellyfin the hero is made of the Recently Added row: the first ten of its titles that have a backdrop. Under the hero a Remedia movie or show library has one row, Continue Watching; the old app lists Recently Added there as well, the hero's titles again.
- **Shows.** A Remedia show library lists its shows as landscape cards, four across, on the columns of the Continue Watching row above them: the show's wide picture with its logo in the lower corner, or its name in letters when it has no logo, and in the upper corner the number of episodes left or a tick once all are watched. A show with no wide picture shows the middle of its poster, and one with no picture its name on a plain card. The library's Collections view lists posters, six across, as a movie library does. The old app lists every library as posters. What the other four show for a library of shows was not looked up.
- **Browse by.** Remedia has person pages, a page for each of fourteen genres and each of twelve moods, opened from the Genres row and the Moods row of the Search page (2026-11-13 and 2026-11-14, below under Genres and Moods), a section for the holiday that is near (below under The season), a section for the year at its turn, whose cards open the genres and the mood he watched most (below under Your year), and genre and collection shelves in Search's results. It does not group a library's own list by genre, decade or rating; a movie library's films can be browsed by decade and by year in its Time Machine, and by theme in Journeys (both below). Neptune browses by person, genre, studio, network, format, tags and era. Moonfin and Zuno do this through Seerr or Discover.
- **The Time Machine.** Under a movie library, Remedia's sidebar has a Time Machine row. It opens a full-screen console, drawn as the inside of a spacecraft, for that library's films by decade and by year. Left and Right, or the clickpad's ring, turn a dial through the decades, and Select on the dial takes a four-digit year. The films stand on a shelf as cases that go by the year of release: a film reel before 1977, a VHS tape through 1996, a DVD case through 2005, a Blu-ray case from 2006. Yearly picks is one film a year, the best rated; All titles is every film of the decade, the most played first. Select on a case opens the film's page and Back returns to the same case, and one line names a film of the library released on this day in an earlier year. Films only, never a series. Whether the other four browse a library along a timeline was not looked up.
- **Journeys.** A journey is a theme in the app (Leaving Earth, The Big Score, Whodunit and so on, thirty-two in all), told by the tags a Jellyfin server files on a film: the theme's eight best rated films, each rated 6.5 or better, in the order they were made, with a bar for how many are watched and one Play that starts or continues it. A theme the library has fewer than four such films of is no journey, and a library whose films carry no tags has none. Twelve are shown at a time and the set moves on each Monday; a journey with a film part-watched, or watched in the last four weeks, stays. A journey's card shows another of its films' pictures each day. They open from a Journeys row under the first movie library in the sidebar, or, with Journeys in Sidebar switched off in Settings, Appearance, from a row of cards on the Search page. Whether the other four have such paths was not looked up.
- **Missing items.** Moonfin lists a collection's missing titles through Seerr. Neptune shows placeholders for missing episodes. Zuno has "Complete the set".
- **Folders.** Remedia opens Jellyfin "mixed" libraries as folders; a movie or show library cannot be switched to folders on Jellyfin. Neptune's documentation does not describe a folder view, and its users ask for folder-style grouping.
- **Shuffle.** Remedia shuffles a show or a whole library. Neptune shuffles a show. Zuno has a "Surprise Me" view.
- **Playlists.** Remedia: a Playlists entry per server, Play, Shuffle, continue where you stopped, watched marks, and Move, Remove, Rename, Delete and Add to Playlist. Neptune's documentation has no playlists. Zuno uses them as a source for home rows.

## 5. Detail pages

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Choice of layout | 🟡 | ✅ | ❔ | ✅ | 🟡 |
| Review scores | 🟡 | ✅ | ✅ | 🟡 | ✅ |
| Cast and crew with a page per person | ✅ | ✅ | ✅ | ✅ | ✅ |
| Trailers play inside the app | 🟡 | ✅ | ✅💲 | 🟡 | 🟡 |
| Extras | ✅ | ✅ | ✅ | ✅ | ✅ |
| More like this | ✅ | ✅ | ❔ | ❔ | ❔ |
| Favorite | ✅ | ✅ | ✅ | ✅ | ✅ |
| A rating of your own (stars, like) | ❌ | ✅ | 🟡 | ❔ | ❔ |
| Watchlist | ❌ | ❔ | ❔ | 🟡 | ✅ |
| Mark watched; delete and refresh for admins | 🟡 | ✅ | ❔ | ✅ | 🟡 |
| Hide spoilers for unwatched episodes | ❌ | ❔ | ✅ | ✅ | ✅ |
| Upcoming episodes | ❌ | ✅ | ❔ | ✅ | ✅ |
| Theme music | ❌ | ✅ | ❔ | ✅ | ✅ |
| Choose which sections and buttons show | ❌ | ✅ | ❔ | ❔ | ❔ |

- **Layout.** Remedia has one look: the Theme setting and its second look, Cinematic, are left out since 2026-11-12; the old app has one. Moonfin has five detail styles. Neptune has three and a Big Picture Mode. Zuno has two background styles.
- **Show pages.** Remedia's opens as a season timeline: under the title and its buttons are the seasons, a line with one point per episode (filled through the watched ones and part of the way to the one in progress) and six episode cards with the next one marked; the card in focus has a brighter title and a short tick under its point on the line. The old app has the episodes further down the page, four across with a description, each with a tick or a bar. Whether the other four draw a season's progress was not looked up.
- **Scores.** From Jellyfin, Remedia shows the critic rating (as Rotten Tomatoes) and the community rating. The old app adds IMDb, Metacritic, Letterboxd, TMDB and the Rotten Tomatoes audience score through its servers; that top-up is off in Remedia, and so is the setting that picks which score leads. The line of facts under a title shows the critic score, or the community rating when a title has no critic score. The old app shows nothing there for such a title. Infuse shows up to five (TMDB, Trakt, IMDb, Rotten Tomatoes; Metacritic is paid). Zuno offers an average, IMDb, Rotten Tomatoes or TMDB. Moonfin uses MDBList and TMDB through its plugin.
- **Trailers.** Remedia, Neptune and Zuno play a trailer stored on the server and send anything else to the YouTube app. In Remedia a trailer that is a file on the server also plays behind the title's page and in a top picture (section 3, Video). Moonfin plays YouTube trailers in the app at up to 1080p. Infuse's trailers are paid.
- **Where you have seen them.** In a film's or a show's Cast & Crew row, Remedia answers a person in focus with where the profile watching has seen them: beside the row's heading, the poster of another title of theirs that was watched and "You watched (name) in (title)", with "as (character)" under it where the credit names one. A person with no such title shows nothing. What the other four show for a cast member was not looked up.
- **Your own rating.** Moonfin offers like or dislike, five stars or a score out of ten. Infuse syncs ratings with the server.
- **Watchlist.** Remedia has none, and Jellyfin has none of its own. Zuno keeps its own in iCloud. Neptune has Pins for titles, people, genres and moments in a video.
- **Delete and refresh.** Remedia's Apple TV app marks watched and offers neither, on purpose (2026-11-11): no screen deletes a file, and Refresh Metadata is gone from the long-press menus. Both are upkeep of the server, done in its own web page. The old app deletes from a tile's or an episode's menu, never from a title's own page, for an account with the right on the server. Remedia's iPhone and Mac apps, which are not being built, still have the inherited Delete.

## 6. Search, discovery and requests

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Search every server at once | ✅ | ✅ | ✅ | ✅ | ✅ |
| People, genres and collections in the results | ✅ | ❔ | ✅ | ✅ | ✅ |
| Search by describing what you want | ❌ | ❌ | ❌ | ✅ | ✅💲 |
| Discover titles you do not have | ✅ | ✅ | ❌ | ✅ | ✅ |
| Request a title (Seerr, Jellyseerr, Overseerr) | ✅ | ✅ | ❌ | ✅ | ✅💲 |
| Release calendar, follow shows | ❌ | ❔ | ❌ | ✅ | ✅💲 |
| Trakt or Simkl | ❌ | ❌ | ✅ | ❌ | ✅💲 |

- **Discover.** Remedia's Discover is its own: a page where everything can be found, much like the one Seerr opens on, with rows of its own such as Top Unwatched Movies and Top Unwatched Shows. It is the Search page while nothing is typed. The sidebar has one row for both, Search. tvOS's search keys lie across the top picture, on a soft blur that fades out under them, so the letters read over a busy picture, and the field reads "Find Media". The top picture is ten good unwatched titles the rows under it do not list, others each day: rated 7 or better by the community and with a wide picture, filled up from the rows' best where the library has fewer. Down from the keys goes to its Play; further down, the keys slide away with the page and come back with it. From two letters the results take the page's place, as before, and the page is back at its top when the text is cleared. Recently Searched is its first row once a title was opened from a search. Then Top Unwatched Movies and Top Unwatched Shows from the library: twenty each by community rating, a film neither played nor in progress, a series with no episode played. With Seerr connected, five more rows as Seerr's own Discover page lists them: Trending, Popular Movies, Popular Series, Upcoming Movies and Upcoming Series. Then the Networks row, and the Studios row. A title the library has plays; one it lacks carries a plus and opens the page with Request, and one already requested carries a clock in the plus's place, so nobody takes it for a title still to be requested. A request made in the app turns the plus into the clock at once. With no Seerr the page is Moods, the library's two rows with Genres between them, Networks and Studios. With Journeys in Sidebar switched off in Settings, Appearance, a Journeys row stands under Moods (section 4). With the library's top picture switched off in Settings, the first row starts under the keys. Seerr's rows get two seconds while the page is behind Loading; a page already on screen keeps what it shows and waits. Seen in the simulator against Jellyfin 12.4.0 and Seerr 3.5.2 in containers, never on an Apple TV.
- **Genres.** The Search page at rest has a Genres row between Top Unwatched Movies and Top Unwatched Shows (2026-11-13): genres are one of the page's ways of finding a title without typing, with the moods and the season below. A card for each genre the library has eight titles of, the genre with the most titles first, twelve at most, and no row with fewer than three: the genre's name over a wide picture of one of its best rated titles, four across. The genres are fourteen families (Comedy, Drama, Action & Adventure, Sci-Fi & Fantasy, Thriller, Horror, Animation, Family, Romance, Crime & Mystery, Documentary, War & History, Western, Music), each with the names a Jellyfin server files titles under, so a film under Science Fiction and a series under Sci-Fi & Fantasy are one genre. A card opens the genre's page over Search, built as a network's page is: its name and "64 titles in your library" at the top left, its newest titles in the top picture, Top Unwatched Movies and Top Unwatched Shows of the genre, and All Titles, every film and series of it from A to Z with the sorts and the letters. With Seerr connected a row, More to Request, comes before the list: up to twenty titles of the genre that the server lacks, a film and a series by turns, each rated 7 or better by a thousand votes (three hundred for a series) and none dated after today; it needs three such titles, waits two seconds behind Loading as a network's rows do, and a family Seerr has no series genre for (Thriller, Horror, Romance, Music) lists films only. Everything is worked out in the app from one listing of the film and TV libraries the sidebar shows, kept ten minutes and dropped when a watch mark changes, so no request names a genre: asked for a genre by its address, a Jellyfin 12.4.0 writes a record for a name it does not have. Measured on a Jellyfin 12.4.0 with 5,000 stub films and 1,000 series: the listing is 7.5 MB and half a second, and a genre's page of 2,006 titles was on screen 0.4 seconds after Select in the simulator. The genres are matched by their English names, so a server with genres in another language has no row. The row's name, "More to Request" and the genres' names are in the String Catalog in every language. Seen in the simulator with the remote against a Jellyfin 12.4.0 and a Seerr 3.5.2 in containers, never on an Apple TV and never against a server in use.
- **Moods.** The Search page at rest has a Moods row above Top Unwatched Movies. A server has no mood: a mood is a rule in the app, applied to the same listing of the library the genres are worked out from, which now asks for each title's tags as well. Twelve moods, always in this order, six since 2026-11-14 and six more since 2026-11-16: Feel-Good (comedy, family, music and romance, or a tag such as heartwarming; never horror, thrillers, crime, war or mystery, nor a tag such as dark comedy; rated 6.5 or better by the community), Edge of Your Seat (thrillers and mysteries, or a tag such as suspenseful or heist; never comedy, family, animation or documentaries; 6.5), Mind-Bending (science fiction, fantasy, mystery or thriller and a tag such as time travel, simulation or twist ending; 6.5), A Good Cry (drama and either romance or a tag such as grief; never comedy, action, crime, thrillers, horror, war or animation; 7), Family Night (family, children's and animation rated G, PG, TV-Y, TV-Y7, TV-G or TV-PG; 6), Short & Sweet (a film of 95 minutes or less, not horror; 7), Settle In (a film of 150 minutes or more; 7), Laugh Out Loud (a comedy with a tag such as hilarious, satire or sitcom; never horror; 6.5), Dark & Gritty (a crime drama, or a crime story, drama, thriller, mystery, western or war title with a tag such as neo-noir, mafia or corruption; never comedy, family, animation or horror; 7), True Stories (history, or a tag such as based on true story or biography; never a documentary; 7), Inspiring (a tag such as inspirational, hopeful or underdog on a drama, comedy, family title, music title, history, romance or documentary; never horror, thrillers, crime, mystery, animation or children's titles; 7) and Thought-Provoking (a tag such as philosophical, moral dilemma or social commentary; never horror, family or children's titles; 7). A mood has a card from eight titles and the row needs three moods. A card is the mood's name over the wide picture of one of its best rated titles, another each day (Rotating art, below), and no other card of the Moods row or the Genres row has that picture. A card opens the mood's page, which is a genre's page with the mood's titles: its name and count at the top left, its newest in the top picture, Top Unwatched Movies and Top Unwatched Shows, More to Request, and All Titles from A to Z. More to Request is asked of Seerr by a recipe for each mood: genres, for seven of them TMDB's keywords (Thought-Provoking by its keywords alone), which are words for what a title is about, and for Laugh Out Loud and the series of Dark & Gritty the rule's own words, some of them words for a tone ("hilarious", "absurd", "grim", "gritty"), for two a highest age rating, and a score. Seerr refuses to leave a genre out, so the app drops off-mood titles itself by the genres each result carries. A Good Cry and Inspiring list films only, and Short & Sweet and Settle In have no such row: asked for films of 95 minutes or less, Seerr listed nine longer ones among its first twenty, one of 137 minutes, asked for films of 150 minutes or more it listed eleven shorter ones among its first forty, and its lists carry no running time to check by. The rules were settled on a test library of 130 well-known titles by reading what each mood takes, with its tags and with tags ignored. With no tags Mind-Bending, Laugh Out Loud, Inspiring and Thought-Provoking have no card and the other eight still work. The six of 2026-11-16 were also read one word at a time on TMDB's own popular titles, through the test Seerr: TMDB's words for a title's tone ("complex", "thoughtful", "admiring", "grim") are filed on anything popular, so such a word counts only beside a genre such a title is of, or is left out. Family Night goes by United States age ratings, and every word a rule looks for is English. The rules are written in TMDB's genre names, and a title filed under one of TheTVDB's four that say the same (Children, Anime, Suspense, Musical) is read as its twin (Kids, Animation, Thriller, Music): a server that takes its series from TheTVDB files them so. "Moods" and the twelve names are in the String Catalog in every language. Counted on 2026-11-14 on a nameless record of one real library: nearly every film there has tags, its age ratings are United States ones, and each of the six moods has well over a card's worth of titles. Counted there again on 2026-11-16 for the six more: 71 films fit Settle In, 150 titles Laugh Out Loud, 94 Dark & Gritty, 142 True Stories, 57 Inspiring and 36 Thought-Provoking. Only counts were read there, so whether a mood reads right on that library's titles is not known. Seen in the simulator with the remote, against a Jellyfin 12.4.0 of 130 well-known titles with a Seerr 3.5.2, both in containers: the row over Top Unwatched Movies with the Genres row under it showing none of its pictures, a mood's page with its top line, its rows, More to Request and its list from A to Z, a title to request opened and closed, Menu back onto the card, Short & Sweet's page with no More to Request, the More to Request row of each other mood, the kept cards on a second start, and the row and Feel-Good's More to Request as a user with a PG-13 limit, whose titles there each had a United States certificate inside the limit. On a library of 6,000 stub titles a mood's page of 779 was on screen 0.4 seconds after Select. The six of 2026-11-16 were walked the same way that day, on that library grown to 179 titles: 19 films were added for the walk, ten long ones as files of 160 minutes, since the library's other files run two seconds, and nine that TMDB's keywords put in Inspiring. Seen there: the row of twelve cards in the list's order, each with a picture of its own, each of the six new pages opened from its card with its top line, its Top Unwatched rows and All Titles with its letters, More to Request on five of them (films only on Inspiring) and none on Settle In, a title to request opened and closed, Menu back onto each card, and the Genres row under it showing none of the twelve pictures. Not walked for the six: a user with limits, a second start from the kept cards, and a library with no tags. Never on an Apple TV and never against a server in use.
- **Rotating art.** The cards of the Moods row and the Genres row show another of their titles each day (since build 21): not while the row is on screen, and not at each visit to Search. A card has up to four pictures, of its best rated titles that have a wide picture, and shows the next one each day, then its first again. The pictures are dealt over both rows together, a round at a time, so no title's picture is on two cards and each card's first picture is the one it had before. No motion is added: a row that is on screen when its cards are drawn again on a new day dissolves once to its new pictures, as any row that is drawn again does. No list is asked of the server for it: the pictures are of titles the listing behind the cards already holds, and a picture's file is fetched when its card first shows it. The day is the device's, midnight to midnight, as the Search page's top picture counts it.
- **The season.** While a holiday is near, the Search page at rest has a section under the holiday's name, right under Recently Searched and over the Moods row (since build 18, which had up to ten large cards, one across; one large card with a row under it since build 19). One holiday at a time: Valentine's Day from 1 to 14 February and St. Patrick's Day from 1 to 17 March, Halloween through October, Thanksgiving from 1 November to Thanksgiving Day on a device whose region is the United States, Christmas from the day after (1 December elsewhere) to the 25th. The two holidays of February and March were added in build 20; their days follow the pattern of the others. For Valentine's Day a film or a series counts by TMDB's keyword for the day alone, and an episode by Valentine, Galentine or Cupid in its name. For St. Patrick's Day a film or a series counts when it is tagged for the day, for leprechauns or as set in Ireland, any title when it is named for St. Patrick or St. Paddy, and an episode also by Leprechaun or Shamrock in its name. A server has no holiday: in season the Jellyfin server is asked for the films and series that carry one of the holiday's tags, and for the films, series and episodes named with each word it is searched for, four to nine small requests beside Discover's own, and none out of season. One large card from margin to margin (1760 by 520 pt), his best-rated film or series of the holiday, with a row of small cards under it (410 by 231 pt, four across, twenty at most): his other films and series by rating, then his best-rated episodes, one a show. A card is the title's wide picture with its logo (an episode's is its show's) over a line ("Movie · 1987 · Comedy", "S5, E8 · the episode's name"), and the large card has two lines of its description. The two rest in one place on the screen, so Down from the card and Up from the row move focus and not the page. Select and a long press are those of any row of titles. It has no page of its own and nothing from Seerr. Home has the same section, right under Continue Watching, or first under its top picture with nothing in progress (since build 20): its titles are asked for when the Networks row is and kept for the next launch, and Home's top picture shows none of them. The words are English, and an episode counts by its name alone. Whether the other apps feature a library's own titles by holiday was not looked up.
- **Your year.** From 26 December to 15 January, Home and the Search page at rest have a section named for the year, "Your 2026", where a holiday's section stands: what whoever is watching watched most that year. Until 31 December it is the year so far, and from 1 January the year that ended. One large card: "YOU WATCHED MOSTLY", the kind watched most in large letters, the next two ("then Drama and Sci-Fi & Fantasy"), the counts ("48 movies · 312 episodes · about 212 hours"), and a bar for each of the top five kinds with its share. Under it a row of cards: the top three kinds ("34% of your year"), "Your top mood" and "Your top show · 86 episodes". A kind's card opens that genre's page, the mood's card the mood's page, the large card the top kind's page, and the show's card the show. A kind is one of the Genres row's fourteen families. Its share is the part of the watched time that went to titles of it, and a title of two kinds counts for both, so shares can add up to more than 100. A Jellyfin server keeps each title's last play and no list of plays, so the year is the films and episodes whose last play is in it: a title played again in January has left the year that ended, which is why that year is read once, at January's first reading, and kept. A title played to its end counts for its running time and one left part way for the part watched. A title dated under two minutes after the one before it is a mark and not a watch (a season marked as watched in one go), and under ten hours there is no section. The server is asked as whoever is watching, for its films and episodes in order of last play down to the year's first day, 200 at a time (measured on Jellyfin 12.4.0: 177 kB and 0.05 s a request), when the Networks row is asked for, so at most every ten minutes, and never outside the three weeks. Each profile has its own, kept under that user. Its words are in the app's eight languages, seven of them by machine. Seen in the simulator with the remote, on a throwaway Jellyfin 12.4.0 with a made-up year: not on an Apple TV. Whether the other apps show a year in review was not looked up.
- **Search with Seerr.** With Seerr connected the search page also asks Seerr, once for each query it sends, and lists what the library lacks in a row, Available to Request, right after Movies & TV: twenty at most, each with a plus. What the server has comes first. A title both found is shown once, as the server's. A query only Seerr answers shows that row alone, where the page said "No results". The server's results show as soon as the server answers, and Seerr's row joins them when Seerr answers, so nobody waits for Seerr. A row he has moved down to stays where it is when Seerr's row comes in above it. With nothing on the server the page says "Searching" for two seconds at most, then "No Results", and Seerr's row still comes when Seerr answers. A title already requested carries the clock there too. After a failure Seerr is left out for five minutes. A title he lacks is not kept in Recently Searched. Seerr's people are not searched.
- **Requests.** Moonfin (through its plugin), Neptune and Zuno all let you request a title from inside the app and show its status. Neptune adds approval by admins and a release calendar. Zuno adds alerts from Sonarr and Radarr. Remedia requests from a title's page, through Seerr: a film, or every season of a series, after one question, which opens on Cancel. Measured on Seerr 3.5.2 only: the connection works from 3.3, and an older Seerr's lists and requests were not tried. The button then reads Requested and its plus is drawn into a clock, and it reads so from the start for a title somebody already asked for. A series with no season that has an episode yet reads No Seasons Yet and sends nothing: Seerr's own request window offers no season of one, and from 3.5.0 its server refuses the request. It has no list of requests, no choice of seasons and no approval. Overseerr, which is Plex's, is not supported.
- **Remedia connects to Seerr.** Settings has a Seerr row while a Jellyfin server is signed in. Its page asks for Seerr's address and nothing else: the app signs in with the Jellyfin sign-in it holds, by approving Seerr's Quick Connect code itself, and renews the session the same way. Where the Jellyfin server has Quick Connect off, or Seerr is older than 3.4.0 and has no such sign-in, the page asks for the Jellyfin password once and does not keep it. The page's tile shows Seerr's own mark. Tried in the simulator against Seerr 3.5.2 and 3.3.0 beside Jellyfin 12.4.0, all in containers. Never against a server in use, and never on an Apple TV. Six things use the connection: the networks' logos, the rows of a network's page, Discover's rows, search, the page of a title the library lacks (its synopsis, age rating, score and cast, from Seerr) and Request. Pictures of such titles come through Seerr while its Enable Image Caching is on, and from TMDB's picture site, with no key, while it is off. Titles the library lacks are on a network's page, on Discover and in search.
- **Describing what you want.** Neptune has an on-device index that tolerates typos, and AI search where you can bring your own model; its hosted model is paid. Zuno's is paid and not on Apple TV.
- **Trakt.** Infuse syncs one way for free and both ways in its paid tier.

## 7. Live TV and DVR

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Jellyfin Live TV: channels and guide | ✅ | ✅ | ❌ | ❌ | ❌ |
| Record a programme or a series | ✅ | ✅ | ❌ | ❌ | ❌ |
| Pause and rewind live TV | ✅ | ✅ | ❌ | ❌ | 🟡 |
| Captions on live TV | ✅ | ✅ | ❌ | ❌ | ❔ |
| Favorite channels and guide filters | ✅ | ✅ | ❌ | ❌ | 🟡 |
| Change channel without leaving the picture | ✅ | ✅ | ❌ | ❌ | ❔ |
| Several channels on screen at once | ✅ | ❌ | ❌ | ❌ | ❌ |
| IPTV playlist with a guide (M3U, XMLTV) | ✅ | ❌ | 🟡 | ❌ | ✅💲 |
| Xtream Codes | ✅ | ❌ | ❔ | ❌ | ✅💲 |
| Dispatcharr, Tvheadend, Threadfin | ✅ | ❌ | ❌ | ❌ | ❌ |
| Works with no media server at all | ✅ | ❌ | ❌ | ❌ | ❌ |
| Channels made from your own library | ❌ | ❌ | ❌ | ❌ | ✅💲 |
| Live sports scores | 💤 | ❌ | ❌ | ❌ | ❌ |
| Recovers a stalled channel by itself | ✅ | ✅ | ❌ | ❌ | ❔ |
| Type a channel number, go back to the last channel | ❌ | ❔ | ❌ | ❌ | ❔ |

- **This is Remedia's widest lead.** Neptune's developer: "My current focus is on personal media libraries". Zuno's: "True live TV isn't supported", with server Live TV planned. Infuse has open requests and no answer.
- **Remedia.** One layout, a guide grid: the rows of cards called What's On are left out. The guide fills 24 hours at launch and 8 days once Live TV is opened. A paused channel can be rewound about 30 minutes on a direct stream. Captions: CEA-608, teletext, DVB. Recording works on Jellyfin when the user may manage Live TV, with a Recordings screen for upcoming items and series rules. Multiview plays up to four channels.
- **Remedia's Guide.** The channel that keeps playing in the corner is marked in the grid (under Only in Remedia). The box over the channel column says the day at the grid's left edge, TODAY or a weekday, and a day's first half hour says its weekday on the time ruler. As focus moves Up or Down between channels, a small tick on the ruler marks the time the move lands by. A channel's logo is shown as it came, on a light, a dark or a mid-grey tile chosen from the logo itself; a badge that fills its picture keeps its own background, and a channel with no logo shows its name. A source that does not answer keeps its channels and its guide; with no channels to show, the Guide says Unable to Load, with Try Again; and a guide link that fails is named in a small note under the programme's description.
- **Remedia's sources.** A source of the user's own is added, changed (Edit Source) and removed under Settings, Live TV, Live TV Sources; the Jellyfin server's own Live TV is changed in Jellyfin. A Dispatcharr away from home, behind a proxy that lets only its Xtream Codes paths out, is added with the Dispatcharr form all the same: where the address has no Dispatcharr playlist, the username and password typed are tried as an XC login there, and the source is saved as Xtream Codes, which watches and does not record.
- **Jellyfin limits in Remedia.** Jellyfin channels have no groups, so there are no group tabs. An HLS-transcoded channel offers only WebVTT captions and whatever rewind the playlist holds.
- **Moonfin** has a guide with category filters, a quick channel changer, recovery in up to three attempts, rewind where the stream keeps at least a minute, and recording with series rules.
- **Zuno Live** (paid) builds channels from your library and merges your own IPTV into the same guide, with pause and jump to live. It does not use the Jellyfin tuner.
- **Infuse** opens M3U files since 8.5.6; staff say live streaming "will be added in upcoming versions".
- **Xtream Codes in Remedia** is live channels only, never films or series.

## 8. Music, photos and other media

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Music library with a full player | ❌ | ✅ | ❌ | ❌ | ❌ |
| Synced lyrics | ❌ | ❔ | ❌ | ❌ | ❌ |
| Photo libraries and slideshows | ❌ | ❔ | ❔ | ❌ | ❌ |
| Music videos and home videos | ✅ | ✅ | ❔ | ✅ | ✅ |
| Books, comics and audiobooks | ❌ | ✅ | ❌ | ❌ | ❌ |
| Retro games | ❌ | ✅ | ❌ | ❌ | ❌ |

- **Remedia leaves music and photos out by choice.** It is a video app. A server's music and photo libraries are not listed in the sidebar, in Settings or on Home, and there are no photo settings. A Home Videos library that holds both clips and pictures lists only the clips.
- **Neptune** plays music-video libraries only. **Zuno** removed music and photo libraries from the app and is testing a separate music app. **Infuse** describes itself as a video player.
- **Moonfin** reads EPUB, MOBI, AZW, PDF and comic archives, plays audiobooks, and runs retro games through its server plugin.

## 9. Downloads

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| On Apple TV | ❌ | ❌ | ❔ | ✅💲 | ❌ |
| On iPhone and iPad | ✅ | ✅ | ✅ | ✅💲 | ✅💲 |
| On Mac | ❌ | ✅ | ✅ | ❌ | ✅💲 |
| A smaller, converted copy from Jellyfin | ❌ | ❔ | ❔ | ✅💲 | ❌ |
| Keeps new episodes downloaded by itself | ❌ | ✅ | ❔ | 🟡 | ✅💲 |

- **Remedia on iPhone and iPad**: a Download button per title and per season, background transfers with pause and resume, Wi-Fi only unless allowed, a Downloads screen that plays with no server, and watch progress sent to the server on reconnect. From Jellyfin it is always the original file, and the user needs the download right.
- **Neptune** is the only one that downloads on Apple TV, and its server plugin can prepare converted copies. Its iPhone app is still in TestFlight.
- **Moonfin** follows a series and keeps a set number of unwatched episodes; not on Apple TV.

## 10. Parental controls

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| PIN on the app, its settings or a profile | ✅ | ✅ | ✅ | ✅ | ❌ |
| Age-rating limit that hides titles | ✅ | ✅ | ✅ | ✅ | ✅ |
| Kids mode or child profile | ✅ | ✅ | ❔ | ✅ | ✅ |
| Lock to chosen libraries or folders | ✅ | ❔ | ✅ | ✅ | ❔ |

- **Remedia holds each profile to its Jellyfin user's limits, and sets none of its own** (since 2026-11-14). The limits are made in Jellyfin's Dashboard, for the user: a highest rating, titles with no rating blocked, blocked or allowed tags, hours, and which libraries the user has. The app asks the server as whoever is watching, so that user's Home, libraries, rows and search hold only what Jellyfin allows: that is the rating limit and the lock to chosen libraries of the table. A child's profile is a user with such limits, and for it Remedia adds six things. A title from Seerr is shown only when its United States rating is inside the limit; one with no rating, or with a blocked tag, is left out, has no page and cannot be requested. A network's or a studio's All Titles lists Seerr's titles for such a profile too, each judged a page at a time as the list is scrolled, and has no letter bar. The sidebar has no Settings, unless every user on the Apple TV has limits. Content Filtering cannot be paused from the player. Live TV sources added in Settings are not listed. And since 2026-11-16, where such a profile has Settings, it has no iCloud Sync row, and its Sign Out signs out that Apple TV alone, with no offer of All Devices. The PIN is a profile's, four digits, kept on the Apple TV: it is what keeps a child out of an adult's profile, and it is no Jellyfin password. Three things to know. Seerr's titles are judged by the United States ratings TMDB holds, through the server's own table of ratings, so on a server set to another country a user with limits may see nothing from Seerr. Seerr's own website does not apply the limit. And the content filter mutes and skips; it is not a rating gate. Seen in tests and with the remote in the simulator, against a test Jellyfin server and a test Seerr: not on an Apple TV.
- **Moonfin**: a PIN for settings, blocked ratings that work as a ceiling and hide titles everywhere, and a Kids Mode with its own PIN.
- **Infuse**: PIN, allowed ratings, folder restrictions and a search lock.
- **Neptune**: child accounts with an age ceiling and a library allow-list, account and admin PINs.
- **Zuno**: managed profiles with a maturity level; its documentation says "No PIN yet".

## 11. Look and customization

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Themes | ❌ | ✅ | 🟡 | ✅ | ✅ |
| True black | ❌ | ✅ | ❔ | ❔ | ✅ |
| Interface size | ❌ | ✅ | ❔ | ✅ | ❔ |
| Setup wizard for the look | ❌ | ✅ | ❔ | ❔ | ❔ |
| Search inside Settings | ❌ | ✅ | ❔ | ❔ | ❔ |
| Seasonal effects | 🟡 | ✅ | ❔ | ❔ | ❔ |
| Screensaver from your library | ❌ | ✅ | ❔ | ❔ | ❔ |
| Choice of app icon | 🟡 | ❔ | ❔ | ❔ | ✅💲 |
| Interface languages | 8 | not counted | 37 | 3 | 8 |

- **Themes.** Remedia: one look and no theme to pick, since 2026-11-12. Moonfin: a theme store, an editor and an OLED mode. Neptune: nine themes in three colour modes. Zuno: Pure Black, Graphite, Slate and Espresso, with five more paid. Infuse: light and dark.
- **True black.** Remedia has none: its near-black Cinematic theme is left out.
- **Size.** Moonfin scales the whole interface. Neptune's Display Size shows 8, 7, 6 or 5 posters a row.
- **Seasonal.** Remedia has one Halloween easter egg. Moonfin has thirteen effects.
- **Icons.** Remedia offers four on iPhone and Mac; Apple does not accept alternate icons on Apple TV.
- **Languages.** Remedia: English, German, French, Greek, Spanish, Italian, Dutch and Brazilian Portuguese. It follows the Apple TV's own language and has no setting for it. The last four were translated by machine and have not been read by a speaker; Remedia's own screens are translated in all seven.
- **How the apps are built.** Remedia's Apple TV interface is Apple's own UIKit, measured against the Apple TV app. Moonfin is one Flutter codebase for every platform.

## 12. Apple platform features

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Siri | 🟡 | ❔ | ❔ | 🟡 | ❌ |
| HomePod and AirPlay speakers | ✅ | ✅ | ✅ | 🟡 | ❔ |
| iCloud sync of settings and sign-ins | ✅ | ❌ | ✅ | ❌ | ✅ |
| Links that open a title in the app | ✅ | ❔ | ✅ | ❔ | ✅ |
| Widgets on iPhone | ❌ | ❔ | ❔ | ✅💲 | ✅ |

- **Siri.** Remedia answers what tvOS can ask of an app, with a Jellyfin server alone (2026-11-15): a search for a term opens the Search tab with the words typed, a title asked for by its whole name plays, and "Turn on subtitles" turns on full subtitles. Pause, play and "skip ahead two minutes" were answered already. With Remedia open, a press and release of the Siri button and then a held title open the Search tab: seen on an Apple TV (build 20, 2026-11-17). A held "Play (a film) on Remedia" did nothing there the same day, though the app would play a title asked for by its whole name if tvOS sent it, and that is left as it is. "Turn on subtitles" while a film plays turned them on there (2026-11-17). "Play" and a film's name from the Home Screen is for those partners alone. Neptune takes playback commands but cannot start a title by name. Zuno has Siri on iPhone, iPad and Mac, not Apple TV.
- **Speakers.** Remedia uses the system's audio route, so HomePods chosen in tvOS work; there is no picker inside the app. Neptune's developer has acknowledged sync trouble on some tracks.
- **iCloud.** Remedia syncs chosen settings and, encrypted, the Jellyfin sign-in, the Seerr address and the Live TV sources; it is off by default and set per Apple TV, and a new Apple TV is offered the sign-in on its first screen. iCloud signs no Apple TV in by itself, so an Apple TV that was signed out signs in by hand; Sign Out, All Devices still signs out every Apple TV that has iCloud Sync on. A profile with limits has neither the switch nor that choice. The people on Who's Watching stay on each Apple TV. Watch progress stays on the server. Infuse syncs history in its paid tier. Moonfin and Neptune sync through their server plugins instead.
- **Links.** `remedia://play` and `remedia://detail` on Apple TV and Mac.

## 13. Watching together, casting and admin

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Watch together in sync | ❌ | ✅ | ❌ | ❌ | ✅ |
| Control, or be controlled by, other Jellyfin apps | ❌ | ✅ | ❌ | ❔ | 🟡💲 |
| Send video to another device | 🟡 | ✅ | ✅💲 | ❌ | 🟡 |
| Server admin tools | ❌ | 🟡 | ❌ | ✅💲 | 🟡💲 |
| Messages from the server's admin | ❌ | ✅ | ❌ | ❔ | 🟡 |

- **Together.** Moonfin uses Jellyfin's SyncPlay. Zuno has its own "Screenings" that work across servers; hosting is paid. Neptune has announced a Watch Party with no date.
- **Sending video.** Remedia's iPhone and Mac players have an AirPlay button. Moonfin has Google Cast, DLNA and AirPlay. Infuse's AirPlay and Google Cast are paid.
- **Admin.** Moonfin's admin panel is on phones, tablets, desktop and web, not TV. Neptune has a paid admin console. Zuno has a paid dashboard on iPhone and iPad.

## 14. Privacy, diagnostics and updates

| | Remedia | Moonfin | Infuse | Neptune | Zuno |
|---|---|---|---|---|---|
| Crash reports stay off the developer's servers | 🟡 | ✅ | ❔ | ❔ | ❔ |
| A switch to turn reporting off | ❌ | ✅ | ❔ | ❔ | ❔ |
| Tells you an update is available | ❌ | ✅ | ❔ | ❔ | ❔ |

- **Remedia** has the inherited Sentry reporting, which sends to the developer's project in release builds and has no off switch. The key in this repository is a placeholder, so there is nowhere for a report to go today. Before a release this needs a decision: remove it, or add a key and a switch.
- **Moonfin** uploads crash reports to the user's own server and has a switch.
- **A log on request.** Remedia has Send Log under Settings, About while a Jellyfin server is signed in. It posts the app's setup and recent log to that server, which keeps it with its own logs for three days unless its log retention is changed, and `Scripts/fetch-log.sh` fetches it on the Mac, by the name the Apple TV shows once it is sent. Tokens, the query string of any address, the server's address and all of a path but its last part are taken out first. The inherited Send Diagnostics sends the same report to the old app's server and is hidden in Remedia. For each title that plays, the log also has two lines from the player itself (2026-11-12): what it found in the file (container, codec, size, frame rate, the range with its Dolby Vision profile and enhancement layer), who decodes the picture and what it is shown as, what the TV takes and whether it is in HDR, then which sound track plays, how it leaves (copied, decoded and encoded anew, without its Atmos, not played at all) and what tvOS says of the sound output. They name no title, file, address or language. Until then the log had only the server's word for a file, which is also what the badges show, so a wrong badge and a wrong playback read the same. A title played as the server's conversion has no such lines. Checked in tests and on a clip in the simulator; not yet on an Apple TV. What the other four offer here was not looked up.
- **What's New.** Remedia has no release notes of its own yet. The old app's were hidden on 2026-11-10 and taken out on 2026-11-17: Settings, About has no Changelog, and no What's New panel follows an update.

## What to build, in order

Ordered by how much a Jellyfin user on an Apple TV would feel it, with the apps that already have it.

Ideas of our own, which are not about catching up with anyone, are in [IDEAS.md](IDEAS.md).

**First: what would lose someone on day one**

1. **Keep a second address** for away from home. *(Infuse, Neptune, Zuno.)* Finding the server on the network is in since 2026-11-13.
2. **More than one Jellyfin server.** *(Moonfin, Infuse, Neptune, Zuno.)* Remedia signs in to one. Switching user, with a "Who's Watching?" screen, is in since 2026-11-14.
3. **Subtitle style settings in the app.** *(Moonfin, Infuse, Neptune, Zuno.)*
4. **Skip markers from a public database on Jellyfin.** It needs a client: the inherited one ran only for Plex and went with Plex's code. *(Infuse, Neptune.)*
5. **A Skip Preview button.** The segment is already read. *(Moonfin, Infuse, Neptune.)*

**Second: what the best of them have**

6. **A list of the user's own requests with their status, and a choice of seasons.** Discover and a search that finds what can be requested are in (2026-11-13), through Seerr. *(Moonfin, Neptune, Zuno.)*
7. **Review scores, trending titles and trivia without the old app's servers**: a small backend, or the user's own TMDB key. Decide which before building anything on it.
8. **Remember audio and subtitle choices per series**, and write the choice back to Jellyfin. *(Infuse, Neptune, Zuno.)*
9. **Chapter marks on the bar, and zoom or aspect modes.** *(Moonfin, Infuse, Neptune, Zuno between them.)*
10. **A watchlist on Jellyfin.** *(Zuno; Neptune's Pins.)*
11. **Watch together.** *(Moonfin, Zuno.)*
12. **Trailers and pre-rolls before a movie from Jellyfin.** *(Moonfin.)*
13. **Hide spoilers, upcoming episodes, theme music.** *(Infuse, Neptune, Zuno.)*
14. **True black, more themes, interface size.** *(Moonfin, Neptune, Zuno.)*
15. **Apple TV user profiles for Jellyfin.** *(Infuse.)* Siri's part is built (2026-11-15): search by voice opens Search on an Apple TV, and a title asked for by voice does not reach the app (2026-11-17).
16. **Disc images.** *(Infuse, Neptune.)* Depends on the engine.
17. **Two subtitle tracks at once.** *(Moonfin only.)* The engine holds one selection.

**Third: reach**

18. **Ship it.** A TestFlight build, a real Apple TV, a real Jellyfin server. Build 0.1.0 (1) went to TestFlight on 2026-11-10 (`Scripts/testflight.sh`), and TestFlight builds had run on an Apple TV against a real Jellyfin server by 2026-11-12 (the notes of section 1). Not released.
19. **More languages.** Infuse has 37.
20. **tvOS 18.** The others run there; Remedia needs 26 because the video libraries are built for it.
21. **Downloads on Mac and Apple TV; converted downloads.** *(Infuse, Moonfin, Zuno on Mac; Neptune on Apple TV.)*
22. **Trakt.** *(Infuse, Zuno.)*

## Only in Remedia

Against these five, on Jellyfin.

**Remedia alone**

- The Home hero that dissolves into the artwork behind the rows.

**Where Remedia differs from the app it began as, on purpose**

The old app here is the code Remedia inherited; that app today was not looked at.

- Continue Watching shows ten titles, and a series once, on cards four across where the old app has five.
- A Continue Watching card's line says what a press will get: "Next · S1, E2" for an episode not started, and what is left of a title in progress ("S1, E2 · 35m left", "1h 19m left"). The old app writes "S1, E2 · 35m" for both. Where its picture is bright, the card is shaded under the line.
- On the Apple TV Home screen, Top Shelf lists every title as a large 16:9 card where the old app has posters: the title's wide picture with its logo in the lower left corner, or its name in letters, and "Show · Episode" under the card in focus. Continue Watching's cards carry tvOS's progress bar. Recently Added follows as cards with no bar, and leads as cards when nothing is in progress. It is the ten newest titles of every library, by the date the server says each was added (a show by its newest episode), that the row above does not show; the old app lists each library's in the sidebar's order, so a first library with ten new films fills the row. A show with an episode in Continue Watching is not listed again in Recently Added. The pictures of the Full Screen carousel are made only in the Full Screen style, where the old app makes them at every refresh whatever the style. The setting reads Cards where the old app's reads Posters. Checked in tests and walked in the simulator with the remote, on a stand-in server and on a throwaway Jellyfin with real artwork; not yet on an Apple TV or on a real server.
- Home and the sidebar are drawn at a start from a copy of what they last showed, kept on the Apple TV for each user, while the server is read. A server that cannot be reached leaves them up, and with nothing to show Home says Unable to Load, with Try Again. A profile with limits keeps no copy.
- A title added to a Jellyfin server while the app is open is on Home's rows, and on Top Shelf, within about a minute. Once a minute, while a page is on screen, the app asks the server one small thing: its newest film or episode and how many it holds. When that is no longer what it remembered, it reads its rows again. The old app reads a Jellyfin server's rows at launch, on coming to the front and after a watch-state change, and takes a timed look only at a Plex server. No look is taken while a film, an episode or a channel plays, while Who's Watching is up, or while the app is not in front. Checked in tests, and in the simulator against a throwaway Jellyfin 12.4; not yet on an Apple TV or a real server.
- A small card in the top right corner says when a title is added to a Jellyfin server while the app is open: every new movie, new episodes of a show you have watched an episode of (one card a show, and none for it again until twelve hours pass with no new episode), and a film or a show you asked for in Seerr (a film's card then says "You asked for it"). More than three at once are one card that counts them. A title you have already watched or started has none, so a watched film whose file is replaced by a better copy brings no card, and a film that sits in two libraries has one, whether its copies arrive together or hours apart. A card is for a title in a library the sidebar shows. It stays six seconds, takes neither focus nor a press, and is not shown over a film, an episode, a channel or Who's Watching, nor while a channel plays in the Guide's corner: it waits for a page. Settings, Appearance, New Title Cards switches the cards off. The old app has none. Checked in tests, and in the simulator against a throwaway Jellyfin 12.4 and a throwaway Seerr 3.5; not yet on an Apple TV or a real server.
- A library's own Continue Watching row shows the fifteen titles watched last, and a show once, by the episode watched last. The old app lists up to 24 as the server sends them, every episode in progress, the ones left halfway first. Checked in tests on a stand-in library; not yet on a real server or an Apple TV.
- The next episode of a show you are in the middle of stands in Continue Watching where the show's last watch puts it, however many titles are in progress: on Home, on Top Shelf and in a library's own row. The old app lists the titles in progress first and cuts the list (at forty here, at twenty-four on a library's page), so an account with that many has no next episode in the row. A show is still listed once: by its episode in progress or its next episode, whichever was watched last. Checked in tests, and in the simulator against a throwaway Jellyfin 12.4; not yet on an Apple TV or a real server.
- A title with no critic score shows its community rating under its name.
- Progress bars move: the bar on a card, the one in the detail page's Play button and the season line on a show's page fill in when their screen arrives and glide when their value changes. The season line fills as one bar (2026-11-11): a single front runs along it through the episodes in order, when the page arrives, once the rail has slid to another season, and when progress changes, forward or back. One set of timings (`RemediaMotion`), still when you scroll, and off with Reduce Motion. Checked in tests; the season line was also watched in recordings of the simulator, the others not yet on a screen. Its one flow was drawn at five moments from the real views in the simulator, and has not been on an Apple TV.
- A title's artwork dissolves into its theme video, and the video dissolves back into the artwork when the title is left, the page changes or a menu opens over it: on Home's hero, a title's page, an episode's and a season's, in the 0.35 seconds the app's other motion takes, with the clip still playing while it goes. The old app's way in is a quarter of a second with most of it over in a tenth, and its way out is a cut. Checked in tests and filmed in the simulator against a throwaway Jellyfin; not yet on an Apple TV.
- A title rested on in a top picture for three seconds plays its trailer there, where the server has one as a file, then each of its theme videos once, and the top picture then moves on. A film's or a show's own page plays the same clips behind it and ends on its picture. Every clip starts muted, and a sound button switches its sound on and off. Settings, Appearance, Teasers has a switch for each place. The code Remedia inherited plays no trailer in either place, and loops one theme video.
- The app opens on Remedia's own five-second film, with its sound, once for each start: the R is painted in over three notes, and the film hands over by zooming through the R's opening onto the app. It plays over the app's first seconds while the app loads beneath it, so nothing waits. Any button of the remote ends it and does nothing else. There is no film with Reduce Motion on, or when the start asks for a title (a Top Shelf card, a link, Siri). The old app has no such film. Checked in tests and watched in the simulator, where its sound played through the Mac; not yet on an Apple TV.
- Each person can have a profile, on Jellyfin: a user of the server saved on the Apple TV, picked on a "Who's Watching?" screen when the app opens, from the sidebar's top row or with a held Play/Pause, with a four-digit PIN and a picture of its own if wanted, or one user the app opens as without asking. A profile is held to its Jellyfin user's limits, in the library and in what Seerr lists, and a user with limits has no Settings. The old app's profiles are Plex Home's. Seen in tests and in the simulator; not on an Apple TV.
- Search and Discover are one page. With nothing typed, the Search tab shows Discover's top picture and rows under tvOS's search keys; from two letters it shows the results. The old app has a sidebar row for each, and its Search page at rest is Recently Searched alone. Seen in the simulator with the remote, never on an Apple TV.
- Genres are a way in. The Search page at rest has a row of genre cards, and each opens a page of that genre's titles: the best unwatched, what can be requested, and all of them from A to Z. The old app has genre shelves in its search results only. Seen in the simulator with the remote, never on an Apple TV.
- Home has Find something to watch: three questions (Movie or Show, a length, a mood), then up to three unwatched titles to play, the best rated first. The code Remedia inherited has nothing of the kind.
- A movie library has a Time Machine, a row under the library in the sidebar: a full-screen console for the library's films by decade and by year, each on a shelf as the case of its time, a film reel, a tape or a disc case. The code Remedia inherited has none.
- The library has Journeys: a theme's eight best rated films, in the order they were made, with how far along you are and one Play that starts or continues it. They open from a row under the first movie library in the sidebar, or from a row on the Search page. The code Remedia inherited has none.
- A log goes to the user's own Jellyfin server (Send Log), not to the developer's.
- The log says how a title played, from the player itself: two lines a title, with the file as the player found it, what reached the TV and what reached the receiver. The old app's log has the server's word for the file. Checked in tests and on a clip in the simulator; not yet on an Apple TV.
- A title says DV where the player plays it as Dolby Vision though the server calls its Dolby Vision record invalid: profile 8 with a base layer of kind 6, which Dolby's rules do not have and the engine plays as 8.1. Its page has the DV badge, and the player's Details has the Dolby Vision row with "Playing As" under it. The old app shows the base layer's range for every record the server calls invalid, so HDR on a title that plays as Dolby Vision. Any other such record keeps the base layer's range here too. One such title was seen playing as Dolby Vision on an Apple TV (2026-11-12), under the old words; the new ones are checked in tests only.
- Scrub pictures from Jellyfin's trickplay are asked for one at a time, the newest scrub step next, and each sheet is downloaded once; a picture shows when it lands, a title that plays as the server's conversion has them too, and the log says once a title where they come from. The old app asks for a sheet with every scrub step, shows whichever answer lands last, and has no scrub picture on a transcode. Checked in tests, and filmed in the simulator against a throwaway Jellyfin 12.4.0 with trickplay switched on; not yet seen on an Apple TV. One real server had made no trickplay pictures on 2026-11-13 (0 of 30,032 films and episodes), so there the picture is still the engine's frame until trickplay is switched on in Jellyfin's dashboard.
- The player has no Quality button. Quality is set in Settings, Playback, for home and for away. The old app's player can also change it, for the session. Live TV keeps the button on a channel with more than one stream, where it picks between them. Checked in a test and with the remote in the simulator, over a clip playing; not yet on an Apple TV.
- Live TV has one layout, the Guide: every channel against the time. The old app opens on What's On, rows of cards of what is on now, and offers the Guide as its other layout, in Settings and from the sidebar's Live TV row. Neither offers a layout here, and a layout an older build saved is passed over. Multiview's Add More still lists those rows. Checked in tests and walked in the simulator on a made-up source; not yet on an Apple TV.
- In the Guide, the channel that keeps playing in the corner is marked: its whole row is a little brighter, its box and its programme that is on now wear a white outline, and the programme a tag that says Watching, or a play glyph alone where its line has no room for the word. The corner picture wears a white outline while it has focus, and Up from the row of pills reaches it. In the old app nothing in the grid marks that channel, the picture in focus is a twenty-fifth larger with a brighter hairline, and only Menu from the grid goes to it. Select on the channel's row, or on the picture, takes it back full screen with no new tune in both. Checked in tests and walked in the simulator on a made-up source; not yet on an Apple TV, and never with a swipe.
- In the Guide, the box over the channel column says the day at the grid's left edge, TODAY or a weekday, and follows it past midnight, and a day's first half hour says its weekday. The old app writes the box from the clock, so once the grid has been moved into tomorrow a guide that changes puts TODAY back beside tomorrow's programmes, and its ruler says a time and no day. A small tick on the ruler marks the time a move Up or Down between channels lands by, which nothing in the old app's grid shows. And a channel's logo is shown as it came, on a tile chosen from the logo itself, light under dark ink and dark under light, where the old app turns a dark transparent logo white.
- A Live TV source of your own can be changed after it is added: its page in Settings has Edit Source, which opens the form it was added with, filled in, and Save checks the connection before anything changes. A source saved under a new link keeps its name, and its channels keep their place among the favourites and the recent channels. The old app's page for a source has Remove Source alone. And a removed source is gone at once: the old app takes it off the list only when every other source has answered a connection check, a channel load still running can bring its channels back, and the Guide goes on saying "Guide data unavailable" under its name. Checked in tests and with the remote in the simulator, on made-up playlists; not yet on an Apple TV or against a real provider.
- A title's page has three buttons: Play, Watched and More. More lists the rest by name (Shuffle, Add to Favorites, Details, Play Version, Go to Show, and on a film or a show Explore Related), and the line of cast beside the buttons is gone. The old app has a round icon for each, five on a show. A page with one other action keeps it as its own button: the season page (Details), and an episode's own page (Go to Show) until the episode has a second file. That page no longer shows the Watchlist button a Jellyfin server cannot answer. In the carousel, focus lands on Play when More's list closes, as it does after the inherited lists there; on a title's own page it returns to More. Nothing on the page shows that a title was made a favorite. Checked in tests and drawn in the simulator, not yet watched in the running app.
- While the Watched button under a film or a show is in focus, a line beside the buttons says what a press will do ("Mark as Watched", "Mark as Unwatched"). On a film a press changes the mark at once, and a mark the server refuses goes back, with a line that says why; on a show a press still asks first.
- Holding Select on a tile or an episode offers what to do with the title: play it from the beginning, open it, go to its show, add it to a playlist, mark it watched, take it off Continue Watching. The old app's menu also has Refresh Metadata, Go to Episode (the season's list at that episode, where More Info opens the episode's own page) and, for an account allowed to, Delete.
- A show's page opens as a season timeline: the seasons, a progress line with a point per episode and six episodes, all on its first screen.
- A collection opens as a page of its own. Its wide picture is across the top, drawn as Home's hero draws one, with the word Collection, its name, a line of what it holds (how many films or series, the years, the whole running time, two genres, the age rating), its description, a bar for how far through it you are, and at the top right the logo of the title in focus, or its name in letters when it has no logo: the title Play starts while focus is on a button. Play names the title to watch next ("Resume Slingshot", "Play Aphelion", "Play Again") and carries on through the films after it, and Shuffle, for the films, is beside it. The titles are a row of posters in release order, each with its year and running time under it, and past twelve titles a row for each decade; the first row rests under the whole header, so the logo is in sight while focus is in it. A collection with no picture of its own borrows the wide picture of its title to watch next. The old app opens a collection as its name over a grid of posters. Checked in tests and with the remote in the simulator, on stand-in collections and on a throwaway Jellyfin server with real artwork; not yet on an Apple TV or a real library.
- Under a title, Related is the last row, below Cast & Crew and the information. Cast & Crew lists the cast first, then a hairline, then the crew: the directors and the writers. The old app has Related above the cast, lists the directors first and shows no writers.
- A title's Related row starts with the collections it is part of, then a hairline, then the titles its server calls related. Selecting a collection there opens its page. The old app's row lists only the related titles. A Jellyfin server is asked once more for each page; a film or series in no collection has the row as it was. Checked in tests and with the remote in the simulator, on a throwaway Jellyfin with real artwork; not yet on an Apple TV or on a real server.
- Under a poster of that row, one line says why the title is there, the first of four that holds: the same director ("Same director: …"), a cast member both titles have ("With …"), the same studio, or a genre both have. A row in which a poster has such a line is taller by that line's band, and a row with none is as it was. The old app's row gives no reason. The server is asked nothing new: the request for a title's related titles asks for three fields more. Checked in tests and with the remote in the simulator, on a throwaway Jellyfin with made-up films; not yet on an Apple TV or on a real server.
- A film or a show has a related map: More on its page lists Explore Related, which opens the title's poster in the middle of a screen with up to six related titles round it, each joined to it by a line with the word for why it is there (the same collection, director, cast, studio or genre, or Similar where none of them holds). Selecting a related title moves it to the middle with its own six, selecting the middle opens its page, Play/Pause plays the title in focus, and Menu goes back one title. None of the other four apps describes such a map. Seen in tests and with the remote in a simulator against a throwaway Jellyfin of made-up films; not yet on an Apple TV. From build 33 a Home button under the middle poster closes the map and whatever it was opened over, and shows Home.
- A film of a collection is followed by that collection's next film: Up Next opens at the film's credits, or one countdown before its end where the server marks no credits, and asks. It waits for the remote and does not count down, where after an episode it starts the next one by itself, and Dismiss after the film is over closes the player. The old app offers nothing after a film unless it was started from a playlist. A film in several collections is followed by the next film of the smallest one that has a film after it, and the last film of a collection by nothing. The list is found while the film's stream is, and a start waits for it 0.4 seconds at most. Checked in tests, the credits case on a real file in the engine with its credits marked, and with the remote in the simulator on a throwaway Jellyfin, where no film has its credits marked. Not yet on an Apple TV.
- A film that nothing follows, and a show's last episode, end on one title you may also like: the Up Next card comes up at the credits headed "You May Also Like", with one film (after a film) or one show (after a show) of the library that was never played, a line for why it is there (the same director, a shared cast member, the same studio, a genre), and Play and Dismiss. It waits for the remote and does not count down; Play on a show starts the episode its page would start. The old app offers nothing there and closes the player. It asks the Jellyfin server alone, for the titles it calls similar; a title with nothing to offer, or a server slower than four seconds, ends as before. Checked in tests and with the remote in the simulator on a throwaway Jellyfin, in English and German. Not yet on an Apple TV.
- While a film plays as part of a collection, the player's rail says Collection, where the old app says Playlist for every list. And a skip button (Skip Intro, Skip Credits) has the screen and focus to itself from the moment it is offered, a title's start included, so one press skips: the old app keeps it small among the controls a title opens with, for eight seconds, where Select pauses. A skip button offered with the controls away is drawn, as in the old app since its own fix of 2026-11-10. Checked in tests, and walked in the simulator against a throwaway Jellyfin whose intro and credits marks a pass-through answered; not yet on an Apple TV.
- A movie library's collections have a row of their own in the sidebar, set in under the library's: a page of the collections' posters alone, from A to Z, with the letters. The old app reaches them from the library's page, as a row and as a view of its list, which Remedia keeps as well. The row is there only for a Jellyfin movie library that has a collection, it goes where its library goes, and a library hidden from the sidebar takes the row and its page with it. A server is asked again about its libraries' collections once an answer is ten minutes old. Checked in tests and with the remote in the simulator, on a throwaway Jellyfin with seven collections and two movie libraries; not yet on an Apple TV, on a real server, or on a library with hundreds of collections. A Time Machine row, and under the first movie library a Journeys row, are set in there too, and in the open sidebar a fine line joins the library's row to the rows under it.
- With a library's View set to Collections, its list is the collections and the Collections row is not over it. The old app keeps the row there, so every collection is on the page twice, one above the other. The row is back with the titles, and the page stays on the list's header as the view changes: where nothing but that row was between the hero and the list, the header rests 64 pt higher in the one view than in the other, and goes there at once. Checked in tests and with the remote in the simulator, filmed both ways on a throwaway Jellyfin with seven collections; not yet on an Apple TV, on a server in use, or with a show library on a real server.
- A collection the server holds twice is listed once. A Jellyfin server can hold two box sets with the same titles in them, under one name or under two, and the old app lists both. Two box sets that hold as many titles and have one name, or one TMDB id, are one tile here: in a library's Collections row and view, on the sidebar's Collections page and in a title's Related row. The one with a wide picture stays, where the first stood. Search already listed such a pair once, by the inherited rule that no title is on two shelves. Collections that differ in size are each listed, and so are two of one size that share neither a name nor a TMDB id. Counted on one real server on 2026-11-13: of 354 box sets 25 were a tile too many, ten under their twin's name and fifteen under another name with the same TMDB id. Checked in tests and with the remote in the simulator, on a throwaway Jellyfin given twins by hand; not yet on an Apple TV or on that real server.
- Cast & Crew stops at twelve people: the crew keeps up to four of the places, directors before writers, and each group takes the places the other leaves. The old app lists everyone the server names. There is no About row either: its three cards repeated the synopsis, the age rating and the scores from the top of the page, and the full synopsis and every score are still one Select away (the information, or Details under More). The old app has it on every title. A title with nothing else under it (no cast, trailer, extra or collection) still opens on About.
- A person in focus in a title's Cast & Crew row is answered with where the profile watching has seen them: beside the row's heading, a poster and "You watched (name) in (title)", with the character they played where the credit names one. The inherited row has no such line.
- Holding Up or Down in a library sorted by title lands on the A to Z letters, at the next one that way. The old app hides the letters and scrolls faster. Checked in tests and watched in the simulator; not yet tried on an Apple TV. While the arrow stays held on the letters, the strip widens to show the letter in focus, large, between its neighbours.
- A library opens from A to Z, so its letters are there, and a sort chosen for it is kept. The old app opens it on Recently Added and loses a Jellyfin user's chosen sort each time the app starts. Checked in tests and watched in the simulator against Jellyfin's demo server; not yet tried on an Apple TV.
- A movie or show library's page has no Recently Added row: its hero shows those titles. Continue Watching stays under the hero, then the list. A page with no hero (switched off in Settings, or no new title has a backdrop) keeps the row. The old app lists the row under the hero as well. Checked in tests and with the remote in the simulator, on a stand-in library; not yet on an Apple TV or a real server.
- A show library lists its shows as landscape cards, four across, where the old app has posters, six across: the show's wide picture with its logo, or its name when it has none, and the episodes left or a tick in the corner. Shows are still posters in the library's Collections view, on Home's rows, in Search, in Favorites and on a collection's page, and a movie library is posters throughout. Checked in tests and with the remote in the simulator, on a stand-in server of 900 shows (the letters, a fast scroll, every sort, the view menu, the long-press menu, a show's page and back); not yet on an Apple TV or a real server.
- A film or a show with no poster wears a cover set in type: its title, large, with its year under it, on a muted colour from its backdrop. The old app shows a faint glyph over a small grey title. A poster in focus casts a soft light in its cover's colour onto the shelf under it, and a collection's poster stands on two slim edges, which fan out a little in focus to show the covers of its next films.
- Small motions say where things go. A menu has one highlight, which glides between neighbouring rows, where each row of the old app's menu paints its own. A library filter's posters that still match glide to their new places. A cast member's photo is carried into the person's page, and back. Play on a title's page keeps the page's picture up until the film takes over. And while Select is held on a poster, a line traces its top corner until the menu opens. Each takes its timing from the app's one set (`RemediaMotion`), and with Reduce Motion on each change is made at once, with no motion.

**Remedia, and described by none of the other four**

- Four live channels on screen at once.
- Live TV from Tvheadend, Dispatcharr and Threadfin, and Live TV with no media server at all.
- Muting language and skipping scenes on the device, from subtitles or an imported list.
- Subtitles written on the device from the speech.
- Teletext, with a page picker.
- Most of a Profile 7 FEL title's enhancement layer kept. Infuse plays no Profile 7; Neptune and Zuno drop the layer; Moonfin does not say.

## Switched off until Remedia has a backend

These are in the code and call the old app's servers, which Remedia never does. Each needs a backend of Remedia's own, or the user's own API key.

- The "Trending" source for the Home hero. It is the hero's default, so its setting stays and reads "Automatic": with no backend it shows titles from Home's rows.
- Extra review scores beyond what the server has. The setting that picks which score leads is hidden.
- Title logos and text-free backdrops from TMDB.
- Trivia and the TMDB cast in the player's Insights pane.
- Biographies from TMDB on person pages.
- Live sports scores in Live TV.
- "Send Diagnostics" in Settings. The row is hidden. Send Log, which needs no backend, stands in for it.

One switch stands for the backend, `RemediaScope.backend`, and it is off. The two hidden settings follow it. The hero's wording is the String Catalog's English for the key "Trending".

Nothing reaches the placeholder addresses from a real device, going by the code: every request to the backend has to be signed, Remedia has no signing key, and an unsigned request is refused before it is sent. The simulator cannot sign, so there the requests go out and fail to resolve. That is what its log shows at every Home load and every playback, and it is not what a device does.

## Built for Plex only

These worked only with a Plex server, so none of them works in Remedia, whose Plex code was taken out on 2026-11-17. Where a screen for one is still in the code, it has nothing from Jellyfin to show. Each is either worth rebuilding for Jellyfin or worth leaving out.

- Watchlist.
- Personalized Recommendations row, and Year in Review: full-screen pages of the year that read a Plex server. Remedia's own section for the year reads a Jellyfin server (Your year, above).
- Community marker database (introdb.app) for intros, recaps and credits.
- Trailers Before Movies.
- Downloads converted to a smaller size (the Download Quality setting on iPhone).
- Plex Home's profile switcher, "Profile Picker on Launch" and profile PINs. Remedia has profiles of its own, for Jellyfin users.
- Common Sense Media age advisory, and critic review excerpts.
- Collections pinned to Home or a library, and the Collection row on a detail page.
- The Folders toggle on a movie or show library.
- The "Known For" row on a person page.
- Audio and subtitle choices saved per title on the server.
- Two extra library sorts by quality.
- Discovery rows on a library's page (Top Rated, Rediscover, Similar Items), and the Discovery Rows setting that hides them. A Jellyfin library's page has Continue Watching and Recently Added; a movie or show library's leaves Recently Added to its hero.
- The cast list fallback in the Insights pane.

## Not verified

- The Remedia column comes from reading code, and code that is present can still fail on a device. Where a part was checked in tests, walked in the simulator or tried on an Apple TV, its note says so.
- The first part that was looked at was getting connected and the settings pages, and only in the simulator: the setup screen on Apple TV, and on iPhone the sign-in prompt, the Jellyfin form, the Account page, the Playback and Downloads settings and the empty Live TV tab. The Mac app's version was built and not opened.
- Remedia was first signed in to a real server on 2026-11-10: a Jellyfin 12.4 server, in the Apple TV simulator. Seen working there: the sidebar with the server's libraries, search, a library page, detail pages with the server's logo art, a trailer card and a Related row, the server's Live TV channels and guide loading, and one H.264 episode resumed and played directly with its start and stop reported to the server. Later that day the Continue Watching rule ran on the same server's data: the server sent 40 titles, and Home and Top Shelf listed ten. Not seen there: subtitles, HDR or Dolby Vision, a transcode, Live TV playback, the iPhone or Mac app signed in.
- On a real Apple TV Remedia runs as TestFlight builds. What was tried there is said where this page says so: for the player, in the notes under the tables of section 1 (eleven titles, 2026-11-12). The simulator cannot decode H.264 in hardware, so the episode above played through the engine's software path, which is not the path a device takes.
- The simulator does not behave like an Apple TV for focus and the remote.
- The season timeline on a show's page (2026-11-10) has been seen only in the simulator, with a made-up show: its layout in pictures, its focus moves through simulated presses.
- The order of the rows under a title, and the cast before the crew (2026-11-11), have been seen only in the simulator, with a made-up movie and show: in pictures, and walked row by row with presses of the simulator's remote. No real server's cast list has been through it. The same holds for the rail of twelve and the page without About (2026-11-11).
- A release build was first started in the simulator (2026-11-10): it reached the setup screen, and its log showed nothing from the crash reporter with the placeholder key. Build 0.1.0 (1) was uploaded to TestFlight on 2026-11-10 (`Scripts/testflight.sh`) and Apple's upload checks raised nothing. TestFlight builds are release builds (the script archives the Release configuration) and run on an Apple TV, as said above.
- Send Log was first run in the simulator, against a stand-in server on the Mac (2026-11-10): the row, its messages, the upload, and `Scripts/fetch-log.sh` fetching the file back. A log has since been sent to a real Jellyfin server and fetched from it (2026-11-20); which device sent it is not recorded.
- Subtitles while muted (2026-11-12) have been seen only in the simulator, with the mute marked by a small tool standing in for tvOS, which writes what tvOS 27.2 writes. On an Apple TV they did not come on in build 6, and the cause is open until a log from one says what a mute found.
- iCloud Sync in a build signed for the store. Remedia's CloudKit record type has to be put in Production by hand (the steps are `CloudKit/README.md`); until that has taken, sign-ins do not sync from a TestFlight build and the Settings row reads On, Settings Only. The steps were done on 2026-11-21, and whether they took has not been seen. Settings use the key-value store and need no schema. Nobody has seen CloudKit answer a Remedia build, and the offer on a new Apple TV's first screen (2026-11-16) has been seen only in the simulator, against a stand-in for iCloud.
- Whether `.strm` items from Jellyfin play.
- How AV1 with HDR10 plays in Remedia. AV1 with Dolby Vision was tried: see 1.2.
- Whether the inherited trivia, scores and extra ratings work for Jellyfin titles; they were read, not tried.
- Competitor cells rest on what each maker publishes. None of the four was installed.
- Infuse research was cut short; its ❔ cells are the least certain on this page.
- Reddit could not be read directly; threads were read through an archive.

## Sources

Collected on 2026-11-10.

**Remedia**

- This repository: `README.md` and `CLAUDE.md` as they stood when Remedia began, and the code itself.
- AetherEngine: <https://github.com/superuser404notfound/AetherEngine>

**Moonfin**

- Wiki: <https://github.com/Moonfin-Client/Moonfin-Core/wiki> (Features, Playback and Codecs, Downloads, User Guide, Installation, Getting Started), revision of 2026-11-04.
- App Store: <https://apps.apple.com/app/moonfin/id6761283970>

**Infuse**

- Product page: <https://firecore.com/infuse>
- Release notes: <https://firecore.com/releases>
- App Store: <https://apps.apple.com/us/app/infuse/id1136220934>
- Streaming from Plex, Emby and Jellyfin: <https://support.firecore.com/hc/en-us/articles/360006462093-Streaming-from-Plex-Emby-and-Jellyfin>
- Audio options: <https://support.firecore.com/hc/en-us/articles/217735707-Audio-Options-Capabilities>
- Settings overview: <https://support.firecore.com/hc/en-us/articles/360015608854-Settings-Overview>
- Subtitles: <https://support.firecore.com/hc/en-us/articles/215090967-Using-Subtitles>
- 8.5 release thread (transcoding): <https://community.firecore.com/t/infuse-8-5-smarter-streaming/60410>
- 8.4 (skip databases, extras): <https://firecore.com/blog/infuse-84-extras-intros-and-favorites>
- Quick Connect request: <https://community.firecore.com/t/add-jellyfin-quickconnect-login-feature/49024>
- Trickplay request: <https://community.firecore.com/t/support-jellyfin-trickplay-feature/48999>
- Live TV request: <https://community.firecore.com/t/support-plex-emby-jellyfins-live-tv/59582>
- Dolby Vision Profile 7 thread: <https://community.firecore.com/t/dolby-vision-profile-7-8-support-ts-mkv-files/19713?page=99>
- AV1 and HDR on Apple TV: <https://community.firecore.com/t/apple-4k-tv-no-hdr-playback-av1-codec/59218>
- Player engine: <https://community.firecore.com/t/what-player-does-infuse-use/38003>

**Neptune**

- Documentation: <https://docs.neptuneplayer.com> (codecs, HDR, audio, subtitles, playback menu, skip intros, Up Next, backends, profiles, Neptune Pro)
- Newsroom: <https://news.neptuneplayer.com> (versions 1.0 to 1.4.3, July 2026 update)
- App Store: <https://apps.apple.com/us/app/neptune-media-player/id6756797773>
- Developer's format table, February 2026: <https://www.reddit.com/r/jellyfin/comments/1r6cnfc/neptune_for_tvos_beta_review_trident_player_uiux/>
- No Live TV, developer, 2026-11-01: <https://www.reddit.com/r/jellyfin/comments/1xksljw/neptune_jellyfin_player_iptv/>

**Zuno**

- Documentation: <https://docs.zunoplayer.app> (supported formats, Apple TV formats, streaming and quality, subtitles, playback, Jellyfin, multiple servers, Zuno Live, Zuno Pro, all settings, platform comparison)
- App Store: <https://apps.apple.com/us/app/zuno-media-player/id6759619793>
- Website: <https://www.zunoplayer.app>
- Developer on Profile 7 and FEL, 2026-11-04: <https://www.reddit.com/r/appletv/comments/1xnup71/comment/19s580wswadic/>
- Developer on TrueHD Atmos and patents, 2026-10-27: <https://www.reddit.com/r/appletv/comments/1xgvpxo/native_player_20_brings_lossless_truehd_atmos_and/19rqmksoqz0sg/>
- Developer on Live TV, 2026-07-24: <https://www.reddit.com/r/ZunoPlayer/comments/1v4qekq/>

**Independent**

- Perfect Media Server, Apple TV clients for Jellyfin (updated 2026-07-09): <https://perfectmediaserver.com/jellyfinjune/clients/tvos/>

## Keeping this page current

- When a feature lands in Remedia, change its mark in the same commit and move it out of "What to build".
- When a row is tested on a real Apple TV with a real Jellyfin server, say so in the note under its table.
- Re-read the four apps' release notes before each Remedia release and put the date at the top.
- Judge every row on Jellyfin. A feature that only works on Plex is a ❌ here.
