# Remedia: how the code works

This guide is for anyone who works on the code, people and coding agents alike. It says how the code is laid out, which traps are already solved, and how to build and check a change.

**Local rules come first.** The maintainer keeps his working rules in a file named `CLAUDE.local.md` in the root of his main checkout. It is never committed. Where that file exists, its rules come before this guide. A coding agent that works in such a checkout, or in a git worktree of one, and was not given that file's contents reads it before it does anything else (`git rev-parse --git-common-dir` prints the main checkout's `.git` folder). A plain clone has no such file, and nothing more to read than this guide.

**Nothing in this repository reads like a private conversation.** A comment, a document, a commit message and an issue say what the code does and why. They name no person, quote nobody, and say nothing of who asked for a thing or how it was decided. `python3 Scripts/public-check.py` stops a build or a push that does.

Remedia is a tvOS app for Jellyfin and the user's own Live TV sources, with an iPhone/iPad app and a Mac app in the same tree. The primary surfaces (Home, Library, Search, Discover, Media Detail, the preview carousel, Person detail, Music, and the player chrome) are **UIKit**, as is Settings; SwiftUI remains for thin navigation shells and Live TV slots.

**UIKit is the default. Do not add SwiftUI to a primary surface.** When you find SwiftUI in one, assume it is a leftover and check reachability before building on it.

**The rule covers enhancements, not just new surfaces.** A substantial addition to
an existing SwiftUI file on a UIKit surface is a signal to port that file, not to
extend it. The player's render layers count as a UIKit surface: being
non-interactive kept SwiftUI overlays there from fighting the focus engine, which
is the only reason they survived as long as they did. The subtitle overlays were
the worked example (since ported to `CaptionOverlayView`), and staying in
SwiftUI had cost three hacks UIKit does not need:
- SwiftUI `Text` has no stroke, so the caption outline drew the whole string 8
  times at offsets. `NSAttributedString` with a negative `.strokeWidth` is one pass.
- A text box cannot be measured without a layout pass, so cue placement estimated
  half the box height and was wrong for multi-line cues. `boundingRect` is exact.
- `LiveTVAetherPlayerViewController` wrapped the overlay in a `UIHostingController`
  and rebuilt its root view from five call sites, because nothing observes the
  player from SwiftUI. A plain subview needs none of that.

**A clean SwiftLint run does not mean you complied.** The
`swiftui_import_on_uikit_surface` rule only scans paths matching
`Views/**/UIKit/**`. Everything under `Views/Player/`, `Views/Player/Aether/`, and
`Services/**` is invisible to it. Judge by the surface the code renders on, not by
whether the linter fired.

**Detail is UIKit, with no SwiftUI fallback.** Every route lands on the same two surfaces: `MediaItemDetailPageViewController` for episodes, `PreviewCarouselViewController(standaloneDetail:)` for everything else. That holds for in-app taps, tile-menu "More Info" / "Go to …", hero Info, and `remedia://detail` links from Top Shelf and Siri (`TVSidebarView.presentDetail(_:from:)`, which opens a season in `SeasonDetailViewController`).

The video player is **AetherPlayer**, an adapter around AetherEngine (FFmpeg demux + HLS-fMP4 remux + AVPlayer, with HDR10+ / HLG / EAC3+JOC Atmos, plus a software sample-buffer backend for AV1 / VP9 / MPEG-2 / VC-1 / MPEG-4p2). It is the only player: VOD **and** Live TV. Video MUST render through the engine surface (`AetherVideoSurfaceView` → `engine.bind(view:)`), never an AVPlayerLayer on `currentAVPlayer`. The only other path is `hls`: AVPlayer on a Jellyfin server's conversion, used when the server gives no direct-play URL or as the fallback after an Aether startup failure. `ContentRouter.plan(...)` picks aether vs hls per item.

## Quick Reference

- **Platform**: tvOS 26+ (Apple TV)
- **Language**: Swift 6
- **UI Framework**: UIKit for the primary surfaces (see above); SwiftUI for the rest
- **Video Player**: AetherPlayer for VOD and Live TV; AVPlayer only for the `hls` route (a Jellyfin conversion, when there is no direct-play URL or after an Aether failure).
- **AetherEngine**: a SwiftPM dependency (`superuser404notfound/AetherEngine`), pinned `exactVersion` (8.0.0), with one optional package trait, `DolbyVisionFelCurves` (P7 FEL curve fold), set in `project.pbxproj`; the other five stay off: the engine marks its optional parts as possibly subject to third-party patent licensing, and `BitstreamMediaClock` uses a property Apple does not document. **There is no fork**: engine fixes need a release of the engine or a host-side workaround; do not propose editing engine sources. A bump is made by hand: edit the version in `project.pbxproj`, resolve the packages, check that the lock file's engine entry is all that changed (with FFmpegBuild-SPM's and LibDovi's, where the engine moves them), and name the new version on the legal screen. FFmpeg + libdovi arrive **only transitively through Aether**; there is no app-level FFmpeg layer and no direct FFmpegBuild dependency. Since FFmpegBuild 2.0.0 the FFmpeg libs ship as **embedded dynamic frameworks** in `Remedia.app/Frameworks/`: their `MinimumOSVersion` (26.0) must stay >= `TVOS_DEPLOYMENT_TARGET` (26.0), so do not raise the deployment target.
- **Design**: see "Design Philosophy" below.
- **Commit messages**: short and plain. They say what changed, name no person and quote nobody.

## Project Structure

Six code roots. `RemediaCore/` is a buildable folder compiled into ALL THREE app
targets (not a module: `internal` spans each target); `Remedia/` is the tvOS
app, `RemediaiOS/` the iOS app, `RemediaMac/` the native macOS app, `TopShelfExtension/` the tvOS Top Shelf, and
`AssetPackExtension/` the tvOS Background Assets downloader that fetches the
speech model as an Apple-hosted asset pack (`SpeechModelStore`; Remedia's App Store
record holds no pack, so every build fetches the model from Hugging Face instead:
`RemediaSpeechModel`). See "Platform Boundary" below for what goes where.

```
RemediaCore/            # Shared tvOS + iOS + macOS. NO #if os(...), lint-enforced.
│                       #   Client/ (AppSession, BrowseStore, PlayerBackend/ProviderBackend,
│                       #   ClientHost: the iPhone and Mac apps' stores), Platform/HostPlatform,
│                       #   MediaProvider/ (the backend seam: MediaProvider, PhotoProvider,
│                       #   MusicProvider, registries; Jellyfin/ implements it, see "Media providers"),
│                       #   Models/Media, Models/Music, Models/Photos (the agnostic item types),
│                       #   Models/Title (TitleMetadata and its family, the shapes playback and
│                       #   Jellyfin titles are shown through; ClientIdentity),
│                       #   LiveTV/ (the ONE Live TV stack: LiveTVDataStore, IPTV and Jellyfin
│                       #   providers, LiveTVSourceConnector, LiveShelves, LiveSessionCloser),
│                       #   IPTV/ (M3U, XMLTV, Xtream, Dispatcharr, Tvheadend), Playback/
│                       #   (CaptionAppearance, MarkerRules, provider playback), Streaming/ (quality
│                       #   decision, throughput, version ranking), Scores/ (Live TV scoreboard),
│                       #   Home/ (Home row visibility and order, playlist pins, hero sources,
│                       #   personal rows), Sync/ (iCloud), Security/ (attest, keychain),
│                       #   Diagnostics/ (log, Sentry startup), Links/ (RemediaLink, also in the
│                       #   Top Shelf extension), Artwork/ (Continue Watching card and the shared
│                       #   artwork analysis), Remedia/ (Remedia's own rules), Config/ (Secrets).
RemediaiOS/             # iOS/iPadOS app (SwiftUI). Shell/ (tabs, Account sheet,
│                       #   navigation contract), Browse/ (Home/Library/Detail views, no endpoint
│                       #   code), Search/, Settings/, LiveTV/ (views over the shared
│                       #   LiveTVDataStore), Player/ (iOS AetherPlayer, IOSPlaybackController:
│                       #   PiP, Now Playing), Downloads/ (background transfer, download center,
│                       #   list; records + offline progress live in RemediaCore/Downloads),
│                       #   Photos/ (photo library grid and viewer over PhotoListingModel).
RemediaMac/             # Native macOS app (SwiftUI + AppKit). See "Mac app" and
│                       #   RemediaMac/README-MAC.md (navigation contract, file map).
Remedia/                # The tvOS app: everything below.
├── Remedia/            # Remedia's own screens and rules
├── Models/Shared/      # TopShelfItem, also compiled into the Top Shelf extension
├── Services/
│   ├── DeepLinkHandler.swift  # Opens a RemediaLink or Siri activity once the shell is ready
│   ├── MediaProvider/  # tvOS stores over the seam: ServerDataStore (Home rows and Top Shelf),
│   │                   #   PlaylistAvailability (sidebar), PersonalHomeRows.
│   ├── Playback/       # AetherPlayer, DisplayCriteriaManager, NowPlayingService
│   │   ├── Pipeline/        # ContentRouter (routing decisions)
│   │   ├── ContentFilter/   # Local mute/skip filter (see "Content Filter (VOD)"),
│   │   │                    #   SubtitleImageReader (reads image subtitles on device)
│   │   └── Subtitles/       # LibassRenderer + ASSCompositor (the libass layer), SubtitleCue,
│   │                        #   VTT/SRT/ASS parsers (content-filter only; captions are not app-parsed)
│   ├── LiveTV/         # LiveTVSessionHandoff (store + providers live in RemediaCore/LiveTV)
│   ├── Insights/       # InsightsTriviaClient, InsightsShowIDResolver (off: no backend)
│   ├── Cache/          # ImageCacheManager, TopShelfFeed, TopShelfComposer,
│   │                   #   TopShelfImageCompositor (Top Shelf artwork and logo placement)
│   ├── Input/          # DirectionalInputBinding and the player's press handling
│   └── Focus/          # FocusMemory (tvOS section focus restoration)
└── Views/
    ├── Player/         # UniversalPlayerView, UniversalPlayerViewModel, PlayerContainerViewController,
    │   │               #   AVPlayerLayerView, TrackSelectionSheet, PlayerPresenter, ProviderPlayer
    │   ├── Aether/     # AetherVideoSurfaceView, AetherSubtitleCue
    │   ├── Subtitles/  # SubtitleModel (cue store; publishes the active set)
    │   └── UIKit/      # CaptionOverlayView (the only caption renderer) + ASSOverlayView,
    │                   #   PlayerRailView, PlayerRailPanelView, PlayerProgressBarView,
    │                   #   PlayerInfoPaneViews (AVKit info pane: Info card, card rows), UpNextRowState,
    │                   #   pills (the player chrome, cloned from AVKit; DEBUG AVKitScrubProbe measures it),
    │                   #   PostVideoOverlayView (post-playback / Up Next)
    ├── Media/          # PreviewContext, HeroBackdropSupport, FocusScrollMotion
    │   ├── Home/       # HomeViewController (Home, a library's page, Search and Discover), the hero
    │   ├── UIKit/, MediaDetail/UIKit/, Person/UIKit/, Library/UIKit/, PreviewCarousel/UIKit/
    │   │               #   The UIKit detail/library/person/carousel surfaces and shared cells.
    ├── Music/UIKit/    # Music (hidden): a measured clone of Apple Music on tvOS 26.
    ├── Photos/UIKit/   # Photos (hidden): PhotoLibraryViewController, grids and viewer
    ├── LiveTV/         # EPGGuideView + GuideLayoutView (the guide), LiveChannelsPaneView,
    │                   #   LiveTVAetherPlayerViewController (UIKit live rail), LiveTVContainerView,
    │                   #   MultiStreamViewModel; UIKit/: LiveBrowseViewController ("What's On"),
    │                   #   LiveMultiviewViewController, LiveCardCell, LiveMiniPlayerView
    ├── Settings/       # SettingsDescriptors, SettingsModels
    │   └── UIKit/      # SettingsContainer/Page VCs, SettingsCell, SettingsPageModels,
    │                   #   JellyfinSettingsContent, AddLiveTVSourceContent
    ├── Components/     # CachedAsyncImage, GlassRowStyle, WelcomeGlowView; UIKit/: the first
    │                   #   screen (SetupLandingViewController), the launch splash
    └── TVNavigation/   # TVSidebarView (tab content, launch gates), RootShellHost,
        │               #   MenuPressInterceptor, NavigationEnvironment
        └── UIKit/      # RootShellViewController, ShellSidebarViewController,
                        #   ShellSidebarModel (the custom sidebar, see "Sidebar and profiles")
```

## Feature parity

**On hold while the Apple TV app comes first.** When it applies again: every user-facing feature is built for every app, and a feature that leaves an app out says so in the commit message, or is listed below. A gap nobody wrote down is a bug.

Standing exceptions:
- Downloads are iOS only.
- Delete is offered on an episode in a show or season page's episode list, which animates it out (on the iPhone and Mac; the Apple TV app deletes nothing: `RemediaScope.deleteMedia` is off). A detail page never deletes its own title (an episode's page included): it would be left showing what it deleted.
- The pause screen is tvOS only: iOS and the Mac app keep their controls up while paused, as the system player does.

## Platform Boundary (tvOS / iOS)

Three buildable folders, three memberships. `Remedia/` is the tvOS app.
`RemediaiOS/` is the iOS/iPadOS app. `RemediaCore/` is compiled into both, and into the Mac app. All
three are `PBXFileSystemSynchronizedRootGroup`s, so a file joins its targets by
where it sits on disk and never needs a project edit. Do not add shared code by
hand-listing `PBXBuildFile` entries in the iOS target: that list has to be
maintained inside `project.pbxproj`, which is the worst conflict surface in the repo.

**Shared code contains no `#if os(...)`.** That single rule is the boundary, and
it is the only thing keeping the iOS app from taxing tvOS work. It is
lint-enforced: `platform_conditional_in_shared_code` in `.swiftlint.yml` errors
on any platform directive under `RemediaCore/`. When a shared
file needs a platform branch, the file is in the wrong place: lift the
platform-specific part out into `Remedia/` or `RemediaiOS/`. Do not add the
ifdef. Two worked examples: an `#if os(tvOS)` around `M3UParser.toUnifiedChannel`
(the fix is to move that extension next to `UnifiedChannel`, after which the
parser needs no conditional at all), and an `#if os(iOS)/#else` wrapping two
unrelated `AetherPlayer` classes in one 1799-line file (the fix is two files).

### What qualifies as shared

The test is **"must a bug found on one platform be fixed on both?"**, not "does
it compile everywhere."

Yes, so it belongs in `RemediaCore/`: anything encoding how Jellyfin or IPTV
actually behaves. `RemediaCore/MediaProvider/` (the Jellyfin client, mapper and
session), `Models/Title/`, the Live TV stack and `LiveSessionCloser`,
`WatchProgressPolicy`, `ContentRouter`'s rules, `TrackIntent`, `MediaTrack`,
`StreamBodyClassifier`, the IPTV parsers, `Security/`, `LiveTVDataStore`.

No, so it stays in `Remedia/`: all of `Views/` (focus engine, morphs, Siri
Remote), `Services/Input/`, `Services/Focus/`, the Top Shelf composer and
extension, `Services/Siri/`, `DisplayCriteriaManager` (`AVDisplayManager` is
tvOS-only), and `ServerDataStore`, whose state is shaped for the tvOS Home (the
iPhone and Mac apps go through `BrowseStore`).

**An import of UIKit or SwiftUI does not make a file tvOS-only.** Both exist on
iOS, and `ObservableObject` / `@Published` are the only reason most of the
service layer imports them. Judge by tvOS-only frameworks (`TVServices`,
`TVUIKit`, `AVDisplayManager`) and focus/press API, nothing else.

Move existing files into `RemediaCore/` when a slice actually needs them, not
speculatively.

**The app folders hold GUI; logic lives in `RemediaCore/`, even when only one
app ships it.** `Remedia/` and `RemediaiOS/` are for views, input, focus, and
stores shaped for one app's screens. Server and API behavior, rules, mapping and
non-UI state go in `RemediaCore/` from the first commit, built on the shared
types (`MediaItem`, `MediaProvider`) or generic over the item type. Multi-server
discovery and the Continue Watching merge once landed in the tvOS folder and had
to be lifted before iOS could use them.

**There is exactly one Jellyfin client**, in `RemediaCore/MediaProvider/Jellyfin/`.
`RemediaCore/Client/` holds `AppSession` (the iPhone and Mac apps' root object,
which follows the servers signed in through the registry) and `BrowseStore`
(every server's content over `MediaProviderRegistry` and the shared `HomeFeed`).
No endpoint code in the iOS or Mac folders. Never add a second decoder for a
server's endpoint to an app folder: a bug fixed in the shared client must be the
fix for every app.

### Host injection instead of platform conditionals

Where shared code genuinely differs per platform, the app injects the
difference at launch: the shared file stays free of `#if os(...)` and of
references to per-platform types.

- `ClientIdentity.platform` / `ClientIdentity.deviceName` are `static var`s defaulting to
  the tvOS values; `RemediaiOSApp.init` and `RemediaMacApp.init` override them before any
  request is built. Not `UIDevice.systemName`, which splits iPads across "iOS"/"iPadOS".
- `SentryStartup.start(platform:)` takes the platform from the caller for the
  same reason.

RemediaCore is compiled into each app target, not built as a module, so
`internal` visibility spans the whole target and no `public` is needed. That
also means an extension on a shared type inside `RemediaiOS/` is not a
retroactive conformance.

### Mac app (native, `RemediaMac/`)

Scheme `Remedia Mac`, macOS 26+, SwiftUI + AppKit, sandboxed. It reads the same `RemediaCore/Client`
stores as iOS; only `RemediaMac/Player/AetherPlayer.swift` imports AetherEngine
(a third adapter, so a mapping fix lands in three files until it moves to core).
Captions have no libass layer: LibassBuild ships no macOS slice.

- **Host differences come through `HostPlatform`** (`RemediaCore/Platform/`):
  foreground notification, appearance, video-preview policy and app icon,
  installed by `UIKitHostPlatform.swift` on tvOS/iOS and `AppKitHostPlatform.swift`
  on Mac. Shared code returns `CGImage`/`CGColor`/`CTFont`, never `UIImage`.
- **`SentryStartup.start(platform:configure:)`**: options that exist only on
  UIKit platforms go in the host's `configure` closure.
- **A focused/scene value must never be a fresh closure per body pass.** It
  republishes, re-renders the root and loops the window toolbar at 100% CPU
  (seen on sidebar toggle). Publish a stable reference box (`MacPageRefresh`,
  `MacShellBox` in `Shell/MacNavigation.swift`).

```bash
xcodebuild -project Remedia.xcodeproj -scheme "Remedia Mac" \
  -destination 'platform=macOS,arch=arm64' build CODE_SIGNING_ALLOWED=NO
```

### iOS app on Mac (Designed for iPad)

The iOS app also runs on Apple silicon Macs as **Designed for iPad**, not Mac Catalyst:
the FFmpeg, LibDovi and LibTrueHD xcframeworks under AetherEngine ship no
`maccatalyst` slice and the engine is not ours to change, so Catalyst cannot link
(`SUPPORTS_MACCATALYST = NO`). The Mac runs the iphoneos binary; the only
runtime signal is `ProcessInfo.isiOSAppOnMac`, read in `RemediaiOSApp.init` to
inject `ClientIdentity.platform`/`deviceName` and Sentry's `macOS` platform. Build with
`-destination 'platform=macOS,arch=arm64,name=My Mac'` (the `variant=` form
can't take Xcode 27's comma); a local build only launches in the App Store
wrapper layout, so `generic/platform=iOS` is the usual compile check.

### The player split

`AetherPlayer` is three pieces in two homes. The engine mapping (state and track
translation, cue conversion, background→foreground reload, mute persistence
across Aether's internal player swaps) is platform-neutral and belongs in
`RemediaCore`. The `PlayerProtocol` conformance stays tvOS. iOS has its own
adapter, `RemediaiOS/Player/AetherPlayer.swift` (the only iOS file that imports
AetherEngine), driven by `IOSPlaybackController` (PiP, background audio, Now
Playing). The mapping has not moved to `RemediaCore` yet, so a mapping fix
currently lands in every adapter. This is not bookkeeping: keeping both classes in one
file also forced `@preconcurrency import AVFoundation` above the conditional,
which silently loosened Swift 6 Sendable checking on the *shipping tvOS player*
for the iOS half's benefit.

### Folders, not a SwiftPM package

A local `RemediaCore` package would enforce the boundary at compile time, but
every shared symbol would need `public`: a mechanical diff across 170+ files
touching every access modifier. The folder buys the same boundary for a day's
work, and the lint rule above makes the no-`#if` half mechanical. What lint
cannot catch is a shared file quietly referencing a per-platform type; if that
starts happening, the package is the escalation: it is the enforcement
mechanism for a rule that discipline is failing to hold, not an upgrade to
reach for on its own.

## Key Architectural Patterns

### Focus Management (tvOS)

**On the primary (UIKit) surfaces, focus is the UIKit focus engine**: `preferredFocusEnvironments`, `didUpdateFocus`, `setNeedsFocusUpdate`, and `pressesBegan` for Siri Remote input. Read `Docs/UIKIT_FOUNDATIONS.md` before writing or debugging any of it: the focus, press and morph traps there are already solved and are not guessable.

- **The sidebar is the UIKit shell** (`RootShellViewController` + `ShellSidebarViewController`), not `TabView(.sidebarAdaptable)`: the shell drives sidebar/content focus (`expandSidebar` / `collapseSidebar`, the edge catcher), and `TVSidebarView` only builds tab content.
- Where SwiftUI still sets focus (the player's container and its track sheet), it uses `@FocusState` in `.onAppear` and closes with `.onExitCommand`. No custom focus scope manager.

### Sidebar and profiles

**The sidebar is custom, and its reference is the Apple TV app's sidebar.** The
Apple TV app does not use UIKit's system tab sidebar: it builds its own on a
split view, with its own panel radius, row pitch, focus platter and icon column.
`ShellSidebarViewController`'s `Metrics` are measured against that. Do not
measure the system sidebar (`UITabBarController`, `TabView(.sidebarAdaptable)`)
as the reference: its numbers differ (a 52 pt panel radius against the Apple TV
app's 40), and matching it moves Remedia away from the app it sits beside. Only
the panel frame, the pill origin and the morph timing still come from the system
sidebar.

- **`RootShellViewController` is the shell**: one content child per tab, the
  sidebar as chrome, the left-edge focus catcher and the Menu policy. SwiftUI
  stays the tab authority. The shell reports intent through `onTabChange`, and
  `TVSidebarView`'s selection binding pushes the result back. The rows come from
  `ShellSidebarModel.sections`, which is pure and unit-tested.
- **The profile row is not a tab.** Selecting `.account` never becomes
  `selectedTab`: with two or more saved users it opens Who's Watching
  (`RemediaProfileGate.shared.open()`), and with one it does nothing. Entering
  another user goes to Home with the sidebar closed (`onEntered`, set in
  `TVSidebarView`), as the Apple TV app does. Who's Watching is `RemediaProfileGate` and
  `RemediaWhoIsWatchingViewController`.
- **Live TV with no media server opens on Live TV.** With no Jellyfin server
  signed in and a Live TV source of the user's own, `ShellSidebarModel` hides
  Search and Home (`opensToLiveTV`) and `TVSidebarView` switches to the Live TV tab.
- **A new install sees the setup landing instead of the shell.**
  `SetupLandingViewController` (the Jellyfin card, in front of it the iCloud
  card when iCloud holds a sign-in for a new Apple TV, and after it the QR Code
  card that sets the Apple TV up from a phone, on `WelcomeGlowView`, maps
  from `tools/welcome/flow_map.py`) stands in until Start Watching sets
  `setupComplete`; signing out of everything clears it. Its flows are the
  Settings pages themselves, run standalone
  (`SettingsContainerViewController(rootPage:)` + `onExit`): never a second form.
  The Live TV card is behind `RemediaScope.liveTVOnSetup`, off.

### Remote Input (every remote type)

**tvOS delivers remote input on two disjoint transports, and a surface must
handle both.** A touch-surface swipe (Siri Remote, iPhone Remote) arrives as
`.indirect` `UITouch`es feeding the focus engine and NEVER as an arrow
`UIPress`; d-pad and clickpad-edge clicks, IR and HDMI-CEC remotes, and
keyboards send ONLY discrete arrow `UIPress`es. The iPhone Remote emits NO
arrow presses at all, so any press-only interaction is a hard wall for it,
not a degraded one. Focusable surfaces get both transports for free: the
engine translates everything. A surface is broken exactly when it is
focusless AND single-transport, or when a needed hand-off is press-only.

- **New focusless directional surface → use `DirectionalInputBinding`**
  (`Services/Input/`). One call installs arrow-press taps, optional holds at
  `InputConfig.holdThreshold`, and `.indirect` swipe recognizers, funneled
  into one callback, so one transport cannot be adopted without the other.
  Adopters: `LiveTVPressCatcher`, `InfoPopupViewController`, Music's Now
  Playing anchor, `PhotoViewerViewController`.
- **A sometimes-focusable surface claiming swipes must gate in
  `gestureRecognizerShouldBegin`, never by bailing inside the handler.** A
  recognizer that begins has already cancelled the focus engine's move, so a
  handler-side bail still eats the swipe. The carousel's horizontal paging
  swipes shipped exactly this bug (claimed unconditionally, which made
  swiping between the detail action buttons dead on every touch remote); the
  gate is `state.isCarouselInputEnabled` in `PreviewCarouselViewController`.
- **Focusable surface whose press half is a declined-press `pressesBegan`
  override → `DirectionalInputBinding(gatedSwipesOn:)`.** The press override
  is correct there (engine acts first, declined presses bubble); the gated
  swipes are its touch-remote twin. The gate must claim exactly the moves
  the engine cannot perform, so reuse the press override's own predicate
  (the player's `contentOwnsPress`, the alphabet strip's `containsFocus`).
  Adopters: the Live TV guide (`EPGGuideView`), the player's content anchor,
  the library alphabet strip (`LibraryAlphabetBarView`), Music's scrubber and
  the open sidebar's Right-to-close. The
  player's info panes don't need it: a `UIFocusGuide` between the pills and
  the pane carries Up and Down.
- **The hero pages both ways, as the TV app's does**.
  `HeroButtonRowView` takes the Right the engine declines from Next and the
  Left from Play in `pressesBegan`, plus gated swipes on the same predicates;
  focus stays put. Not an invisible focus stop past the row: paging rebuilt the
  row under it, focus stranded on the stop and every arrow key went dead. The
  gesture that lands on Play or Next never pages, and one swipe is one page: a
  gesture counter (`MenuPressInterceptor.remoteGestures`) holds the rest of it.
  Left from Play pages back until the first item, where it opens the sidebar;
  Up and Menu reach the sidebar from any page.
- **A focusless surface that hands some touches to another recognizer passes
  `swipeGate`.** The focusless binding claims its swipes unconditionally
  unless `swipeGate` is given; then each swipe asks it in
  `gestureRecognizerShouldBegin`. Music's Now Playing anchor is the adopter:
  over loaded lyrics with the controls hidden, vertical touches belong to one
  indirect pan that drags the lyric column, so the Up and Down swipes decline
  exactly when that pan may begin (one predicate, `lyricsBrowsable`).
  `onHoldEnd` reports a hold's release so a repeat can stop. Lyric browsing
  adds no focus item: `MusicLyricsPaneView` stays non-interactive, and showing
  the controls ends browsing.
- **Do not migrate an already dual-transport surface onto the binding.** It
  changes nothing at runtime and splits a tuned interaction across two
  mechanisms. Settings reorder (grab-gated press taps + swipes) stays
  hand-rolled on purpose.
- **A handler that claims a press at the WINDOW level must gate on focus
  containment, never on `isKeyWindow`.** `MenuPressInterceptor` swizzles
  `UIWindow.sendEvent`, which is earlier than every responder and every
  gesture recognizer, so a `MenuBackHandling` handler that wrongly returns
  true kills Menu inside whatever modal is on screen. A modal presents into
  the SAME window, so `view.window?.isKeyWindow` is TRUE while it covers
  you: it is not a frontmost test. Require the focused item to be a
  descendant of your own view (a presented VC's view is added to the window,
  never to the presenter's view, so this is exact). `RootShellViewController`
  shipped without that check and, from the carousel's below-fold
  detail, expanded a sidebar buried under the modal and returned true,
  withholding the press from the system AND from the carousel's own `.menu`
  recognizer. Because the invisible expand flipped `sidebar.isExpanded`, the
  next press took the collapse branch and worked: **every other Menu press
  did nothing at all.** `HomeViewController.handleMenuBack` had the check
  from the start, which is why only the shell absorbed the press.
- **A press a presented VC declines reaches its PRESENTER's `pressesBegan`.**
  The presented VC's next responder is the presenter, so a VC that overrides
  `pressesBegan` and presents anything must open with
  `guard presentedViewController == nil else { super.pressesBegan(...); return }`
  and gate its swipe recognizers the same way. Without it, Down on the show
  page's Watched alert also scrolled `PreviewCarouselViewController` behind it.
- **The VOD player's content state has ONE press owner.**
  `PlayerContainerViewController`'s `pressesBegan`/`Ended` ("Content-state
  presses") handle Left/Right/Up/Down/Select whenever no control holds focus,
  reached from `ContentFocusAnchorView`, an invisible UIKit focus stop. Do not
  put focus back on a SwiftUI layer there (arrow presses to a focused SwiftUI
  item never reliably reached UIKit, which is why IR/CEC and clicks-only Siri
  Remotes could not skip), and do not add a GameController
  listener for anything that also arrives as a `UIPress`:
  `RemoteInputHandler` (in `UniversalPlayerView.swift`) acts only on input
  with no `UIPress` (clickpad rotation, shoulders, X). Tap-vs-hold is
  still duration-based (`DirectionalPressDetector`); how a held IR button
  arrives still wants field data (`InputProbe`).
- **The focus engine's occlusion test is geometric, not hit-test based.** Any
  non-hidden view with alpha above zero that sits above an item's frame makes
  that item unfocusable, even with a clear background and a `hitTest`
  override returning nil. `UIFocusDebugger.checkFocusability(for:)` names the
  occluder. The library's A–Z strip shipped full-bleed once to host its centre
  letter and silently made every grid tile unfocusable: Left from a letter
  went to the shell's edge catcher, Select and Menu did nothing. A view that
  overlays a focus surface must be exactly its own footprint, and anything
  larger (the letter indicator) must be `isHidden` before a focus request.
- **A held Up/Down hands focus to tvOS's fast-scroll index bar after ~1.5s.**
  The engine moves row by row, then focuses `_UIFocusFastScrollingIndexBarView`
  (a hidden subview of the collection, the "dots") and stops issuing focus
  moves. That hand-off bypasses `shouldUpdateFocus` and happens even under
  `indexDisplayMode = .alwaysHidden`; on this self-scrolling collection the
  system bar scrolls nothing, so focus just vanishes. `HomeViewController`
  treats the hand-off as the fast-mode signal and drives the offset itself
  while the arrow stays down (`heldArrow`, `stepFastScroll`), landing on the
  centre tile on release. Do not refuse the engine's repeat moves instead:
  after the same ~1.5s it escalates past the collection to the sidebar.

### Context Menus (long-press)

**On tvOS 26, UIKit's context-menu machinery never engages**: not in this app, not in a clean-room control. A held Select press is delivered then cancelled at +0.4s and no configuration is ever requested. `UIContextMenuInteraction` / `contextMenuConfigurationForItemsAt` are dead ends; do not reach for them, and do not "fix" their absence.

The canonical menu is therefore hand-built: a plain `UILongPressGestureRecognizer` (needs a simultaneous-permissive delegate, or the collection view's own press recognizers force it to fail) feeding `TileMenuPopupViewController`, with actions built as `[[TileMenuAction]]` (inner arrays = divider-separated groups). `UIAction` is useless here: its handler can't be invoked programmatically. Builders live in `HomeViewController.tileMenuSections`.

SwiftUI's `.contextMenu` *does* still work: the tvOS 26 breakage is UIKit-only. But do not reach for it on a UIKit surface: hosting each tile to get it re-introduces the per-cell `UIHostingController` the UIKit migration removed for its measured hitch cost. Nothing in the tvOS app uses it now.

**`UIButton.menu` with `showsMenuAsPrimaryAction = true` does work on tvOS 26** (verified in the tvOS 26.5 simulator, not yet on a device). Select opens the system glass menu, with checkmarks, subtitle rows and submenus, and Menu closes only the menu. Music uses it for every "..." button and for Sort and Filter (`MusicMenus.uiMenu`; Sort and Filter in `MusicBrowseViewController.refreshMenus`). Only long press needs the hand-built popup.

### Video Player Architecture

**AetherPlayer** (an adapter around AetherEngine) is the only player, used for both VOD and Live TV. It conforms to `PlayerProtocol`; video renders through the engine surface via `AetherVideoSurfaceView` (`engine.bind(view:)`), which hosts whichever layer the active backend uses. The app drives a plain `AVPlayer` only on the `hls` route (the Jellyfin server's conversion). `UniversalPlayerViewModel.providerPlan(for:)` makes a `PlaybackPlan { primary, fallbacks }`; the route, plan and failure types are in `ContentRouter.swift`.

```
UniversalPlayerView (SwiftUI) + PlayerContainerViewController (UIKit chrome)
        │
UniversalPlayerViewModel  ← state, markers, post-video, NowPlaying, route changes
        │
   providerPlan(for:) → PlaybackPlan { primary, fallbacks }
        │
        ├── .aether → AetherPlayer, rendered via AetherVideoSurfaceView (the server offers the file; the default)
        └── .hls    → AVPlayer on the server's conversion (the server offers only that, or the fallback after an Aether failure)

Live TV: MultiStreamViewModel instantiates AetherPlayer() per multiview slot, rendered by
         LiveMultiviewTileView through the engine surface. Up to 4 concurrent slots.
```

Key components:
- **`UniversalPlayerView`** / **`UniversalPlayerViewModel`**: SwiftUI container + state. Handles markers, post-video, route changes, NowPlaying. The player chrome itself is UIKit (`Views/Player/UIKit/`).
- **`AetherPlayer`**: `PlayerProtocol` adapter around AetherEngine. Exposes Combine publishers for state, audio/subtitle tracks, and `currentAVPlayer`. Handles HDR10+ / HLG / EAC3+JOC Atmos. `setMuted` persists across Aether's internal player swaps (used by the Live TV grid). Also owns background→foreground recovery: the engine tears its pipeline down on tvOS background and has NO tvOS foreground observer: the host must call `reloadAtCurrentPosition()` (playing user: on foreground; paused user: deferred to play(), because a reload zeroes the clock until playback starts). See `observeAppLifecycle` in AetherPlayer.
  **AetherPlayer is the only file allowed to name an AetherEngine type.** Map
  engine values to host types at the wrapper and publish those; do not widen the
  `import AetherEngine` set to reach a new engine API. `seekEvents` is the worked
  example: `AetherPlayer` maps `SeekEvent` to `SeekHoldEvent` so
  `UniversalPlayerViewModel` stays uncoupled. Putting the `switch` in the view
  model fails to compile ("enum case 'stalled' is not available due to missing
  import of defining module 'AetherEngine'"), and adding the import is the wrong
  fix.
- **`ContentRouter.swift`**: the route, plan and failure types (`PlaybackRoute`, `PlaybackPlan`, `DirectPlayFailureKind`).
- **Captions are UIKit: `CaptionOverlayView`** (`Views/Player/UIKit/`), mounted as a
  plain subview above the video and below the chrome by both
  `PlayerContainerViewController` and `LiveTVAetherPlayerViewController`. Cues come
  from the engine's publishers via `SubtitleModel`; Live TV's remote-HLS direct path
  feeds the SAME view from `AVPlayerItemLegibleOutput`. One renderer, two sources.
  The VOD `hls` route draws no captions of its own: a forced conversion declares no
  subtitle profiles, so the server burns the chosen subtitle in (`JFPlaybackInfoRequest.playback`).
  Do not add a second view, and do not mount it through a `UIHostingController`: that
  applies the tvOS title-safe inset to the content, so every caption margin is
  measured against the wrong box.
- **ASS/SSA renders through libass**, inside `CaptionOverlayView` as `ASSOverlayView`
  (one caption renderer, with a libass layer). VOD loads with
  `preserveASSMarkup: true`, so an ASS track's cues arrive as raw event lines
  (`Body.assEvents`). `AetherPlayer` publishes `ASSTrackSource` (header plus the
  file's `fontAttachments`) and `sourceTime(atHostTime:)`, the frame-accurate
  clock the display link renders against. Lines a muxer left in the track's
  header arrive as cues too, and the engine takes them out of the header it
  hands over (AetherEngine#1127), so libass is never fed a line twice. libass
  comes from the package
  `l984-451/LibassBuild` (one static xcframework, pinned `exactVersion`); do not
  swap in swift-ass-renderer, AssKit or mpvkit binaries.
  - **Video Override decides the path.** All three `allowsContent*` true (the
    default): libass. Any pinned: plain captions in the system style, keeping
    `\an`/`\pos`, dropping drawings. libass's selective style override is NOT a
    substitute: it never touches inline tags and skips positioned events.
  - **libass's ReadOrder dedupe is off** (`ass_set_check_readorder(track, 0)`):
    real files hardcode ReadOrder 0. `ASSOverlayView` dedupes on the engine's
    cue id (stamped once per session, kept across re-decodes); id 0 falls back
    to start plus line.
  - **Rail and Height stepper lift dialogue through `ass_set_line_position`**,
    which libass applies to non-positioned events only.
  - **libass renders ahead; the display tick never calls it.** `ASSRenderQueue`
    keeps ~500 ms of units (image + start/end) rendered on the libass queue: a
    new unit per display frame while libass reports a change, the last one
    extended while it doesn't. The tick picks the unit for `targetTimestamp`.
    Rendering inside the tick is what made tracked signs judder and trail;
    Infuse renders ahead the same way. Only a seek (playhead
    outside the queue by more than its window) resets it; falling slightly
    behind renders on from the playhead, or every tick resets into one stale
    frame and nothing shows for seconds (caught on device). The step widens to
    twice the measured cost when libass can't keep a frame's pace.
  - **Images composite into at most 4 regions**, one layer each
    (`ASSCompositor`), never one buffer over the union: a top sign plus bottom
    dialogue was ~30 MB per frame at 4K. Measured on a 2nd-gen Apple TV 4K
    (optimized build): ~4.5 ms per frame at 3840x2160. A Debug build is ~12x
    slower; never judge subtitle performance on Debug.
  - **libass is built off the main thread, once a track.** `ASSOverlayView`
    asks `LibassRenderer.built(header:fonts:)` and takes the renderer up when it
    is ready; `AetherPlayer` hands a track over once, with the engine's fonts. The engine reads a
    file's fonts after its first frame unless a load says otherwise, so `loadFile` sets
    `readsContainerAttachmentsAtOpen`: without it a track is handed over with no fonts. Never build a
    `LibassRenderer` on the main thread.
  - **Bumping libass** is a new tag of LibassBuild (built by its `build.sh`, tagged
    `<libass>-<rev>`, pinned `0.17.5-2` today), never a moved one, because SwiftPM
    records each tag's revision and refuses one that changes. The module map stays in
    `Headers/Libass/`: at the `Headers` root it collides with LibDovi's in the
    shared `include/` directory.
- **Generated subtitles** (the player's subtitle menu, aether route only; the first
  pick downloads the model and the open menu shows its progress) are written from the content filter's speech model (`SpeechCaptions` groups
  the heard words into lines). The track is id `generatedSubtitleId` (-2), added only
  to the menu (`subtitleMenuTracks`), never to `subtitleTracks`, so intent and the
  filter's track logic never see it. While it shows, the
  overlay's model holds generated cues and the engine's cues (the filter's unseen
  read) wait in `engineCues`. The pick saves no preference; it carries on to the
  session's next items unless one has a real English track (`preferRealSubtitlesOverGenerated`).
- `SubtitleParser.swift` is NOT dead, but nothing in it
  renders: it serves the content filter. `VTTParser` reads `text/mcf+vtt` lists
  (`ContentFilterParsers`), and all three parsers (VTT, SRT, ASS) read a title's
  external subtitle file in full so language muting works with subtitles off and on
  the `hls` route (`ContentFilterSources`). Check for the type, not the filename,
  before deleting anything here.

**Playback States** (PlayerProtocol): `.idle`, `.loading`, `.playing`, `.paused`, `.buffering`, `.ended`, `.failed`

**Playback and every request use system trust.** The app sets no certificate rule of its own:
no trust evaluator in the player adapters and no relay, so a server whose certificate the
system does not trust is not reached.

#### Routing policy (VOD)
1. `providerPlan(for:)` returns `PlaybackPlan { primary, fallbacks }`, from `initialRoutes(for:)`. Route cases: `.aether`, `.hls`.
2. `.aether`: whenever the server offers the file itself (`directPlay`, `progressiveTranscode`). AetherEngine handles demux + remux + HDR internally, and software-decodes AV1 / VP9 / MPEG-2 / VC-1 / MPEG-4p2. DV P7 becomes 8.1 on a DV panel, FEL with its enhancement layer folded into the curves (see "HDR / DV").
3. `.hls`: the server's conversion; primary when the server offers only that (`hlsTranscode`), and the fallback after an Aether startup failure.

#### Live TV
The guide fills 24 hours ahead at launch and the full 8 days once a Live TV screen has appeared
in the session (`LiveTVDataStore.fillHorizonHours`, raised by `elevatePreloadPriority`).
The Guide (`GuideLayoutView`) is Live TV's one layout; What's On (`LiveBrowseViewController`) is in the code behind `RemediaScope.whatsOn`, off. Both play through `LiveTVAetherPlayerViewController` on the VOD glass rail. Multiview (`LiveMultiviewViewController`) runs **AetherPlayer** per slot (`MultiStreamViewModel` instantiates `AetherPlayer()`, each tile binds the engine surface), up to 4 concurrent slots. The sources are the user's own (an M3U playlist, Xtream Codes, Dispatcharr, Tvheadend) and the Jellyfin server's own Live TV (`LiveTVSourceType`).
**Xtream Codes** (`RemediaCore/IPTV/XtreamService.swift`) is live channels only, never VOD or series: account check on `player_api.php` with no `action`, channels from `get_live_streams` + `get_live_categories` (not `get.php`), guide from one bulk `xmltv.php`, streams `/live/<user>/<pass>/<id>.ts`. Panels mix ints and strings for the same field, so replies are walked by hand; never put a reply body in a log or error, `player_api.php` echoes the password. Never loop `get_short_epg` across channels: it gets users rate-banned.
The iPhone and Mac apps read the same `LiveTVDataStore` and saved sources and add sources through the same `LiveTVSourceConnector`. Dispatcharr API keys and M3U playlist/guide URLs (which often embed credentials) live in the Keychain (`liveTVSourceToken_`, `liveTVSourceM3U_`, `liveTVSourceEPG_` + source id); the saved source JSON keeps one only if the Keychain write fails. An M3U source id is a hash of its URL (`m3uSourceId`), never the URL itself; older URL-keyed sources are re-keyed on launch with their saved channel ids renamed.

### Content Filter (VOD)

A local VidAngel/ClearPlay-style filter: mute language, skip scenes, never touch the
file. Off by default (Settings → Playback → Content Filtering).
`ContentFilterManager`, owned by `UniversalPlayerViewModel`, merges three sources and
judges all of them against the user's settings at playback time:
1. **The title's own subtitle file**: an English external text subtitle the server
   keeps as a file of its own (`ContentFilterSources.transcriptStream`; such a
   sidecar's key is its URL, `ProviderPlaybackMetadata`), fetched and scanned against
   `ProfanityDictionary` up front. It is the only language source on the `hls` route.
2. **The engine's subtitle cues**: the track on screen, or, with subtitles off and
   no other language source, an embedded English or unlabeled track the filter
   selects and reads unseen (`ContentFilterSources.silentTrack`,
   `syncSilentSubtitleRead`; no preference saved, the user's subtitles stay Off).
   Image tracks (PGS, VobSub, DVB) are read on device by `SubtitleImageReader`
   (Vision), in memory only. Aether route only.
3. **An imported MCF/EDL list** from the user's list source, the only source of
   scene skips. A folder source is searched by file name, IMDb id, then the title's
   id on its server.

Rules that look wrong until you know them:
- **An embedded subtitle stream has no `key`**: only a sidecar file is mapped to one,
  so it cannot be fetched on its own. That is why source 2 reads the
  engine's cues: the silent track is selected in the engine and never drawn. The
  engine holds one subtitle selection, so a track the user turned on always wins
  it, and the silent read only runs while theirs is Off.
- **Image cues are read ahead of the playhead**, one at a time and off the main
  thread, so a line's words are usually known before it is spoken. Text ranks
  before image and forced-only last when the silent track is picked.
- **A title with no English or unlabeled subtitle track cannot be language
  filtered**, and neither can an embedded-only title on the `hls` route. The rail
  says so instead of failing quietly (`ContentFilterSources.languageNotice`): "No
  Readable Subtitles", or "Use English Subtitles" when another language's track is
  on screen and blocks the silent read.
- **moviecontentfilter.com's `.mcf` download is not in real time.** It rescales the
  title onto 0–99:59:59.999 and leaves the player to map it back with the release's
  own start and end, which the app can't know, so such a file is rejected as
  `.unsynchronized`. That site's EDL export takes the start and end and is the
  supported route. An MCF file is a full annotation, not a per-user filter, which is
  why `FilterCategory(mcfName:)` drops topics like product placement and kissing.
- **The list cache is keyed by the URLs a list would be fetched from**, not the
  title's id, so clearing or changing the source can't resurrect an old list. The
  cached copy is deleted only when every candidate answers "not found" (404/410, or
  S3's 403) or holds nothing usable; a timeout, a 5xx, a 401/429, or a page that
  isn't a filter list at all (a captive portal) leaves it in place.
- **Profanity Strength applies to profanity from every source**, imported lists
  included. EDL entries carry no severity and count as strong.
- **Only "fuck" matches inside a word.** Every other term is whole-word, because
  every other term has an innocent host ("Scunthorpe", "cocktail", romanized names).
- **The rail button pauses filtering for the current title only.** It shows only
  while filtering is on in Settings, and `reset()` clears the pause on every item.

### Top Shelf and deep links

**Link entry points live on the SwiftUI scene and must stay there**: `.onOpenURL`
on the `WindowGroup` in `RemediaApp.swift`. In a scene-based app UIKit never calls
the app delegate's `application(_:open:options:)`, and it fails silently. Links
were once handled there for six months, and for that whole time every Top Shelf
button opened the app and did nothing else.

- **One link definition**: `RemediaCore/Links/RemediaLink.swift` builds and parses
  `remedia://play` and `remedia://detail`, and is compiled into the app and the
  Top Shelf extension. Do not write the scheme, a host or a query name as a
  string anywhere else.
- `DeepLinkHandler` holds a link that arrives before the shell is ready
  (`isShellReady`: launch, Who's Watching) and delivers it afterwards.
- **Verify any change by opening a link**, with the app closed and with it
  running. A clean build says nothing about whether the scene receives the URL.

```bash
xcrun simctl openurl <udid> "remedia://detail?ratingKey=<id>"
xcrun simctl openurl <udid> "remedia://play?ratingKey=<id>"
```

### Artwork analysis (Continue Watching, Top Shelf)

Two surfaces read the artwork before drawing over it, and they share one
analysis. `ContinueWatchingCardCompositor.analyse` (in
`ContinueWatchingCardPlacement.swift`) turns a still into `Signals`: face boxes,
a luminance grid, and Vision's attention and objectness maps. The scoring is pure
functions over those signals in the same file (`cost`, `chooseSlot`, `choose`,
`placement`), tested without Vision in `ContinueWatchingCardCompositorTests`.

- **Continue Watching card**: `ContinueWatchingCardCompositor` builds the card
  as one image (the still, a mirrored blurred band under it, a gradient), once
  per still, cached by `ContinueWatchingCardCache`. The title rests leading, on the
  floor (`restingPlacement`), and stays there while it reads (`goodEnoughCost`);
  it moves only when another spot reads clearly better (`moveMargin`), so a row
  keeps one look. `trailingCost` keeps it off the trailing edge unless needed.
  The same hold applies to Top Shelf through `chooseSlot`. The pause screen
  (`PauseScreenView`) does not read its artwork: its logo has a fixed place.
- **Top Shelf logo**: `TopShelfImageCompositor.placement` runs the same `choose`
  over its own candidate rects.
- **The Home hero does not read its artwork.** Its scrim is the Apple TV app's,
  constant black on every image (`HeroBackdropView`); do not bring back a
  brightness-driven boost (it read as a dim filter next to Apple's).
- **Vision needs the CPU pin in the simulator.** The simulator can only build
  Vision's models on the CPU; without `setComputeDevice` under
  `#if targetEnvironment(simulator)` face detection fails there, `Signals.faces`
  is nil and each title stays where it started, which looks like scoring that
  does nothing. Even pinned, the simulator's saliency and objectness maps are
  junk: the same near-zero map for every image (measured 2026-10-20). Faces
  work, but almost every title stays on the floor. **Judge placement on a device
  or on a macOS bench** (swiftc the two pure files plus a small `main.swift`;
  the Mac's Vision returns real maps), never in the simulator.
- **Vision and drawing run on `ContinueWatchingCardCache`'s own serial queue
  (`offPool`), never in a `Task`.** On Swift's cooperative pool a few cards'
  analysis held every thread of a 3-core Apple TV (2nd-gen 4K), and image
  loads and server requests queued behind it: Home stayed empty on some
  launches. The simulator has the Mac's cores and never shows it.
- **Tune the weights, never special-case a title.** A bad placement is fixed in
  `subjectWeight`, `faceWeight`, `travelWeight`, `comfortableLuma` or
  `trailingCost`, with the still added as a test case. A per-title exception fixes
  one card on one server.

### Watch State

`WatchProgressPolicy` is the **only** definition of "has a resume point" and
"how far in" (2% floor, 90% ceiling, one capped fraction). `MediaUserState`,
`MediaItem`, and `TitleMetadata` all delegate to it: there were once three rival
copies under the same name, two of them gating the same resume prompt with
different thresholds. Do not add a fourth: extend the policy.

Two rules that look wrong until you know them:
- **A resume point outranks the watched flag.** `TitleMetadata.isWatched` reports
  false while a rewatch is in progress, and the poster/episode cells draw the
  progress bar *instead of* the watched glyph. A label keyed on
  `viewOffset > 0 && !isWatched` mislabels a resumable rewatch.
  `MediaUserState.isInProgress` adds `!isPlayed` for exactly one reason: On Deck
  must advance past a finished episode.
- **Drawing a partial progress bar is a different rule** (`0 < fraction < 1`) and
  lives at the render sites on purpose. Folding it into the 90% ceiling changes
  every tile.

**Changing watch state must repaint.** `.watchStateChanged` is the live
channel; Home, the detail pages and the carousel observe it. Post it after the
server call. Do not bring back an optimistic path (a cell or a store that marks
the title before the server has answered), and don't reintroduce optimistic
Continue Watching mutation from a shelf (reverted for focus reasons).

**The server marks a title watched by itself only past 90%.** A Jellyfin server keeps
the position of a stop as the title's resume point whenever it lies between 5% and 90%
of the title, also on a title marked watched (measured on 12.4.0). So the player marks
a title watched when its credits begin (`markCurrentAsWatched`), and once more after its
stop when it was left at or after that point (`remediaWatchedAt`).

Home answers the notification through `ServerDataStore.remediaWatchStateChanged()`,
which reads the servers again; behind a film it waits until the player has closed
(`RemediaServerReads`). A library or
drill-in page that is off screen defers its refresh to `viewDidAppear`
(`needsWatchStateRefresh`).

### Content margin and tile grid

Every media surface (Home hero and shelves, library grids, Search,
Discover, Person, the expanded detail with its below-fold rows and footer) rests
on one grid, measured against the Apple TV app's layout:
an **80 pt** side margin, **40 pt** between tiles, and a tile width that divides
the rest by the column count (`MediaRowMetrics.gridWidth`: 6 across = 260 for
posters and cast, 5 = 320 for Continue Watching, 4 = 410 for episodes, 3 = 560).
`MediaRowMetrics.rowLeading` is the one margin, and `tileGap` the one gap. Do not
write either number anywhere else.

- **The grid numbers are ARTWORK numbers; a cell is the lockup's frame.**
  `TVPosterView` and `TVCardView` rest their artwork short of their frame and grow
  into it on focus, so `MediaRowMetrics.Tile` derives the frame, the spacing
  between frames and the frame inset that put the artwork on the grid. Size a
  cell from `Tile.frame`, never from the artwork width.
- **The collapsed carousel card is the one exception to 80**: its content sits 160
  from the screen edge (120 card inset + 40), `PreviewCarouselGeometry.collapsedChromeInset`.
  The below-fold collection rests there untransformed and is pulled left by the
  difference on expand. Its sections set `contentInsetsReference = .none`: the
  collection's safe area changes with that pull, and a section measured from it
  moves outside the morph's clock.
- **`ShelfRowCell` shelves land on the grid exactly; the detail's episode, cast and
  trailer rails do not.** Those are orthogonal sections the focus engine scrolls:
  they rest on the margin, but a mid-rail landing is the engine's (measured: the
  focused view flush with x 1840 going right, about 80 pt past the margin coming
  back left). Insets and in-content padding do not change that; exact landings
  there mean hosting the rail the way `ShelfRowCell` does.
- Music (already at 80), Live TV (`liveLeading`, `EPGTheme.pageMargin`), Settings
  and the sidebar keep margins of their own.

### Media providers

Jellyfin sits behind one seam, on all three apps,
`RemediaCore/MediaProvider/MediaProvider.swift`, with `Jellyfin/` below it.
Views talk to the protocol. A server's item plays through `ProviderPlayback+Prepare.swift`,
which never names a backend.

- **A new feature is a protocol requirement plus its Jellyfin implementation.**
  Keep the server's own words and requests in `Jellyfin/`, behind the seam.
- **Continue Watching goes through `ContinueWatchingRow` and `ContinueWatchingMerge`**,
  which join several servers' rows into one card per title (on ids only, never the
  name). With the one Jellyfin server signed in, its own row and order stand; what
  the row lists is `RemediaContinueWatching`'s.
- Server floor is 10.10 (`JellyfinSession.minimumVersion`), measured on 12.1 and 12.4. No
  per-version code paths.

### Photos

The photo browser is left out of the Apple TV app (`RemediaScope.photos`, false): a photo
library (Jellyfin `photos`, or `homevideos` holding photos and no video) is listed nowhere, and
the code stays. With the switch on it is a library like any other: listed in the sidebar and in
Settings > Sidebar Libraries, opened by
`PhotoLibraryViewController` (`Views/Photos/UIKit/`), a stack of `PhotoGridViewController` grids
with a focusless full-screen `PhotoViewerViewController` (paging and slideshow, both remote
transports through `DirectionalInputBinding`). The names here are tvOS's; the iPhone and Mac
apps have SwiftUI ones in `RemediaiOS/Photos/` and `RemediaMac/Photos/` over the shared
`RemediaCore/Photos/` listing.

- **Photos are `PhotoItem`, never `MediaItem`.** That is what keeps them out of Home rows,
  Search, the detail page, Continue Watching and Top Shelf. Do not map one into a `MediaItem`.
- **One seam: `PhotoProvider.photoPage(in:folder:query:page:)`**, adopted by extension on the
  Jellyfin provider. Every server assumption lives in `JellyfinPhotoProvider.swift`.
- **On iOS and Mac, `BrowseStore.libraries` never holds photo libraries (`photoLibraries` does),**
  which is what keeps photos off Home.
- **Never request the original file.** Thumbnails ask for a 520 px cover, the viewer for a fit
  inside 3840x2160.
- **What Jellyfin does** (measured on 12.1):
  - **A `homevideos` view is a photo library only when it holds photos and no video.**
    `JellyfinProvider.libraries()` asks each one for two counts with no items
    (`homeVideosContent(libraryID:)`: `Items?parentId=<view>&recursive=true&includeItemTypes=Photo&limit=0`,
    then the same for `Video`). A view with a video is `.mixed` and browses by folder, as a
    video library. A failed count fails `libraries()`, so the store keeps the previous list.
    A `photos` view is always a photo library, with no count. A 12.1 server can only create
    `homevideos`. The mapper stays pure (`JellyfinMediaMapper.library(_:providerID:homeVideos:)`).
  - Every level is two `Items` requests with `parentId`: `includeItemTypes=PhotoAlbum,Folder`
    sorted by `SortName`, first page only, and `includeItemTypes=Photo,Video` sorted
    `DateCreated,SortName` descending and paged against `TotalRecordCount`. The media request
    adds `recursive=true` at the root, which lists every photo and clip in the library.
  - **The folders request must say `recursive=false`.** With `includeItemTypes` and a library id
    the server recurses by itself: the root gains every nested album and the library's own
    physical `Folder`. Inside an album it does not.
  - A sub-folder is a `PhotoAlbum`. `RecursiveItemCount` counts its photos and clips at any
    depth. It has no image (404), so the cell keeps the folder glyph.
  - A photo's `PremiereDate` is the camera's wall clock stamped `Z`: read its first ten
    characters as a day in the device's zone. A clip's `PremiereDate`, and `DateCreated` (all a
    photo without EXIF has), are real instants. `DateCreated` arrives only with `fields=DateCreated`.
  - Images come from `Items/<id>/Images/Primary` with the item's tag and no token:
    `fillWidth=fillHeight=520` is a cover, `maxWidth=3840&maxHeight=2160` a fit. Neither
    upscales, both apply EXIF rotation. No size parameters means a full-resolution re-encode.
  - Server limits: HEIC is not indexed (0 of 4), `isFolder` is not an `/Items` parameter, and
    the legacy `X-Emby-Token` header answers 401 (the client sends `Authorization: MediaBrowser`).

### iCloud sync

All three apps sync through `RemediaCore/Sync/`. What Remedia carries is
`CloudSync.syncedAccountKinds`, and the one-time step at Apple is `CloudKit/README.md`.

- **Preferences ride `NSUbiquitousKeyValueStore`, from an allowlist.** `SyncCatalog`
  names every synced key (exact keys plus per-profile/per-server families);
  `PreferenceMirror` reconciles them with `UserDefaults`, which stays the source of
  truth. A new setting does not sync until it is listed. **Never put a secret in KVS**:
  it is unencrypted on disk, and a key that can embed access (a list source URL) stays out.
- **Credentials ride one CloudKit record, encrypted with `encryptedValues`.**
  `AccountVault` holds the record, `AccountSyncCoordinator` runs a cycle, and the
  kinds (`SyncedAccountKind`: Live TV and Jellyfin in `CloudSync.accountKinds`, and
  Seerr's) live in RemediaCore beside their sessions. What a device takes is
  `CloudSync.syncedAccountKinds`, which hands the sync `remediaJellyfin` (it never
  signs a device in by itself) and adds `remediaSeerr`. A new account type is one
  kind registered there, not a per-app hook.
- **Sign-out asks "this device only" or "all devices" when the account is shared**
  (`CloudSync.isSynced(accountID:)`); a token that was ever shared is revoked only
  by "all devices". A tombstone makes the other devices sign out without revoking.
- **One per-device switch, `iCloudSyncEnabled`, off by default**, never itself synced.
  Order at launch: the Live TV store (it re-keys old M3U ids) and the provider registry
  populate first, then `CloudSync.shared.start()`.
- **Adoption reaches the UI through the existing paths**: the provider registry's
  `populateFromCurrentAuth` (the iPhone and Mac apps follow `onSecondaryProvidersChanged`),
  and `CloudSync.onAccountsChanged`. Do not add a second refresh route.

### The pairing service (`pair-site/`)

`pair-site/` is a Cloudflare Worker with one web page, published at `pair.remediatv.com`. No
app target compiles it. The Apple TV app uses it: its first screen's QR Code card shows a QR
code; the page that code opens takes a Jellyfin server's address, a user name and a password
and, where they are typed, a Seerr address and a Live TV address with its user name and
password, locks them in the browser to that Apple TV's key, and the Worker keeps the locked
package until the Apple TV takes it, for 24 hours at most. The iPhone and Mac apps do not use it.

- `src/` is the Worker: `code.js` (one code's states), `requests.js` (the five requests and
  their shapes), `worker.js` (one Durable Object for each code, and the glue). `public/` is
  the page: `lock.js` (the link, a code's id and number, and the lock, on Web Crypto alone),
  `words.js` (its words in eight languages), `pair.js`.
- Plain JavaScript, with no dependencies and no build step. The one tool fetched is
  wrangler, named in `pair-site/wrangler.sh`.
- The service logs nothing and cannot read what it keeps. The page loads nothing from
  another host and keeps nothing in the browser. `python3 Scripts/pair-site.py` checks
  these and exits 1 on a fault.
- Tests: `(cd pair-site && node --test "test/unit/*.test.js")`, and the live ones, which
  run `wrangler dev` and headless Chrome on loopback and take the lock every test run on
  the machine takes:
  `(cd pair-site && lockf -k /tmp/remedia-tests.lock node --test --test-concurrency=1 "test/live/*.test.js")`.
- The lock's two test vectors are `pair-site/test/unit/vectors.js`. Any other
  implementation of the lock has to give the same bytes.
- A package is `"v": 1` with `jellyfin`, and with `seerr` (`address`) and `liveTV`
  (`address`, `username`, `password`) only where the page's optional part was filled in
  (`packageText` in `lock.js`). The Worker cannot tell: every locked package is 8,285 bytes.
  A new part is added the same way, on both sides at once: an Apple TV leaves out an
  optional part it cannot hold to a rule, and says that it was not added.
- The page reads each address before it sends (`reads` in `lock.js`): one that does not read
  as a server's address (a letter in a port, two ports, a colon and no port, a percent escape
  or a mark such as `|` in the name, another scheme than http or https) is said on the phone
  as `addressShape`, where it can still be corrected. `ADDRESSES` in
  `pair-site/test/unit/vectors.js` lists addresses the page sends and addresses it says, and
  `PairingVectors.sentAddresses` and `refusedAddresses` hold the same two lists for the
  Apple TV's rules: change both together. The check puts no address together, and must not:
  `Scripts/pair-site.py` stops any address the page's code names or builds but its one link,
  and lets a bare scheme pass only inside a sentence.
- `Scripts/pair-deploy.sh` publishes the service, and stops while the docs' privacy page
  has no part on pairing (`id="pairing"`). Only the maintainer publishes. That page says what
  the service keeps and what the app sends it and keeps: a change to either changes the page
  first, and the page goes out before the service or the build that makes it true.

**The Apple TV's side is behind `RemediaScope.pairing`, on.** The first screen has a card
after the Jellyfin card, which opens a screen with a QR code and a four-digit number. What a
phone sends is asked about, with the server and the user it names, before any server is asked
anything, and Connect signs in with the app's own sign-in. A setup can also name a Seerr and a
Live TV source (a Dispatcharr server or an Xtream Codes login): the question shows each by
its host and port, and once the sign-in has succeeded each is tried once. With the switch off
there is no card, no code, and no request to the service.

- `RemediaCore/Remedia/RemediaPairing.swift` is the code an Apple TV shows, the opening of
  what the page locked to it (CryptoKit alone) and the rules a setup is held to.
  `RemediaPairingService.swift` is the three requests an Apple TV makes (open, take, close).
  `RemediaPairingSession.swift` is what is kept, and the flow from a code to a sign-in. The
  screens are `Remedia/Remedia/RemediaPairingViewController.swift` and
  `RemediaPairingOffer.swift`, the first screen's card, behind three marked lines of
  `SetupLandingViewController`.
- What is kept is one Keychain item, on this device only (`KeychainHelper.add` with
  `thisDeviceOnly`): the code, a setup once one has arrived, and a deadline at most a day
  after the service first answered. A sign-in, Don't Connect and a passed deadline delete it
  (`RemediaPairingSession.tidy(signedIn:)`, which `RemediaLinks.serversChanged` calls at
  every read of the servers).
- `RemediaPairing.setup(from:)` holds every part of a package to its rules: a stranger can
  send anything to a code that is shown. A Jellyfin part that breaks a rule is no setup at
  all. A Seerr or a Live TV part that breaks one is left out and named in `Setup.unread`:
  nothing of it is kept, shown, asked about or tried, and once somebody is signed in it is
  said as not added, as a part that failed is. A Seerr or a Live TV address is read as the
  sign-in form reads one (https, unless `http://` is typed or the server is at home) and
  keeps no query and no fragment. A Live TV user name and password are both there or both
  empty.
- The question shows each server by its host and port (`RemediaPairing.line(of:)`). A path
  in an address is used and not shown: a Live TV address that ends in
  `/output/m3u/<profile>` is asked for that Dispatcharr channel profile. The rows are set in
  the question's own 24 points, and smaller (`RemediaPairingViewController.rowType`) only as
  far as rows as long as the rules allow need to stand whole on the card: what is asked about
  is never cut.
- After the sign-in, `RemediaPairingSession.begin` tries the two parts side by side:
  `connectSeerr` is `RemediaSeerr.connect(typed:)` with no password, so Seerr is connected by
  a Quick Connect code the app approves with the sign-in it now holds, and **the Jellyfin
  password is never sent to the Seerr address**; `addLiveTV` is the Dispatcharr form's own
  connect (`LiveTVSourceConnector`, asked what `RemediaPairingSession.liveTVRequest(for:)`
  makes: the source's own user name and password, and nothing of the Jellyfin sign-in), with
  its Xtream Codes fallback. A test hands the session stand-ins for both. Neither is tried
  when the sign-in fails, and neither is kept for a second try.
- A Seerr address a setup names counts as connected by hand by the user the setup signs in
  (`RemediaSeerr.connect(typed:)` keeps it with `byHand`, which vouches for it): the package
  held that user's password. So other users of that Apple TV can be signed in to that Seerr
  with nothing pressed, which the privacy page says, and iCloud Sync carries the address,
  exactly as with an address that user connected in Settings.
- A part that could not be added, or could not be read, leaves the sign-in standing and is
  said once, on a card with one button
  (`RemediaPairingViewController.notice(of:then:)`), by whoever takes it
  (`takeMissed()`): the code's screen, or the first screen's card when that screen was closed
  or closing as the sign-in landed. The first screen is left once the card is answered. With
  another screen over the first screen nothing is said, and the log has it.
- A code that still waits when somebody signs in is closed at the service as it is deleted,
  once, so the page stops promising that the Apple TV will pick a setup up. Every deletion
  made for a sign-in goes through `RemediaPairingSession.forget()` or the session's own
  `dropEverything()`, and the sign-in the question starts closes only what is still kept when
  it returns. Neither closes a code whose deadline has passed: the service no longer knows
  it. `forget()` asks nothing where setting up from a phone is not offered: an item an
  earlier build left is deleted with no request.
- When the card's own sign-in lands with nothing, or the card's own screen, presented, the
  first screen is left. With another screen over it, the card has the first screen draw its
  cards again (`refresh`, on the marked line that makes the card), and the first screen stays
  until Start Watching. Where the card is taken away, `refresh` is called only for the card's
  own sign-in that is still adding the rest (`session.state == .connecting`), so the first
  screen says who is signed in meanwhile. Never call it there for any sign-in: an ordinary
  sign-in through the Jellyfin card passes there before `flowFinished()`, which then no
  longer moves focus to Start Watching.
- A log line of pairing is a fixed sentence with at most an error's domain and code. A
  password that arrives is taught to `RemediaLogSecrets` before its line is written, and
  again before every sign-in, and so are a Live TV user name and password.
- A debug build started with `REMEDIA_PAIRING_SITE` asks that service instead of the
  published one, for a walk on one Mac: the variable is read only when its host is 127.0.0.1.
  A release build does not read it, and a test run asks no service unless a test hands it one.
- `RemediaPairingTests` holds the lock's two vectors (`PairingVectors`, in
  `RemediaTests/Helpers/PairingStandIns.swift`). A change to the lock changes
  `pair-site/public/lock.js`, this code and both sets of vectors together.

## Common Tasks

### UI text and localization

Every string a user reads goes through the String Catalog
(`Remedia/Localizable.xcstrings`, `RemediaiOS/…`, `TopShelfExtension/…`; English
is the source, keys are the English text). Xcode extracts a literal only when it
is passed as a localizable type, so:
- **Funnels take `String.LocalizationValue`**: `SettingsRowItem(title:)`,
  `SettingDescriptor`, `EntryStep`, `TileMenuAction`, `MusicMenuItem`,
  `CardStepperConfig`, `presentConfirm`. Pass a bare literal. Text that isn't
  ours (server, library, channel, profile names) goes through `verbatim:`.
  Never add a same-label `String` overload: Swift picks it for literals and
  nothing is extracted (measured).
- **Anywhere else, `String(localized: "…")`.** SwiftUI `Text("…")` already is.
  The `unlocalized_ui_text` lint rule catches literals assigned to UIKit text.
- **Two meanings, two keys.** The same English word in two places shares one
  translation, so give the odd one out its own key:
  `String(localized: "streaming.home", defaultValue: "Home")`.
- **One literal per sentence**, interpolated (`"Resume S\(s), E\(e)"`), never
  concatenated pieces. Counts use one key (`"\(n) albums"`) with English plural
  variants in the catalog.
- **Display text is never an id.** A raw value that is persisted or matched stays
  English and gets a separate `title` (`LiveGenre`, `SubtitleMode`); a header's id
  comes from its English key (`LocalizedStringResource.key`).
- License text, brand names and codec/format tokens stay English.
- Building in Xcode syncs new keys into the catalogs; from the command line, a build and
  `python3 Scripts/translate.py --adopt --built <the build's folder>` list the code's new
  strings, and `--missing`, `--take` and `--check` do the rest.
  The catalogs are `Remedia/Localizable.xcstrings`, `Remedia/InfoPlist.xcstrings`,
  `TopShelfExtension/Localizable.xcstrings`, and the iPhone's and the Mac's own
  (`RemediaiOS/`, `RemediaMac/`), which `translate.py` does not read.

### Adding Settings

Settings is **UIKit** on tvOS (the iOS app's settings are a SwiftUI Form in the Account sheet, `RemediaiOS/Settings/`). A page is a list of `SettingsRowItem` values built in
`Views/Settings/UIKit/SettingsPageModels.swift`; `SettingsPageViewController`
renders each one through `SettingsCell`. Add a row by adding a case to the
relevant page's builder, picking a `SettingsRowItem.Kind`:
- `.navigation` / `.navigationValue` - pushes another page (chevron)
- `.navigationAction` - runs `prepare` (stash the tapped item), then pushes a per-item page
- `.toggle` - On/Off toggle
- `.cycle` - cycles through options in place
- `.action` - runs a handler (supports `destructive:`)
- `.info` - read-only value
- `.option` / `.selectable` - checkmark rows on a picker page
- `.textEntry` - presents `TextEntryViewController`

Every row title renders at one size and weight; there is no per-row-kind
typography. The SwiftUI settings rows are gone (`SettingsComponents.swift` and
`UserProfileSettingsView.swift` are deleted): do not reintroduce them.

**A form that collects several fields** (add-source, Jellyfin sign-in) builds its
rows from `EntryStep`s (`AddLiveTVSourceContent.swift`): one list of its fields.
Nothing opens on arrival; landing on a form and being made to type first read as
forced. Selecting any text row opens the system keyboard at once and Menu goes
straight back, as tvOS Settings does (measured: About > Name has no page between
the row and the keyboard). The keyboard's only header is the field's placeholder,
so the placeholder names the field and examples go in the row's description
panel. Only a field with suggestions shows a page, and no form has one today.

**A row's `key:` is not wired to anything by adding the row.** Nothing reads it
for you and nothing warns you, so a toggle can look and persist perfectly while
having no effect: one shipped that way for 16 builds of the old app, after the UIKit
migration orphaned two keys whose only reader was the deleted SwiftUI library
view. When you add or touch a row, grep its key across the repo: a single hit, in
`SettingsPageModels.swift`, means dead. The Music page was withdrawn for exactly
this (`SettingsPageModels.music` returns no rows): its three rows had no reader. Restore a row
only with its reader. Also check the reader re-renders on
`UserDefaults.didChangeNotification` if the surface computes from the key at
snapshot/render time, and never apply a display preference where it would be
written to a cache.

**Never put a subtitle/description inside a settings row.** Rows are title-only
so the list stays scannable and the focus target stays compact. Any descriptive
copy lives in the **left-side description panel**, which is driven by
`SettingsDescriptors.swift`. Register a descriptor keyed by the row's
`focusedSettingId` with an icon, color, and a clear description. The panel
updates as the user moves focus between rows.

### Image Loading

UIKit surfaces load remote images through `ImageCacheManager` (Music: `MusicChrome.loadArtwork`).
`.thumb`, the default tier, asks the server for a copy fitted inside 900 px (`ArtworkSizing` in
RemediaCore: `MaxWidth`/`MaxHeight` on Jellyfin)
and falls back to the file itself when the server will not size it. `.full` does the same inside the
screen's width in pixels (`ImageQuality.screenPixels`, set at launch), and `.logo` downloads the file:
a logo keeps its transparency. So a `.thumb` load does not warm a later `.full` read of the same
artwork: call `warmFullSize` for that. `prefetch` is part of its caller's task: cancel the task to let
go of what it still downloads. A shelf row and a library's list fetch their posters' covers ahead through
`RemediaTilePrefetch`, their `prefetchDataSource`, which lets a cover go when its place stops coming.
The remaining SwiftUI views use `CachedAsyncImage`:
```swift
CachedAsyncImage(url: imageURL) { phase in
    switch phase {
    case .success(let image): image.resizable()
    case .empty: ProgressView()
    case .failure: Image(systemName: "photo")
    }
}
```

**SVG goes through `SVGRasterizer`** (`RemediaCore/Images/`), reached from both image caches
when ImageIO declines the bytes (ImageIO and `UIImage` have no SVG decoder, measured on tvOS and
iOS 27). That file is the only importer of SwiftDraw, which crashes or hangs on hostile files, and
a logo URL comes from the IPTV provider. So two checks run first: `RemediaSVGGate`, Remedia's own
(`RemediaCore/Remedia/RemediaSVGGate.swift`), and then the inherited `SVGSafetyCheck`.
`SVGRasterizerTests` pins each case. Fuzz again when bumping SwiftDraw: that rule says how, and
what 0.30.0 still does.

## Build & Run

One-time setup: `RemediaCore/Config/Secrets.swift` is ignored by git (`.gitignore` ignores any `Secrets.swift`) and required for every app target to compile. Copy the template and fill in real values (or leave its placeholders for a build that doesn't need Sentry/TMDB/etc. to actually work):

```bash
cp RemediaCore/Config/Secrets.swift.template RemediaCore/Config/Secrets.swift
```

It lives in `RemediaCore/` because all three apps start Sentry through `RemediaCore/Diagnostics/SentryStartup.swift`. Beside it, `TMDBConfig` and `InsightsConfig` are tracked, and `Remedia/Config/InputConfig.swift` is the tvOS app's. Copying the template is the whole step: every target uses Xcode buildable-folder references (`PBXFileSystemSynchronizedRootGroup`), so files are picked up from disk and never need adding to the project. `RemediaApp.swift`, `RemediaiOSApp.swift` and `RemediaMacApp.swift` read `Secrets.sentryDSN`, so no app compiles without it.

Three shared schemes: `Remedia` (tvOS), `Remedia iOS` and `Remedia Mac`. No SwiftFormat is configured.

SwiftLint is configured, but **every stock rule is off** (`only_rules: [custom_rules]`
in `.swiftlint.yml`). It is not a style checker here and has no opinion about force
casts, line length, or naming. It runs five project-specific rules: no SwiftUI on a
UIKit surface, no `UIHostingController` in a cell, no UIKit context menus (dead on
tvOS 26, iOS exempt), no `#if os(...)` in `RemediaCore/` (the platform boundary;
the regex is line-anchored so comments may discuss the directive, and it deliberately
avoids `match_kinds`: a wrong kind name silently disables a custom rule), and no
unlocalized literal assigned to UIKit text. Nothing runs them for you: run them before a build.

```bash
swiftlint lint --strict
```

Do not add stock rules. A full run of the default set produced 129 violations and zero
bugs: all 43 `force_cast` hits were `dequeueReusableCell(...) as! Cell` or
`layer as! CAGradientLayer` behind a `layerClass` override, and all 14 `force_try` hits
were test fixtures. The bar for a new rule is that when it fires, the response is to fix
the code rather than suppress the rule.

```bash
# Build for tvOS Simulator (name one simulator: a generic destination fails to link libass)
xcodebuild -project Remedia.xcodeproj -scheme Remedia -destination 'platform=tvOS Simulator,name=Apple TV' build

# The whole suite: three simulators at once, about six minutes
python3 Scripts/run-tests.py

# One class or one test
python3 Scripts/run-tests.py MediaItemTests
python3 Scripts/run-tests.py MediaItemTests/test_id_returnsRef
```

Most tests live in `RemediaTests/Unit/` (mirrors `Remedia/` roughly by feature: Parsers, Playback, Player, Preferences, Services, Siri, etc.), with shared fixtures/mocks in `RemediaTests/Fixtures/`, `RemediaTests/Helpers/`, `RemediaTests/Mocks/`.

**Building requires full Xcode** (not just Command Line Tools) since it's tvOS. Nothing builds or tests in the cloud: builds, tests and TestFlight uploads run on the maintainer's Mac (`Scripts/run-tests.py`, `Scripts/testflight.sh`). Build with Xcode 27.2: a newer compiler accepts expressions an older one gives up on ("unable to type-check this expression in reasonable time").

**No `.metal` files.** Compiling one needs Apple's separate Metal Toolchain download. Ship a shader as source and compile it at runtime with `makeLibrary(source:)`, as `WelcomeGlowShader` does.

**The Simulator does not fully mimic Apple TV**, especially for focus-engine behavior. Treat Simulator-only verification of tvOS focus/remote-input changes as provisional; say so rather than declaring it fixed.

**`Docs/` is ignored by git**, though some files under it are force-added and do ship: `FEATURE_PARITY.md`, `IDEAS.md`, `DECISION_FUNNEL.md`, `RELATED_REASONS.md`, `UIKIT_FOUNDATIONS.md` and `AETHER_ENGINE_STARTUP_NOTES.md`. A new doc there needs `git add -f`.

## Key Files

| Purpose | File |
|---------|------|
| Player container (SwiftUI) | `Remedia/Views/Player/UniversalPlayerView.swift` |
| Player view model | `Remedia/Views/Player/UniversalPlayerViewModel.swift` |
| Player container (UIKit chrome) | `Remedia/Views/Player/PlayerContainerViewController.swift` |
| Player rail UI (UIKit) | `Remedia/Views/Player/UIKit/PlayerRailView.swift` |
| Rail panel (UIKit) | `Remedia/Views/Player/UIKit/PlayerRailPanelView.swift` |
| Info pane content (UIKit) | `Remedia/Views/Player/UIKit/PlayerInfoPaneViews.swift` |
| Player (AetherEngine adapter) | `Remedia/Services/Playback/AetherPlayer.swift` |
| Route and plan types | `Remedia/Services/Playback/Pipeline/ContentRouter.swift` |
| Aether render surface | `Remedia/Views/Player/Aether/AetherVideoSurfaceView.swift` |
| Caption renderer | `Remedia/Views/Player/UIKit/CaptionOverlayView.swift` |
| libass layer (ASS/SSA) | `Remedia/Views/Player/UIKit/ASSOverlayView.swift` |
| Content filter sources | `Remedia/Services/Playback/ContentFilter/ContentFilterSources.swift` |
| Image subtitle reader | `Remedia/Services/Playback/ContentFilter/SubtitleImageReader.swift` |
| Live TV store | `RemediaCore/LiveTV/LiveTVDataStore.swift` |
| Live TV guide | `Remedia/Views/LiveTV/GuideLayoutView.swift` |
| Live TV player | `Remedia/Views/LiveTV/LiveTVAetherPlayerViewController.swift` |
| Live TV multiview (tiles bind the engine surface) | `Remedia/Views/LiveTV/UIKit/LiveMultiviewViewController.swift` |
| Navigation shell | `Remedia/Views/TVNavigation/UIKit/RootShellViewController.swift` |
| Sidebar | `Remedia/Views/TVNavigation/UIKit/ShellSidebarViewController.swift` |
| Sidebar rows (pure) | `Remedia/Views/TVNavigation/UIKit/ShellSidebarModel.swift` |
| Tab content and launch gates | `Remedia/Views/TVNavigation/TVSidebarView.swift` |
| Setup landing (first screen) | `Remedia/Views/Components/UIKit/SetupLandingViewController.swift` |
| Home, a library's page, Search and Discover | `Remedia/Views/Media/Home/UIKit/HomeViewController.swift` |
| The servers' rows | `Remedia/Services/MediaProvider/ServerDataStore.swift` |
| Who's Watching | `Remedia/Remedia/RemediaWhoIsWatchingViewController.swift` |
| When the app asks who is watching | `Remedia/Remedia/RemediaProfileGate.swift` |
| The saved users | `RemediaCore/Remedia/RemediaProfiles.swift` |
| Remedia's switches | `RemediaCore/Remedia/RemediaScope.swift` |
| Remedia's motion | `Remedia/Remedia/RemediaMotion.swift` |
| `remedia://` links | `RemediaCore/Links/RemediaLink.swift` |
| Deep link handling | `Remedia/Services/DeepLinkHandler.swift` |
| Top Shelf rows | `Remedia/Services/Cache/TopShelfFeed.swift` |
| Top Shelf logo placement | `Remedia/Services/Cache/TopShelfImageCompositor.swift` |
| Continue Watching card | `RemediaCore/Artwork/ContinueWatchingCardCompositor.swift` |
| Artwork analysis and scoring | `RemediaCore/Artwork/ContinueWatchingCardPlacement.swift` |
| Home hero backdrop, scrim and motion | `Remedia/Views/Media/Home/UIKit/HeroBackdropView.swift` |
| Watch progress rule | `RemediaCore/Models/Media/WatchProgressPolicy.swift` |
| Backend seam | `RemediaCore/MediaProvider/MediaProvider.swift` |
| Jellyfin provider | `RemediaCore/MediaProvider/Jellyfin/JellyfinProvider.swift` |
| Jellyfin sign-in | `RemediaCore/MediaProvider/Jellyfin/JellyfinSession.swift` |
| Settings rows / pages | `Remedia/Views/Settings/UIKit/SettingsPageModels.swift` |
| Remedia's filter of Settings rows | `Remedia/Remedia/RemediaSettings.swift` |

## Design Philosophy

- **The guiding principle**: fewer choices on screen, but better choices at every step. Large artwork, minimal navigation, prominent Continue Watching, and a strong visual hierarchy.
- **Simplicity First**: Remove rather than add. The interface should feel calm.
- **Elegant Restraint**: Subtle effects (2% scale, soft glow) over flashy ones.
- **Liquid Glass**: Translucent backgrounds with subtle borders (tvOS 26 aesthetic).
- **Subtle Motion**: Small scale effects, natural animations.
- **Invisible Complexity**: Complex features should feel simple to use.

**Design Don'ts**:
- No over-decoration (gradients, unnecessary shadows)
- No aggressive animations (bouncing, overshooting)
- No redundant icons/labels
- No "just in case" features

## PR Review Standard

Every PR review (contributor or AI-generated) requires two assessments, not one:

1. **Technical**: Will it work? Bugs, Swift 6 correctness, edge cases, regressions.
2. **Fit**: Does it belong in Remedia? Apply these filters:
   - Does it match the design philosophy above (Simplicity First, no "just in case" features) and the guiding principle?
   - Is this better owned by the OS/platform? (If AVPlayer / AetherEngine gets it for free, defer to the system rather than replicate.)
   - Does it add ongoing maintenance surface the project has to own?
   - Does it pull Remedia toward a focused, calm product or away from it?

Good code that adds the wrong thing is still a no. A verdict of MERGE requires both assessments to pass.

**Re-check the head SHA immediately before posting a review**, not just before
starting one. `gh pr view N --json headRefOid,files,state,isDraft`, and compare
against the SHA the review was written from. `mergeable` and the merge-base can
both be unchanged while the author has pushed a fix; a changed file count is the
visible tell. A submitted review cannot be retracted: deleting one returns 422,
and dismissing silently no-ops on a closed PR, leaving only a follow-up comment
as cleanup.

## Troubleshooting

### Focus Not Working in Overlay
UIKit surfaces (the usual case): read `Docs/UIKIT_FOUNDATIONS.md` first. Two traps recur: `indexPathForPreferredFocusedView` must return a path whose cell EXISTS right now, and `setNeedsFocusUpdate` is ignored unless the requesting environment currently CONTAINS focus.

### Post-Video Not Triggering
- Check if `hasTriggeredPostVideo` flag needs resetting
- Verify credits marker detection in `checkMarkers(at:)`
- Ensure `duration > 60` for time-based trigger (one autoplay countdown before the end; at the end when the countdown is off)

## Player (AetherPlayer / AVPlayer) on tvOS

VOD is served by AetherPlayer (`aether` route, the default) or AVPlayer (`hls` route: the server's conversion). Live TV runs on AetherPlayer per grid slot with `LoadOptions.isLive`. AetherEngine does its own demux + HLS-fMP4 remux + HDR handling internally; Remedia has no app-level FFmpeg layer (the packages are linked transitively through AetherEngine only).

On the `aether` route the engine hands AVPlayer each VOD segment while it is still being written (`LoadOptions.progressiveSegmentDelivery`, the engine's default since 7.76.0). The app sets nothing there: a start that waits on a slow source, or a seek that stalls, starts at that option.

The engine's stills (`FrameExtractor.thumbnail`, which `AetherPlayer.scrubFrame` asks for a scrub picture and for a Chapters card where the server has neither trickplay nor a chapter image) stand back while the playing pipeline is thin, on every path since 7.77.0: the call then returns nil, and a Chapters card asks once. The gate opens after three healthy one-second ticks in a row, counted from each load. On the software path a tick is healthy while the title is paused, or plays with a decoded cushion, 4 MB of bytes read ahead and no rebuffer. So a file a server streams with under 4 MB left to read, which is every small test film in a simulator, shows no engine still while it plays: pause it for a few seconds, or give it trickplay.

Since 7.78.0 a `play()` during a fresh load no longer reaches the player or writes playing: an autostarting load ignores it, and a load mounted paused (Live TV joining wireless audio) gets it when the load returns; a `pause()` withdraws it. So Play/Pause pressed while a title loads does nothing. A reload that keeps its session (`reloadAtCurrentPosition`) forwards a `play()` as before. A panel's refusal of the HDR master at a start is remembered until the app next returns from the background, so later HDR and Dolby Vision titles start on the HDR10 base meanwhile: a report of Dolby Vision gone for the rest of a session after one bad start begins there. AV1 is decoded in software on every Apple TV, also one with hardware AV1.

Two engine defaults the app leaves alone show on screen. Since 7.87.0 inverse telecine also finds film in
HD and in interlaced VC-1 and H.264 (on demand, not in plain MPEG-TS files; such a title is sampled before its
first picture), so a film stored as 1080i can play at 23.976, and a stream with both
caption formats shows its CEA-708 text (`embeddedClosedCaptionPreference` picks CEA-608 instead).

### HDR / DV
- Aether drives `AVDisplayManager.preferredDisplayCriteria` itself (host `DisplayCriteriaManager` stands down on the aether route).
- DV is engine-owned; the RPU stays in the samples and Apple's decoder applies it. P5 is a `dvh1` sample entry with `dvcC` and `CODECS="dvh1.05.LL"`. P8.1 / P8.4 are `hvc1` + `dvvC` with `SUPPLEMENTAL-CODECS="dvh1.08.LL/db1p"` (`/db4h` for 8.4), and the HDMI criteria request `dvh1`. The supplemental only rides the master playlist, which is served once the panel is in HDR, so real DV needs a DV TV plus Match Dynamic Range (or HDR/DV output locked). P7 is converted live to single-layer 8.1 (libdovi) on a DV panel. For FEL the `DolbyVisionFelCurves` trait keeps the stream's own mapping and folds the EL's luma residual into each scene's luma curve, so Apple's decoder applies most of the EL (fine detail and grain are lost); there is no load option and no setting. Not the `DualLayerDolbyVision` composer, which stays off. Without DV on the TV, P7 plays the HDR10 base. P8.2 plays its SDR base. Without DV on the TV, 8.x plays its base layer. The app sets neither `dolbyVisionHandling` nor `forceDolbyVisionOnNonDVDisplay`, so the engine defaults apply. P5 has no engine stills, so its scrub pictures are the server's trickplay where it has made them. Routing lives in the engine's `CodecRoutePolicy.swift`.

## Sentry Error Patterns

| Error | Likely Cause |
|-------|-------------|
| `FFmpeg avformat_open_input failed` | Bad stream URL, a network issue, or the server answered with an error page instead of a stream |
| `unsupported codec` | AetherEngine probe failure: check the engine's demux logs |
| `HLS transcode session failed` | The server's conversion did not start |
| `NSURLErrorDomain -999 cancelled` | User navigated away, request timeout |
| Aether/AVPlayer startup fatal → auto HLS fallback | Expected: the player falls back to `.hls` once at the current playback time |

### Performance tracing

Sampling is driven by `options.tracesSampler`, **not** a flat `tracesSampleRate`.
Transactions we deliberately measure (e.g. `live.join`) return 1.0; everything
else returns 0.05, because `enableSwizzling` otherwise emits a transaction for
every UIViewController appearance and HTTP request, and a saturated quota makes
Sentry drop spans server-side (biasing the named measurements, not just thinning
them). Add new measured transaction names to the sampler's 1.0 branch; do not
restore a flat 1.0. Start transactions through `SentryBridge.startTransaction`,
which no-ops in DEBUG.

**Never send stream URLs to Sentry.** Xtream-style IPTV paths embed credentials
(`/live/user/pass/id.ts`) and a Jellyfin stream URL carries its token. Derive a category and send
that (see `LiveJoinTelemetry`), or use `SensitiveDataRedactor.safeURLString`.
