<div align="center">

<img src="Branding/remedia-logo.png" alt="Remedia" width="180">

# Remedia

A native Apple TV app for Jellyfin, and an app for Apple Vision Pro.

</div>

---

The principle behind every screen: fewer choices on screen, but better choices at every step. Large artwork, minimal navigation, prominent Continue Watching, and a strong visual hierarchy.

**Status:** Remedia is on the App Store for Apple TV: [Download on the App Store](https://apps.apple.com/app/remedia/id6833260562). New builds go to TestFlight for testing first. The Apple Vision Pro app is not on the App Store yet: it goes to TestFlight first. It browses the same libraries in a window, plays a title in a window in your room or in a dark full-immersion cinema, and shows Live TV, up to four channels at once.

## What it does, and what it leaves out

- **Home**: a large picture across the top that plays a title's trailer and theme videos when you rest on it, then Continue Watching (the ten titles watched last, a show once), Find something to watch (three questions, then up to three unwatched picks), each library's newest titles and a row of your networks.
- **Search** is also the page for looking around. Until two letters are typed it shows the best-rated films and shows you have not watched, and rows of moods, genres, networks and studios. Each card opens a page of its own.
- **Libraries** open from A to Z. Under a movie library the sidebar has Collections, Time Machine (its films by decade and year, as film reels, tapes and disc cases) and Journeys (a theme's best films, in the order they were made).
- **A title's page** has three buttons: Play, Watched and More. A show opens as a season timeline, and a film or a show has a map of its related titles (More, Explore Related).
- **The player** plays the file itself whenever the server offers it, with HDR and Dolby Vision on a TV that shows them. It has skip buttons where the server has marked them, Up Next, and one title you may also like when nothing follows.
- **Profiles**: each person can be a user of the Jellyfin server, picked on Who's Watching, with a PIN if wanted, and held to the limits set for that user in Jellyfin.
- **Live TV**: the Jellyfin server's own, or a source of your own added in Settings (an M3U playlist, Xtream Codes, Dispatcharr, Tvheadend), in a guide.
- **Seerr** (Settings → Seerr): connects to your own Seerr server with the Jellyfin sign-in the app holds. With it, Search and the pages of a network, a genre and a mood also list titles you do not have, each with a plus, or a clock once it is asked for, and a page of its own with Request.
- **Jellyfin only.** There is no Plex or Emby support in any of the apps.
- **No music and no photo libraries.** Remedia is a video app: a server's music and photo libraries are not listed.
- **No content backend of its own.** Extra review scores, trivia and live sports scores each need one, so they are off until Remedia has its own, and the settings that only a backend answers are hidden.
- **Send Log** (Settings → About): sends the app's setup and recent log to your own Jellyfin server. `Scripts/fetch-log.sh` fetches it on the Mac, by the name the Apple TV shows once it is sent.

How Remedia compares with Infuse, Moonfin, Neptune and Zuno, feature by feature and in the player, is in [Docs/FEATURE_PARITY.md](Docs/FEATURE_PARITY.md).

What changed in each build, and which build each App Store version is, is in [CHANGELOG.md](CHANGELOG.md), and what to test in it is in [WHAT_TO_TEST.md](WHAT_TO_TEST.md).

How to use the app is at [docs.remediatv.com](https://docs.remediatv.com). Its pages are `docs-site/`, published with `Scripts/docs-deploy.sh`.

## Building

Requires Xcode 27.2. Copy the secrets template once (placeholder values are fine), then open the project:

```bash
cp RemediaCore/Config/Secrets.swift.template RemediaCore/Config/Secrets.swift
open Remedia.xcodeproj
```

`Remedia` is the Apple TV scheme, `Remedia Vision` the Apple Vision Pro scheme, `Remedia iOS` the iPhone and iPad scheme, `Remedia Mac` the Mac scheme. `CLAUDE.md` is the architecture guide.

From the command line, build for a named simulator. The generic simulator destination also links for Intel, which the subtitle library (libass) does not ship:

```bash
xcodebuild -scheme Remedia -destination 'platform=tvOS Simulator,name=Apple TV 4K (4th generation)' build
```

Music and photos are switched off in one file, `RemediaCore/Remedia/RemediaScope.swift`; the code behind each switch stays in the tree. `Scripts/make-icons.py` rebuilds every icon, and the backdrop of the first screen, from `Branding/remedia-logo.png`.

## License

Remedia is licensed under the [PolyForm Noncommercial License 1.0.0](LICENSE). The notices the license requires are at the top of that file.

It is free to use, read, fork and build on for personal, educational, research, hobby or other noncommercial purposes. It may not be sold, and neither may anything built from it. Third-party components keep their own licenses: FFmpeg (built by the FFmpegBuild package) under LGPL-2.1+, AetherEngine under LGPL-3.0 with an App Store exception, libdovi under MIT. See [LICENSE](LICENSE).

## Credits

- [AetherEngine](https://github.com/superuser404notfound/AetherEngine): the playback engine
- [FFmpeg](https://ffmpeg.org/), [libdovi](https://github.com/quietvoid/dovi_tool), [libass](https://github.com/libass/libass)
- [Jellyfin](https://jellyfin.org/): the open source media server

## Support

Remedia is free and stays free. If you'd like to say thanks, an optional tip on [Ko-fi](https://ko-fi.com/remediatv) is welcome, and it gets you nothing extra.

---

<div align="center">

Remedia is not affiliated with or endorsed by the Jellyfin project, Plex, Inc., or Emby LLC.

</div>
