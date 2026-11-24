# Remedia for Mac: notes for feature agents

Native SwiftUI + AppKit app. Logic lives in `RemediaCore/` (shared with iOS and tvOS, no `#if os`), GUI in
`RemediaMac/`. Parity target: everything `RemediaiOS/` offers except Downloads (iOS only).
Each feature owns the files listed below; do not edit another feature's file, extend through the contract.

## Navigation contract (`Shell/MacNavigation.swift`)

- `MacRoute`: `.detail(MediaItem)`, `.hub(MediaHub)` (See All), `.playlist(MediaPlaylist)`, `.library(MediaLibrary)`.
  `MacRootView` maps each case to its view once. A new page type is a new case plus one line there.
- `MacSidebarItem`: `.home .search .liveTV .favorites .library(_) .playlists(providerID:)`.
- Environment closures, set by `MacRootView`:
  - `@Environment(\.macOpen)`: `macOpen(.detail(item))` pushes on the current row's stack.
  - `@Environment(\.macSelect)`: `macSelect(.search)` switches sidebar row.
  - `@Environment(\.macOpenAccount)`: presents the account sheet.
- Each sidebar row has its own `NavigationStack` and path; a server switch (`browse.sessionGeneration`) resets all.

## Environment objects

`AppSession` (`app`), `BrowseStore` (`app.browse`, every server's content, via `MediaProviderRegistry`),
`MacPlaybackController`. The Settings scene gets the same three. Sheets inherit them on macOS.

## Playing

`@EnvironmentObject MacPlaybackController`: `play(item, fromBeginning:, sourceID:, queue:)`, `close()`, `playbackError`.
Setting a request makes `macPlaybackHost` cover the window with `MacPlayerView(request:onClose:)`
(`Player/`). The player agent owns that view, `Player/MacPlaybackCommands.swift` (the Playback menu) and the
session behind it. Routing to copy: `IOSPlaybackController.startItem` in `RemediaiOS/Player/IOSPlaybackController+Provider.swift`
(`ProviderBackend`, local vs remote); shared backends are in `RemediaCore/Client/`
(`AppSession+Playback`, `PlayerBackend`, `ProviderBackend`). Of the iPhone's and the Mac's files, only each app's `Player/AetherPlayer.swift` may import AetherEngine.

## Item actions

`@Environment(\.macActions)` (`MacActions`, `Shell/MacActions.swift`): play, playFromBeginning, playQueue, shuffleLibrary,
shuffleShow, addToPlaylist, open, setWatched, setFavorite, playExtra, refreshMetadata, delete, `preparingID`.
`.macContextMenu(item)` or `MacItemMenu(item:)` gives the right-click menu. No download actions.

## Components (`Shell/MacComponents.swift`, `Shell/MacArtworkCache.swift`)

`MacImage(url:)`, `MacItemArtwork(item:kind:width:aspectRatio:)`, `MacResolvedLogo`, `.macWatchState(item)`, `.macTileHover()`,
`.macPill()`, `MacPosterCard(item:width:showsCaption:)`, `MacContinueCard(item:width:)`, `MacTileButton(item:) { }`
(click opens detail, right-click menu), `MacShelfHeader`, `MacRail(title:hub:kind:items:badge:) { item, width in }`,
`MacShelfView(hub:)`, `MacPosterGrid(items:loadMore:)` / `(slots:slotAppeared:)`, `MacServerFailureBanner`, `MacErrorView`,
`MacAccountAvatar`, `MacAccountButton`, `MacFeaturePlaceholder`, `MacMetrics`. Images load through `MacArtworkCache`
(`cachedImage(for:)`, `image(for:)`); `ClientHost.prefetchImage` is wired to it.

## Files by feature, with the iOS source to port

| Area | Mac file | iOS source |
|---|---|---|
| Home | `Home/MacHomeView.swift`, `MacHubGridView.swift` | `Browse/Home/IOSHomeView`, `IOSHeroFeed`, `IOSHomeHero`, `IOSHubGridView`, `Browse/Components/IOSThemeVideoBackdrop`, `IOSAmbientBackdrop` |
| Library | `Library/MacLibraryView.swift` | `Browse/Library/IOSLibraryView` (Recommended + Browse, sort via `IOSLibrarySorts`) |
| Photos | `Photos/MacPhotoLibraryView.swift` (grid, folders, clips), `MacPhotoViewer.swift` (arrows, Space slideshow, Esc, pinch) | `RemediaiOS/Photos/`; listing in `RemediaCore/Photos/` |
| Playlists | `Library/MacPlaylistViews.swift` | `Browse/Library/IOSPlaylistViews` |
| Favorites | `Library/MacFavoritesView.swift` | `Browse/Library/IOSFavoritesView` |
| Detail | `Detail/MacDetailView.swift` | `Browse/Detail/IOSDetailView`, `IOSDetailSections` |
| Search | `Search/MacSearchView.swift` | `Search/IOSSearchView` |
| Player | `Player/MacPlayerView.swift`, `MacPlaybackCommands.swift` | `Player/` (`IOSPlaybackController`, `IOSPlayerChrome`, `IOSCaptionOverlay`, `IOSNowPlaying`), `Player/IOSPlayerView` |
| Live TV | `LiveTV/MacLiveTVView.swift` | `LiveTV/` (all seven files; shared logic in `RemediaCore/LiveTV/LiveClient.swift`) |
| Settings, Account | `Settings/MacSettingsView.swift`, `MacAccountView.swift`, `MacSignInViews.swift` | `Settings/IOSAccountView`, `IOSHomeSettings`, `IOSSettingsPages`, `IOSLiveTVSettingsView`, `IOSServerSignInView`, `Shell/IOSAccountViews` |
| Shell | `Shell/MacRootView.swift`, `MacCommands.swift` | `IOSRootView`, `Shell/IOSAccountViews` |

## Rules

- Strings: `String(localized:)` / SwiftUI literals; `RemediaMac/Localizable.xcstrings` (source `en`).
- New settings keys that should sync must be added to `RemediaCore/Sync/SyncCatalog`. Mac-only keys: `MacSettingsKeys`.
- Logic that is not view code goes to `RemediaCore/`, not here. No Downloads UI (ignore `BrowseStore.canDownload`).
- `remedia://` links: `RemediaLink` is in `RemediaCore/Links/` (also compiled into Top Shelf); `MacRootView` resolves them with `RemediaLinkResolver`.
- Offline progress is dropped on the Mac (`NoOfflineHost`).
