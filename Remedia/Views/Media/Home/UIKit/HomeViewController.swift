// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

// The UIKit Home, also driving the library, Search, collection and playlist surfaces by `mode`.
// `HeroBackdropView` sits behind the collection; sections run hero, Continue Watching, then Recently
// Added per library. Detail and the preview carousel present from here, and a dismissed preview's
// `PreviewSourceTarget` maps back to the tile to refocus.

import UIKit
import TVUIKit
import Combine
import os.log

private let homeUIKitLog = Logger(subsystem: "com.smidley.remedia", category: "HomeUIKit")

// MARK: - Section model

nonisolated struct HomeSectionID: Hashable, Sendable {
    let raw: String
    static let hero = HomeSectionID(raw: "hero")
    /// Library-mode-only sections: the sort header (title + count + sort
    /// button) and the paginated poster grid below the hub rows.
    static let sortHeader = HomeSectionID(raw: "sortHeader")
    static let grid = HomeSectionID(raw: "grid")
    /// Favorites-mode-only: the two rows, movies then shows.
    static let favoriteMovies = HomeSectionID(raw: "favorites.movies")
    static let favoriteShows = HomeSectionID(raw: "favorites.shows")
    /// Library-mode-only: the library's Collections shelf. Each library key
    /// has its own cached controller, so the id cannot collide.
    static let libraryCollections = HomeSectionID(raw: "collections")
    /// Search-mode-only sections: the empty-query prompt, the inline
    /// searching/error/no-results state, and the grouped result grids.
    static let searchPrompt = HomeSectionID(raw: "search.prompt")
    static let searchState = HomeSectionID(raw: "search.state")
    static func searchGroup(_ key: String) -> HomeSectionID { .init(raw: "search.group:\(key)") }
    static func hub(_ hubID: String) -> HomeSectionID { .init(raw: "hub:\(hubID)") }
}

/// Which surface this controller renders. The library page IS the home page —
/// same hero, rows, focus, scroll, backdrop — just fed a single library's hubs
/// (plus, later, a sortable grid section). One implementation, two surfaces:
/// parity by construction instead of a separate VC that drifts.
enum HomeMode {
    case home
    /// A single library (`key` = its settings key, `title` for headers).
    case library(key: String, title: String)
    /// The Search surface: no hero — a prompt/recents state when the query is
    /// empty, inline searching/error/no-results states, and grouped poster
    /// GRIDS of results (Movies & TV / Episodes & Seasons / Music). The query
    /// arrives from `SearchContainerViewController` via `updateSearchQuery`.
    case search
    /// Favorites surface: no hero, one poster grid of every server's favorite
    /// movies and shows (`FavoritesFeed`), merged by title, whole in page 0.
    case favorites
    /// Collection page: one collection's members under the collection's title.
    case collection(MediaItem)
    /// One server's video playlists as a poster grid (its sidebar Playlists row).
    case playlists(providerID: String)
    /// Playlist page: a collection-style page of the entries in server order, under Play and Shuffle.
    case playlist(MediaItem)
}

nonisolated struct HomeItemID: Hashable, Sendable {
    let sectionID: HomeSectionID
    /// Item identifier — the item's id for rows, "hero-overlay" for hero,
    /// `skeletonSentinel` for the loading-skeleton card at row end.
    let itemID: String

    /// Reserved string used as the itemID for a section's loading-skeleton
    /// card. No real item will ever produce this value.
    static let skeletonSentinel = "__skeleton__"
}

enum HomeSectionKind: Equatable {
    case hero
    case continueWatching
    case recentlyAdded
    /// Library mode only — full-width sort header (library title + item
    /// count + focusable sort button and View menu,
    /// `MediaLibrarySortControl`).
    case sortHeader
    /// Library mode only — 6-across paginated poster grid of the whole
    /// library, sorted by `gridSort`; or, in the Collections view, the
    /// library's collection list whole.
    case grid
    /// Search mode only — the empty-query prompt + recent-searches pills.
    case searchPrompt
    /// Search mode only — inline searching / error / no-results state.
    case searchState
    /// Search mode only — one grouped result grid (Movies & TV, Episodes &
    /// Seasons, Music) with a row-style header. Same 6-across poster grid
    /// as the library, no pagination (search caps at 80 results).
    case searchGrid
    /// Search mode only — the People row: cast and crew circles, each opening its person page.
    case searchPeople
}

struct HomeSectionData {
    let id: HomeSectionID
    let kind: HomeSectionKind
    let title: String?
    /// Header style for the section (see `HubHeaderView.Style`).
    let headerStyle: HubHeaderView.Style
    /// Total item count for the "X of Y" indicator; nil when the row has none.
    let totalSize: Int?
    /// MediaItems for hub, CW and grid sections.
    var items: [MediaItem]
    /// The hero carousel's items; empty is the hero's loading placeholder.
    var heroMediaItems: [MediaItem] = []
    let hubKey: String?
    let hubIdentifier: String?
    /// The header's server badge (the server's name); nil with one server.
    var sourceBadge: String? = nil
    /// Search's People row.
    var people: [MediaPerson] = []

    /// True when this section holds music (artist/album/track). Sections are
    /// content-uniform (a whole row / library is music or not), so the first
    /// item is representative. Drives 1:1 square tiles instead of 2:3 posters.
    var isMusic: Bool { items.first?.isMusic == true }
    /// Search's Episodes & Seasons row, drawn as episode stills with captions.
    var isEpisodeRow: Bool { kind == .searchGrid && (items.first?.kind == .episode || items.first?.kind == .season) }

    static func hub(id: HomeSectionID, title: String, items: [MediaItem], isContinueWatching: Bool, hubKey: String?, hubIdentifier: String?, totalSize: Int? = nil) -> HomeSectionData {
        HomeSectionData(
            id: id,
            kind: isContinueWatching ? .continueWatching : .recentlyAdded,
            title: title,
            headerStyle: .swiftUIInfiniteRow,
            totalSize: totalSize,
            items: items,
            hubKey: hubKey,
            hubIdentifier: hubIdentifier
        )
    }

    /// Search mode: empty-query prompt with recent searches.
    static func searchPrompt() -> HomeSectionData {
        HomeSectionData(
            id: HomeSectionID.searchPrompt,
            kind: .searchPrompt,
            title: nil,
            headerStyle: .swiftUIInfiniteRow,
            totalSize: nil,
            items: [],
            hubKey: nil,
            hubIdentifier: nil
        )
    }

    /// Search mode: inline searching / error / no-results state.
    static func searchState() -> HomeSectionData {
        HomeSectionData(
            id: HomeSectionID.searchState,
            kind: .searchState,
            title: nil,
            headerStyle: .swiftUIInfiniteRow,
            totalSize: nil,
            items: [],
            hubKey: nil,
            hubIdentifier: nil
        )
    }

    /// Search mode: one grouped result grid with a header.
    static func searchGrid(id: HomeSectionID, title: String, items: [MediaItem]) -> HomeSectionData {
        HomeSectionData(
            id: id,
            kind: .searchGrid,
            title: title,
            headerStyle: .swiftUIInfiniteRow,
            totalSize: nil,
            items: items,
            hubKey: nil,
            hubIdentifier: nil
        )
    }

    /// Search mode: the People row.
    static func searchPeople(people: [MediaPerson]) -> HomeSectionData {
        HomeSectionData(
            id: HomeSectionID.searchGroup("people"),
            kind: .searchPeople,
            title: String(localized: "People"),
            headerStyle: .swiftUIInfiniteRow,
            totalSize: nil,
            items: [],
            hubKey: nil,
            hubIdentifier: nil,
            people: people
        )
    }

    /// The hero carousel; no items is the loading placeholder.
    static func hero(items: [MediaItem]) -> HomeSectionData {
        HomeSectionData(
            id: .hero,
            kind: .hero,
            title: nil,
            headerStyle: .swiftUIInfiniteRow,
            totalSize: nil,
            items: [],
            heroMediaItems: items,
            hubKey: nil,
            hubIdentifier: nil
        )
    }

    /// Library mode: the sort-header section. `title` carries the library
    /// title for `MediaLibrarySortControl.configure(title:count:sortName:view:viewMenu:)`;
    /// count, sort name and view live on the controller
    /// (totalGridCount / gridSort / gridShowsCollections).
    static func sortHeader(title: String) -> HomeSectionData {
        HomeSectionData(
            id: .sortHeader,
            kind: .sortHeader,
            title: title,
            headerStyle: .swiftUIInfiniteRow,
            totalSize: nil,
            items: [],
            hubKey: nil,
            hubIdentifier: nil
        )
    }

    /// Paginated poster grid. `items` carries the grid slots. Library mode
    /// passes no title (its sort header names the library); the collection
    /// page passes the collection's title, drawn in the large page-title
    /// style.
    static func grid(items: [MediaItem], title: String? = nil) -> HomeSectionData {
        HomeSectionData(
            id: .grid,
            kind: .grid,
            title: title,
            headerStyle: title == nil ? .swiftUIInfiniteRow : .swiftUIWatchlist,
            totalSize: nil,
            items: items,
            hubKey: nil,
            hubIdentifier: nil
        )
    }
}

// MARK: - Controller

@MainActor
final class HomeViewController: UIViewController {

    /// Search mode: the controller changed the query itself (a recents pill
    /// was tapped) — the container mirrors it into the search bar.
    var onSearchQueryChangedByController: ((String) -> Void)?

    /// Surface selector — .home (default) or .library(key:title:). All
    /// library-specific behavior branches off this; home-mode code paths are
    /// byte-identical to before the mode was introduced.
    let mode: HomeMode

    /// Collection mode: runs once the page has been dismissed, never when it
    /// only covers itself with a carousel or detail. The carousel passes one
    /// that puts focus back on the below-fold tile that opened the page.
    var onDismiss: (() -> Void)?
    /// Library mode: the tab container, which saves the View choice and adds Folders.
    var onSelectViewMode: ((LibraryViewMode) -> Void)?

    var hasCollections: Bool { !libraryCollections.isEmpty }
    /// Collection mode's blur-fade transition. UIKit holds a transitioning
    /// delegate weakly, so the page keeps it alive (PersonDetailViewController
    /// does the same).
    private let blurFade = BlurFadeTransitioningDelegate()

    /// The collection or playlist a drill-in page shows; nil on every other surface.
    var drillInItem: MediaItem? {
        switch mode {
        case .collection(let item): item
        case .playlist(let item): item
        default: nil
        }
    }
    /// The collection and playlist pages: presented over the surface they were opened from.
    var isDrillInPage: Bool { drillInItem != nil || RemediaRowsPage.isOpenedFromATile(providerLibrary) }   // Remedia: a network's page or a genre's is opened over the page its tile is on, as a collection's is

    /// The playlist page's rows, in server order; the grid shows their items.
    private(set) var playlistEntries: [PlaylistEntry] = []
    /// The server's answer, not the opener's: a list opened from search or a carousel was never listed.
    private var playlistIsSmart = true
    /// The playlist page's Move mode (nil on other pages), and the order it started from.
    private var entryMove: GrabReorderController?
    private var entriesBeforeMove: [PlaylistEntry] = []
    /// A refresh was held back or a load dropped during the move; reload when it ends without a server call.
    private var refreshAfterMove = false
    /// The playlists grid's lists, kept for `isSmart`: the grid holds only items.
    private var loadedPlaylists: [MediaPlaylist] = []

    /// The library a library page shows. Grid, rows, collections, A to Z bar
    /// and hero go through its server's `MediaProvider`. The mode's key is
    /// `providerLibrary.settingsKey`.
    private let providerLibrary: MediaLibrary?

    init(mode: HomeMode = .home, providerLibrary: MediaLibrary? = nil) {
        self.mode = mode
        self.providerLibrary = providerLibrary
        // Library mode restores the persisted per-library sort; Home never reads gridSort.
        if case .library(let key, _) = mode {
            self.gridSort = LibrarySettingsManager.shared.getSortOption(for: key)
            self.libraryFilter = Self.sessionFilters[key] ?? .none
        } else {
            self.gridSort = .addedAtDesc
        }
        super.init(nibName: nil, bundle: nil)
        if isDrillInPage {
            // A drill-in like the person page and the standalone detail: the
            // shell has no navigation controller, so it blur-fades in over
            // whatever presented it.
            modalPresentationStyle = .overFullScreen
            transitioningDelegate = blurFade
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    deinit {
        // Diagnostic for the launch double-build: confirms whether the
        // discarded first instance actually deallocates. Cancellables release
        // with the instance, and the scroll display link holds only a weak
        // proxy (see DisplayLinkProxy), so nothing here can pin the VC.
        StartupTimer.mark("HomeVC deinit")
    }

    /// This library's non-empty collections in server order, filled by
    /// refreshThisLibraryHubs. Feeds the Collections row and, while the
    /// Collections view is on, the grid. Kept as-is
    /// when a fetch fails.
    private var libraryCollections: [MediaItem] = []
    /// A library's own rows (Continue Watching, Recently Added).
    private var providerLibraryRows: CachedHomeRail = []
    /// A library page's hero.
    private var providerHeroItems: [MediaItem] = []

    /// Backmost ambient wash, diffused by the frost above it; latched once per screen
    /// (see updateAmbientIfNeeded()).
    private var ambientView: AmbientBackdropView!
    private var backgroundBlurView: UIVisualEffectView!
    private var backdropView: HeroBackdropView!
    /// Remedia: a title rested on in the top picture plays its clips there.
    private let remediaHeroPreview = RemediaHeroPreview()
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<HomeSectionID, HomeItemID>!

    /// Leading-edge guide that stops fast Left swipes escaping to the sidebar mid-row. `didUpdateFocus`
    /// points it at `item - 1`, or leaves it empty at item 0 so focus passes to the sidebar.
    private var leftEdgeFocusGuide: UIFocusGuide!

    /// Full-screen state placeholder (notConnected / loading / error / empty).
    /// `isHidden` toggles based on auth + data-store state precedence
    /// matching `PlexHomeView.body`.
    private var stateView: HomeStateView!
    /// True while `stateView` is showing a state that carries a focusable
    /// action button (.error / .empty). Drives preferredFocusEnvironments so a
    /// contentless Home always has a reachable focus target.
    private var stateViewHasFocusableAction = false
    /// Collection page only: a zero-size focus target that holds focus while
    /// page 0 is in flight, so focus never stays on the library tile under
    /// this modal. Visible only in the loading state (see updateHomeState).
    private let collectionFocusAnchor = PreviewFocusAnchorView()

    private var sectionsSnapshot: [HomeSectionData] = []

    /// Hero carousel index (drives backdrop image + overlay current item).
    private var heroCurrentIndex: Int = 0

    private var dataStoreObservers: Set<AnyCancellable> = []

    private var hasMarkedFirstFrame = false

    /// Pending focus restoration after preview dismiss.
    private var pendingPreviewRestore: PreviewSourceTarget?
    private var shouldRestoreCollectionFocusMemoryAfterPreview = false

    /// The merged Continue Watching row's other copies, by the card shown: a
    /// card's watch-state actions go to every copy, or one would bring it back.
    private var mergedCWOthers: [MediaItemRef: [MediaItem]] = [:]
    static let mergedContinueWatchingID = HomeSectionID(raw: HomeRowOrder.continueWatchingKey)

    // MARK: Library-mode grid state
    //
    // The grid is sparse: one slot per item once the first page reports the total, so the alphabet
    // bar can jump without loading everything before it. `gridGeneration` bumps on every reset
    // so an in-flight page from an older sort discards itself.

    /// Grid slots as rendered. nil = not loaded yet. `totalGridCount` long once the
    /// first page has landed. Slot identity is positional (`gridSlotID`), so
    /// a page landing under the focused cell reconfigures it in place instead
    /// of deleting it out from under the engine.
    private var gridItems: [MediaItem?] = []
    /// Authoritative library item count (drives the sort-header count and
    /// the slot array's length).
    private var totalGridCount = 0
    /// Active sort for the grid. Initialized from LibrarySettingsManager in
    /// `init` for library mode; never read in home mode.
    private var gridSort: LibrarySortOption
    /// Pages (by `gridPageSize` index) fetched or in flight this generation.
    /// A page that fails is removed so scrolling back over it retries.
    private var gridPagesRequested: Set<Int> = []
    /// Generation token — see the MARK comment above.
    private var gridGeneration = 0
    /// Library grid page size.
    private let gridPageSize = 60
    /// Collection page only: page 0's outcome. An empty `gridItems` reads the
    /// same while the request is in flight, after it failed and after an
    /// empty answer, so updateHomeState reads this instead. Set by
    /// loadGridPage's page 0 success and catch, reset by the retry.
    private enum PageZeroState: Equatable { case loading, loaded, failed(String) }
    private var pageZero: PageZeroState = .loading
    /// Letter → offset table behind the alphabet bar; nil under a non-title
    /// sort or before the counts arrive.
    private var alphabetIndex: LibraryAlphabetIndex?
    /// Slot revealed by the last letter jump. Consumed by
    /// `indexPathForPreferredFocusedView` when Left leaves the bar for the
    /// grid; cleared once focus is in the grid.
    private var pendingGridFocusItem: Int?
    /// The Collections view. While on, `gridItems` is `libraryCollections`
    /// in server order.
    private var gridShowsCollections = false
    /// Remedia: Poster View as the list was last drawn (RemediaLibrarySwitch.showsPosters). Changed only
    /// while the list is drawn again: a card kept for a place in the list cannot become a poster.
    private var remediaShowsAsPosters = RemediaLibrarySwitch.showsPosters.isOn()
    private var remediaRowsDrawnAsPosters = RemediaLibrarySwitch.showsPosters.isOn()   // Remedia: Poster View as a row was last drawn
    /// Genre, Decade and Unwatched on the Titles grid of a video library, kept per library for the
    /// session (never persisted).
    private var libraryFilter = LibraryFilter.none
    private var filterOptions = LibraryFilterOptions()
    private static var sessionFilters: [String: LibraryFilter] = [:]
    /// Remedia: the titles a filter's new list keeps glide to their places in it. Not private, so a test can read it.
    let remediaFilterGlide = RemediaFilterGlide()
    private let alphabetBar = LibraryAlphabetBarView()
    private let letterIndicator = LibraryLetterIndicatorView()
    /// Desired bar state; the fade's completion reads it so an interrupted
    /// hide cannot land after a newer show.
    private var alphabetBarShown = false
    /// One-shot: `preferredFocusEnvironments` routes the next focus update to
    /// `pendingGridFocusItem` (strip idle return, letter stepping).
    private var wantsPendingGridFocus = false
    /// A few seconds parked on a letter hands focus back to the grid.
    private var stripIdleWork: DispatchWorkItem?
    private var gridSectionIndex: Int? { sectionsSnapshot.firstIndex(where: { $0.kind == .grid }) }

    // MARK: Fast scroll (held Up/Down)
    //
    // After ~1.5s of a held arrow tvOS hands focus to its hidden fast-scroll index bar, which cannot
    // scroll this self-driven collection. That hand-off is the fast-mode signal: the offset is driven
    // here while the arrow stays down, and release lands focus on the centre tile.

    /// Up/Down arrow currently held, tracked at the controller so a hold that
    /// began on a tile is still known once focus sits on the hidden bar.
    private var heldArrow: UIPress.PressType?
    private var isOnSystemIndexBar = false
    private var fastScrollLink: CADisplayLink?
    private var fastScrollStart: CFTimeInterval = 0
    private var fastScrollLastTick: CFTimeInterval = 0
    /// The single item id of the sort-header section.
    private static let sortHeaderItemID = HomeItemID(sectionID: .sortHeader, itemID: "sort-header")

    private static func gridSlotID(_ index: Int) -> HomeItemID {
        HomeItemID(sectionID: .grid, itemID: "grid-\(index)")
    }

    /// Empty-state copy for the current surface.
    private var emptyStateMessage: String {
        switch mode {
        case .collection:
            return String(localized: "This collection is empty.")
        case .playlists:
            return String(localized: "No playlists yet.")
        case .favorites:
            return String(localized: "No favorites yet. Hold Select on a movie or show to add one.")
        case .playlist:
            return String(localized: "This playlist is empty.")
        case .library where RemediaDiscoverPage.isDiscover(providerLibrary): return RemediaDiscoverPage.emptyMessage   // Remedia: Discover is no library
        case .library:
            return String(localized: "This library is empty.")
        case .home, .search:
            return String(localized: "Your library appears to be empty.")
        }
    }

    /// Hero gate for every mode, despite the name: `HeroSources` on Home, `showLibraryHero` (on when
    /// never set) on a library page.
    private var showHomeHero: Bool {
        // Remedia: a Jellyfin collection's page draws its picture as a hero does (RemediaCollectionPage).
        if case .collection = mode { return true }
        if RemediaLibraryCollections.isCollections(providerLibrary) { return false }   // Remedia: a library's collections have no top picture, so their posters start under the sidebar's pill
        switch mode {
        case .home:
            return HeroSources.isEnabled
        case .library:
            return (UserDefaults.standard.object(forKey: "showLibraryHero") as? Bool) ?? true
        case .search:
            return false  // Search has no hero — keyboard + results only
        case .collection, .playlist:
            return false  // A collection page is its title and grid
        case .playlists, .favorites:
            return false  // The grid alone
        }
    }
    /// `promptResumeOrRestart` AppStorage gate.
    private var promptResumeOrRestart: Bool {
        UserDefaults.standard.bool(forKey: "promptResumeOrRestart")
    }

    // MARK: - Lifecycle

    /// Search mode's top inset IS the safe area (see `updateContentTopInset`),
    /// so it has to be re-read whenever the search chrome grows or collapses.
    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        updateContentTopInset()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Diagnostic only — the embedded orthogonal scrollers are NOT
        // configured or driven in any way (the layout owns them and reverts
        // external writes; the shelf margin lives in the section contentInsets
        // instead, see makeHubSectionLayout).
        for subview in collectionView.subviews {
            if let scroller = subview as? UIScrollView {
                observeScrollerSettleIfNeeded(scroller)
            }
        }
    }

    /// Diagnostic: log where each hub row's embedded scroller settles after a
    /// focus-driven scroll, so landing offsets can be checked against the
    /// shelf grid (multiples of tile+gap) without guessing from screenshots.
    private var scrollerSettleObservations: [ObjectIdentifier: NSKeyValueObservation] = [:]
    private var scrollerSettleWork: [ObjectIdentifier: DispatchWorkItem] = [:]

    private func observeScrollerSettleIfNeeded(_ scroller: UIScrollView) {
        let id = ObjectIdentifier(scroller)
        guard scrollerSettleObservations[id] == nil else { return }
        // A scroll view's offset changes on the main thread, and the work below is queued on the main queue.
        scrollerSettleObservations[id] = scroller.observe(\.contentOffset, options: [.new]) { [weak self, weak scroller] _, _ in
            MainActor.assumeIsolated {
                guard let self, let scroller else { return }
                let workID = ObjectIdentifier(scroller)
                self.scrollerSettleWork[workID]?.cancel()
                let work = DispatchWorkItem { [weak scroller] in
                    MainActor.assumeIsolated {
                        guard let scroller else { return }
                        let x = scroller.contentOffset.x
                        let inset = scroller.adjustedContentInset
                        NSLog("[ShelfSettle] x=%.1f insetL=%.1f insetR=%.1f y=%.0f", x, inset.left, inset.right, scroller.frame.minY)
                    }
                }
                self.scrollerSettleWork[workID] = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
            }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if case .library = mode { StartupTimer.mark("HomeVC.viewDidLoad (library)") }
        else { StartupTimer.mark("HomeVC.viewDidLoad (home)") }
        // No opaque base behind `backgroundBlurView`, so the blur samples what is behind the home. Search
        // keeps the clear root too: an opaque fill reads as a darker panel against the system surround.
        view.backgroundColor = .clear
        // Collection page: presented over the library through
        // BlurFadeAnimator, which assumes an opaque page.
        if isDrillInPage { view.backgroundColor = .black }

        Perf.event(.homeFirstRender, message: "viewDidLoad start")

        configureBackdrop()
        configureCollectionView()
        RemediaNetworkBadge.install(in: view, over: collectionView, for: providerLibrary)   // Remedia: a network's page or a genre's says whose it is
        configureStateOverlays()
        configureDataSource()
        observeDataStore()
        observeUserDefaults()

        applySnapshot(animated: false)
        updateHomeState()

        switch mode {
        case .home:
            // Home's rows are `ServerDataStore`'s, which loads them itself.
            break
        case .library:
            // Library page: only this library's rows; the grid's first page loads in parallel.
            Task { @MainActor in await refreshThisLibraryHubs() }
            if RemediaRowsPage.isOpenedFromATile(providerLibrary) { view.addSubview(collectionFocusAnchor) }   // Remedia: a network's page or a genre's is over another page, and holds focus itself while its titles come
            loadGridPage(containing: 0)
            loadAlphabetIndex()
            loadFilterOptions()
        case .search:
            // Search page: no upfront content — results arrive per query.
            break
        case .playlists, .favorites:
            // A server's playlists, or every server's favorites, whole in page 0.
            loadGridPage(containing: 0)
        case .collection, .playlist:
            // Collection page: its members only. No hubs, hero or alphabet
            // bar. The zero-size anchor is the page's focus target while
            // page 0 loads.
            collectionFocusAnchor.frame = .zero
            view.addSubview(collectionFocusAnchor)
            // A 416-member collection is 70 rows: keep tvOS's fast-scroll
            // index bar invisible, as library mode does. It still takes focus
            // on a held Up/Down, which starts the page's own fast scroll.
            collectionView.showsVerticalScrollIndicator = false
            collectionView.indexDisplayMode = .alwaysHidden
            loadGridPage(containing: 0)
        }
    }

    // MARK: - Search mode

    // Search: short debounce, token race protection, 2-char minimum, visible-library filtering, and
    // recents in UserDefaults.
    private var searchQuery = ""
    /// The servers' hits for the current query.
    private var otherServersSearchHits = SearchHits()
    private var remediaSearch = RemediaSearch.Found()   // Remedia: Seerr's part of the current query's results
    private var remediaDescribed = RemediaDescribedRows.Found()   // Remedia: what a sentence describes
    private var isSearchLoading = false
    private var searchError: String?
    private var lastSubmittedQuery = ""
    private var searchTask: Task<Void, Never>?
    private var searchToken = 0

    static let searchMinQueryLength = 2   // Remedia: not private, the Search tab's two pages change places by it
    /// The Apple TV app has none; this spares a remote server a request per key.
    private static let searchDebounceNs: UInt64 = 100_000_000
    private static let maxRecentSearches = 10
    // Remedia: each saved user has recent searches of its own; the first user keeps the app's key.
    private static var recentSearchItemsKey: String { RemediaProfiles.scoped("recentSearchItems") }

    private var trimmedSearchQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isAwaitingSearchResults: Bool {
        guard trimmedSearchQuery.count >= Self.searchMinQueryLength else { return false }
        return isSearchLoading || lastSubmittedQuery != trimmedSearchQuery
    }

    /// Recently Searched is the items you OPENED from search, not the queries
    /// you typed — that is what the Apple TV app's row shows, and it is
    /// what makes a card able to carry artwork. `MediaItem` is already
    /// `Codable`, so it stores whole.
    private var recentSearchItems: [MediaItem] {
        let data = UserDefaults.standard.data(forKey: Self.recentSearchItemsKey) ?? Data()
        return (try? JSONDecoder().decode([MediaItem].self, from: data)) ?? []
    }

    private func saveRecentSearchItem(_ item: MediaItem) {
        guard !item.isMetadataOnly else { return }   // Remedia: a title the library lacks is not kept
        var items = recentSearchItems
        items.removeAll { $0.ref == item.ref }
        items.insert(item, at: 0)
        if items.count > Self.maxRecentSearches {
            items = Array(items.prefix(Self.maxRecentSearches))
        }
        UserDefaults.standard.set(
            (try? JSONEncoder().encode(items)) ?? Data(), forKey: Self.recentSearchItemsKey)
    }

    private func removeRecentSearchItem(_ item: MediaItem) {
        let items = recentSearchItems.filter { $0.ref != item.ref }
        UserDefaults.standard.set(
            (try? JSONEncoder().encode(items)) ?? Data(), forKey: Self.recentSearchItemsKey)
        reconfigureVisibleSearchCells()
        // Remedia: on the Search tab at rest the row goes with its last card, and a page with nothing else then says it is empty.
        if RemediaDiscoverPage.isDiscover(providerLibrary) { applySnapshot(animated: false); updateHomeState() }
    }

    /// Query updates from `SearchContainerViewController`. Debounced search,
    /// identical to PlexSearchView.scheduleSearch.
    func updateSearchQuery(_ rawQuery: String) {
        guard case .search = mode, rawQuery != searchQuery else { return }
        searchQuery = rawQuery
        let trimmed = trimmedSearchQuery
        // A new query shows its results from the top. Without this the page
        // keeps whatever offset the last visit left, so the first row is
        // scrolled out of sight above the viewport and a Down press off the
        // keyboard lands on the SECOND row — the engine picking the first row
        // that is actually visible.
        scrollToContentTop()

        guard trimmed.count >= Self.searchMinQueryLength else {
            searchTask?.cancel()
            searchToken += 1
            isSearchLoading = false
            searchError = nil
            otherServersSearchHits = SearchHits()
            remediaDescribed = RemediaDescribedRows.Found()   // Remedia
            lastSubmittedQuery = ""
            applySnapshot(animated: false)
            return
        }

        searchTask?.cancel()
        searchToken += 1
        let currentToken = searchToken
        // Re-render now: "Searching" shows only when there are no results to keep.
        applySnapshot(animated: false)
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.searchDebounceNs)
            if Task.isCancelled { return }
            await self?.performSearch(query: trimmed, token: currentToken)
        }
    }

    /// Immediate search on keyboard submit (skips the debounce).
    func submitSearch() {
        guard case .search = mode else { return }
        let trimmed = trimmedSearchQuery
        guard trimmed.count >= Self.searchMinQueryLength else { return }
        if trimmed == lastSubmittedQuery && !otherServersSearchHits.isEmpty { return }

        searchTask?.cancel()
        searchToken += 1
        let currentToken = searchToken
        Task { await performSearch(query: trimmed, token: currentToken) }
    }

    /// Every server, searched at once. One server down only loses its
    /// own results; a failure counts only when every server failed.
    private func otherServersSearch(_ query: String) async -> Result<SearchHits, Error> {
        let store = ServerDataStore.shared
        let providers = store.sources.compactMap { MediaProviderRegistry.shared.provider(for: $0.providerID) }
        guard !providers.isEmpty else { return .success(SearchHits()) }
        let results = await withTaskGroup(of: (Int, Result<SearchHits, Error>).self) { group in
            for (index, provider) in providers.enumerated() {
                let all = store.libraries.filter { $0.providerID == provider.id }
                let visible = store.visibleLibraries.filter { $0.providerID == provider.id }.map(\.id)
                group.addTask {
                    do {
                        // Hidden libraries' results stay out.
                        return (index, .success(try await provider.searchHits(
                            query, inLibraries: visible.count < all.count ? visible : nil)))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }
            var found: [Int: Result<SearchHits, Error>] = [:]
            for await (index, result) in group { found[index] = result }
            return found.sorted { $0.key < $1.key }.map(\.value)
        }
        let found = results.compactMap { try? $0.get() }
        if found.isEmpty, case .failure(let error)? = results.first { return .failure(error) }
        return .success(found.reduce(into: SearchHits()) { merged, hits in
            merged.titles += hits.titles
            merged.people += hits.people
            merged.shelves += hits.shelves
        })
    }

    private func performSearch(query: String, token: Int) async {
        guard ServerDataStore.shared.isSignedIn else { return }

        isSearchLoading = true
        searchError = nil

        let seerrs = RemediaSearch.asked(query)   // Remedia: Seerr is asked beside the servers
        // Remedia: the rows worked out from the library's own list wait for no server, nor does a
        // name search that fails take them away.
        remediaDescribed = RemediaDescribedRows.waiting(query, after: remediaDescribed)
        Task { [weak self] in
            let found = await RemediaDescribedRows.found(query)
            guard let self, token == self.searchToken else { return }
            self.remediaDescribed = found
            // Another query's names are not kept beside this one's rows while its own names are out.
            if !found.isEmpty, self.lastSubmittedQuery != query {
                self.otherServersSearchHits = SearchHits()
                self.remediaSearch = RemediaSearch.Found()
            }
            self.applySnapshotKeepingFocusedRowStill()
            self.reconfigureVisibleSearchCells()
        }
        let othersResult = await otherServersSearch(query)
        guard token == searchToken else { return }

        otherServersSearchHits = (try? othersResult.get()) ?? SearchHits()
        isSearchLoading = false
        // An error only when every server failed: `otherServersSearch` keeps one server's results.
        if case .failure(let error) = othersResult { searchError = error.localizedDescription }
        remediaSearch = seerrs.before(failed: searchError != nil, after: remediaSearch)   // Remedia: the servers' results are drawn now
        lastSubmittedQuery = query
        applySnapshotKeepingFocusedRowStill()   // Remedia: the names may land above a row already drawn
        reconfigureVisibleSearchCells()
        // Remedia: Seerr's part joins them when it comes, while this is still the query on screen.
        guard remediaSearch.pending else { return }
        for await part in seerrs.parts(after: remediaSearch, beside: otherServersSearchHits.titles) {
            guard token == searchToken else { return }
            remediaSearch = part
            applySnapshotKeepingFocusedRowStill()
            reconfigureVisibleSearchCells()
        }
    }

    /// Movies & TV, then each collection and genre shelf, People, and Episodes & Seasons.
    private func computeSearchSections() -> [HomeSectionData] {
        if trimmedSearchQuery.count < Self.searchMinQueryLength {
            return [.searchPrompt()]
        }
        // A request in flight keeps the previous results on screen, as the
        // Apple TV app does; the state cell shows only with nothing to keep.
        if searchError != nil {
            return [.searchState()]
        }

        let hits = otherServersSearchHits
        guard !hits.isEmpty else { return [.searchState()] }

        func titles(_ kinds: Set<MediaKind>) -> [MediaItem] {
            hits.titles.filter { kinds.contains($0.kind) }
        }
        let named = titles([.movie, .show])
        let episodes = titles([.episode, .season])
        let shelves = SearchResults.distinct(hits.shelves, excluding: Set(named.map(\.ref)))
        let people = hits.people
        let labelsServers = ServerDataStore.shared.labelsServers

        var sections: [HomeSectionData] = []
        if !named.isEmpty {
            sections.append(.searchGrid(id: .searchGroup("titles"), title: String(localized: "Movies & TV"), items: named))
        }
        for (index, shelf) in shelves.enumerated() {
            let title = shelf.kind == .collection
                ? String(localized: "\(shelf.name) · Collection")
                : String(localized: "\(shelf.name) · Genre")
            var section = HomeSectionData.searchGrid(id: .searchGroup("shelf:\(index):\(shelf.name)"), title: title,
                                                     items: shelf.items)
            section.sourceBadge = shelf.items.first.flatMap { Self.sourceBadge(for: $0.ref, labelsServers: labelsServers) }
            sections.append(section)
        }
        if !people.isEmpty {
            sections.append(.searchPeople(people: people))
        }
        if !episodes.isEmpty {
            sections.append(.searchGrid(id: .searchGroup("episodes"), title: String(localized: "Episodes & Seasons"),
                                        items: episodes))
        }
        return sections
    }

    /// The prompt/state cells render controller state that isn't part of the
    /// diffable identity (recents list, searching vs error vs no-results), so
    /// a snapshot apply alone won't refresh an already-visible one.
    private func reconfigureVisibleSearchCells() {
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard indexPath.section < sectionsSnapshot.count else { continue }
            let section = sectionsSnapshot[indexPath.section]
            switch section.kind {
            case .searchPrompt:
                (collectionView.cellForItem(at: indexPath) as? SearchRecentsCell)?
                    .configure(recentItems: recentSearchItems)
            case .searchState:
                (collectionView.cellForItem(at: indexPath) as? SearchStateCell)?
                    .configure(state: currentSearchState)
            default:
                continue
            }
        }
    }

    private var currentSearchState: SearchStateCell.State {
        if remediaDescribed.pending { return .searching }   // Remedia: the library's own list may still match
        if let searchError { return .error(message: searchError) }
        if isAwaitingSearchResults || remediaSearch.pending { return .searching }   // Remedia: more may still match
        return .noResults
    }

    /// Tap routing for search results: the preview carousel over the tapped
    /// group — the same experience as tapping a library grid tile.
    private func handleSearchTap(section: HomeSectionData, indexPath: IndexPath) {
        // Recently Searched is written HERE, on open, not on submit: the row
        // shows what you went to, not what you typed.
        if indexPath.item < section.items.count {
            saveRecentSearchItem(section.items[indexPath.item])
        }
        presentPreview(forSection: section, indexPath: indexPath)
    }

    /// Library-mode data load: this library's rows, collections and hero.
    private func refreshThisLibraryHubs() async {
        guard let library = providerLibrary else { return }
        await refreshProviderLibrary(library)
    }

    /// `refreshThisLibraryHubs`'s work: rows, collections and hero. A failed
    /// fetch keeps what was there.
    private func refreshProviderLibrary(_ library: MediaLibrary) async {
        guard let provider = MediaProviderRegistry.shared.provider(for: library.providerID) else { remediaRowsAnswered = true; return }   // Remedia: nothing to wait for
        async let rows = provider.hubs(in: library)
        async let collections = provider.collections(in: library)
        var heroChanged = false
        do {
            providerLibraryRows = try await rows.map(ServerDataStore.row)
            let hero = RemediaNetworkTitles.onTop(of: library) ?? Self.heroItems(from: providerLibraryRows)   // Remedia: a network's top picture, and Discover's, stay on titles the library has
            heroChanged = hero.map(\.ref.itemID) != providerHeroItems.map(\.ref.itemID)
            providerHeroItems = hero
        } catch {
            homeUIKitLog.debug("[Library] provider rows fetch failed: \(error.localizedDescription, privacy: .public)")
        }
        var collectionsChanged = false
        do {
            let collections = try await collections
            collectionsChanged = collections.map(\.ref.itemID) != libraryCollections.map(\.ref.itemID)
            libraryCollections = collections
        } catch {
            homeUIKitLog.debug("[Library] provider collections fetch failed: \(error.localizedDescription, privacy: .public)")
        }
        if heroChanged { heroCurrentIndex = 0 }
        remediaRowsAnswered = true   // Remedia: the page waits no longer for its rows (shouldWaitForHeroBeforeContent)
        applySnapshotKeepingFocusedRowStill()
        if collectionsChanged { refreshSortHeaderCount() }
        // The hero cell's item id is constant, so the apply above never
        // re-vends it; without this it keeps the first list while the
        // backdrop reads the new one.
        if heroChanged { reconfigureHeroCell() }
        updateBackdropForCurrentHeroItem()
        updateHomeState()
        syncCollectionsGrid()
    }

    /// The apply for refreshThisLibraryHubs. The Collections row has no warm cache, so it can appear or
    /// vanish on a live page; shift the offset by however far the apply moved the focused section, or
    /// a row inserted above pushes the focused tile down.
    private func applySnapshotKeepingFocusedRowStill() {
        func lateRows() -> [HomeSectionID] {
            sectionsSnapshot.map(\.id).filter { $0 == .libraryCollections || RemediaDescribedRows.comesLate($0) || RemediaSearch.comesLate($0) || RemediaSeasonRow.comesLate($0) || RemediaNetworkRow.comesLate($0) }   // Remedia: and the rows Seerr's part of a search puts in, the holiday's section, and the Search page's rows of cards
        }
        let lateRowsBefore = lateRows()
        let focusedID = focusedSectionForHandoff.flatMap { sectionsSnapshot[safe: $0]?.id }
        let minYBefore = focusedID.flatMap { firstItemMinY(ofSection: $0) }
        let oldY = collectionView.contentOffset.y   // Remedia: read before the apply. A row that goes can leave the page too short for where it is, and the list then moves it before the shift is worked out
        applySnapshot(animated: false)
        guard lateRows() != lateRowsBefore,
              let focusedID, let minYBefore else { return }
        collectionView.layoutIfNeeded()
        guard let minYAfter = firstItemMinY(ofSection: focusedID) else { return }
        // Remedia: and where the list itself has pulled the page back, for a page grown too short for where it stood, no further than that.
        let newY = max(-collectionView.adjustedContentInset.top, min(oldY + minYAfter - minYBefore, RemediaNetworkRow.pullBack(of: collectionView, from: oldY) ?? .greatestFiniteMagnitude))
        collectionView.contentOffset.y = newY
        // A focus scroll in flight follows its target; move it too or the
        // scroll pulls the page back by the shift.
        if offsetLink != nil {
            offsetTargetY += newY - oldY
        }
    }

    private func firstItemMinY(ofSection id: HomeSectionID) -> CGFloat? {
        guard let section = sectionsSnapshot.firstIndex(where: { $0.id == id }) else { return nil }
        return collectionView.layoutAttributesForItem(at: IndexPath(item: 0, section: section))?.frame.minY
    }

    // MARK: - Library grid data

    /// Loads the page holding slot `index` unless it is loaded or in flight.
    /// The first page to land sizes the slot array from the server's total; a later
    /// page resizes it if the library changed underneath. A landed page
    /// reconfigures its slots in place (positional identity), so the focused
    /// cell is never deleted out from under the engine, and a page that
    /// fails is forgotten so scrolling back over it retries.
    private func loadGridPage(containing index: Int) {
        // Collections state: the grid is `libraryCollections`, already whole,
        // so `willDisplay`'s look-ahead paging goes inert.
        guard !gridShowsCollections else { return }
        guard index >= 0,
              gridItems.isEmpty || index < gridItems.count else { return }
        let pageSize = gridPageSize
        let fetchPage: (Int) async throws -> (items: [MediaItem], totalSize: Int?)
        if let library = providerLibrary {
            guard let provider = MediaProviderRegistry.shared.provider(for: library.providerID) else { return }
            let sort = Self.providerSort(gridSort)
            let filter = libraryFilter
            fetchPage = { start in
                let page = try await provider.items(in: library, sort: sort, filter: filter, page: Page(offset: start, limit: pageSize))
                return (page.items, page.total)
            }
        } else if case .playlists(let providerID) = mode {
            guard let provider = MediaProviderRegistry.shared.provider(for: providerID) else { return }
            let generation = gridGeneration
            fetchPage = { [weak self] start in
                guard start == 0 else { return ([], nil) }
                let lists = try await provider.videoPlaylists()
                if let self, self.gridGeneration == generation { self.loadedPlaylists = lists }
                return (lists.map(\.item), lists.count)
            }
        } else if case .favorites = mode {
            // Every server's favorites, merged by title, in page 0.
            fetchPage = { start in
                guard start == 0 else { return ([], nil) }
                let items = await FavoritesFeed.load(from: PersonalHomeRows.providers)
                return (items, items.count)
            }
        } else if case .playlist(let playlist) = mode {
            // Every entry in page 0. Kept whole beside the grid, which has only their items.
            guard let provider = MediaProviderRegistry.shared.provider(for: playlist.ref.providerID) else { return }
            let generation = gridGeneration
            fetchPage = { [weak self] start in
                guard start == 0 else { return ([], nil) }
                let contents = try await provider.playlistEntries(playlist.ref)
                if let self, self.gridGeneration == generation {
                    self.playlistEntries = contents.entries
                    self.playlistIsSmart = contents.isSmart
                }
                return (contents.entries.map(\.item), contents.entries.count)
            }
        } else if case .collection(let item) = mode {
            // A collection (a Jellyfin box set): members arrive whole, so page 0 is the page.
            guard let provider = MediaProviderRegistry.shared.provider(for: item.ref.providerID) else { return }
            fetchPage = { start in
                guard start == 0 else { return ([], nil) }
                let members = try await provider.children(of: item.ref)
                return (members, members.count)
            }
        } else {
            return
        }
        let page = index / gridPageSize
        guard gridPagesRequested.insert(page).inserted else { return }
        let gen = gridGeneration
        let start = page * gridPageSize
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await fetchPage(start)
                guard gen == self.gridGeneration else { return }
                let remediaPlaces = self.remediaFilterGlide.places(in: self.collectionView, showing: self.sectionsSnapshot)   // Remedia: where each title on screen stands, when the list was held for a filter's new one. The held list then gives way to the emptied one, here, as a list always did before its new one: the grid's items are still empty
                if page == 0 { self.pageZero = .loaded }
                let total = result.totalSize ?? max(self.gridItems.count, start + result.items.count)
                let countChanged = total != self.gridItems.count
                if countChanged {
                    self.totalGridCount = total
                    self.gridItems = Array(self.gridItems.prefix(total))
                        + Array(repeating: nil, count: max(0, total - self.gridItems.count))
                }
                // A reload can land after the grid shrank below this page's
                // start: the range stays empty instead of trapping on start..<end.
                let slots = Self.gridSlotRange(
                    start: start, returned: result.items.count, slotCount: self.gridItems.count
                )
                for (offset, item) in result.items.enumerated() where slots.contains(start + offset) {
                    self.gridItems[start + offset] = item
                }
                // Favorites show the list as two rows, not a grid of slots: rebuild and repaint them.
                if case .favorites = self.mode {
                    self.applySnapshot(animated: false)
                    self.reconfigureFavoriteTiles()
                    self.updateHomeState()
                    return
                }
                // Same slot count: the identities are unchanged, so patch the page into the
                // rendered sections instead of rebuilding a snapshot of every slot in the library.
                if !countChanged, let grid = self.sectionsSnapshot.firstIndex(where: {
                    if case .grid = $0.kind { $0.items.count == self.gridItems.count } else { false }
                }) {
                    for slot in slots { self.sectionsSnapshot[grid].items[slot] = self.gridItems[slot] ?? .gridPlaceholder }
                } else {
                    self.applySnapshot(animated: false)
                }
                if countChanged || page == 0 {
                    self.refreshSortHeaderCount()
                    self.updateHomeState()
                }
                self.reconfigureGridSlots(slots)
                self.remediaFilterGlide.glide(from: remediaPlaces, in: self.collectionView, showing: self.sectionsSnapshot)   // Remedia: the titles it keeps glide from there to their places, and those new to the screen fade in
            } catch {
                guard gen == self.gridGeneration else { return }
                self.gridPagesRequested.remove(page)
                if page == 0 { self.pageZero = .failed(error.localizedDescription) }
                // First page: hub rows still render; updateHomeState surfaces
                // a library-level error only when there are no hubs either.
                if self.gridItems.isEmpty { self.updateHomeState() }
            }
        }
    }

    /// Re-vend the cells of a landed page. Slot identifiers never change, so
    /// `applySnapshot` alone leaves the placeholder cards on screen.
    /// Repaints both favorites rows in place: a reload keeps their ids, not their tiles.
    private func reconfigureFavoriteTiles() {
        var snap = dataSource.snapshot()
        let ids = [HomeSectionID.favoriteMovies, .favoriteShows]
            .filter(snap.sectionIdentifiers.contains)
            .flatMap { snap.itemIdentifiers(inSection: $0) }
        guard !ids.isEmpty else { return }
        snap.reconfigureItems(ids)
        dataSource.apply(snap, animatingDifferences: false)
    }

    private func reconfigureGridSlots(_ range: Range<Int>) {
        guard !range.isEmpty else { return }
        var snap = dataSource.snapshot()
        guard snap.sectionIdentifiers.contains(.grid) else { return }
        snap.reconfigureItems(range.map(Self.gridSlotID))
        dataSource.apply(snap, animatingDifferences: false)
    }

    /// Slots a landed page may write: `start..<end`, with `end` clamped to the
    /// slot count and never below `start`. A reload can answer for a page that
    /// begins past a grid that has since shrunk, and `start..<end` with
    /// `end < start` traps.
    nonisolated static func gridSlotRange(start: Int, returned: Int, slotCount: Int) -> Range<Int> {
        start..<max(start, min(start + returned, slotCount))
    }

    /// Re-requests every loaded grid page in place, for when a member's watch state may have changed.
    /// The generation bump drops in-flight pages, which are re-requested below.
    // ponytail: re-requests every loaded page (a library scrolled deep can hold
    // dozens); fetch only visible pages if it shows up.
    private func reloadLoadedGridPages() {
        gridGeneration += 1
        let pages = gridPagesRequested
        gridPagesRequested = []
        pages.forEach { loadGridPage(containing: $0 * gridPageSize) }
    }

    // MARK: - Alphabet bar

    /// Fetches the per-letter counts behind the alphabet bar. Title sorts
    /// only: under any other order the letters do not map to offsets.
    private func loadAlphabetIndex() {
        alphabetIndex = nil
        alphabetBarShown = false
        alphabetBar.setLetters([])
        alphabetBar.isHidden = true
        guard case .library = mode, let library = providerLibrary,
              let provider = MediaProviderRegistry.shared.provider(for: library.providerID),
              !gridShowsCollections, !libraryFilter.isActive,   // letter counts ignore filters
              gridSort == .titleAsc || gridSort == .titleDesc else { return }
        let gen = gridGeneration
        let descending = gridSort == .titleDesc
        Task { @MainActor [weak self] in
            guard let characters = try? await provider.letterCounts(in: library),
                  let self, gen == self.gridGeneration else { return }
            let index = LibraryAlphabetIndex(characters: characters, descending: descending)
            guard index.entries.count > 1 else { return }
            self.alphabetIndex = index
            self.alphabetBar.setLetters(index.entries.map(\.title))
            let focusedKind = self.focusedSectionForHandoff.flatMap { self.sectionsSnapshot[safe: $0]?.kind }
            if focusedKind == .grid, let slot = TileLongPress.focusedCell(in: self.collectionView)?.item {
                self.alphabetBar.entryIndex = index.entryIndex(containing: slot)
            }
            self.setAlphabetBarVisible(focusedKind == .grid)
        }
    }

    /// The bar is up only while focus is in the grid (or on the bar itself).
    /// Hidden, not merely transparent, so it leaves the focus graph.
    private func setAlphabetBarVisible(_ visible: Bool) {
        let show = visible && alphabetIndex != nil
        guard show != alphabetBarShown else { return }
        alphabetBarShown = show
        if !show { letterIndicator.hide() }
        if show { alphabetBar.isHidden = false }
        UIView.animate(withDuration: 0.2, animations: {
            self.alphabetBar.alpha = show ? 1 : 0
        }, completion: { finished in
            // An interrupted fade reports finished == false; only a fade
            // that ran to the end may hide, and only if nothing re-showed.
            if finished, !self.alphabetBarShown { self.alphabetBar.isHidden = true }
        })
    }

    /// Alphabet bar: snap the grid so the first title under the focused
    /// letter heads the viewport. Snapped, not animated: a jump can span
    /// thousands of points, and an animated offset would dequeue hundreds of
    /// cells per frame on the way. The pages behind the new viewport load
    /// through willDisplay like any other scroll.
    private func jumpGrid(toLetterAt index: Int) {
        guard let entry = alphabetIndex?.entries[safe: index],
              let gridSection = sectionsSnapshot.firstIndex(where: { $0.kind == .grid }),
              entry.offset < gridItems.count,
              let attrs = collectionView.layoutAttributesForItem(at: IndexPath(item: entry.offset, section: gridSection))
        else { return }
        offsetLink?.invalidate()
        offsetLink = nil
        // Centre the row, which is where the focus-scroll puts it anyway, so
        // landing on it afterwards does not move the grid a second time.
        let target = attrs.frame.midY - collectionView.bounds.height / 2
        let maxOffset = max(0, collectionView.contentSize.height - collectionView.bounds.height)
        collectionView.contentOffset = CGPoint(x: 0, y: max(-collectionView.adjustedContentInset.top, min(target, maxOffset)))
        collectionView.layoutIfNeeded()
        pendingGridFocusItem = entry.offset
    }

    /// Hand focus to the jumped-to slot. Asked through the controller, which
    /// contains the strip: a request naming the cell is dropped while focus
    /// sits outside that cell (measured), the same rule as setNeedsFocusUpdate.
    private func focusPendingGridSlot() {
        guard pendingGridFocusItem != nil else { return }
        wantsPendingGridFocus = true
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    /// Left, Select, Menu and the idle timer on the strip: back to the grid at
    /// the current letter, failing that the tile nearest the centre.
    private func leaveStrip() {
        stripIdleWork?.cancel()
        // Hidden before the request: visible, it occludes the tiles under it.
        letterIndicator.hide()
        if let grid = gridSectionIndex,
           pendingGridFocusItem.flatMap({ collectionView.cellForItem(at: IndexPath(item: $0, section: grid)) }) == nil {
            pendingGridFocusItem = centerGridIndexPath()?.item
        }
        focusPendingGridSlot()
    }

    /// From a letter, the engine's own Left search lands on the shell's edge
    /// catcher, and Right on a shelf tile peeking past the strip. No
    /// directional move may leave the strip. leaveStrip's own request is not
    /// asked here (measured), so it passes.
    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        // Move mode: focus stays on the held tile, and only its own follow-the-step request passes.
        if let entryMove, entryMove.isMoving {
            guard context.focusHeading.isEmpty, let grid = gridSectionIndex, let next = context.nextFocusedView,
                  let held = collectionView.cellForItem(at: IndexPath(item: entryMove.index, section: grid))
            else { return false }
            return next.isDescendant(of: held)
        }
        if let prev = context.previouslyFocusedView, prev.isDescendant(of: alphabetBar),
           let next = context.nextFocusedView, !next.isDescendant(of: alphabetBar),
           !context.focusHeading.isEmpty || !next.isDescendant(of: view) {
            return false
        }
        return super.shouldUpdateFocus(in: context)
    }

    private func scheduleStripIdleReturn() {
        stripIdleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.leaveStrip() }
        stripIdleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }


    /// Reconfigures the sort-header cell so its count + sort name reflect
    /// the latest state. Its item identifier never changes across snapshots,
    /// so `applySnapshot` alone won't re-vend the cell. Guards on
    /// `sectionIdentifiers.contains` — NOT `itemIdentifiers(inSection:)`,
    /// which throws when the section is absent.
    private func refreshSortHeaderCount() {
        var snap = dataSource.snapshot()
        guard snap.sectionIdentifiers.contains(.sortHeader) else { return }
        snap.reconfigureItems([Self.sortHeaderItemID])
        dataSource.apply(snap, animatingDifferences: false)
    }

    // MARK: - Library grid sort

    static func providerSort(_ option: LibrarySortOption) -> SortOption {
        switch option {
        case .addedAtDesc: .addedAtDesc
        case .addedAtAsc: .addedAtAsc
        case .titleAsc: .titleAsc
        case .titleDesc: .titleDesc
        case .releaseDateDesc: .releaseDateDesc
        case .releaseDateAsc: .releaseDateAsc
        case .ratingDesc: .ratingDesc
        case .lastEpisodeAddedDesc: .lastContentAddedDesc
        // Not offered for provider libraries (`MediaProvider.sortOptions`).
        case .resolutionDesc, .resolutionAsc: .addedAtDesc
        }
    }

    /// The library the header's Shuffle plays: this page's library, when it is video.
    private var shuffleLibrary: MediaLibrary? {
        guard case .library = mode, let providerLibrary else { return nil }
        if RemediaRowsPage.isOpenedFromATile(providerLibrary) { return nil }   // Remedia: a network's films and series, or a genre's, are not one thing to shuffle
        return providerLibrary.canShuffle ? providerLibrary : nil
    }

    /// The sort menu: this library's options, the active one checked.
    private func sortMenu() -> UIMenu {
        let options = providerLibrary.map { library in
            MediaProviderRegistry.shared.provider(for: library.providerID)?.sortOptions(for: library.kind)
                ?? LibrarySortOption.expressible(for: library.kind)
        } ?? []
        return UIMenu(children: options.map { option in
            UIAction(title: option.displayName, state: option == gridSort ? .on : .off) { [weak self] _ in
                self?.applySort(option)
            }
        })
    }

    /// Persists the new sort, resets the grid (bumping the generation token
    /// so any in-flight page discards itself), and reloads the first page.
    /// The snapshot + sort-header reconfigure run immediately so the sort
    /// name flips on selection rather than after the fetch resolves.
    private func applySort(_ option: LibrarySortOption) {
        guard case .library(let key, _) = mode, option != gridSort else { return }
        gridSort = option
        LibrarySettingsManager.shared.setSortOption(option, for: key)
        resetGrid()
        // Read only by a provider library: its empty state waits on page 0.
        pageZero = .loading
        applySnapshot(animated: false)
        refreshSortHeaderCount()
        loadGridPage(containing: 0)
        loadAlphabetIndex()
    }

    // MARK: - Library grid filter

    /// Movie and TV libraries filter their Titles grid; music, mixed and the rest do not.
    private var offersFilters: Bool {
        guard case .library = mode, !gridShowsCollections, let providerLibrary else { return false }
        return providerLibrary.kind == .movies || providerLibrary.kind == .shows
    }

    /// The View menu's filter group, nil where the library has none.
    private func filterMenu() -> UIMenu? {
        guard offersFilters else { return nil }
        return LibraryFilterMenu.menu(libraryFilter, options: filterOptions) { [weak self] in self?.applyFilter($0) }
    }

    /// Reloads page 1 under the new filter, the way a sort change does; the header cell is
    /// re-vended in place, so focus stays on the View button.
    private func applyFilter(_ filter: LibraryFilter) {
        guard case .library(let key, _) = mode, filter != libraryFilter else { return }
        libraryFilter = filter
        Self.sessionFilters[key] = filter.isActive ? filter : nil
        resetGrid()
        pageZero = .loading
        // Remedia: the list on screen stays drawn for a moment, so the titles the new list keeps can glide from where they
        // stand. The emptied list is still drawn before the new one: as that lands, or when the wait for it is
        // over, and at once with Reduce Motion.
        if !remediaFilterGlide.holds(collectionView, showing: sectionsSnapshot, emptied: { [weak self] in self?.applySnapshot(animated: false) }) { applySnapshot(animated: false) }
        refreshSortHeaderCount()
        loadGridPage(containing: 0)
        loadAlphabetIndex()
        // Remedia: no updateHomeState() here. Called here with the filter switched off, the list just emptied read as
        // a page still loading: the page was hidden and focus went to its top. The first page calls it when it lands.
    }

    /// Fetches the genres and decades once per page; the menu shows the Unwatched toggle until they land.
    private func loadFilterOptions() {
        guard case .library = mode, let library = providerLibrary,
              let provider = MediaProviderRegistry.shared.provider(for: library.providerID) else { return }
        Task { @MainActor [weak self] in
            guard let options = try? await provider.filterOptions(in: library), let self else { return }
            self.filterOptions = options
            self.refreshSortHeaderCount()
        }
    }

    /// Empties the grid for a new source: a sort change or the Titles /
    /// Collections switch. The generation bump makes any in-flight page
    /// discard itself. The remembered focus path goes off because it can name
    /// a slot the new grid lacks (titles slot 500 in a 71-slot collections
    /// grid), and entering the collection view on such a path moves focus
    /// nowhere. The `.grid` focus branch turns it back on.
    private func resetGrid() {
        gridGeneration += 1
        gridItems = []
        totalGridCount = 0
        gridPagesRequested = []
        pendingGridFocusItem = nil
        collectionView.remembersLastFocusedIndexPath = false
    }

    /// Puts the whole collection list into the grid slots, in server order
    /// (`[MediaItem]` upcasts to `[MediaItem?]` implicitly). The
    /// reconfigure is required: `grid-N` ids are the same in both states, so
    /// the apply alone leaves the old posters on screen.
    private func showCollectionsInGrid() {
        gridItems = libraryCollections
        totalGridCount = libraryCollections.count
        applySnapshot(animated: false)
        refreshSortHeaderCount()
        reconfigureGridSlots(0..<gridItems.count)
    }

    /// Titles or Collections. Collections come whole in server order: no paging, A-Z bar or sort
    /// (`sort=mediaHeight:desc` returns an empty list). No focus request: the header re-vends the same
    /// cell, so focus stays on the View button.
    func setGridShowsCollections(_ on: Bool) {
        guard on != gridShowsCollections else { return }
        gridShowsCollections = on
        guard isViewLoaded else { return }
        resetGrid()
        remediaDrawTheEmptiedList()   // Remedia: before the other view's tiles arrive, and with the page on its header
        if on {
            showCollectionsInGrid()
        } else {
            // The grid is empty, so there are no slots to reconfigure.
            pageZero = .loading
            applySnapshot(animated: false)
            refreshSortHeaderCount()
            loadGridPage(containing: 0)
        }
        loadAlphabetIndex()
    }

    /// Remedia: the page drawn with its list emptied, as the list's view changes. Two things hang on it.
    /// A show library's cards leave the list before its collections' posters arrive: a card kept for a place
    /// in the list cannot be turned into a poster (RemediaShowCard). And the Collections row is left out while
    /// the list is the collections (computeLibrarySections), so a row goes, or comes back, over the list's
    /// header in this pass. The view is chosen in that header's menu, with focus in the menu, so nothing else
    /// moves the page: left to itself the header stood a row higher, off the screen, until the menu had
    /// closed, and the page glided back then. The page is put where it rests on the header, at once.
    private func remediaDrawTheEmptiedList() {
        func header() -> Int? { sectionsSnapshot.firstIndex { $0.id == .sortHeader } }
        let wasOnItsHeader = lastFocusedSection != nil && lastFocusedSection == header()
        applySnapshot(animated: false)
        guard wasOnItsHeader, let header = header() else { return }
        collectionView.layoutIfNeeded()
        guard let rest = restingOffsetY(forSection: header) else { return }
        offsetLink?.invalidate()
        offsetLink = nil
        collectionView.contentOffset.y = rest
        lastFocusedSection = header
    }

    /// Remedia: Poster View was switched (RemediaLibrarySwitch.showsPosters). Rows of shows change their
    /// tiles on every page; a show library's list is drawn again as posters or cards, as the Collections
    /// view does it (setGridShowsCollections).
    private func remediaFollowPosterView() {
        let posters = RemediaLibrarySwitch.showsPosters.isOn()
        guard posters != remediaShowsAsPosters || posters != remediaRowsDrawnAsPosters else { return }
        let wasCards = RemediaShowCard.lists(providerLibrary, collections: gridShowsCollections, posters: remediaShowsAsPosters)
        remediaShowsAsPosters = posters
        remediaRowsDrawnAsPosters = posters   // rows off screen read the switch when they are shown again
        guard isViewLoaded else { return }   // a page not drawn yet draws with the new value
        collectionView.collectionViewLayout.invalidateLayout()
        guard wasCards != RemediaShowCard.lists(providerLibrary, collections: gridShowsCollections, posters: posters) else {
            applySnapshot(animated: false)
            return
        }
        resetGrid()
        remediaDrawTheEmptiedList()
        pageZero = .loading
        applySnapshot(animated: false)
        refreshSortHeaderCount()
        loadGridPage(containing: 0)
        loadAlphabetIndex()
    }

    /// Runs after every library refresh. While the grid shows collections it
    /// holds its own copy of `libraryCollections`; a refreshed list replaces
    /// that copy in place (no `resetGrid()`, which is for user toggles only)
    /// unless the grid is busy.
    private func syncCollectionsGrid() {
        guard gridShowsCollections else { return }
        // Busy: focus in the grid, or anything presented over this page (a
        // collection page opened from the grid, the tile menu popup). Slot
        // ids are positional, so a swap would repaint the focused tile, or
        // the tile focus returns to, with a different collection.
        let focusedSection = focusedSectionForHandoff
        let busy = (focusedSection != nil && focusedSection == gridSectionIndex)
            || presentedViewController != nil
        switch Self.collectionsGridUpdate(
            gridKeys: gridItems.map { $0?.ref.itemID },
            listKeys: libraryCollections.map(\.ref.itemID),
            isGridBusy: busy
        ) {
        case .unchanged:
            break
        case .hold:
            // ponytail: a held swap waits for the next list fetch (the next
            // .watchStateChanged); apply it when focus leaves the grid if
            // stale collection posters ever show up in use.
            break
        case .titles:
            setGridShowsCollections(false)
        case .apply:
            showCollectionsInGrid()
        }
    }

    /// What a refreshed collection list does to a grid showing collections.
    nonisolated enum CollectionsGridUpdate { case unchanged, titles, hold, apply }

    /// An empty list returns to Titles first, even under focus and even when
    /// the grid is already empty: with no collections the header hides the
    /// switch, so an empty collections grid would have no way out. Any other
    /// change waits while the grid is busy. Order counts, because the slots
    /// are positional: a reordered list is a change.
    nonisolated static func collectionsGridUpdate(
        gridKeys: [String?], listKeys: [String?], isGridBusy: Bool
    ) -> CollectionsGridUpdate {
        if listKeys.isEmpty { return .titles }
        if gridKeys == listKeys { return .unchanged }
        return isGridBusy ? .hold : .apply
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Collection page: own Menu from the start of the blur-fade (see
        // handleMenuBack). The library that presented it already installed
        // the interceptor; viewDidAppear registering again is harmless.
        if isDrillInPage { MenuPressInterceptor.register(self) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        backdropView.setActive(true)
        // Remedia: the Search tab keeps Discover's page, so it asks again each time it is back on screen. When it only takes the
        // results' place again it asks nothing, and lists what was opened from them in Recently Searched.
        if hasMarkedFirstFrame, RemediaDiscoverPage.isDiscover(providerLibrary) {
            if RemediaDiscover.quietReturn { applySnapshot(animated: false); reconfigureVisibleSearchCells(); updateHomeState() } else { needsWatchStateRefresh = true }
        }
        if !hasMarkedFirstFrame {
            hasMarkedFirstFrame = true
            Perf.event(.homeFirstFrameOnScreen, message: "viewDidAppear")
        }
        applyPendingPreviewRestoreIfNeeded()
        nudgeInitialHeroFocusIfNeeded()
        if needsWatchStateRefresh {
            needsWatchStateRefresh = false
            Task { await refreshPageAfterWatchStateChange() }
        }
        if !isDrillInPage { HalloweenBats.showIfHalloween(in: view) }
        if let window = view.window {
            MenuPressInterceptor.install(in: window)
            MenuPressInterceptor.register(self)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        backdropView.setActive(false)
        // Stop taking Menu presses the moment the page leaves the screen, and
        // keep the handler list from growing by one per page visited. A fresh
        // appearance re-registers.
        MenuPressInterceptor.resign(self)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Only a real dismissal. A carousel presented over the collection page
        // (.overFullScreen) never makes it disappear at all.
        if isBeingDismissed { onDismiss?() }
    }

    /// Set when a watch-state change arrived while this page was off screen.
    private var needsWatchStateRefresh = false

    /// Library and drill-in pages after a watch-state change: repaint badges and progress.
    private func refreshPageAfterWatchStateChange() async {
        switch mode {
        case .library:
            // Repaint badges (show unwatched counts). The
            // reload bumps the generation, which discards an
            // in-flight letter count; ask again.
            reloadLoadedGridPages()
            loadAlphabetIndex()
            await refreshThisLibraryHubs()
        case .collection, .playlist, .playlists, .favorites:
            // Playback and detail-page watch changes: re-request
            // the loaded pages so badges and progress repaint.
            // A playlist page also picks up entry edits; the grid, created and deleted lists.
            // Mid-move a reload would reorder the grid under the held tile: run it after.
            if entryMove?.isMoving == true { refreshAfterMove = true; return }
            reloadLoadedGridPages()
        case .home, .search:
            break
        }
    }

    // MARK: - Stale focus appearance (focus returning into the collection)

    /// Focus leaving the whole collection sends no per-cell unfocus, so a TVPosterView can stay enlarged.
    /// When focus returns, clear that look on every visible poster but the newly focused one.
    override func didUpdateFocus(in context: UIFocusUpdateContext,
                                 with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let prevInside = context.previouslyFocusedView?.isDescendant(of: collectionView) == true
        let nextInside = context.nextFocusedView?.isDescendant(of: collectionView) == true
        guard !prevInside, nextInside else { return }
        let landed = context.nextFocusedView
        for case let row as ShelfRowCell in collectionView.visibleCells {
            let landedIndex = row.rowCollectionView.visibleCells.first {
                landed === $0 || landed?.isDescendant(of: $0) == true
            }.flatMap { row.rowCollectionView.indexPath(for: $0)?.item }
            row.resetVisibleFocusAppearance(except: landedIndex)
        }
    }

    // MARK: - Initial focus (hero Play)

    /// Launch focus lands on the hero's Play, not the engine's default (an off-screen CW tile). While
    /// set, preferredFocusEnvironments routes to the hero; cleared once the hero has focus or the user
    /// moves.
    private var needsInitialHeroFocus = true

    private var heroSectionIndex: Int? {
        sectionsSnapshot.firstIndex(where: { $0.kind == .hero })
    }

    /// The section a staged Menu back returns to. Every hero-bearing mode
    /// (home, library, discover) tops out at the hero; Search has no hero, so
    /// its first section is the top.
    private var topSectionIndex: Int {
        heroSectionIndex ?? (drillInItem != nil ? gridSectionIndex : nil) ?? 0   // Remedia: drillInItem, not isDrillInPage: a network's page has rows above its list
    }

    /// Set while a staged Menu back is pulling focus to the top section. Only
    /// used by modes with no hero — hero modes reuse `needsInitialHeroFocus`
    /// so focus lands on Play exactly as it does at launch.
    private var wantsTopFocus = false

    /// Set by `focusRowAbove()` for exactly one focus update: the section whose
    /// first cell should take focus. Cleared as soon as it is read.
    private var pendingRowFocusSection: Int?

    /// Whether the focus engine has moved focus since this was last read.
    /// See the note in `didUpdateFocusIn`; read through `consumeEngineMovedFocus`.
    private var engineMovedFocus = false

    /// The section focus was in most recently. Survives focus leaving the page.
    private(set) var lastFocusedSection: Int?

    /// Read-and-clear: did the engine move focus since the last press?
    func consumeEngineMovedFocus() -> Bool {
        defer { engineMovedFocus = false }
        return engineMovedFocus
    }

    /// Last value posted on `.contentFocusBelowTopChanged`, so the SwiftUI
    /// shell only hears about crossings of the top-row boundary, not every
    /// focus move.
    private var focusBelowTop: Bool?

    private func postFocusBelowTop(_ below: Bool) {
        guard below != focusBelowTop else { return }
        focusBelowTop = below
        homeUIKitLog.log("pill experiment: posting belowTop=\(below)")
        NotificationCenter.default.post(name: .contentFocusBelowTopChanged, object: below)
    }

    /// Ask the engine to re-resolve focus while initial-hero routing is
    /// active. Called from viewDidAppear AND after snapshot applies — on cold
    /// launch the hero cell doesn't exist yet when the view first appears.
    private func nudgeInitialHeroFocusIfNeeded() {
        guard needsInitialHeroFocus,
              let heroIndex = heroSectionIndex,
              collectionView.cellForItem(at: IndexPath(item: 0, section: heroIndex)) != nil
        else { return }
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    // MARK: - Backdrop

    private func configureBackdrop() {
        // The three background layers, back to front: the ambient artwork wash,
        // the frosted material that diffuses it, and the hero art. All are
        // allocated up front so references elsewhere stay valid even when the
        // surface doesn't use them.
        ambientView = AmbientBackdropView()
        ambientView.translatesAutoresizingMaskIntoConstraints = false
        backgroundBlurView = UIVisualEffectView(effect: UIBlurEffect(style: .regular))
        backgroundBlurView.translatesAutoresizingMaskIntoConstraints = false
        backgroundBlurView.isUserInteractionEnabled = false
        backdropView = HeroBackdropView(themeVideo: remediaHeroPreview.view)   // Remedia: the title's clips, where its theme video played
        backdropView.translatesAutoresizingMaskIntoConstraints = false
        // Remedia: Home's rows wait for the first backdrop on screen, so its picture does not pop in after them.
        backdropView.onFirstImageLoaded = { [weak self] in
            self?.remediaPictureWaitEnds()
        }

        // Search has NO ambient wash, frosted base, or hero — it renders on a
        // flat opaque surface inside the system search container. Keep
        // all three background layers OUT of the hierarchy entirely (they stay
        // allocated so the rest of the code's references are valid, just never
        // parented), so none can paint an image into the search surface.
        if case .search = mode { return }

        // Backmost: the ambient wash — a single artwork image the frosted
        // material (next layer) diffuses into an Apple TV -style color field.
        // Latched once per screen by updateAmbientIfNeeded().
        view.addSubview(ambientView)
        NSLayoutConstraint.activate([
            ambientView.topAnchor.constraint(equalTo: view.topAnchor),
            ambientView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            ambientView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            ambientView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        // Frost in front of the ambient: a standard tvOS material that adapts
        // to light/dark and diffuses the wash. The hero art (added next, in
        // front) bleeds full-screen at the top and translates up on scroll;
        // past it this surface shows instead of black. Static and
        // non-interactive. Visible even when the hero is off.
        view.addSubview(backgroundBlurView)
        NSLayoutConstraint.activate([
            backgroundBlurView.topAnchor.constraint(equalTo: view.topAnchor),
            backgroundBlurView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            backgroundBlurView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            backgroundBlurView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        view.addSubview(backdropView)
        NSLayoutConstraint.activate([
            backdropView.topAnchor.constraint(equalTo: view.topAnchor),
            backdropView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            backdropView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            backdropView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        backdropView.isHidden = !showHomeHero
    }

    /// Top inset: 0 with the hero, otherwise room for the first row.
    private func updateContentTopInset() {
        // Remedia: Discover's page is under tvOS's search keys. Its top picture is drawn behind them, and with none its first row starts under them.
        if RemediaDiscoverPage.isDiscover(providerLibrary) {
            let top = RemediaDiscover.topInset(underATopPicture: heroSectionIndex != nil, keys: view.safeAreaInsets.top)
            if collectionView.contentInset.top != top { collectionView.contentInset.top = top }
            return
        }
        // Search reads the safe area: measured on tvOS 26.5, the results view stays full screen and
        // publishes `safeAreaInsets.top = 306` for the keyboard chrome, which `.never` would drop. Only the
        // top is read, since the 80pt side insets would shift every row. With no hero, clear the sidebar
        // pill; Search hides the pill instead.
        var noHeroTop = ShellPillMetrics.contentClearance
        if case .search = mode { noHeroTop = view.safeAreaInsets.top }
        // Remedia: the hero's switch says a top picture is wanted, not that the page has one. With the switch on and no
        // title that has a wide picture there is none, and the first row clears the sidebar's pill as it does with the
        // switch off. A page opened over another (a collection's, a network's) is under no pill and starts where it did.
        let topInset: CGFloat = showHomeHero && (isDrillInPage || heroSectionIndex != nil) ? 0 : noHeroTop
        if collectionView.contentInset.top != topInset {
            collectionView.contentInset.top = topInset
        }
    }

    /// Single chokepoint for driving the hero backdrop.
    private func setHeroBackdrop(url: URL?, item: MediaItemRef? = nil, paging: HeroPageDirection? = nil,
                                 titleCheck: HeroTitleCheck? = nil) {
        backdropView.setBackdrop(url: url, item: item, host: self, paging: paging, titleCheck: titleCheck)
        // Continue the hero's lower-edge palette beneath the shelves. A second
        // full-screen blurred image creates a visible band of mismatched colors.
        ambientView.usesHeroEdgeColors = url != nil
        backgroundBlurView.isHidden = url != nil
        ambientView.setAmbient(url: url)
        if url == nil {
            remediaPictureWaitEnds()   // Remedia: a hero with no picture waits for none
        }
    }

    private func updateBackdropForCurrentHeroItem() {
        let isHome = { if case .home = mode { true } else { false } }()
        // Home's hero is computed rather than read off the snapshot, which an
        // apply may not have caught up with yet.
        let items = heroShowsList ? listHeroItems
            : isHome ? homeMediaHeroItems()
            : sectionsSnapshot.first(where: { $0.kind == .hero })?.heroMediaItems ?? []
        guard showHomeHero, !items.isEmpty else {
            setHeroBackdrop(url: nil)
            return
        }
        let clamped = max(0, min(heroCurrentIndex, items.count - 1))
        updateBackdrop(forMediaItem: items[clamped])
    }

    /// The hero backdrop for an item; its artwork URLs are absolute.
    private func updateBackdrop(forMediaItem item: MediaItem, paging: HeroPageDirection? = nil) {
        guard showHomeHero else {
            setHeroBackdrop(url: nil)
            return
        }
        let request = item.heroBackdropRequest()
        setHeroBackdrop(url: request.backdropURL ?? request.thumbnailURL, item: item.ref, paging: paging,
                        titleCheck: HeroTitleCheck(logo: request.logoURL, title: item.showTitle, tmdb: item.heroTMDB))
    }

    // MARK: - State overlays (loading / empty / error / not-connected)

    private func configureStateOverlays() {
        // Full-screen state placeholder.
        stateView = HomeStateView()
        stateView.translatesAutoresizingMaskIntoConstraints = false
        stateView.isHidden = true
        stateView.onAction = { [weak self] in
            guard let self else { return }
            // Collection page and provider library: Try Again (page 0
            // failed) and Refresh (empty) both ask for page 0 again. A
            // settled empty page 0 is still marked requested, so forget it
            // first.
            let isPlaylists = if case .playlists = self.mode { true } else { false }
            if self.isDrillInPage || isPlaylists || self.providerLibrary != nil {
                self.pageZero = .loading
                self.updateHomeState()
                self.gridPagesRequested.remove(0)
                self.loadGridPage(containing: 0)
                if self.providerLibrary != nil {
                    self.loadAlphabetIndex()
                    // The rows failed with page 0 too; fetch them again.
                    Task { await self.refreshThisLibraryHubs() }
                }
                return
            }
            if case .home = self.mode, ServerDataStore.shared.isSignedIn {
                ServerDataStore.shared.reload()
            }
        }
        view.addSubview(stateView)

        NSLayoutConstraint.activate([
            stateView.topAnchor.constraint(equalTo: view.topAnchor),
            stateView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stateView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stateView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    /// Signed in to the server this surface reads. A library needs its own
    /// provider; Home and Search take any signed-in server.
    private var isSignedIn: Bool {
        if let providerLibrary {
            return MediaProviderRegistry.shared.provider(for: providerLibrary.providerID) != nil
        }
        switch mode {
        case .home, .search, .library:
            return ServerDataStore.shared.isSignedIn
        case .favorites:
            return PersonalHomeRows.offersFavorites
        case .collection(let item):
            return MediaProviderRegistry.shared.provider(for: item.ref.providerID) != nil
        case .playlist(let playlist):
            return MediaProviderRegistry.shared.provider(for: playlist.ref.providerID) != nil
        case .playlists(let providerID):
            return MediaProviderRegistry.shared.provider(for: providerID) != nil
        }
    }

    /// Page 0's outcome, for surfaces whose content waits on the grid.
    private var pageZeroState: (loading: Bool, error: String?) {
        switch pageZero {
        case .loading: (true, nil)
        case .loaded: (false, nil)
        case .failed(let message): (false, message)
        }
    }

    /// Evaluate auth + data-store state and show the right overlay (or
    /// the home content). Precedence: credentials → data → loading →
    /// error → content.
    private func updateHomeState() {
        let hasCredentials = isSignedIn
        // Data presence/loading/error per mode: the home reads the global hub
        // store; a library page reads its own hub fetch state.
        let isLoadingHubs: Bool
        let hubsError: String?
        let hubsEmpty: Bool
        switch mode {
        case .home:
            let servers = ServerDataStore.shared
            isLoadingHubs = (servers.isLoading || RemediaHomeLaunch.readIsDue(servers)) && servers.homeRows.isEmpty   // Remedia: and the servers' first read still to begin, which was taken for an empty library before
            // Remedia: with nothing loaded and a server's last read failed, Home says that it could not be reached, where before it said the library is empty
            hubsError = servers.remediaFailure
            // Visible rows only: rows that are all hidden must take the empty
            // state, never the content path with nothing in it. Favorites and
            // playlist rows count as `homeRail` draws them.
            hubsEmpty = servers.visibleHomeRows.isEmpty
                && Self.homeRail(otherServers: [], personal: PersonalHomeRows.shared.homeRows,
                                 libraryOrder: Self.sidebarLibraryOrder()).isEmpty
        case .library:
            if RemediaRowsPage.isOpenedFromATile(providerLibrary), !providerLibraryRows.isEmpty, !sectionsSnapshot.isEmpty {   // Remedia: a network's page or a genre's is shown once its rows are in hand and it has drawn something: a row, or its top picture. Its list can be every title Seerr lists for the network, and comes in under them
                (isLoadingHubs, hubsError, hubsEmpty) = (false, nil, false)
            } else if RemediaDiscoverPage.isDiscover(providerLibrary) {   // Remedia: Discover has rows and no list, so its rows say when it is loading, empty or failed
                (isLoadingHubs, hubsError, hubsEmpty) = RemediaDiscover.state(rows: providerLibraryRows.count, pageZero: pageZeroState, recents: !recentSearchItems.isEmpty)
            } else {
                // Rows arrive with the provider fetch; until page 0 lands the
                // page is loading, after that the grid decides empty.
                let state = pageZeroState
                isLoadingHubs = state.loading
                // A failed page 0 with rows in hand still shows the rows.
                let failedWithRows = state.error != nil && !providerLibraryRows.isEmpty
                hubsError = failedWithRows ? nil : state.error
                // An active filter keeps the page (and its header, the way to clear it) up when nothing matches.
                hubsEmpty = gridItems.isEmpty && !failedWithRows && !libraryFilter.isActive
            }
        case .search:
            // Search renders its own inline prompt/searching/error states as
            // sections — the only full-screen state is notConnected.
            isLoadingHubs = false
            hubsError = nil
            hubsEmpty = false
        case .collection, .playlist, .playlists, .favorites:
            // Page 0's own outcome: an empty grid reads the same while the
            // request is in flight, after it failed and after an empty answer.
            let state = pageZeroState
            isLoadingHubs = state.loading
            hubsError = state.error
            hubsEmpty = gridItems.isEmpty
        }

        // Precedence: notConnected → loading → error → empty → content.
        // Only the error/empty states carry a focusable button; track that so
        // preferredFocusEnvironments can steer the engine onto it (otherwise a
        // contentless Home can trap focus).
        let isWaitingForHero = shouldWaitForHeroBeforeContent(hubsEmpty: hubsEmpty)
        stateViewHasFocusableAction = false
        var showsLoading = false
        if !hasCredentials {
            stateView.configure(kind: .notConnected)
            stateView.isHidden = false
            collectionView.isHidden = true
            backdropView.isHidden = true
        } else if (isLoadingHubs && hubsEmpty) || isWaitingForHero {
            stateView.configure(kind: .loading)
            stateView.isHidden = false
            collectionView.isHidden = true
            backdropView.isHidden = true
            showsLoading = true
        } else if let error = hubsError, hubsEmpty {
            stateView.configure(kind: .error(message: error))
            stateView.isHidden = false
            collectionView.isHidden = true
            backdropView.isHidden = true
            stateViewHasFocusableAction = true
            setNeedsFocusUpdate()
        } else if hubsEmpty {
            stateView.configure(kind: .empty(message: emptyStateMessage))
            stateView.isHidden = false
            collectionView.isHidden = true
            backdropView.isHidden = true
            stateViewHasFocusableAction = true
            setNeedsFocusUpdate()
        } else {
            // Content path: cached content renders whether or not the server
            // is reachable.
            let wasUnfocusable = collectionView.isHidden
            stateView.isHidden = true
            collectionView.isHidden = false
            // A hidden collection is invisible to the focus engine and un-hiding does not make it look
            // again, so tell the shell to re-drive.
            if wasUnfocusable, isDrillInPage {
                // Collection page: a modal, where the shell's re-drive does nothing. Page 0 was applied while
                // hidden, so lay out and request the first tile explicitly.
                collectionView.layoutIfNeeded()
                if let cell = collectionView.cellForItem(at: IndexPath(item: 0, section: 0)),
                   let system = UIFocusSystem.focusSystem(for: collectionView) {
                    system.requestFocusUpdate(to: cell)
                    system.updateFocusIfNeeded()
                }
            } else if wasUnfocusable {
                // Reloaded from nothing (a profile switch): top of the page, as at launch.
                aimFocusAtTopRow()
                NotificationCenter.default.post(name: .contentBecameFocusable, object: nil)
            }
            backdropView.isHidden = !showHomeHero
        }

        // Collection page: the anchor is visible only while page 0 is in
        // flight, so it never competes with the grid or the state view's
        // button. Entering loading again (the retry) re-resolves focus, which
        // moves it off the Try Again button that just vanished.
        if isDrillInPage {
            collectionFocusAnchor.isHidden = !showsLoading
            if showsLoading { setNeedsFocusUpdate() }
        }

        // Remedia: a Home that has settled waits for its big picture no longer, so a picture that comes later does not
        // take its rows away again.
        if case .home = mode, hasCredentials, !(isLoadingHubs && hubsEmpty), !isWaitingForHero {
            remediaPictureWaitEnds()
        }
    }

    // Remedia: a library's page, a network's, a genre's and a mood's waits for its rows and collections, answered or
    // failed, before it shows its list: shown first, the list was pushed down when its top picture and rows landed above it.
    private var remediaRowsAnswered = false

    // Remedia: Home waits for its own big picture before it shows its rows.
    private func shouldWaitForHeroBeforeContent(hubsEmpty: Bool) -> Bool {
        if case .library = mode, !hubsEmpty, !remediaRowsAnswered, !RemediaDiscoverPage.isDiscover(providerLibrary) { return true }   // Remedia: see remediaRowsAnswered
        guard case .home = mode else { return false }
        return showHomeHero && !hubsEmpty && remediaWaitsForTheBigPicture()
    }

    // Remedia: whether this Home has shown its big picture, or waits for it no longer. The page's own.
    private var remediaPictureShown = false

    // Remedia: ends a Home's wait for its big picture once RemediaHomeLaunch.pictureWait has run.
    private var remediaPictureWait: Task<Void, Never>?

    // Remedia: the end of a Home's wait for its big picture: the picture shown or failed, a hero with nothing to show,
    // the page settled without one, or the wait run its length. The timer goes, so a wait again is as long again. The
    // page looks again itself.
    private func remediaPictureWaitEnds() {
        remediaPictureWait?.cancel(); remediaPictureWait = nil
        guard !remediaPictureShown else { return }
        remediaPictureShown = true
        if case .home = mode { DispatchQueue.main.async { [weak self] in self?.updateHomeState() } }
    }

    // Remedia: whether Home waits for its big picture: until it has one or waits no longer (the picture, shown or
    // failed, or the wait run its length), while its hero has a title to show (with a list in the hero, as Home last
    // drew the list).
    private func remediaWaitsForTheBigPicture() -> Bool {
        guard !remediaPictureShown, !(heroShowsList ? listHeroItems : homeMediaHeroItems()).isEmpty else { return false }
        if remediaPictureWait == nil {
            // Counted from here: the task starts behind whatever the main queue holds, an apply of the page among it.
            let end = ContinuousClock.now + RemediaHomeLaunch.pictureWait
            remediaPictureWait = Task { @MainActor [weak self] in
                // A wait that ended another way stops its timer, also once the sleep has run.
                guard (try? await Task.sleep(until: end, clock: .continuous)) != nil, !Task.isCancelled else { return }
                self?.remediaPictureWaitEnds()
            }
        }
        return true
    }

    // Remedia: the Jellyfin sign-in whose Home this page draws (nil: none), once the page has looked.
    private var remediaHomeUser: String?
    private var remediaHomeLooked = false

    // Remedia: another user's Home (a switch of profile, a sign-in after a sign-out that leaves the shell up) starts
    // over, so its rows wait for that user's own big picture, a wait of its own
    // length. The hero is forgotten, so the apply that follows draws the next user's hero, and its picture calls back,
    // at once when it is in memory; the backdrop is cleared, which also stops the wait's timer. Not at the page's
    // first look: a new Home has no user before it.
    private func remediaStartOverForANewUser() {
        let user = JellyfinSession.account.map { "\($0.serverID)/\($0.userID)" }
        defer { (remediaHomeUser, remediaHomeLooked) = (user, true) }
        guard remediaHomeLooked, user != remediaHomeUser, case .home = mode else { return }
        homeMediaHeroRefs = []
        setHeroBackdrop(url: nil)
        remediaPictureShown = false
    }

    // MARK: - Layout

    // Remedia: fetches the covers of the list's posters coming on screen (RemediaTilePrefetch).
    private let remediaGridPrefetch = RemediaTilePrefetch()

    /// Remedia: the cover the list's tile at `place` asks for, where the tile is a poster: not a playlist's
    /// card, a show card or a place still waiting for its title.
    private func remediaGridCover(at place: IndexPath) -> URL? {
        if case .playlists = mode { return nil }
        guard place.section < sectionsSnapshot.count, case .grid = sectionsSnapshot[place.section].kind,
              !RemediaShowCard.lists(providerLibrary, collections: gridShowsCollections, posters: remediaShowsAsPosters),
              let item = sectionsSnapshot[place.section].items[safe: place.item], !item.isGridPlaceholder else { return nil }
        return PosterCell.cover(of: item)
    }

    private func configureCollectionView() {
        let layout = UICollectionViewCompositionalLayout { [weak self] sectionIndex, environment in
            guard let self else { return nil }
            return self.layoutSection(at: sectionIndex, environment: environment)
        }

        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.delegate = self
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.prefetchDataSource = remediaGridPrefetch   // Remedia: the list's covers coming on screen are fetched ahead
        remediaGridPrefetch.cover = { [weak self] in self?.remediaGridCover(at: $0) }
        // Search: name the scroll view that drives the search chrome. With none set UIKit guesses, and the
        // guess collapsed the field on the way down and never restored it.
        if case .search = mode {
            setContentScrollView(collectionView, for: .top)
        }
        // Remedia: Discover's page is under tvOS's search keys too. With no list named, tvOS does not tell the page the
        // height of its keys (its top safe area was 0, where it is 305.5 with the list named), and guesses, as above.
        if RemediaDiscoverPage.isDiscover(providerLibrary) { setContentScrollView(collectionView, for: .top) }
        // No hero: 48pt of room above the first row.
        updateContentTopInset()
        // Remedia: a screen of room under a library's list. A sort or a filter empties the list to load it again, and
        // the page was then too short for where it was: UIKit moved it, and the header went to the foot of the screen.
        // Not on Discover, which has no list: with the room its last row rested mid-screen, over nothing.
        if case .library = mode, !RemediaDiscoverPage.isDiscover(providerLibrary) { collectionView.contentInset.bottom = view.bounds.height }
        // Not in search mode: its content swaps wholesale, and an invalid remembered path makes the engine
        // produce no focus update at all. Preview-dismiss restore uses `pendingPreviewRestore`.
        if case .search = mode {
            collectionView.remembersLastFocusedIndexPath = false
        } else {
            collectionView.remembersLastFocusedIndexPath = true
        }
        collectionView.clipsToBounds = false
        // We drive every vertical move from `didUpdateFocusIn`. Left enabled, the engine's own scroll
        // animator races the CADisplayLink driver in `animateContentOffset` and stutters.
        collectionView.isScrollEnabled = false

        // Select long-press on a grid tile → tile action menu. Our own
        // recognizer: the system context-menu path never engages on tvOS 26
        // (see TileMenuPopupViewController's header).
        collectionView.addGestureRecognizer(
            TileLongPress.makeRecognizer(target: self, action: #selector(handleGridLongPress(_:))))
        if case .playlist = mode { installEntryMove() }

        collectionView.register(HubHeaderView.self,
                                forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                                withReuseIdentifier: HubHeaderView.reuseID)
        collectionView.register(PosterCell.self, forCellWithReuseIdentifier: PosterCell.reuseID)
        // Remedia: a show library's list is landscape cards (RemediaShowCard).
        collectionView.register(RemediaShowCardCell.self, forCellWithReuseIdentifier: RemediaShowCardCell.reuseID)
        collectionView.register(ShelfRowCell.self, forCellWithReuseIdentifier: ShelfRowCell.reuseID)
        collectionView.register(ContinueWatchingCell.self, forCellWithReuseIdentifier: ContinueWatchingCell.reuseID)
        collectionView.register(PlaylistCardCell.self, forCellWithReuseIdentifier: PlaylistCardCell.reuseID)
        collectionView.register(HeroOverlayCell.self, forCellWithReuseIdentifier: HeroOverlayCell.reuseID)
        collectionView.register(HeroLoadingCell.self, forCellWithReuseIdentifier: HeroLoadingCell.reuseID)
        collectionView.register(PosterSkeletonCell.self, forCellWithReuseIdentifier: PosterSkeletonCell.reuseID)
        // Library-mode sort header (inert registration in home mode — the
        // .sortHeader section only ever exists in library snapshots).
        collectionView.register(MediaLibrarySortControl.self, forCellWithReuseIdentifier: MediaLibrarySortControl.reuseID)
        collectionView.register(PlaylistHeaderCell.self, forCellWithReuseIdentifier: PlaylistHeaderCell.reuseID)
        // Search-mode cells (inert registrations in other modes).
        collectionView.register(SearchRecentsCell.self, forCellWithReuseIdentifier: SearchRecentsCell.reuseID)
        collectionView.register(SearchStateCell.self, forCellWithReuseIdentifier: SearchStateCell.reuseID)

        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        // Library alphabet bar, over the grid's trailing margin.
        // Hidden until focus is in the grid, so Right from a hub row's last
        // tile cannot land on it and jump a grid the user is not looking at.
        if case .library = mode {
            // tvOS's fast-scroll index bar stays invisible. It still takes
            // focus ~1.5s into a held Up/Down (see didUpdateFocusIn); that
            // hand-off is the signal for our own fast scroll below.
            collectionView.showsVerticalScrollIndicator = false
            collectionView.indexDisplayMode = .alwaysHidden
            alphabetBar.translatesAutoresizingMaskIntoConstraints = false
            alphabetBar.isHidden = true
            alphabetBar.alpha = 0
            alphabetBar.onLetterFocused = { [weak self] index in
                guard let self else { return }
                self.letterIndicator.letter = self.alphabetIndex?.entries[safe: index]?.title
                self.jumpGrid(toLetterAt: index)
                // Letter-to-letter moves never involve the collection view,
                // so its focus delegate cannot reset the idle timer; do it here.
                self.scheduleStripIdleReturn()
            }
            alphabetBar.onLetterSelected = { [weak self] in self?.leaveStrip() }
            alphabetBar.onFocusContainmentChanged = { [weak self] _ in
                self?.letterIndicator.hide()   // Remedia: the letter is said beside the strip, not over the posters (RemediaLetterLens)
            }
            letterIndicator.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(letterIndicator)
            view.addSubview(alphabetBar)
            RemediaLetterLens.install(beside: alphabetBar)   // Remedia: the strip widens around its letter in a fast scroll
            NSLayoutConstraint.activate([
                alphabetBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
                alphabetBar.widthAnchor.constraint(equalToConstant: LibraryAlphabetBarView.width),
                alphabetBar.topAnchor.constraint(equalTo: view.topAnchor),
                alphabetBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                letterIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                letterIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                letterIndicator.widthAnchor.constraint(equalToConstant: 220),
                letterIndicator.heightAnchor.constraint(equalToConstant: 220)
            ])
        }

        // Leading-edge focus guide. See property doc for the why.
        leftEdgeFocusGuide = UIFocusGuide()
        view.addLayoutGuide(leftEdgeFocusGuide)
        NSLayoutConstraint.activate([
            leftEdgeFocusGuide.leadingAnchor.constraint(equalTo: collectionView.leadingAnchor),
            leftEdgeFocusGuide.widthAnchor.constraint(equalToConstant: 1),
            leftEdgeFocusGuide.topAnchor.constraint(equalTo: collectionView.topAnchor),
            leftEdgeFocusGuide.bottomAnchor.constraint(equalTo: collectionView.bottomAnchor)
        ])
    }

    private func layoutSection(at sectionIndex: Int, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection? {
        guard sectionIndex < sectionsSnapshot.count else { return nil }
        let section = sectionsSnapshot[sectionIndex]
        switch section.kind {
        case .hero:
            return makeHeroSectionLayout()
        case .continueWatching, .recentlyAdded, .searchGrid:
            if let tile = RemediaNetworkRow.tile(for: section) { return RemediaSeasonRow.spaced(makeHubSectionLayout(section: section, isContinueWatching: false, tile: tile), for: section) }   // Remedia: the Networks row's own tile; the row under the holiday's large card stands close under it
            return makeHubSectionLayout(section: section, isContinueWatching: section.kind == .continueWatching)
        case .searchPeople:
            return makeHubSectionLayout(section: section, isContinueWatching: false, tile: MediaRowMetrics.person)
        case .sortHeader:
            return makeSortHeaderSectionLayout()
        case .grid:
            return makeGridSectionLayout(section: section)
        case .searchPrompt, .searchState:
            return makeSearchFullWidthLayout()
        }
    }

    /// Full-width section for `MediaLibrarySortControl` (library mode only).
    /// Self-sizing: 48pt title, 29pt count, 20pt padding above and below.
    private func makeSortHeaderSectionLayout() -> NSCollectionLayoutSection {
        let itemSize = NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1),
            heightDimension: .estimated(136)
        )
        let item = NSCollectionLayoutItem(layoutSize: itemSize)
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: itemSize, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        // On the content margin from the PANEL edge, like the grid below it.
        section.contentInsetsReference = .none
        section.contentInsets = NSDirectionalEdgeInsets(
            top: 0, leading: MediaRowMetrics.rowLeading, bottom: 24, trailing: MediaRowMetrics.rowTrailing)
        return section
    }

    /// Multi-column poster grid (library + search modes). Derived ENTIRELY
    /// from MediaRowMetrics so grid columns land exactly where the shelf
    /// rows' at-rest tiles sit: the tile's frame inset and spacing,
    /// posterFullCount across, which makes the computed column width the
    /// tile's frame width and rests its artwork on the grid.
    /// Search-mode group grids add a row-style header when titled.
    private func makeGridSectionLayout(section data: HomeSectionData) -> NSCollectionLayoutSection {
        // Remedia: a show library's list is landscape cards, four across (RemediaShowCard).
        if RemediaShowCard.lists(providerLibrary, collections: gridShowsCollections, posters: remediaShowsAsPosters) { return RemediaShowCard.listSection() }   // Remedia: Poster View
        // Music libraries render 1:1 square tiles, playlists 16:9 cards; everything else 2:3.
        let isPlaylists = if case .playlists = mode { true } else { false }
        let tile = isPlaylists ? MediaRowMetrics.playlist
            : (data.isMusic ? MediaRowMetrics.music : MediaRowMetrics.poster)
        let columns = isPlaylists ? MediaRowMetrics.playlistFullCount : MediaRowMetrics.posterFullCount
        // Posters sit on Apple's row pitch; the other tiles keep their padded rows with a gap.
        let isPosterGrid = !isPlaylists && !data.isMusic
        let groupHeight = isPosterGrid ? MediaRowMetrics.posterGridPitch
            : tile.frame.height + MediaRowMetrics.focusGrowthPadding

        let itemSize = NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1.0 / CGFloat(columns)),
            heightDimension: .absolute(groupHeight)
        )
        let item = NSCollectionLayoutItem(layoutSize: itemSize)

        let groupSize = NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1.0),
            heightDimension: .absolute(groupHeight)
        )
        // Horizontal group with explicit count fixes each row at N items
        // regardless of fractional rounding.
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize,
                                                       repeatingSubitem: item,
                                                       count: columns)
        group.interItemSpacing = .fixed(tile.gap)

        let section = NSCollectionLayoutSection(group: group)
        // Margins from the PANEL edge to match the shelves (not the safe area).
        section.contentInsetsReference = .none
        section.interGroupSpacing = isPosterGrid ? 0 : 24
        section.contentInsets = NSDirectionalEdgeInsets(
            top: 24,
            leading: tile.leading,
            bottom: 48,
            trailing: tile.leading
        )

        if data.title != nil {
            let headerSize = NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1),
                heightDimension: .estimated(40)
            )
            let header = NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: headerSize,
                elementKind: UICollectionView.elementKindSectionHeader,
                alignment: .top
            )
            // The header follows the section's insets (the frame inset), so
            // add the rest of the margin to rest it on the artwork's edge.
            header.contentInsets.leading = MediaRowMetrics.rowLeading - tile.leading
            section.boundarySupplementaryItems = [header]
        }
        return section
    }

    /// Full-width section for the search prompt / state cells. Self-sizing —
    /// the cells pin their content with generous top padding so the block
    /// sits below the system search keyboard.
    private func makeSearchFullWidthLayout() -> NSCollectionLayoutSection {
        let itemSize = NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1),
            heightDimension: .estimated(420)
        )
        let item = NSCollectionLayoutItem(layoutSize: itemSize)
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: itemSize, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.contentInsetsReference = .none
        return section
    }

    private func makeHeroSectionLayout() -> NSCollectionLayoutSection {
        let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1),
                                              heightDimension: .absolute(Self.heroHeight))
        let item = NSCollectionLayoutItem(layoutSize: itemSize)
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: itemSize, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        // Edge-referenced like the hub rows (the overlay's internal rowLeading
        // is measured from the panel edge). Insets stay zero — the overlay
        // cell already owns its own vertical composition.
        section.contentInsetsReference = .none
        // Small bottom gap so the first row (Continue Watching) sits a bit
        // lower, separated from the hero.
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: Self.heroShelfGap, trailing: 0)
        return section
    }

    /// The hero section: the screen less 200 pt, then a 40 pt gap to the first shelf.
    private static var heroHeight: CGFloat { max(400, UIScreen.main.bounds.height - 200) }
    private static let heroShelfGap: CGFloat = 40
    /// The line the backdrop's bottom catches up with: 40 pt above the hero's
    /// bottom, leaving Apple's ~100 pt between the art and the first row title.
    private static var heroBackdropFloor: CGFloat { heroHeight - 40 }

    /// Nothing covers Home, so a hero page change would be seen. Checks the
    /// window's root: the carousel and player present from the shell, not here.
    private var heroCanAutoAdvance: Bool {
        // Remedia: nor while the app is not in front. Under the screensaver the page is still in its window with nothing over it.
        guard HostPlatform.isForeground() else { return false }
        guard let root = view.window?.rootViewController else { return false }
        // Remedia: a network's page is itself presented over Home, so the root presents something for
        // as long as it is up. What counts is that nothing covers this page.
        var top = root
        while let presented = top.presentedViewController { top = presented }
        return view.isDescendant(of: top.view)
    }

    /// One full-width ShelfRowCell per hub section, scrolling itself rather than an orthogonal section
    /// (see ShelfRowCell for why and for the landing math).
    private func makeHubSectionLayout(section: HomeSectionData, isContinueWatching: Bool,
                                      tile override: MediaRowMetrics.Tile? = nil) -> NSCollectionLayoutSection {
        let tile = override ?? (isContinueWatching
            ? MediaRowMetrics.continueWatching
            : section.isEpisodeRow ? EpisodeCollectionCell.searchTile
            : (section.isMusic ? MediaRowMetrics.music : MediaRowMetrics.poster))
        let rowHeight = tile.frame.height + MediaRowMetrics.focusGrowthPadding  // room for focus growth

        let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1),
                                              heightDimension: .absolute(rowHeight))
        let item = NSCollectionLayoutItem(layoutSize: itemSize)
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: itemSize, subitems: [item])

        let layoutSection = NSCollectionLayoutSection(group: group)
        // Full-bleed row from the PANEL edge (not the safe area): the
        // ShelfRowCell carries the margin and the peeking sliver
        // internally.
        layoutSection.contentInsetsReference = .none
        // Titled rows: header baseline to artwork and artwork to next artwork follow Apple's
        // measured spacing (`shelfInsets`). The row's flow layout centres the tiles in their padding.
        let insets = section.title != nil
            ? MediaRowMetrics.shelfInsets(for: tile)
            : (top: MediaRowMetrics.rowTopInset, bottom: MediaRowMetrics.rowBottomInset)
        layoutSection.contentInsets = NSDirectionalEdgeInsets(
            top: insets.top,
            leading: 0,
            bottom: insets.bottom,
            trailing: 0
        )

        if section.title != nil {
            let headerSize = NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1),
                heightDimension: .absolute(MediaRowMetrics.headerHeight)
            )
            let header = NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: headerSize,
                elementKind: UICollectionView.elementKindSectionHeader,
                alignment: .top
            )
            // The section has no horizontal insets (full-bleed row), so the
            // header carries its own margin to align with the first tile.
            header.contentInsets = NSDirectionalEdgeInsets(
                top: 0,
                leading: MediaRowMetrics.rowLeading,
                bottom: 0,
                trailing: MediaRowMetrics.rowTrailing
            )
            layoutSection.boundarySupplementaryItems = [header]
        }

        return layoutSection
    }

    // MARK: - Data source

    private func configureDataSource() {
        dataSource = UICollectionViewDiffableDataSource<HomeSectionID, HomeItemID>(collectionView: collectionView) { [weak self] collectionView, indexPath, itemID in
            guard let self else { return nil }
            return self.cell(for: itemID, at: indexPath, in: collectionView)
        }
        dataSource.supplementaryViewProvider = { [weak self] collectionView, kind, indexPath in
            guard let self,
                  kind == UICollectionView.elementKindSectionHeader,
                  indexPath.section < self.sectionsSnapshot.count
            else { return nil }
            let header = collectionView.dequeueReusableSupplementaryView(
                ofKind: kind,
                withReuseIdentifier: HubHeaderView.reuseID,
                for: indexPath
            ) as! HubHeaderView
            self.configureHeader(header, section: indexPath.section)
            return header
        }
    }

    private func configureHeader(_ header: HubHeaderView, section index: Int) {
        let section = sectionsSnapshot[index]
        let loadedCount: Int
        switch section.kind {
        case .hero, .sortHeader, .searchPrompt, .searchState:
            loadedCount = 0
        case .continueWatching, .recentlyAdded, .grid, .searchGrid:
            loadedCount = section.items.count
        case .searchPeople: loadedCount = section.people.count
        }
        header.configure(
            title: section.title ?? "",
            style: section.headerStyle,
            loadedCount: loadedCount,
            totalCount: section.totalSize,
            sourceBadge: section.sourceBadge
        )
    }

    /// Headers are configured only at dequeue, and a diffable apply never
    /// re-vends a header whose section id survived, so a header change on a
    /// visible row (the server badge) is pushed in place.
    private func reconfigureVisibleHeaders() {
        let kind = UICollectionView.elementKindSectionHeader
        for indexPath in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: kind)
        where indexPath.section < sectionsSnapshot.count {
            guard let header = collectionView.supplementaryView(forElementKind: kind, at: indexPath)
                    as? HubHeaderView else { continue }
            configureHeader(header, section: indexPath.section)
        }
    }

    private func cell(for itemID: HomeItemID, at indexPath: IndexPath, in collectionView: UICollectionView) -> UICollectionViewCell {
        guard indexPath.section < sectionsSnapshot.count else {
            return collectionView.dequeueReusableCell(withReuseIdentifier: PosterCell.reuseID, for: indexPath)
        }
        let section = sectionsSnapshot[indexPath.section]
        let perfKey = "\(itemID.sectionID.raw):\(itemID.itemID)"

        // Skeleton: a sentinel itemID at the row's end while a page loads.
        if itemID.itemID == HomeItemID.skeletonSentinel {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PosterSkeletonCell.reuseID, for: indexPath) as! PosterSkeletonCell
            cell.configure(layout: section.kind == .continueWatching ? .continueWatching : .poster)
            return cell
        }

        switch section.kind {
        case .hero:
            if itemID.itemID == Self.heroLoadingItemToken {
                return collectionView.dequeueReusableCell(withReuseIdentifier: HeroLoadingCell.reuseID, for: indexPath)
            }
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: HeroOverlayCell.reuseID, for: indexPath) as! HeroOverlayCell
            // A library's own titles, or Home's: they play and open info like any tile.
            let isHome: Bool = { if case .home = mode { return true } else { return false } }()
            cell.configure(withMediaItems: HeroOverlayCell.MediaItemConfiguration(
                items: section.heroMediaItems,
                initialIndex: heroCurrentIndex,
                onIndexChanged: { [weak self] newIndex, item, direction in
                    guard let self else { return }
                    self.heroCurrentIndex = newIndex
                    self.updateBackdrop(forMediaItem: item, paging: direction)
                },
                onPlay: { [weak self] item in self?.playResolvingEpisode(item) },
                onInfo: { [weak self] item in self?.presentStandaloneExpandedDetail(item) },
                // Home names each slide's server while more than one is signed in.
                badge: isHome ? { item in
                    Self.sourceBadge(for: item.ref, labelsServers: ServerDataStore.shared.labelsServers)
                } : nil
            ))
            cell.overlay.onFocusEntered = { [weak self] in
                self?.scrollHeroIntoView()
            }
            cell.overlay.autoAdvanceGate = { [weak self] in self?.heroCanAutoAdvance ?? false }
            remediaHeroPreview.bind(to: cell.overlay)   // Remedia: focus here plays the clips, and a clip's picture keeps the page
            return cell

        case .continueWatching, .recentlyAdded, .searchGrid, .searchPeople:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ShelfRowCell.reuseID, for: indexPath) as! ShelfRowCell
            Perf.interval(.cellPrepare, key: perfKey) {
                configureShelfRow(cell, sectionID: section.id)
            }
            return cell

        case .grid:
            if case .playlists = mode {
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PlaylistCardCell.reuseID, for: indexPath) as! PlaylistCardCell
                if let item = section.items[safe: indexPath.item], !item.isGridPlaceholder {
                    cell.configure(item: item, isSmart: listedPlaylist(for: item)?.isSmart == true)
                }
                return cell
            }
            // Remedia: a show library's list is landscape cards (RemediaShowCard).
            if RemediaShowCard.lists(providerLibrary, collections: gridShowsCollections, posters: remediaShowsAsPosters) {   // Remedia: Poster View
                return RemediaShowCard.cell(in: collectionView, at: indexPath, showing: section.items[safe: indexPath.item])
            }
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PosterCell.reuseID, for: indexPath) as! PosterCell
            if indexPath.item < section.items.count {
                let item = section.items[indexPath.item]
                if item.isGridPlaceholder {
                    cell.configurePlaceholder()
                } else {
                    Perf.interval(.cellPrepare, key: perfKey) {
                        cell.configure(item: item)
                    }
                }
            }
            return cell

        case .sortHeader:
            // Remedia: a collection's header: its name, its facts, Play and Shuffle (RemediaCollectionPage).
            if let header = RemediaCollectionPage.header(in: collectionView, at: indexPath, on: self, members: gridItems,
                                                         playAlone: { [weak self] in self?.playResolvingEpisode($0) }) { return header }
            if case .playlist = mode {
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PlaylistHeaderCell.reuseID, for: indexPath) as! PlaylistHeaderCell
                cell.configure(title: section.title ?? "")
                cell.onPlay = { [weak self] in
                    guard let self else { return }
                    startPlaylist(playlistEntries, at: 0, shuffled: false)
                }
                cell.onShuffle = { [weak self] in
                    guard let self else { return }
                    startPlaylist(playlistEntries, at: 0, shuffled: true)
                }
                return cell
            }
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: MediaLibrarySortControl.reuseID, for: indexPath) as! MediaLibrarySortControl
            // Read only when the cell is dequeued or reconfigured, which is why
            // a changed list calls refreshSortHeaderCount().
            let modes: [LibraryViewMode] = [.titles] + (libraryCollections.isEmpty ? [] : [.collections])
                + (onSelectViewMode == nil ? [] : [.folders])
            let viewMenu = LibraryViewMode.menu(modes, current: gridShowsCollections ? .collections : .titles, filters: filterMenu()) {
                [weak self] mode in
                guard let self else { return }
                if let onSelectViewMode { onSelectViewMode(mode) } else { setGridShowsCollections(mode == .collections) }
            }
            cell.configure(
                title: section.title ?? "",
                count: totalGridCount,
                sortName: gridSort.displayName,
                sortMenu: sortMenu(),
                view: gridShowsCollections ? .collections : .titles,
                viewMenu: viewMenu,
                filterSummary: offersFilters ? LibraryFilterMenu.summary(libraryFilter) : nil,
                onShuffle: shuffleLibrary.map { library in { [weak self] in
                    guard let self else { return }
                    ShufflePlayback.shuffle(library, from: self)
                } }
            )
            return cell

        case .searchPrompt:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: SearchRecentsCell.reuseID, for: indexPath) as! SearchRecentsCell
            cell.configure(recentItems: recentSearchItems)
            // A card reopens the ITEM, the way the Apple TV row does. It no
            // longer re-runs a stored query, so nothing is written back into
            // the keyboard field.
            cell.onRecentSelected = { [weak self] item in self?.selectMediaItem(item) }
            return cell

        case .searchState:
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: SearchStateCell.reuseID, for: indexPath) as! SearchStateCell
            cell.configure(state: currentSearchState)
            cell.onRetry = { [weak self] in self?.submitSearch() }
            return cell
        }
    }

    // MARK: - Data store observation

    private func observeDataStore() {
        // Refresh hubs after playback dismissals etc.
        NotificationCenter.default.publisher(for: .watchStateChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    switch self.mode {
                    case .search:
                        break  // results re-fetch per query, nothing standing to refresh
                    case .home:
                        break  // Home's rows are `ServerDataStore`'s, which reads them again itself
                    case .library, .collection, .playlist, .playlists, .favorites:
                        // A page nobody can see (another tab, under the player) waits
                        // until it is shown again: see `viewDidAppear`.
                        guard self.viewIfLoaded?.window != nil else {
                            self.needsWatchStateRefresh = true
                            return
                        }
                        await self.refreshPageAfterWatchStateChange()
                    }
                }
            }
            .store(in: &dataStoreObservers)

        // The servers' rows, favorites and pinned playlists, Home Rows toggles
        // and Sidebar Libraries changes.
        if case .home = mode {
            let servers = ServerDataStore.shared
            servers.$homeRows.map { _ in () }
                .merge(with: servers.$sources.map { _ in () },
                       PersonalHomeRows.shared.$rows.dropFirst().map { _ in () },
                       servers.$isLoading.filter { _ in servers.visibleHomeRows.isEmpty }.map { _ in () },   // Remedia: followed only while Home shows no row of the servers', where it says whether a read failed; a read with rows on screen redraws nothing for it
                       servers.$trending.dropFirst().map { _ in () },
                       ContinueWatchingRow.shared.$version.dropFirst().map { _ in () },
                       LibrarySettingsManager.shared.objectWillChange.map { _ in () },
                       NotificationCenter.default.publisher(for: HomeRowSettings.changedNotification).map { _ in () })
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in
                    self?.otherServersHomeRowsChanged()
                }
                .store(in: &dataStoreObservers)
        }
        // Remedia: the Search page at rest draws its rows of cards again when they change: after a first launch and after a switch of profile they are made once the page is drawn.
        // A page that has not appeared yet asks again when it does. Its list is not laid out, and one that learns of fewer rows before its first layout stops the app.
        // A page that knows nothing of its own rows still draws them again, so cards that went leave it, but is not judged by its cards here: after a switch of profile that failed it said it was loading. Here alone: `RemediaDiscover.knowsItsRows` says what else still judges it
        RemediaDiscover.cardsChanged(on: providerLibrary).sink { [weak self] in guard let self else { return }; if self.hasMarkedFirstFrame { self.setNeedsSnapshotApply(); if RemediaDiscover.knowsItsRows { self.updateHomeState() } } else { self.needsWatchStateRefresh = true } }.store(in: &dataStoreObservers)
    }

    /// Home's hero slides as last drawn (the servers' own, or one of Home's lists).
    private var homeMediaHeroRefs: [MediaItemRef] = []

    /// What the hero shows (`HeroSources`), as a value that changes with any choice.
    static var heroSourcesSignature: [String] {
        HeroSources.Source.allCases.filter(HeroSources.isOn).map(\.rawValue) + HomePlaylistPins.pins(in: .hero).map(\.id)
    }

    /// The list the hero shows, as Home last built it.
    private var listHeroItems: [MediaItem] = []
    private var lastHeroSources = HomeViewController.heroSourcesSignature
    /// The settings a library page's snapshot reads. An unrelated defaults write must not
    /// rebuild a snapshot that holds every slot of the library.
    private var librarySnapshotSettings: [Bool] {
        let defaults = UserDefaults.standard
        return [showHomeHero,
                (defaults.object(forKey: "showLibraryRecentRows") as? Bool) ?? true,
                // Remedia: the Continue Watching and Collections rows' switches
                providerLibrary.map { RemediaLibraryRows.listsContinueWatching(in: $0) } ?? true,
                providerLibrary.map { RemediaLibraryRows.listsCollectionsRow(in: $0) } ?? true]
    }
    private var lastLibrarySnapshotSettings: [Bool] = []
    /// Remedia: every setting the page's settings observer reads, as it was when the observer last ran.
    private var remediaSettingsRead: [String] = []
    private var remediaSettingsReadNow: [String] {
        Self.heroSourcesSignature + librarySnapshotSettings.map(String.init) + [String(RemediaLibrarySwitch.showsPosters.isOn())]
    }
    private(set) var remediaSettingsPasses = 0   // Remedia: how many times the observer acted, which a test counts

    /// Home's hero shows lists, trending mixed in or not; an empty list keeps trending.
    private var heroShowsList: Bool {
        guard case .home = mode, showHomeHero, !HeroSources.isTrendingOnly else { return false }
        return !listHeroItems.isEmpty
    }

    /// The hero's slides when it shows lists (`HeroSources`), from Home's rows as
    /// just built, hidden ones included, mixed by `HomeHero.mix`. Empty when only trending is on.
    private func heroItemsForList(from sections: [HomeSectionData], rail: [(row: CachedHomeHub, kind: MediaProviderKind)]) -> [MediaItem] {
        guard !HeroSources.isTrendingOnly else { return [] }
        let hasBackdrop = { (item: MediaItem) in (item.grandparentArtwork?.backdrop ?? item.artwork.backdrop) != nil }
        let personal = PersonalHomeRows.shared.rows
        var lists: [[MediaItem]] = []
        for source in HeroSources.Source.allCases where HeroSources.isOn(source) {
            switch source {
            case .trending:
                lists.append(homeMediaHeroItems())
            case .continueWatching:
                if let row = sections.first(where: { $0.kind == .continueWatching }) {
                    lists.append(row.items)
                    continue
                }
                // The row is hidden: merge the servers' rows as Home would have.
                let rows = rail.filter(\.row.isContinueWatching).map(\.row.items)
                lists.append(rows.count > 1
                    ? ContinueWatchingRow.shared.cards(rows, identity: { $0.identity ?? [] }, showKey: \.showKey,
                                                       watched: \.userState.lastViewedAt).map(\.item)
                    : rows.first ?? [])
            case .recentlyAdded:
                let rows = rail.filter { !$0.row.isContinueWatching && Self.isRecentlyAddedRow($0.row) }
                lists.append(Array(Self.roundRobin(rows.map(\.row.items)).filter(Self.isHeroCandidate).prefix(10)))
            case .favoriteMovies, .favoriteShows:
                let kind: MediaLibrary.LibraryKind = source == .favoriteShows ? .shows : .movies
                lists.append(Self.roundRobin(PersonalRows.favoriteItems(personal, kind)).filter(hasBackdrop))
            }
        }
        lists += HomePlaylistPins.pins(in: .hero).map { PersonalRows.playlistItems(personal, $0).filter(hasBackdrop) }
        return HomeHero.mix(lists)
    }

    /// Every server's `<library>.recentlyAdded` row.
    static func isRecentlyAddedRow(_ row: CachedHomeHub) -> Bool {
        (row.hubIdentifier ?? row.id).lowercased().contains("recentlyadded")
    }

    /// One item from each list in turn, so no library's additions bury another's.
    static func roundRobin(_ lists: [[MediaItem]]) -> [MediaItem] {
        var out: [MediaItem] = []
        for i in 0..<(lists.map(\.count).max() ?? 0) {
            for list in lists where i < list.count { out.append(list[i]) }
        }
        return out
    }

    /// `labelsServers` as the hero last drew its badges.
    private var homeMediaHeroLabels = false
    /// `labelsServers` as last drawn: a flip re-badges every row.
    private var lastLabelsServers = ServerDataStore.shared.labelsServers

    /// Runs after every apply on Home. The hero cell's item id is constant,
    /// so the apply never re-vends it; without this it keeps the old slides
    /// while the backdrop reads the new ones (as `refreshProviderLibrary`).
    /// One place for every change: a server's reload, a sign-in or sign-out.
    private func revendHomeMediaHeroIfChanged(_ sections: [HomeSectionData]) {
        guard case .home = mode else { return }
        let refs = sections.first(where: { $0.kind == .hero })?.heroMediaItems.map(\.ref) ?? []
        let labels = ServerDataStore.shared.labelsServers
        let labelsChanged = labels != homeMediaHeroLabels
        homeMediaHeroLabels = labels
        guard refs != homeMediaHeroRefs else {
            // Same slides, another server count: only the badges change.
            if labelsChanged { reconfigureHeroCell() }
            return
        }
        homeMediaHeroRefs = refs
        heroCurrentIndex = 0
        reconfigureHeroCell()
        updateBackdropForCurrentHeroItem()
    }

    private func otherServersHomeRowsChanged() {
        remediaStartOverForANewUser()   // Remedia: another user's Home waits for its own big picture
        let labels = ServerDataStore.shared.labelsServers
        let labelsFlipped = labels != lastLabelsServers
        lastLabelsServers = labels
        if labelsFlipped {
            applySnapshot(animated: false)
        } else {
            setNeedsSnapshotApply()
        }
        if labelsFlipped { reconfigureVisibleHeaders() }
        updateHomeState()
    }

    /// React to AppStorage-backed settings (`HeroSources`, the hero switch)
    /// flipping while the page is on screen. `UserDefaults.didChangeNotification` fires once per change.
    /// We just re-evaluate the relevant subsystem; no need to filter by key.
    private func observeUserDefaults() {
        lastLibrarySnapshotSettings = librarySnapshotSettings
        remediaSettingsRead = remediaSettingsReadNow   // Remedia: see remediaSettingsRead
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .debounce(for: .milliseconds(100), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                // Remedia: Poster View is judged against what the rows show, not against the last pass: a switch
                // turned on and off again inside the debounce reads as no change, after a row drew the first value.
                self.remediaFollowPosterView()
                // Remedia: a write of any other setting (a store's record, iCloud's books) does nothing here.
                let read = self.remediaSettingsReadNow
                guard read != self.remediaSettingsRead else { return }
                self.remediaSettingsRead = read
                self.remediaSettingsPasses += 1
                self.backdropView.isHidden = !self.showHomeHero
                if !self.showHomeHero {
                    self.setHeroBackdrop(url: nil)
                }
                self.updateContentTopInset()
                if case .home = self.mode, Self.heroSourcesSignature != self.lastHeroSources {
                    self.lastHeroSources = Self.heroSourcesSignature
                    self.applySnapshot(animated: false)
                }
                // A library page's row set is computed from the Recent/Discovery
                // Rows gates at snapshot time, so flipping either only shows up
                // on a re-apply. Cheap: the diffable snapshot is a no-op when
                // the row set is unchanged.
                if case .library = self.mode {
                    let settings = self.librarySnapshotSettings
                    if settings != self.lastLibrarySnapshotSettings {
                        self.lastLibrarySnapshotSettings = settings
                        self.applySnapshot(animated: false)
                    }
                    // A hero switched on here needs its backdrop. Free when the URL is unchanged.
                    if self.providerLibrary != nil { self.updateBackdropForCurrentHeroItem() }
                }
            }
            .store(in: &dataStoreObservers)
    }

    // MARK: - Snapshot

    /// Coalesces snapshot rebuilds: 4-6 data signals burst at launch, each a full apply (1.9-3.5s on
    /// device). One apply per main-runloop turn services the burst.
    private var snapshotApplyScheduled = false
    private(set) var remediaPageApplies = 0   // Remedia: how many times the page was applied, which a test counts
    private func setNeedsSnapshotApply() {
        guard !snapshotApplyScheduled else { return }
        snapshotApplyScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.snapshotApplyScheduled = false
            self.applySnapshotKeepingFocusedRowStill()   // Remedia: the holiday's section lands on Home after Home is drawn, and a row under it that has focus stays where it is
        }
    }

    private func applySnapshot(animated: Bool) {
        remediaPageApplies += 1   // Remedia: counted, so a test can say a read that changed nothing applied nothing
        // Main-thread timing: applySnapshot runs on every hubsVersion/state
        // change and builds the whole diffable snapshot. If this is the 10s
        // launch hitch, it surfaces here.
        let snapStart = ProcessInfo.processInfo.systemUptime
        defer {
            let ms = Int((ProcessInfo.processInfo.systemUptime - snapStart) * 1000)
            if ms > 200 { StartupTimer.mark("applySnapshot took \(ms)ms (main)") }
        }
        let computeStart = ProcessInfo.processInfo.systemUptime
        let sections = computeSections()
        let computeMs = Int((ProcessInfo.processInfo.systemUptime - computeStart) * 1000)
        if computeMs > 200 { StartupTimer.mark("  computeSections \(computeMs)ms") }
        sectionsSnapshot = sections

        let applyStart = ProcessInfo.processInfo.systemUptime
        defer {
            let applyMs = Int((ProcessInfo.processInfo.systemUptime - applyStart) * 1000)
            if applyMs > 200 { StartupTimer.mark("  dataSource.apply \(applyMs)ms") }
        }

        var snapshot = NSDiffableDataSourceSnapshot<HomeSectionID, HomeItemID>()
        for section in sections {
            snapshot.appendSections([section.id])
            var ids: [HomeItemID]
            switch section.kind {
            case .hero:
                // A hero with no items is the loading placeholder.
                let isPlaceholder = section.heroMediaItems.isEmpty
                ids = [HomeItemID(sectionID: section.id,
                                  itemID: isPlaceholder ? Self.heroLoadingItemToken : "hero-overlay")]
            case .sortHeader:
                ids = [Self.sortHeaderItemID]
            case .continueWatching, .recentlyAdded, .searchGrid, .searchPeople:
                // Shelf rows are ONE diffable item — the ShelfRowCell hosts
                // the tiles in its own horizontal collection view (and shows
                // the pagination skeleton itself). Content changes don't
                // change this identity; applySnapshot pushes new counts to
                // visible rows afterward (updateVisibleShelfRows).
                ids = [HomeItemID(sectionID: section.id, itemID: Self.shelfRowItemToken)]
            case .grid:
                // Positional identity: slot N is "grid-N" whether it holds an
                // item or a placeholder, so a page landing under the focused
                // cell reconfigures it in place instead of deleting it.
                ids = section.items.indices.map(Self.gridSlotID)
            case .searchPrompt:
                ids = [HomeItemID(sectionID: section.id, itemID: "search-prompt")]
            case .searchState:
                ids = [HomeItemID(sectionID: section.id, itemID: "search-state")]
            }

            // Diffable data source crashes on duplicate identifiers: a server
            // can list one title twice in a row. Keep the first.
            var seen = Set<HomeItemID>()
            let deduped = ids.filter { seen.insert($0).inserted }
            snapshot.appendItems(deduped, toSection: section.id)
        }
        dataSource.apply(snapshot, animatingDifferences: animated)
        revendHomeMediaHeroIfChanged(sections)
        // Shelf rows keep a single diffable identity, so content growth /
        // refresh inside a row must be pushed to the visible cells by hand.
        updateVisibleShelfRows()
        updateAmbientIfNeeded()
        updateContentTopInset()   // Remedia: a top picture comes and goes with the page's rows, and with it the room over the first row (the room for the keys, on the Search page)
        // Cold launch: the hero cell materializes only after this apply's
        // layout pass — re-assert the launch focus once it exists.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.nudgeInitialHeroFocusIfNeeded()
        }
    }

    // MARK: - Shelf rows (Continue Watching / Recently Added / search results)

    /// Single diffable itemID for every shelf row (one item per hub section).
    static let shelfRowItemToken = "__shelf-row__"

    /// Diffable itemID for the hero slot's loading placeholder. Distinct from
    /// "hero-overlay" so the snapshot swap re-vends the cell when content lands.
    static let heroLoadingItemToken = "hero-loading"

    /// Resting scroll offset per shelf section, restored across cell reuse.
    private var shelfOffsets: [HomeSectionID: CGFloat] = [:]

    private func isShelfKind(_ kind: HomeSectionKind) -> Bool {
        switch kind {
        case .continueWatching, .recentlyAdded, .searchGrid, .searchPeople: return true
        case .hero, .grid, .sortHeader, .searchPrompt, .searchState: return false
        }
    }

    private func shelfSection(id: HomeSectionID) -> HomeSectionData? {
        sectionsSnapshot.first(where: { $0.id == id })
    }

    private func shelfRealCount(_ section: HomeSectionData) -> Int {
        switch section.kind {
        case .searchPeople: section.people.count
        default: section.items.count
        }
    }

    /// Content identity for a shelf row — reload only when this changes.
    private func shelfContentToken(_ section: HomeSectionData) -> Int {
        shelfTiles(section).hashValue   // Remedia: the row's tiles, which say what changed (`shelfTiles`)
    }

    /// Remedia: each tile of a shelf row, as its title (`id`) and what its cell draws of it (`look`), so a row whose
    /// titles change gives only the changed tiles their titles again (`ShelfRowCell.remediaChangeInPlace`).
    private func shelfTiles(_ section: HomeSectionData) -> [RemediaShelfTile] {
        if section.kind == .searchPeople {
            return section.people.map { RemediaShelfTile(id: [$0.providerID, $0.id], look: 0) }
        }
        return section.items.map { item in
            var hasher = Hasher()
            // Include playback progress so the tile is drawn again when a viewOffset changes (e.g. after watching
            // something) though the title is the same: Continue Watching's progress bars.
            hasher.combine(item.userState.viewOffset)
            hasher.combine(item.userState.lastViewedAt)
            // A show's unwatched count and watched glyph.
            hasher.combine(item.childProgress)
            hasher.combine(item.userState.isPlayed)
            // A poster changed on the server keeps the same items.
            hasher.combine(item.artwork)
            hasher.combine(item.grandparentArtwork)
            hasher.combine(item.isRequested)   // a title asked for since the row was drawn turns its plus into the clock
            if section.isEpisodeRow { hasher.combine(lastSubmittedQuery) }   // a card's emphasized title follows the query
            return RemediaShelfTile(id: item.ref, look: hasher.finalize())
        }
    }

    private func configureShelfRow(_ cell: ShelfRowCell, sectionID: HomeSectionID) {
        guard let section = shelfSection(id: sectionID) else { return }
        bindShelfCellProvider(cell, section: section)
        cell.adaptsToWidth = true   // Remedia: this page can be narrower than the screen (Search beside tvOS's Grid keyboard); its rows count their columns by the width they have
        cell.remediaTitles = section.remediaTitles   // Remedia: a Continue Watching row is told its titles, so it keeps its place when they change under a card in focus
        // Remedia: a row of titles is told its tiles, so it changes only those whose titles changed. A row of tiles drawn
        // from more than its titles (networks, genres, moods, the holiday's and the year's, the funnel) is told none, and reloads.
        cell.remediaTiles = RemediaNetworkRow.isRow(section) ? nil : shelfTiles(section)
        cell.onSelect = { [weak self] itemIndex in
            self?.handleShelfTap(sectionID: sectionID, itemIndex: itemIndex)
        }
        cell.onLongPressItem = { [weak self] itemIndex in
            self?.presentShelfTileMenu(sectionID: sectionID, itemIndex: itemIndex)
        }
        cell.onOffsetChanged = { [weak self] offset in
            self?.shelfOffsets[sectionID] = offset
        }
        remediaRowsDrawnAsPosters = RemediaLibrarySwitch.showsPosters.isOn()   // Remedia: what the rows of shows were drawn with, which another redraw can change
        if let kind = RemediaNetworkRow.shelf(of: section) { return cell.configure(kind: kind, realCount: shelfRealCount(section), hasSkeleton: false, contentToken: shelfContentToken(section), initialOffset: shelfOffsets[sectionID] ?? 0) }   // Remedia: the Networks row's tiles, and a row of shows, whose cards are that size
        cell.configure(
            kind: section.kind == .continueWatching ? .continueWatching
                : section.kind == .searchPeople ? .person
                : section.isEpisodeRow ? .episode : (section.isMusic ? .music : .poster),
            realCount: shelfRealCount(section),
            hasSkeleton: false,
            contentToken: shelfContentToken(section),
            initialOffset: shelfOffsets[sectionID] ?? 0
        )
    }

    /// Binds a row's tile provider to a captured section value, so the row's count and its tiles come
    /// from one snapshot. A live lookup disagreed with the row's `realCount` and left skeletons mid-row.
    private func bindShelfCellProvider(_ cell: ShelfRowCell, section: HomeSectionData) {
        cell.cellProvider = { [weak self] innerCV, indexPath in
            self?.shelfItemCell(in: innerCV, at: indexPath, section: section)
                ?? innerCV.dequeueReusableCell(withReuseIdentifier: PosterCell.reuseID, for: indexPath)
        }
        cell.remediaPrefetch.cover = { RemediaTilePrefetch.cover(in: section, at: $0.item) }   // Remedia: from the same snapshot as the tiles
    }

    /// Push fresh counts / content into already-visible shelf rows after a
    /// snapshot apply (their diffable identity never changes, so diffing
    /// won't reconfigure them).
    private func updateVisibleShelfRows() {
        for case let cell as ShelfRowCell in collectionView.visibleCells {
            guard let indexPath = collectionView.indexPath(for: cell),
                  indexPath.section < sectionsSnapshot.count
            else { continue }
            let section = sectionsSnapshot[indexPath.section]
            guard isShelfKind(section.kind) else { continue }
            configureShelfRow(cell, sectionID: section.id)
        }
    }

    /// Tile cell inside a shelf row. Mirrors the per-item cases the outer
    /// collection used before the rows became self-scrolling; the skeleton
    /// placeholder is the index just past the real items.
    private func shelfItemCell(in innerCV: UICollectionView, at indexPath: IndexPath, section: HomeSectionData) -> UICollectionViewCell? {
        let perfKey = "\(section.id.raw):\(indexPath.item)"

        // Real tiles only — ShelfRowCell places the pagination skeleton itself
        // (it owns the count that decides where the trailing slot is). An index
        // past this section's items means the row is running ahead of the
        // snapshot we were bound to; hand back nil for a blank poster rather
        // than trapping on the subscript.
        guard indexPath.item < shelfRealCount(section) else { return nil }
        if let cell = RemediaNetworkRow.cell(in: innerCV, at: indexPath, section: section) { return cell }   // Remedia: a tile of the Networks row

        switch section.kind {
        case .continueWatching:
            let cell = innerCV.dequeueReusableCell(withReuseIdentifier: ContinueWatchingCell.reuseID, for: indexPath) as! ContinueWatchingCell
            Perf.interval(.cellPrepare, key: perfKey) {
                cell.configure(item: section.items[indexPath.item])
            }
            // The next few cards build now, so one reaching the edge arrives finished.
            let ahead = (indexPath.item + 1)..<min(indexPath.item + 5, section.items.count)
            ContinueWatchingCell.prewarm(section.items[ahead], scale: innerCV.traitCollection.displayScale)
            return cell
        case .searchGrid where section.isEpisodeRow:
            // Select and hold reach the row (`handleShelfTap`, the tile menu); the card's own handlers stay unset.
            let cell = innerCV.dequeueReusableCell(withReuseIdentifier: EpisodeCollectionCell.reuseID, for: indexPath) as! EpisodeCollectionCell
            cell.configure(searchResult: section.items[indexPath.item], query: lastSubmittedQuery)   // Remedia: the query, for the title's emphasis
            return cell
        case .recentlyAdded, .searchGrid:
            let cell = innerCV.dequeueReusableCell(withReuseIdentifier: PosterCell.reuseID, for: indexPath) as! PosterCell
            Perf.interval(.cellPrepare, key: perfKey) {
                let item = section.items[indexPath.item]
                cell.configure(item: item)
                // Remedia: under a collection's poster, its year and running time (RemediaCollectionPage).
                RemediaCollectionPage.caption(cell, for: item, in: mode)
                if section.kind == .searchGrid {
                    cell.setSourceBadge(Self.sourceBadge(for: item.ref,
                                                         labelsServers: ServerDataStore.shared.labelsServers))
                }
            }
            return cell
        case .searchPeople:
            let cell = innerCV.dequeueReusableCell(withReuseIdentifier: CastCollectionCell.reuseID, for: indexPath) as! CastCollectionCell
            let person = section.people[indexPath.item]
            // With several servers the subtitle names the person's.
            let badge = ServerDataStore.shared.labelsServers
                ? Self.serverName(providerID: person.providerID,
                                  kind: person.providerID.flatMap(MediaProviderRegistry.shared.kind(of:)) ?? .jellyfin)
                : nil
            cell.configure(name: person.name, subtitle: [person.role, badge].compactMap { $0 }.joined(separator: " · "),
                           imageURL: person.imageURL)
            return cell
        case .hero, .grid, .sortHeader, .searchPrompt, .searchState:
            return nil
        }
    }

    private func handleShelfTap(sectionID: HomeSectionID, itemIndex: Int) {
        guard let sectionIndex = sectionsSnapshot.firstIndex(where: { $0.id == sectionID }) else { return }
        let section = sectionsSnapshot[sectionIndex]
        guard itemIndex < shelfRealCount(section) else { return }
        if RemediaNetworkRow.open(section, itemIndex, from: self) { return }   // Remedia: a tile of the Networks row opens the network's page
        switch section.kind {
        case .continueWatching:
            // Instant Resume on: a CW tile resumes straight away. Off: it
            // behaves like every other shelf row and opens the preview carousel.
            if SettingsStore.bool("continueWatchingInstantResume", default: true) {
                playItem(section.items[itemIndex])
            } else {
                presentPreview(forSection: section, indexPath: IndexPath(item: itemIndex, section: sectionIndex))
            }
        case .recentlyAdded:
            presentPreview(forSection: section, indexPath: IndexPath(item: itemIndex, section: sectionIndex))
        case .searchGrid:
            handleSearchTap(section: section, indexPath: IndexPath(item: itemIndex, section: sectionIndex))
        case .searchPeople:
            presentPersonPage(section.people[itemIndex])
        case .hero, .grid, .sortHeader, .searchPrompt, .searchState:
            return
        }
    }

    /// Select long-press on a shelf tile → the tile action menu popup.
    /// Same per-section routing the context-menu delegate used before the
    /// system path died on tvOS 26 (see TileMenuPopupViewController).
    private func presentShelfTileMenu(sectionID: HomeSectionID, itemIndex: Int) {
        guard let section = shelfSection(id: sectionID) else { return }
        switch section.kind {
        case .continueWatching, .recentlyAdded:
            guard itemIndex < section.items.count else { return }
            let item = section.items[itemIndex]
            presentTileMenu(for: item, isContinueWatching: section.kind == .continueWatching)
        case .searchGrid:
            guard itemIndex < section.items.count else { return }
            presentTileMenu(for: section.items[itemIndex], isContinueWatching: false)
        case .hero, .grid, .sortHeader, .searchPrompt, .searchState, .searchPeople:
            return  // hero / state cells and people don't get menus
        }
    }

    /// The focused tile's frame in window coordinates, the menu anchor.
    /// The cell is the lockup frame, which the focused artwork fills.
    private func focusedTileFrame() -> CGRect? {
        var view = UIFocusSystem.focusSystem(for: self.view)?.focusedItem as? UIView
        while let current = view, !(current is UICollectionViewCell) { view = current.superview }
        guard let cell = view as? UICollectionViewCell else { return nil }
        return cell.convert(cell.bounds, to: nil)
    }

    // MARK: - Play/Pause button (physical remote)

    /// True while we are consuming a Play/Pause press we began handling, so the
    /// matching `pressesEnded` can be swallowed too. An Ended phase that bubbles
    /// up without its Began having been handled here makes the system apply its
    /// own default handling and peel an extra layer off the presentation stack,
    /// which is the same reason the player chrome tracks this flag.
    private var isHandlingPlayPausePress = false

    /// The physical Play/Pause button starts or resumes the focused tile,
    /// matching what Infuse does. Select is untouched: it
    /// arrives through `didSelectItemAt` on the collection view, an entirely
    /// separate delivery path from presses, so adding this cannot change what
    /// Select does on any row.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for press in presses {
            switch press.type {
            case .upArrow, .downArrow:
                heldArrow = press.type
                RemediaLetterLens.arrow(held: true, beside: alphabetBar)   // Remedia: an arrow held on the letters widens the strip
                if isOnSystemIndexBar { startFastScroll() }
            case .leftArrow, .select:
                if isOnSystemIndexBar { landFocusOnCenterTile() }
            default:
                break
            }
        }
        for press in presses where press.type == .playPause {
            isHandlingPlayPausePress = true
            // Remedia: where a held Play/Pause opens Who's Watching, the press may yet be a hold: the tile plays as the button is let go.
            if !RemediaProfileHold.listens(to: press.responder) { playFocusedTile() }
            return
        }
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        releaseHeldArrow(presses)
        for press in presses where press.type == .playPause && isHandlingPlayPausePress {
            isHandlingPlayPausePress = false
            // Remedia: the short press that waited plays now. A hold ends in pressesCancelled, and plays nothing.
            if RemediaProfileHold.listens(to: press.responder) { playFocusedTile() }
            return
        }
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        releaseHeldArrow(presses)
        for press in presses where press.type == .playPause && isHandlingPlayPausePress {
            isHandlingPlayPausePress = false
            return
        }
        super.pressesCancelled(presses, with: event)
    }

    /// Resolve whatever currently holds focus to a playable MediaItem and play
    /// it. Everything here is deliberately best-effort: a Play press on a tile
    /// with nothing playable behind it (a title the server does not have, a
    /// state or skeleton cell) does nothing at all rather than presenting a
    /// player that cannot start.
    private func playFocusedTile() {
        // A presented popup or player owns its own input; never play underneath
        // one. The player itself consumes Play/Pause before it could ever reach
        // this surface, but the tile menu popup is focusless enough that being
        // explicit costs nothing.
        guard presentedViewController == nil, entryMove?.isMoving != true, let item = focusedPlayableItem() else { return }
        playResolvingEpisode(item)
    }

    /// A show or a season has no playable media of its own, so Play has to
    /// resolve to a concrete episode first, through the item's own provider.
    /// Same composition as the preview carousel's Play pill (`playHeroItem`),
    /// so the two surfaces can never disagree about which episode a Play
    /// press starts.
    private func playResolvingEpisode(_ item: MediaItem, sourceID: String? = nil) {
        guard item.kind == .show || item.kind == .season else {
            playItem(item, sourceID: sourceID)
            return
        }
        Task { [weak self] in
            guard let provider = MediaProviderRegistry.shared.provider(for: item.ref.providerID) else {
                await MainActor.run { self?.playItem(item) }
                return
            }
            let target = await EpisodePicker.resolvePlayTarget(for: item, provider: provider)
            await MainActor.run { self?.playItem(target ?? item) }
        }
    }

    /// The MediaItem behind the focused tile, or nil when focus is on something
    /// that cannot be played. Mirrors the guards `handleTap` and
    /// `handleShelfTap` already apply so a Play press can never reach a target
    /// a Select press would have refused.
    private func focusedPlayableItem() -> MediaItem? {
        // Shelf rows first: their tiles live inside the row cell's own nested
        // collection view, so the outer collection's focused index path is the
        // ROW, not the tile. Ask the row which of its tiles has focus.
        for case let row as ShelfRowCell in collectionView.visibleCells {
            guard let itemIndex = row.focusedItemIndex(),
                  let rowIndexPath = collectionView.indexPath(for: row),
                  rowIndexPath.section < sectionsSnapshot.count
            else { continue }
            return playableShelfItem(section: sectionsSnapshot[rowIndexPath.section], itemIndex: itemIndex)
        }

        // Library grid: its tiles are cells of the outer collection view, so the
        // same lookup the grid long-press uses applies directly.
        guard let indexPath = TileLongPress.focusedCell(in: collectionView),
              indexPath.section < sectionsSnapshot.count
        else { return nil }
        // The trailing loading-skeleton card is not an item.
        if let itemID = dataSource.itemIdentifier(for: indexPath),
           itemID.itemID == HomeItemID.skeletonSentinel {
            return nil
        }
        let section = sectionsSnapshot[indexPath.section]
        guard case .grid = section.kind, let item = section.items[safe: indexPath.item],
              !item.isGridPlaceholder else { return nil }
        return playableItem(item)
    }

    /// Per-shelf-kind resolution of a focused tile index to a playable item.
    /// The state, prompt and hero kinds have no items at all.
    private func playableShelfItem(section: HomeSectionData, itemIndex: Int) -> MediaItem? {
        switch section.kind {
        case .continueWatching, .recentlyAdded, .searchGrid:
            guard itemIndex < section.items.count else { return nil }
            return playableItem(section.items[itemIndex])
        case .hero, .grid, .sortHeader, .searchPrompt, .searchState, .searchPeople:
            return nil
        }
    }

    /// Gate on whether an item can actually be handed to the player. A
    /// metadata-only item is a title the server lacks (Seerr's), and a
    /// collection or person is not playable at all.
    private func playableItem(_ item: MediaItem) -> MediaItem? {
        guard !item.isMetadataOnly, !item.ref.itemID.isEmpty else { return nil }
        switch item.kind {
        case .movie, .show, .season, .episode:
            return item
        case .collection, .playlist, .person, .unknown:
            return nil
        }
    }

    /// A library tile's long-press menu: the Music menu for a music tile, the video one otherwise.
    private func presentTileMenu(for item: MediaItem, isContinueWatching: Bool, gridIndex: Int? = nil) {
        if presentMusicTileMenuIfNeeded(for: item) { return }
        let provider = playableItem(item).flatMap { MediaProviderRegistry.shared.provider(for: $0.ref.providerID) }
        Task { @MainActor [weak self] in
            // Cached per provider after the first menu.
            let canRefresh = await provider?.canRefreshMetadata() ?? true
            guard let self else { return }
            var sections = tileMenuSections(for: item, isContinueWatching: isContinueWatching,
                                            canRefreshMetadata: canRefresh)
            if let provider {
                sections = await Self.addingServerEntries(to: sections, for: item, provider: provider, from: self)
            }
            // A show shuffles every episode, beside Watch from Beginning.
            if item.kind == .show, provider != nil, !sections.isEmpty {
                let shuffle = TileMenuAction(title: "Shuffle", systemImage: "shuffle") { [weak self] in
                    guard let self else { return }
                    ShufflePlayback.shuffle(show: item, from: self)
                }
                sections[0].insert(shuffle, at: min(1, sections[0].count))
            }
            if let gridIndex, let entryGroup = playlistEntryActions(at: gridIndex, item: item) {
                sections.insert(entryGroup, at: 0)
            }
            presentTileMenu(sections: sections)
        }
    }

    /// Adds what the item's server offers: Favorites beside the watched state, Delete last.
    /// Shared with the episode menu on the show and season pages.
    static func addingServerEntries(to sections: [[TileMenuAction]], for item: MediaItem,
                                    provider: any MediaProvider,
                                    from presenter: UIViewController) async -> [[TileMenuAction]] {
        var sections = sections
        if FavoritesFeed.canFavorite(item) {
            let action = favoriteAction(for: item)
            if sections.count > 1 { sections[1].append(action) } else { sections.append([action]) }
        }
        // Remedia: no menu deletes a file (RemediaScope.deleteMedia).
        if RemediaScope.deleteMedia, await provider.canDeleteMedia() {
            sections.append([deleteAction(for: item, provider: provider, from: presenter)])
        }
        return sections
    }

    /// Add to or remove from Favorites, from the item's own state. Every surface repaints after.
    private static func favoriteAction(for item: MediaItem) -> TileMenuAction {
        let isFavorite = item.userState.isFavorite
        return TileMenuAction(title: isFavorite ? "Remove from Favorites" : "Add to Favorites",
                              systemImage: isFavorite ? "heart.slash" : "heart") {
            Task { @MainActor in
                try? await FavoritesFeed.set(!isFavorite, for: item)
                NotificationCenter.default.post(name: .watchStateChanged, object: nil)
            }
        }
    }

    /// "Delete", behind a confirmation.
    private static func deleteAction(for item: MediaItem, provider: any MediaProvider,
                                     from presenter: UIViewController) -> TileMenuAction {
        TileMenuAction(title: "Delete", systemImage: "trash", destructive: true) { [weak presenter] in
            Task { @MainActor in
                let message = await provider.deleteConfirmation(for: item)
                guard let presenter else { return }
                presentDeleteConfirmation(item, message: message, provider: provider, from: presenter)
            }
        }
    }

    private static func presentDeleteConfirmation(_ item: MediaItem, message: String, provider: any MediaProvider,
                                                  from presenter: UIViewController) {
        let alert = UIAlertController(title: String(localized: "Delete \u{201C}\(item.title)\u{201D}?"), message: message,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Delete"), style: .destructive) { [weak presenter] _ in
            Task { @MainActor in
                do {
                    try await provider.deleteMedia(item.ref)
                    NotificationCenter.default.post(name: .watchStateChanged, object: nil)
                } catch {
                    let failed = UIAlertController(title: String(localized: "Couldn't Delete"), message: error.localizedDescription,
                                                   preferredStyle: .alert)
                    failed.addAction(UIAlertAction(title: String(localized: "OK"), style: .cancel))
                    presenter?.present(failed, animated: true)
                }
            }
        })
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        presenter.present(alert, animated: true)
    }

    private func presentTileMenu(sections: [[TileMenuAction]]) {
        let sections = RemediaTileMenu.shown(sections)   // Remedia: what to do with the title, no upkeep
        guard sections.contains(where: { !$0.isEmpty }), presentedViewController == nil else { return }
        // animated: false — the popup runs its own grow-from-the-tile
        // entrance/exit (see TileMenuPopupViewController).
        present(TileMenuPopupViewController(sections: sections,
                                            sourceFrame: focusedTileFrame()), animated: false)
    }

    /// Seed the ambient wash on surfaces that have no hero to drive it (hero
    /// switched off, or none loaded). Uses the first featured row's first item
    /// and runs once. When a hero IS present it owns the wash — every page
    /// change recolors it via `setHeroBackdrop(url:)` — so this backs off.
    private func updateAmbientIfNeeded() {
        guard !ambientView.hasAmbient else { return }
        // Collection page: the collection's own art when it has some (12 of
        // 112 on the measured server), else its first loaded member. Never
        // Home's rows, which are not on this page.
        if let collection = drillInItem {
            // Remedia: a collection's picture itself, where the page was washed with its colours.
            if showHomeHero, let url = RemediaCollectionPage.picture(for: collection, members: gridItems, on: backdropView) {
                setHeroBackdrop(url: url)
                return
            }
            let member = sectionsSnapshot.first { !$0.items.isEmpty }?.items.first?.heroBackdropRequest()
            guard let url = collection.heroBackdropRequest().backdropURL
                    ?? member?.backdropURL ?? member?.thumbnailURL else { return }
            ambientView.setAmbient(url: url)
            return
        }
        // A hero with items owns the wash.
        let heroSection = sectionsSnapshot.first(where: { $0.kind == .hero })
        if showHomeHero, !(heroSection?.heroMediaItems.isEmpty ?? true) { return }

        guard let firstItem = sectionsSnapshot.first(where: { !$0.items.isEmpty })?.items.first else { return }
        let request = firstItem.heroBackdropRequest()
        ambientView.setAmbient(url: request.backdropURL ?? request.thumbnailURL)
    }

    private func computeSections() -> [HomeSectionData] {
        if case .library(let key, let title) = mode {
            return computeLibrarySections(libraryKey: key, libraryTitle: title)
        }
        // One titled grid; the header is supplementary, so the grid stays
        // section 0 (`topSectionIndex`) and Menu never stages a return-to-top.
        if case .collection(let item) = mode {
            // Remedia: a Jellyfin collection is a header over rows of its titles (RemediaCollectionPage).
            if let sections = RemediaCollectionPage.sections(for: mode, members: gridItems) { return sections }
            return gridItems.isEmpty ? [] : [.grid(items: mapGridSlots(gridItems), title: item.title)]
        }
        if case .playlists = mode {
            return gridItems.isEmpty ? [] : [.grid(items: mapGridSlots(gridItems))]
        }
        // Every server's favorites as Home's rows: Movies, then Shows, each by title.
        // A Recently Added-kind row, so tap, tile menu and captions are Home's.
        if case .favorites = mode {
            let items = gridItems.compactMap { $0 }
            func row(_ id: HomeSectionID, _ title: String, _ items: [MediaItem]) -> [HomeSectionData] {
                items.isEmpty ? [] : [.hub(id: id, title: title, items: items, isContinueWatching: false,
                                           hubKey: nil, hubIdentifier: nil)]
            }
            return row(.favoriteMovies, String(localized: "Movies"), items.filter { $0.kind == .movie })
                + row(.favoriteShows, String(localized: "Shows"), items.filter { $0.kind != .movie })
        }
        // Title, Play and Shuffle ride the header cell; `topSectionIndex` keeps Menu dismissing.
        if case .playlist(let playlist) = mode {
            return gridItems.isEmpty ? [] : [.sortHeader(title: playlist.title), .grid(items: mapGridSlots(gridItems))]
        }
        if case .search = mode {
            // Remedia: what Seerr can ask for, after what the server has.
            return RemediaDescribedRows.sections(
                RemediaSearch.sections(computeSearchSections(), with: remediaSearch, for: lastSubmittedQuery,
                                       failed: searchError != nil),
                with: remediaDescribed)
        }

        var sections: [HomeSectionData] = []

        // Hero (when enabled): the servers' trending titles, or their newest
        // additions when too few match.
        let servers = ServerDataStore.shared
        if showHomeHero {
            let items = homeMediaHeroItems()
            if !items.isEmpty { sections.append(.hero(items: items)) }
        }

        // Each server's Continue Watching and per-library Recently Added rows (`homeRail`).
        // With more than one server, Continue Watching is one merged row under one id.
        // The order is the user's from Settings > Home > Rows (`HomeRowOrder`).
        let labelsServers = servers.labelsServers
        let rail = HomeRowOrder.arrange(
            Self.homeRail(otherServers: servers.visibleHomeRows,
                          personal: PersonalHomeRows.shared.homeRows, libraryOrder: Self.sidebarLibraryOrder(),
                          kindOf: { MediaProviderRegistry.shared.kind(of: $0) }),
            key: { HomeRowOrder.key(for: $0.row) })
        var cwOthers: [MediaItemRef: [MediaItem]] = [:]
        var mergedContinueWatching: HomeSectionData?
        if labelsServers {
            let cards = ContinueWatchingRow.shared.cards(rail.filter(\.row.isContinueWatching).map(\.row.items),
                                                         identity: { $0.identity ?? [] }, showKey: \.showKey,
                                                         watched: \.userState.lastViewedAt)
            for card in cards where !card.others.isEmpty { cwOthers[card.item.ref] = card.others }
            if !cards.isEmpty {
                mergedContinueWatching = .hub(id: Self.mergedContinueWatchingID, title: String(localized: "Continue Watching"),
                                              items: RemediaContinueWatching.listed(cards.map(\.item)),
                                              isContinueWatching: true, hubKey: nil,
                                              hubIdentifier: Self.mergedContinueWatchingID.raw)
            }
        }
        for (hub, kind) in rail {
            // The merged row takes the place of the first server's.
            if labelsServers, hub.isContinueWatching {
                if let row = mergedContinueWatching { sections.append(row) }
                mergedContinueWatching = nil
                continue
            }
            let id = HomeSectionID(raw: hub.id)
            var items = hub.items
            if hub.isContinueWatching {
                // One title in two of this server's libraries is one card.
                let cards = ContinueWatchingMerge.merge([items], keys: { $0.identity ?? [] }, watched: \.userState.lastViewedAt)
                for card in cards where !card.others.isEmpty { cwOthers[card.item.ref] = card.others }
                items = RemediaContinueWatching.listed(cards.map(\.item))
            }
            var section = HomeSectionData.hub(
                id: id,
                title: hub.title,
                items: items,
                isContinueWatching: hub.isContinueWatching,
                hubKey: hub.hubKey,
                hubIdentifier: hub.hubIdentifier,
                totalSize: hub.totalSize
            )
            section.sourceBadge = labelsServers
                ? Self.serverName(providerID: hub.items.first?.ref.providerID, kind: kind) : nil
            sections.append(section)
        }
        mergedCWOthers = cwOthers

        // The hero reads every row, hidden ones included, so Settings > Home >
        // Rows never changes it.
        let heroRail = Self.homeRail(
            otherServers: servers.homeRowsInSidebarOrder, libraryOrder: Self.sidebarLibraryOrder(),
            kindOf: { MediaProviderRegistry.shared.kind(of: $0) })
        listHeroItems = RemediaSeasonRow.besideHomesSection(heroItemsForList(from: sections, rail: heroRail))   // Remedia: nor a top picture made of his lists
        if heroShowsList {
            sections.removeAll { $0.kind == .hero }
            sections.insert(.hero(items: listHeroItems), at: 0)
        }

        return RemediaNetworkRow.onHome(sections)   // Remedia: the holiday's section under Continue Watching, and the Networks row, Home's last
    }

    /// Home's rows with several servers, never merged: each server's Continue
    /// Watching side by side at the top, then the library rows. Each server's
    /// rows keep their own order (its sidebar library order).
    /// `libraryOrder` (keys in sidebar order) moves each library's rows to its
    /// library's place, across servers. A row without a library key stays with
    /// the row before it.
    /// Each row is tagged with its server's kind (`kindOf` takes a provider
    /// id; Home passes the registry's).
    /// `personal` (`PersonalHomeRows`): a favorites row follows its library's
    /// rows, and is dropped with a library the sidebar hides; pinned playlists
    /// come after every library row.
    static func homeRail(otherServers: CachedHomeRail, personal: CachedHomeRail = [],
                         libraryOrder: [String] = [],
                         kindOf: (String) -> MediaProviderKind? = { MediaProviderKind(providerID: $0) })
        -> [(row: CachedHomeHub, kind: MediaProviderKind)] {
        func tagOther(_ rows: [CachedHomeHub]) -> [(row: CachedHomeHub, kind: MediaProviderKind)] {
            rows.map { (row: $0, kind: kindOf($0.providerID) ?? .jellyfin) }
        }
        // A favorites or playlist row's id carries no provider prefix; its items name the server.
        func tagByItems(_ rows: [CachedHomeHub]) -> [(row: CachedHomeHub, kind: MediaProviderKind)] {
            rows.map { (row: $0, kind: $0.items.first.flatMap { kindOf($0.ref.providerID) } ?? .jellyfin) }
        }
        let favorites = personal.filter { row in
            row.libraryKey.map { libraryOrder.isEmpty || libraryOrder.contains($0) } ?? false
        }
        var libraryRows = tagOther(otherServers.filter { !$0.isContinueWatching })
            + tagByItems(favorites)
        if !libraryOrder.isEmpty {
            let rank = Dictionary(libraryOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            var last = -1
            let ranked = libraryRows.map { entry -> (entry: (row: CachedHomeHub, kind: MediaProviderKind), rank: Int) in
                last = entry.row.libraryKey.flatMap { rank[$0] } ?? last
                return (entry, last)
            }
            libraryRows = ranked.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }
                .map(\.element.entry)
        }
        return tagOther(otherServers.filter(\.isContinueWatching))
            + libraryRows
            + tagByItems(personal.filter { $0.libraryKey == nil })
    }

    /// Every visible library's key in the sidebar's order across servers.
    static func sidebarLibraryOrder() -> [String] {
        LibrarySettingsManager.shared.arrange(ServerDataStore.shared.visibleLibraries.map(\.settingsKey)) { $0 }
    }

    /// The badge naming an item's server, shown only while more than one is
    /// signed in.
    static func sourceBadge(for ref: MediaItemRef, labelsServers: Bool) -> String? {
        guard labelsServers else { return nil }
        return serverName(providerID: ref.providerID, kind: MediaProviderRegistry.shared.kind(of: ref.providerID) ?? .jellyfin)
    }

    /// The server's own name ("Angel", "Home Server"), falling back to the
    /// backend's name when the provider is no longer registered.
    static func serverName(providerID: String?, kind: MediaProviderKind) -> String {
        let registry = MediaProviderRegistry.shared
        // An id the registry no longer holds names the kind. Without an id, a
        // kind with exactly one registered server names it.
        let ofKind = registry.enabledProviders().filter { $0.kind == kind }
        let provider = providerID.flatMap(registry.provider(for:))
            ?? (providerID == nil && ofKind.count == 1 ? ofKind.first : nil)
        guard let provider else { return kind.displayName }
        // Two servers with one name also say their type.
        let twins = registry.enabledProviders().filter { $0.displayName == provider.displayName }.count
        return twins > 1 ? "\(provider.displayName) (\(provider.kind.displayName))" : provider.displayName
    }

    /// A library's hero: the newest additions with a backdrop, up to ten.
    static func heroItems(from rows: CachedHomeRail) -> [MediaItem] {
        Array(rows.filter { !$0.isContinueWatching }
            .flatMap(\.items)
            .filter(isHeroCandidate)
            .prefix(10))
    }

    /// A title the hero can show from a Recently Added row: one with a
    /// backdrop, and never an album (a music library's row has those too).
    static func isHeroCandidate(_ item: MediaItem) -> Bool {
        item.isMusic != true && (item.grandparentArtwork?.backdrop ?? item.artwork.backdrop) != nil
    }

    /// Home's hero: the servers' trending titles, one library at a time, when
    /// enough have a backdrop; their newest additions otherwise.
    static func heroItems(trending: [[MediaItem]], rows: CachedHomeRail) -> [MediaItem] {
        let picks = Array(roundRobin(trending)
            .filter { ($0.grandparentArtwork?.backdrop ?? $0.artwork.backdrop) != nil }
            .prefix(10))
        return picks.count >= heroTMDBMinMatches ? picks : heroItems(from: rows)
    }

    /// Home's hero: the servers' trending titles or newest additions.
    private func homeMediaHeroItems() -> [MediaItem] {
        let store = ServerDataStore.shared
        // Every row, hidden ones included: Settings > Home > Rows never changes the hero.
        // Remedia: and no title the holiday's section on Home features (RemediaSeasonRow.besideHomesSection).
        return RemediaSeasonRow.besideHomesSection(Self.heroItems(trending: store.visibleTrending, rows: store.homeRowsInSidebarOrder))
    }

    /// Library-mode section assembly: hero (from the library's own rows) +
    /// one row per library row, in the server's order: its Continue Watching,
    /// Recently Added, and so on.
    private func computeLibrarySections(libraryKey key: String, libraryTitle: String) -> [HomeSectionData] {
        var sections: [HomeSectionData] = []

        if showHomeHero, !providerHeroItems.isEmpty {
            sections.append(.hero(items: providerHeroItems))
        }

        // The Recent Rows gate applies here at render time.
        let showRecentRows = (UserDefaults.standard.object(forKey: "showLibraryRecentRows") as? Bool) ?? true

        let firstHubRow = sections.count
        var hubRowKinds: [(isContinueWatching: Bool, isRecent: Bool)] = []
        for hub in providerLibraryRows {
            if !showRecentRows, Self.isRecentRow(hub) { continue }
            // Remedia: a movie or show library's hero is made of its Recently Added row, and a network's of its newest titles, so the row is left out under it.
            if let providerLibrary, Self.isRecentRow(hub), !RemediaLibraryRows.listsRecentlyAdded(
                in: providerLibrary, underAHero: showHomeHero && !providerHeroItems.isEmpty) { continue }
            if hub.isContinueWatching, let providerLibrary, !RemediaLibraryRows.listsContinueWatching(in: providerLibrary) { continue }   // Remedia: a movie or show library's own Continue Watching row is off unless switched on
            hubRowKinds.append((isContinueWatching: hub.isContinueWatching, isRecent: Self.isRecentRow(hub)))
            let id = HomeSectionID(raw: hub.id)
            var items = hub.items
            // Remedia: a library's Continue Watching row lists the fifteen watched last, a show once.
            if hub.isContinueWatching, providerLibrary != nil {
                items = RemediaContinueWatching.listed(items, limit: RemediaContinueWatching.libraryLimit)
            }
            sections.append(.hub(
                id: id,
                title: hub.title,
                items: items,
                isContinueWatching: hub.isContinueWatching,
                hubKey: hub.hubKey,
                hubIdentifier: hub.hubIdentifier,
                totalSize: hub.totalSize
            ))
        }

        // Collections: placed after the gates, so it follows whatever CW and
        // recent rows survive. It arrives with refreshThisLibraryHubs.
        if !libraryCollections.isEmpty, providerLibrary.map({ RemediaLibraryRows.listsCollectionsRow(in: $0) }) ?? true {   // Remedia: a movie library's Collections row can be switched off
            sections.insert(.hub(
                id: .libraryCollections,
                title: String(localized: "Collections"),
                items: libraryCollections,
                isContinueWatching: false,
                hubKey: nil,
                hubIdentifier: nil,
                totalSize: libraryCollections.count
            ), at: firstHubRow + Self.collectionsRowInsertionIndex(rows: hubRowKinds))
        }

        // Remedia: Recently Searched is the first row of the Search tab at rest, right under its top picture. No row with nothing searched.
        if RemediaDiscoverPage.isDiscover(providerLibrary), !recentSearchItems.isEmpty { sections.insert(.searchPrompt(), at: firstHubRow) }
        if RemediaDiscoverPage.isDiscover(providerLibrary) { return RemediaNetworkRow.appended(to: sections) }   // Remedia: Discover is rows, Networks and Studios last, and no list
        if RemediaLibraryCollections.isCollections(providerLibrary) { return sections + [.grid(items: mapGridSlots(gridItems))] }   // Remedia: a library's collections are their posters alone, with no header of buttons

        // Below the hub rows: the sort header (library title + count + sort
        // button) and the whole-library poster grid. Always present so the
        // header renders while the grid's first page is still in flight (an
        // empty grid section lays out at zero height). gridItems arrives
        // mapped; unloaded slots become placeholders for the cell.
        if RemediaRowsPage.isOpenedFromATile(providerLibrary), case .loading = pageZero, gridSectionIndex == nil { return sections }   // Remedia: a network's page or a genre's ends after its rows until its list has landed once. A list that is on the page stays on it: a sort empties it to load it again
        sections.append(.sortHeader(title: libraryTitle))
        // Remedia: a list held for its filter's new one stays drawn, whoever draws the page meanwhile: the page's
        // own list is empty then. Not once the list is the collections: their posters never take a held title's place.
        sections.append(.grid(items: (gridShowsCollections ? nil : remediaFilterGlide.heldItems) ?? mapGridSlots(gridItems)))
        // Remedia: while the list is the library's collections, the row of the same collections is left out over it.
        if gridShowsCollections { sections.removeAll { $0.id == .libraryCollections } }

        return sections
    }

    /// A "recent" library row: Recently Added, Recently Released, Newest
    /// Releases. Gated by the "Recent Rows" setting. Titles are translated, so
    /// identifiers decide; titles only catch a hub whose identifier is unknown.
    nonisolated static func isRecentRow(_ hub: CachedHomeHub) -> Bool {
        RemediaLibraryRows.isRecent(identifier: hub.hubIdentifier, title: hub.title)
    }

    /// Where the Collections row goes among a library's hub rows: right after
    /// the LAST Continue Watching or recent row, else first. Keyed on the
    /// last essential row so a genre or promoted-collection hub that an
    /// admin moved above them cannot pull Collections up with it.
    nonisolated static func collectionsRowInsertionIndex(rows: [(isContinueWatching: Bool, isRecent: Bool)]) -> Int {
        RemediaLibraryRows.collectionsRowIndex(rows: rows)
    }

    /// Grid slots → cell items, position for position. An unloaded slot
    /// becomes `MediaItem.gridPlaceholder`.
    private func mapGridSlots(_ slots: [MediaItem?]) -> [MediaItem] {
        slots.map { $0 ?? .gridPlaceholder }
    }

    // MARK: - Hero

    private static let heroTMDBMinMatches = 3

    /// Re-vend the single hero cell after its items change. Needed because the
    /// hero item identifier is constant across snapshots (see `applySnapshot`).
    private func reconfigureHeroCell() {
        var snap = dataSource.snapshot()
        let hero = HomeItemID(sectionID: .hero, itemID: "hero-overlay")
        // The slot may hold only the loading placeholder, and reconfiguring
        // an id the snapshot lacks raises.
        guard snap.indexOfItem(hero) != nil else { return }
        snap.reconfigureItems([hero])
        dataSource.apply(snap, animatingDifferences: false)
    }

    // MARK: - Direct play

    /// Every Home, library and search play routes here: the item plays through
    /// its own provider, behind the resume prompt.
    private func playItem(_ item: MediaItem, fromBeginning: Bool = false, sourceID: String? = nil) {
        let offsetSec = item.userState.viewOffset
        if promptResumeOrRestart, !fromBeginning, item.isInProgress, offsetSec > 0 {
            presentResumeChoice(forMediaItem: item, offsetSec: offsetSec, sourceID: sourceID)
        } else {
            resolveAndPlay(item, fromBeginning: fromBeginning, sourceID: sourceID)
        }
    }

    /// Resume-or-restart prompt for an item in progress.
    private func presentResumeChoice(forMediaItem item: MediaItem, offsetSec: TimeInterval, sourceID: String? = nil,
                                     onChoice: ((_ fromBeginning: Bool) -> Void)? = nil) {
        let play = onChoice ?? { [weak self] in self?.resolveAndPlay(item, fromBeginning: $0, sourceID: sourceID) }
        let offsetMs = Int(offsetSec * 1000)
        let alert = UIAlertController(
            title: String(localized: "Resume Playback?"),
            message: nil,
            preferredStyle: .actionSheet
        )
        alert.addAction(UIAlertAction(title: String(localized: "Resume from \(TitleMetadata.formatResumeTime(offsetMs))"), style: .default) { _ in
            play(false)
        })
        alert.addAction(UIAlertAction(title: String(localized: "Start from Beginning"), style: .default) { _ in
            play(true)
        })
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        present(alert, animated: true)
    }

    /// Play an item, bypassing the resume prompt (the caller already made the
    /// resume/restart choice).
    private func resolveAndPlay(_ item: MediaItem, fromBeginning: Bool, sourceID: String? = nil) {
        ProviderPlayer.play(item, fromBeginning: fromBeginning, sourceID: sourceID, from: self, onDismiss: nil)
    }

    // MARK: - Selection / navigation

    /// Tile-tap router. Continue Watching tiles play directly; other tiles
    /// open the preview carousel. Hero buttons route through their own callbacks.
    private func handleTap(at indexPath: IndexPath) {
        guard indexPath.section < sectionsSnapshot.count else { return }
        let section = sectionsSnapshot[indexPath.section]

        // Ignore taps on the skeleton placeholder.
        if let itemID = dataSource.itemIdentifier(for: indexPath),
           itemID.itemID == HomeItemID.skeletonSentinel {
            return
        }

        switch section.kind {
        case .hero:
            return  // the hero overlay handles its own input
        case .sortHeader:
            return  // the embedded buttons open their own menus
        case .searchPrompt, .searchState:
            return  // recents pills / Try Again are FocusableActionButtons
        case .continueWatching, .recentlyAdded, .searchGrid, .searchPeople:
            return  // shelf rows route taps through their own delegate (handleShelfTap)
        case .grid:
            guard let item = section.items[safe: indexPath.item], !item.isGridPlaceholder else { return }
            presentPreview(forSection: section, indexPath: indexPath)
        }
    }


    /// Detail for a MediaItem (tile-menu "More Info", "Go to"): the season page, the episode page,
    /// the standalone expanded detail for everything else.
    private func selectMediaItem(_ item: MediaItem) {
        if item.kind == .season {
            present(SeasonDetailViewController(season: item), animated: true)
        } else if item.kind == .episode {
            let page = MediaItemDetailPageViewController(
                item: item,
                seriesTitle: nil,
                onPlay: { [weak self] target, sourceID in self?.playResolvingEpisode(target, sourceID: sourceID) })
            present(page, animated: true)
        } else {
            presentStandaloneExpandedDetail(item)
        }
    }

    /// Search's People row: the person's page; a title on it opens that title's detail.
    private func presentPersonPage(_ person: MediaPerson) {
        let page = PersonDetailViewController(person: person)
        page.onSelectItem = { [weak self] item in self?.presentStandaloneExpandedDetail(item) }
        var top: UIViewController = self
        while let presented = top.presentedViewController { top = presented }
        top.present(page, animated: true)
    }

    /// Standalone expanded detail (mirror of PreviewCarouselViewController's
    /// presentStandaloneDetail, hoisted for the hero Info buttons).
    private func presentStandaloneExpandedDetail(_ item: MediaItem) {
        let detail = PreviewCarouselViewController(
            items: [item],
            selectedIndex: 0,
            sourceFrame: .zero,
            sourceTarget: nil,
            standaloneDetail: true,
            onDismiss: { _ in })
        var top: UIViewController = self
        while let presented = top.presentedViewController { top = presented }
        top.present(detail, animated: true)
    }

    /// A music tile outside Search (Home's Recently Added in Music): an album, which its
    /// Recently Added row lists. False for any other tile.
    private func withMusicItem(for item: MediaItem,
                               _ then: @escaping @MainActor (MusicItem) async -> Void) -> Bool {
        guard item.isMusic == true, let provider = MusicProviderRegistry.shared.provider(for: item.ref) else {
            return false
        }
        Task { [weak self] in
            do {
                await then(.album(try await provider.albumDetail(for: item.ref).album))
            } catch {
                MusicPresenter.reportFailure(error, from: self)
            }
        }
        return true
    }

    /// Select on a music tile, routed as Search routes it.
    private func openMusicIfNeeded(_ item: MediaItem) -> Bool {
        withMusicItem(for: item) { [weak self] music in
            switch music {
            case .album(let album): MusicPresenter.showAlbum(album, from: self)
            case .artist(let artist): MusicPresenter.showArtist(artist, from: self)
            case .track(let track): MusicQueue.shared.playNow(track: track)
            }
        }
    }

    /// Long press on a music tile: the Music library's menu, not the video one.
    private func presentMusicTileMenuIfNeeded(for item: MediaItem) -> Bool {
        let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem
        let tileFrame = focusedTileFrame()
        return withMusicItem(for: item) { [weak self] music in
            await MusicMenus.loadPlaylists()
            // The fetches took a moment: no menu for a tile focus has already left.
            guard let self, UIFocusSystem.focusSystem(for: view)?.focusedItem === focused else { return }
            let navigate: (MusicNavigationRequest) -> Void = { [weak self] in MusicPresenter.show($0, from: self) }
            let rows = switch music {
            case .album(let album): MusicMenus.album(album, navigate: navigate)
            case .artist(let artist): MusicMenus.artist(artist)
            case .track(let track): MusicMenus.track(track, screen: .songs, navigate: navigate)
            }
            MusicMenus.presentPopup(rows, from: self, sourceFrame: tileFrame)
        }
    }

    // MARK: - Preview presentation

    /// Opens a collection tile on its own page; false for anything else. Walks the whole modal stack, so
    /// page, member, collection tile unwinds to the existing page instead of stacking a second.
    @discardableResult
    static func openCollectionIfNeeded(_ item: MediaItem,
                                       from presenter: UIViewController,
                                       onDismiss: (() -> Void)? = nil) -> Bool {
        guard item.kind == .collection else { return false }
        return openDrillIn(item, mode: .collection(item), from: presenter, onDismiss: onDismiss)
    }

    /// `openCollectionIfNeeded` for a playlist tile.
    @discardableResult
    static func openPlaylistIfNeeded(_ item: MediaItem,
                                     from presenter: UIViewController,
                                     onDismiss: (() -> Void)? = nil) -> Bool {
        guard item.kind == .playlist else { return false }
        return openDrillIn(item, mode: .playlist(item), from: presenter, onDismiss: onDismiss)
    }

    /// The playlists grid's own copy of a tile's list, which knows `isSmart`.
    private func listedPlaylist(for item: MediaItem) -> MediaPlaylist? {
        loadedPlaylists.first { $0.item.ref == item.ref }
    }

    private static func openDrillIn(_ item: MediaItem, mode: HomeMode,
                                    from presenter: UIViewController,
                                    onDismiss: (() -> Void)?) -> Bool {
        var top = presenter
        while let presented = top.presentedViewController { top = presented }
        var node: UIViewController? = top
        while let vc = node {
            if let page = vc as? HomeViewController, let open = page.drillInItem,
               open.kind == item.kind, open.ref.itemID == item.ref.itemID {
                // dismiss on a presenter unwinds what it presented. On a page
                // that is already on top it would dismiss the page itself.
                if page.presentedViewController != nil { page.dismiss(animated: true) }
                return true
            }
            node = vc.presentingViewController
        }
        let page = HomeViewController(mode: mode)
        page.onDismiss = onDismiss
        top.present(page, animated: true)
        return true
    }

    /// Plays `entries` in list order from `index`, or shuffled. Play from the top
    /// offers the list's continue point first, in the Resume Playback popup's look.
    func startPlaylist(_ entries: [PlaylistEntry], at index: Int, shuffled: Bool, title: String? = nil) {
        if shuffled {
            if let queue = PlayQueue.shuffled(entries) { playQueue(queue) }
            return
        }
        // Remedia: a collection's Play has named the film it starts, and is asked nothing about another (RemediaCollectionQueue).
        guard index == 0, !RemediaCollectionQueue.isAPages(entries), let resume = PlayQueue.continuePoint(in: entries), resume > 0 else {
            if let queue = PlayQueue(entries: entries, startingAt: index) { playQueue(queue) }
            return
        }
        var title = title
        if title == nil, case .playlist(let playlist) = mode { title = playlist.title }
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
        for (label, start) in [(String(localized: "Continue with \u{201C}\(entries[resume].item.title)\u{201D}"), resume),
                               (String(localized: "Play from Beginning"), 0)] {
            alert.addAction(UIAlertAction(title: label, style: .default) { [weak self] _ in
                if let queue = PlayQueue(entries: entries, startingAt: start) { self?.playQueue(queue) }
            })
        }
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        present(alert, animated: true)
    }

    /// Starts a playlist on its current entry, behind that entry's own resume prompt.
    private func playQueue(_ queue: PlayQueue<PlaylistEntry>) {
        let item = queue.current.item
        let play: (Bool) -> Void = { [weak self] fromBeginning in
            guard let self else { return }
            ProviderPlayer.play(item, fromBeginning: fromBeginning, playQueue: queue, from: self, onDismiss: nil)
        }
        let offsetSec = item.userState.viewOffset
        guard promptResumeOrRestart, item.isInProgress, offsetSec > 0 else { return play(false) }
        presentResumeChoice(forMediaItem: item, offsetSec: offsetSec, onChoice: play)
    }

    private func presentPreview(forSection section: HomeSectionData, indexPath: IndexPath) {
        guard indexPath.item < section.items.count else { return }
        // Grid taps, every shelf row (handleShelfTap) and search
        // (handleSearchTap) all come through here. A collection never opens
        // the carousel, whose Play would hand the collection's key to the player.
        if Self.openCollectionIfNeeded(section.items[indexPath.item], from: self)
            || Self.openPlaylistIfNeeded(section.items[indexPath.item], from: self) {
            return
        }
        // Nor does music: the carousel is a video surface.
        if openMusicIfNeeded(section.items[indexPath.item]) { return }
        // The library grid is sparse (unloaded slots are placeholders), so the
        // carousel gets only what has loaded, with the tapped slot remapped to
        // its index in that list. Every other section maps 1:1 and keeps its
        // nil index map, which the shelf entry morph reads as "all tiles".
        let allIDs = sourceItemIDs(for: section)
        // A Titles grid can hold collection tiles (the library's Collections setting); paging onto one
        // in the carousel would offer to play it.
        let loaded = section.items.indices.filter {
            !section.items[$0].isGridPlaceholder && section.items[$0].kind != .collection
        }
        guard let selected = loaded.firstIndex(of: indexPath.item) else { return }

        presentPreviewOverlay(
            items: loaded.map { section.items[$0] },
            selectedIndex: selected,
            sourceRowID: section.id.raw,
            sourceItemID: allIDs[indexPath.item],
            sourceIndexPath: indexPath,
            sourceIndexMap: section.kind == .grid ? [indexPath.item: selected] : nil,
            sourceItemIDs: loaded.map { allIDs[$0] }
        )
    }

    private func presentPreviewOverlay(
        items: [MediaItem],
        selectedIndex: Int,
        sourceRowID: String,
        sourceItemID: String,
        sourceIndexPath: IndexPath,
        sourceIndexMap: [Int: Int]? = nil,
        sourceItemIDs: [String]? = nil
    ) {
        // Skip Preview: open the carousel's own expanded detail directly. An
        // episode keeps its hero and Play, with the show's seasons below.
        if SettingsStore.bool("skipPreviewCarousel", default: false) {
            guard items.indices.contains(selectedIndex) else { return }
            let item = items[selectedIndex]
            if item.kind == .season { selectMediaItem(item) } else { presentStandaloneExpandedDetail(item) }
            return
        }
        // Capture the source cell's frame in window coordinates so the
        // entry-morph has something to interpolate from.
        var sourceFrames: [PreviewSourceTarget: CGRect] = [:]
        let sourceTarget = PreviewSourceTarget(rowID: sourceRowID, itemID: sourceItemID)
        if let inWindow = tileFrameInWindow(at: sourceIndexPath) {
            sourceFrames[sourceTarget] = inWindow
        }
        let entrySnapshots = previewEntrySnapshots(
            at: sourceIndexPath,
            itemIndexMap: sourceIndexMap
        )

        suppressPreviewPresentationFocusMemory()
        let carouselVC = PreviewCarouselViewController(
            items: items,
            selectedIndex: selectedIndex,
            sourceFrame: sourceFrames[sourceTarget] ?? .zero,
            sourceTarget: sourceTarget,
            entrySnapshots: entrySnapshots,
            sourceItemIDs: sourceItemIDs,
            onPrepareDismiss: { [weak self] sourceTarget in
                self?.preparePreviewRestoreForPendingDismiss(sourceTarget)
            },
            onDismiss: { [weak self] sourceTarget in
                self?.showPreviewTiles()
                if let sourceTarget {
                    self?.pendingPreviewRestore = sourceTarget
                }
                self?.applyPendingPreviewRestoreIfNeeded()
            }
        )
        // Remedia: torn down from outside (a link, a switch of profile, the related map's Home button) a title's page runs no close of its
        // own, and nothing turned the list's memory of its last tile back on. A close of its own has its restore pending here, and ends it itself.
        carouselVC.onTeardown = { [weak self] in self?.showPreviewTiles(); if self?.pendingPreviewRestore == nil { self?.finishPendingPreviewRestore() } }
        // The row's tiles as they are now, for the exit after paging: shown
        // for the capture, hidden again under the still-opaque carousel.
        carouselVC.freshEntrySnapshots = { [weak self] target in
            guard let self, let path = target.flatMap(self.indexPath(for:)) else { return [] }
            // The row may have changed under the carousel: pair tiles to cards by ID.
            var indexMap = sourceIndexMap
            if let sourceItemIDs {
                let cardIndex = Dictionary(
                    sourceItemIDs.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
                indexMap = [:]
                for (row, id) in self.sourceItemIDs(for: self.sectionsSnapshot[path.section]).enumerated() {
                    indexMap?[row] = cardIndex[id]
                }
            }
            let hiddenRow = self.previewHiddenRowID
            self.showPreviewTiles()
            let fresh = self.previewEntrySnapshots(
                at: path, itemIndexMap: indexMap, afterScreenUpdates: true)
            self.previewHiddenRowID = hiddenRow
            self.applyPreviewTileHiding()
            return fresh
        }
        var topVC: UIViewController = self
        while let presented = topVC.presentedViewController { topVC = presented }
        // animated: false — the carousel's spring morph IS the
        // transition. Modal transitions would compose on top.
        topVC.present(carouselVC, animated: false) { [weak self, weak carouselVC] in
            self?.resetVisibleFocusAppearance(except: nil)
            // The flying cards are on screen now and stand in for the tiles.
            guard let self, carouselVC?.presentingViewController != nil, !entrySnapshots.isEmpty else { return }
            self.previewHiddenRowID = sourceRowID
            self.applyPreviewTileHiding()
        }
    }

    // MARK: - Tiles hidden under the preview carousel

    /// Row whose tiles are hidden while the carousel flies them (nil: none).
    private var previewHiddenRowID: String?

    /// Apply `previewHiddenRowID` to the realized shelf rows.
    private func applyPreviewTileHiding() {
        for case let row as ShelfRowCell in collectionView.visibleCells {
            let section = collectionView.indexPath(for: row)?.section ?? -1
            row.tilesHiddenForPreview = previewHiddenRowID != nil
                && sectionsSnapshot.indices.contains(section)
                && sectionsSnapshot[section].id.raw == previewHiddenRowID
        }
    }

    private func showPreviewTiles() {
        previewHiddenRowID = nil
        applyPreviewTileHiding()
    }

    // MARK: - Focus restoration after preview dismiss

    private func suppressPreviewPresentationFocusMemory() {
        if collectionView.remembersLastFocusedIndexPath {
            shouldRestoreCollectionFocusMemoryAfterPreview = true
            collectionView.remembersLastFocusedIndexPath = false
        }
    }

    private func preparePreviewRestoreForPendingDismiss(_ target: PreviewSourceTarget?) {
        guard let target else { return }
        pendingPreviewRestore = target
        if collectionView.remembersLastFocusedIndexPath {
            shouldRestoreCollectionFocusMemoryAfterPreview = true
            collectionView.remembersLastFocusedIndexPath = false
        }
        _ = preparePreviewRestoreLayout(for: target, routeFocus: false)
        // The restore scroll may have realized the row afresh.
        applyPreviewTileHiding()
        resetVisibleFocusAppearance(except: target)
    }

    private func applyPendingPreviewRestoreIfNeeded() {
        guard let target = pendingPreviewRestore else { return }
        guard preparePreviewRestoreLayout(for: target, routeFocus: true) else {
            finishPendingPreviewRestore()
            return
        }
        // Defer to next runloop so the preview-dismiss layout pass finishes
        // before we ask the focus engine to update.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard self.pendingPreviewRestore == target else { return }
            // Let the dismissal's own focus restore finish first: a request
            // made while it is pending loses to the tile the carousel opened from.
            self.updateFocusIfNeeded()
            guard self.preparePreviewRestoreLayout(for: target, routeFocus: true) else {
                self.finishPendingPreviewRestore()
                return
            }
            self.resetVisibleFocusAppearance(except: target)
            self.setNeedsFocusUpdate()
            self.updateFocusIfNeeded()
            self.finishPendingPreviewRestore()
        }
    }

    @discardableResult
    private func preparePreviewRestoreLayout(for target: PreviewSourceTarget, routeFocus: Bool) -> Bool {
        guard let indexPath = indexPath(for: target) else { return false }
        UIView.performWithoutAnimation {
            if indexPath.section < sectionsSnapshot.count,
               isShelfKind(sectionsSnapshot[indexPath.section].kind) {
                // Shelf rows: the outer item is the full-width row; the tile
                // lives in the row's own collection view. Bring both layers on
                // screen before the modal disappears so focus does not flash
                // on the old source tile or visibly jump to the new one.
                // Rest the row where focus will hold it, or the focus move
                // that follows scrolls it again (row 1 rests under the hero).
                let rowPath = IndexPath(item: 0, section: indexPath.section)
                if let restY = restingOffsetY(forSection: indexPath.section) {
                    offsetLink?.invalidate()
                    offsetLink = nil
                    collectionView.contentOffset.y = restY
                } else {
                    collectionView.scrollToItem(at: rowPath, at: .centeredVertically, animated: false)
                }
                collectionView.layoutIfNeeded()
                if let row = collectionView.cellForItem(at: rowPath) as? ShelfRowCell {
                    if routeFocus {
                        row.prepareFocusRestore(on: indexPath.item)
                    } else {
                        row.prepareFocusRestoreLayout(on: indexPath.item)
                    }
                }
            } else {
                // Grids rest where focus will hold the cell (`scrollGridCellIntoView`), so the exit
                // flight lands on the tile focus ends on. Centring did not, near a short grid's edges.
                if let restY = gridRestingOffsetY(for: indexPath, from: collectionView.contentOffset.y) {
                    offsetLink?.invalidate()
                    offsetLink = nil
                    collectionView.contentOffset.y = restY
                }
                collectionView.layoutIfNeeded()
            }
        }
        return true
    }

    private func resetVisibleFocusAppearance(except target: PreviewSourceTarget?) {
        let targetIndexPath = target.flatMap(indexPath(for:))
        for cell in collectionView.visibleCells {
            if let row = cell as? ShelfRowCell {
                let rowIndexPath = collectionView.indexPath(for: row)
                let targetItem = rowIndexPath?.section == targetIndexPath?.section
                    ? targetIndexPath?.item
                    : nil
                row.resetVisibleFocusAppearance(except: targetItem)
            } else {
                let indexPath = collectionView.indexPath(for: cell)
                guard indexPath != targetIndexPath else { continue }
                ShelfRowCell.clearFocusAppearance(in: cell)
            }
        }
        scrollViewDidScroll(collectionView)   // Remedia: the clearing put the top picture's title, buttons and dots back from where the page's scroll had lifted them, and no scroll follows to lift them again
    }

    private func finishPendingPreviewRestore() {
        pendingPreviewRestore = nil
        if shouldRestoreCollectionFocusMemoryAfterPreview {
            shouldRestoreCollectionFocusMemoryAfterPreview = false
            collectionView.remembersLastFocusedIndexPath = true
        }
    }

    /// Window-space frame of a tile, resolving through shelf rows' inner
    /// collection views (the outer index path for shelves is logical:
    /// item = tile index within the row).
    private func tileFrameInWindow(at indexPath: IndexPath) -> CGRect? {
        guard indexPath.section < sectionsSnapshot.count else { return nil }
        if isShelfKind(sectionsSnapshot[indexPath.section].kind) {
            let rowPath = IndexPath(item: 0, section: indexPath.section)
            guard let row = collectionView.cellForItem(at: rowPath) as? ShelfRowCell else { return nil }
            return row.frameInWindow(forItem: indexPath.item)
        }
        guard let attrs = collectionView.layoutAttributesForItem(at: indexPath),
              let window = view.window else { return nil }
        return collectionView.convert(attrs.frame, to: window)
    }

    private func previewEntrySnapshots(
        at indexPath: IndexPath,
        itemIndexMap: [Int: Int]? = nil,
        afterScreenUpdates: Bool = false
    ) -> [PreviewEntrySnapshot] {
        guard indexPath.section < sectionsSnapshot.count else { return [] }
        if isShelfKind(sectionsSnapshot[indexPath.section].kind) {
            let rowPath = IndexPath(item: 0, section: indexPath.section)
            guard let row = collectionView.cellForItem(at: rowPath) as? ShelfRowCell else { return [] }
            return row.visibleEntrySnapshots(itemIndexMap: itemIndexMap, afterScreenUpdates: afterScreenUpdates)
        }
        guard let cell = collectionView.cellForItem(at: indexPath), let window = view.window else { return [] }
        let targetIndex: Int
        if let itemIndexMap {
            guard let mappedIndex = itemIndexMap[indexPath.item] else { return [] }
            targetIndex = mappedIndex
        } else {
            targetIndex = indexPath.item
        }
        return [PreviewEntrySnapshot.capture(
            cell, itemIndex: targetIndex, in: window, afterScreenUpdates: afterScreenUpdates)].compactMap { $0 }
    }

    private func sourceItemIDs(for section: HomeSectionData) -> [String] {
        let isPlaylistGrid = if case .playlist = mode { section.kind == .grid } else { false }
        return Self.sourceItemIDs(section.items, rowID: section.id.raw, positional: isPlaylistGrid)
    }

    /// Item ids, or the slot where an item has none. `positional` always uses the slot: a playlist
    /// can hold a title twice, and the preview must return focus to the copy it opened from.
    nonisolated static func sourceItemIDs(_ items: [MediaItem], rowID: String, positional: Bool) -> [String] {
        items.enumerated().map { index, item in
            positional || item.ref.itemID.isEmpty ? "\(rowID)-\(index)" : item.ref.itemID
        }
    }

    private func indexPath(for target: PreviewSourceTarget) -> IndexPath? {
        guard let sectionIndex = sectionsSnapshot.firstIndex(where: { $0.id.raw == target.rowID }) else { return nil }
        let section = sectionsSnapshot[sectionIndex]
        switch section.kind {
        case .hero, .sortHeader, .searchPrompt, .searchState, .searchPeople:
            return nil
        case .continueWatching, .recentlyAdded, .grid, .searchGrid:
            if let itemIndex = sourceItemIDs(for: section).firstIndex(of: target.itemID) {
                return IndexPath(item: itemIndex, section: sectionIndex)
            }
        }
        return nil
    }

    // MARK: - Scroll-on-focus

    /// Snap the collection view to the top so the hero overlay sits at the
    /// top of the screen and the Continue Watching peek shows below.
    private func scrollHeroIntoView() {
        let targetY = -collectionView.adjustedContentInset.top
        guard collectionView.contentOffset.y != targetY else { return }
        animateContentOffset(toY: targetY)
    }

    /// Scroll a row to where it rests while it holds focus.
    private func scrollSectionToRest(sectionIndex: Int) {
        guard let target = restingOffsetY(forSection: sectionIndex),
              abs(collectionView.contentOffset.y - target) > 1 else { return }
        animateContentOffset(toY: target)
    }

    /// The offset a focused row rests at. Focus moves and the preview-dismiss
    /// restore both use it, so a restored row never shifts once focus lands.
    ///
    /// The first row under the hero collapses the hero to a fixed band: a
    /// slice of the hero's bottom (metadata, action row, dots) stays on screen,
    /// so the hero rests at the SAME offset whether row 1 is Continue Watching
    /// or a poster row (centring it instead moved the hero ~84pt between them).
    /// Deeper rows centre, like the SwiftUI version's `scrollTo(anchor: .center)`.
    private func restingOffsetY(forSection sectionIndex: Int) -> CGFloat? {
        guard sectionsSnapshot.indices.contains(sectionIndex) else { return nil }
        // Remedia: a collection's first row rests with its header whole above it (RemediaCollectionPage).
        if RemediaCollectionPage.restsAtTop(sectionIndex, in: mode) { return -collectionView.adjustedContentInset.top }
        // Remedia: the holiday's section rests with its name at the top of the screen, and first under the keys with the page at its top (RemediaSeasonRow.restingY).
        if let rest = RemediaSeasonRow.restingY(forSection: sectionIndex, of: sectionsSnapshot, in: collectionView) { return rest }
        let target: CGFloat
        if let heroIndex = heroSectionIndex, sectionIndex == heroIndex + 1 {
            guard let heroAttrs = collectionView.layoutAttributesForItem(at: IndexPath(item: 0, section: heroIndex))
            else { return nil }
            // Ends the showcase transition here: backdrop floor at meetY, row title at ~390, as Apple's.
            target = heroAttrs.frame.minY + Self.heroBackdropFloor - HeroBackdropView.meetY
        } else {
            guard let attrs = collectionView.layoutAttributesForItem(at: IndexPath(item: 0, section: sectionIndex))
            else { return nil }
            // Search's top inset is its collapsed search chrome: centre in the space below it.
            let chrome: CGFloat = if case .search = mode { collectionView.adjustedContentInset.top } else { 0 }
            target = attrs.frame.midY - (collectionView.bounds.height + chrome) / 2
        }
        // Remedia: the room under a library's list counts (configureCollectionView). Without it a row rested at the
        // end of a page whose list was empty or on its way, and stayed there once the list was back.
        let maxOffset = max(0, collectionView.contentSize.height + collectionView.contentInset.bottom - collectionView.bounds.height)
        return max(-collectionView.adjustedContentInset.top, min(target, maxOffset))
    }

    /// Keep a grid cell's row on screen (library mode), scrolling only as far
    /// as the system's focus scroll would: the row stays 180 pt inside the
    /// edges. Measured from the in-flight target so rapid moves add up.
    private func scrollGridCellIntoView(at indexPath: IndexPath) {
        let from = offsetLink != nil ? offsetTargetY : collectionView.contentOffset.y
        guard let clamped = gridRestingOffsetY(for: indexPath, from: from),
              abs(from - clamped) > 1 else { return }
        animateContentOffset(toY: clamped)
    }

    /// The offset that keeps a grid cell's row on screen, starting from `from`.
    private func gridRestingOffsetY(for indexPath: IndexPath, from: CGFloat) -> CGFloat? {
        guard let attrs = collectionView.layoutAttributesForItem(at: indexPath) else { return nil }
        let target = FocusScrollMotion.minimalOffset(revealing: attrs.frame, from: from,
                                                     height: collectionView.bounds.height)
        let top = -collectionView.adjustedContentInset.top
        let maxOffset = max(top, collectionView.contentSize.height - collectionView.bounds.height)
        return max(top, min(target, maxOffset))
    }

    /// Section of the focused item, nil outside this page. Read from the focused view, because shelf
    /// tiles live in a nested collection and never resolve to an index path.
    var focusedSectionForHandoff: Int? {
        guard let focused = UIFocusSystem.focusSystem(for: collectionView)?.focusedItem as? UIView,
              focused.isDescendant(of: collectionView)
        else { return nil }
        return sectionIndex(forFocusedView: focused)
    }

    /// Scrolls a row fully into view and hands it focus; false if it cannot. The engine will not
    /// move to a row scrolled off the top, and two 492pt rows do not fit the 873pt Search viewport.
    func focusRow(_ target: Int) -> Bool {
        guard target >= 0, target < sectionsSnapshot.count else { return false }
        // Scroll NOT animated, and before the request: the cell has to exist and
        // be on screen at the moment the engine resolves preferred focus.
        if let attrs = collectionView.layoutAttributesForItem(at: IndexPath(item: 0, section: target)) {
            let insetTop = collectionView.adjustedContentInset.top
            let maxOffset = max(-insetTop, collectionView.contentSize.height - collectionView.bounds.height)
            let clamped = max(-insetTop, min(attrs.frame.minY - insetTop, maxOffset))
            if abs(collectionView.contentOffset.y - clamped) > 1 {
                offsetLink?.invalidate()
                offsetLink = nil
                collectionView.contentOffset.y = clamped
                collectionView.layoutIfNeeded()
            }
        }
        guard collectionView.cellForItem(at: IndexPath(item: 0, section: target)) != nil else { return false }
        pendingRowFocusSection = target
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        return true
    }

    /// Scrolls whatever is focused fully on screen. Driven from outside the focus delegate, since the
    /// outer `didUpdateFocusIn` does not reliably run for a tile inside a shelf row's nested collection.
    func revealFocusedRowIfNeeded() {
        guard let focused = UIFocusSystem.focusSystem(for: collectionView)?.focusedItem as? UIView,
              focused.isDescendant(of: collectionView)
        else { return }
        // On Search the top row means the page's top, matching where the keyboard hand-off puts it;
        // a minimal reveal leaves it ~180pt higher, under the search chrome. Deeper rows centre, as
        // on Home, so the row below always peeks; resting on the bottom edge read as the last row.
        if case .search = mode, let section = sectionIndex(forFocusedView: focused) {
            if section == 0 { animateToContentTop() } else { scrollSectionToRest(sectionIndex: section) }
            return
        }
        revealFocusedView(focused)
    }

    /// Minimal vertical scroll to bring a focused descendant fully on screen.
    ///
    /// Frame-based, not section-based: the caller is the path where the section
    /// index could not be resolved. Scrolls to the nearest edge rather than
    /// centring, so a row already mostly visible barely moves.
    private func revealFocusedView(_ view: UIView) {
        // `collectionView` bounds.origin IS the content offset, so converting
        // into it yields content coordinates directly.
        let frameInContent = view.convert(view.bounds, to: collectionView)
        let insetTop = collectionView.adjustedContentInset.top
        let offset = collectionView.contentOffset.y
        var target = offset
        if frameInContent.minY < offset + insetTop {
            target = frameInContent.minY - insetTop
        } else if frameInContent.maxY > offset + collectionView.bounds.height {
            target = frameInContent.maxY - collectionView.bounds.height
        }
        let top = -insetTop
        let maxOffset = max(top, collectionView.contentSize.height - collectionView.bounds.height)
        let clamped = max(top, min(target, maxOffset))
        guard abs(offset - clamped) > 1 else { return }
        animateContentOffset(toY: clamped)
    }

    // MARK: - Per-frame vertical scroll driver

    // `UIView.animate { setContentOffset }` only animates the PRESENTATION layer:
    // the model contentOffset jumps to the target immediately, so the collection
    // recycles cells based on the final offset and a row that lands off-screen has
    // its cells removed at once — it "pops" before finishing its slide-out (worse
    // here because the collection is clipsToBounds=false, so off-bounds cells are
    // visible). A CADisplayLink advancing the real offset per frame recycles cells
    // progressively, so rows scroll out smoothly.
    private var offsetLink: CADisplayLink?
    private var offsetTargetY: CGFloat = 0
    private var offsetVelocity: CGFloat = 0
    private var offsetLastTick: CFTimeInterval = 0
    private var offsetRemainder: CGFloat = 0   // Remedia: what the list rounded off the slide's last step (stepOffset)

    /// Follows `targetY` with the system's focus-scroll model. A scroll already
    /// in flight is retargeted and keeps its speed, so rapid moves never restart.
    private func animateContentOffset(toY targetY: CGFloat) {
        offsetTargetY = targetY
        guard offsetLink == nil else { return }
        offsetVelocity = 0
        offsetLastTick = CACurrentMediaTime()
        // Weak proxy target: CADisplayLink retains its target, and a discarded instance with a live link
        // would leak with its observers still firing. The proxy invalidates once the VC dies.
        let link = CADisplayLink(target: DisplayLinkProxy(self), selector: #selector(DisplayLinkProxy.tick(_:)))
        link.add(to: .main, forMode: .common)
        offsetLink = link
    }

    /// Weak trampoline between CADisplayLink (strong target) and the VC.
    private final class DisplayLinkProxy: NSObject {
        private weak var owner: HomeViewController?
        init(_ owner: HomeViewController) { self.owner = owner }
        @objc func tick(_ link: CADisplayLink) {
            guard let owner else { link.invalidate(); return }
            owner.stepOffset(link)
        }
        @objc func fastTick(_ link: CADisplayLink) {
            guard let owner else { link.invalidate(); return }
            owner.stepFastScroll(link)
        }
    }

    @objc fileprivate func stepOffset(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        // Remedia: the slide goes on from where it had got to, not from the offset the list kept of it. A list keeps
        // its offset to the screen's pixels, and near the goal a step is under half a pixel: read back, the page had
        // not moved, so it stayed up to 2.4 pt short on a 4K screen and this link never ended.
        let step = FocusScrollMotion.follow(from: collectionView.contentOffset.y + offsetRemainder, to: offsetTargetY,
                                            velocity: offsetVelocity, dt: now - offsetLastTick,
                                            viewport: collectionView.bounds.height)
        offsetLastTick = now
        offsetVelocity = step.velocity
        collectionView.contentOffset = CGPoint(x: 0, y: step.y)
        offsetRemainder = step.y - collectionView.contentOffset.y   // Remedia: the part of this step the list rounded away
        if step.done {
            link.invalidate()
            offsetLink = nil
        }
    }

    private func releaseHeldArrow(_ presses: Set<UIPress>) {
        guard let heldArrow, presses.contains(where: { $0.type == heldArrow }) else { return }
        self.heldArrow = nil
        RemediaLetterLens.arrow(held: false, beside: alphabetBar)   // Remedia: let go, the strip folds back
        guard isOnSystemIndexBar else { return }
        stopFastScroll()
        landFocusOnCenterTile()
    }

    private func startFastScroll() {
        guard fastScrollLink == nil, heldArrow != nil, entryMove?.isMoving != true else { return }
        offsetLink?.invalidate()
        offsetLink = nil
        fastScrollStart = CACurrentMediaTime()
        fastScrollLastTick = fastScrollStart
        let link = CADisplayLink(target: DisplayLinkProxy(self), selector: #selector(DisplayLinkProxy.fastTick(_:)))
        link.add(to: .main, forMode: .common)
        fastScrollLink = link
    }

    private func stopFastScroll() {
        fastScrollLink?.invalidate()
        fastScrollLink = nil
    }

    /// Ramps from a brisk row-a-time pace to about a screen every tenth of a
    /// second over ~2.5s of holding; clamps at either end of the content.
    @objc fileprivate func stepFastScroll(_ link: CADisplayLink) {
        guard let heldArrow else { stopFastScroll(); return }
        let now = CACurrentMediaTime()
        let dt = now - fastScrollLastTick
        fastScrollLastTick = now
        let velocity = min(9000.0, 1500.0 + 3000.0 * (now - fastScrollStart))
        let direction: CGFloat = heldArrow == .upArrow ? -1 : 1
        let insetTop = collectionView.adjustedContentInset.top
        let maxOffset = max(-insetTop, collectionView.contentSize.height - collectionView.bounds.height)
        let y = max(-insetTop, min(maxOffset, collectionView.contentOffset.y + direction * CGFloat(velocity * dt)))
        collectionView.contentOffset = CGPoint(x: 0, y: y)
        if y <= -insetTop || y >= maxOffset { stopFastScroll() }
    }

    /// Fast mode over: focus the grid tile nearest the screen centre.
    /// The visible grid tile nearest the viewport's centre.
    private func centerGridIndexPath() -> IndexPath? {
        guard let grid = gridSectionIndex else { return nil }
        collectionView.layoutIfNeeded()
        let centerY = collectionView.contentOffset.y + collectionView.bounds.height / 2
        return collectionView.indexPathsForVisibleItems
            .filter { $0.section == grid }
            .min { a, b in
                let ya = collectionView.layoutAttributesForItem(at: a)?.frame.midY ?? 0
                let yb = collectionView.layoutAttributesForItem(at: b)?.frame.midY ?? 0
                return abs(ya - centerY) < abs(yb - centerY)
            }
    }

    private func landFocusOnCenterTile() {
        stopFastScroll()
        // Move mode: the index bar hands focus back to the held tile, never the centre one.
        if let entryMove, entryMove.isMoving {
            isOnSystemIndexBar = false
            pendingGridFocusItem = entryMove.index
            focusPendingGridSlot()
            return
        }
        guard let nearest = centerGridIndexPath(), let cell = collectionView.cellForItem(at: nearest),
              let system = UIFocusSystem.focusSystem(for: collectionView) else { return }
        isOnSystemIndexBar = false
        system.requestFocusUpdate(to: cell)
        system.updateFocusIfNeeded()
    }

    // MARK: - UIFocusEnvironment override

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        // Remedia: a fast scroll under a title sort lands on the letters (RemediaLetterStrip).
        if let letters = RemediaLetterStrip.claimFocus(alphabetBar) { return letters }
        // Collection page with page 0 in flight: the grid is hidden, so the
        // anchor is the only target inside this modal. Without it focus stays
        // on the library tile underneath, where the library's staged Menu back
        // would swallow Menu and arrows / Select would drive the hidden page.
        if isDrillInPage, case .loading = pageZero, !collectionFocusAnchor.isHidden {   // Remedia: !isHidden. The anchor is there only behind Loading, and a network's page is shown on its rows while its list is read
            return [collectionFocusAnchor]
        }
        // Strip idle return / letter stepping: land on the jumped-to slot.
        if wantsPendingGridFocus {
            wantsPendingGridFocus = false
            if let item = pendingGridFocusItem, let gridSection = gridSectionIndex,
               let cell = collectionView.cellForItem(at: IndexPath(item: item, section: gridSection)) {
                return [cell]
            }
        }
        // Explicit row hand-off (Up out of a lower row). First, because it is a
        // deliberate one-shot and must beat every heuristic below it.
        if let section = pendingRowFocusSection {
            pendingRowFocusSection = nil
            if let cell = collectionView.cellForItem(at: IndexPath(item: 0, section: section)) {
                return [cell]
            }
        }
        // Contentless Home (error / empty): steer focus onto the state view's
        // action button so the user is never stranded with nothing focusable.
        // The collection is hidden in these states, so it has no competing cell.
        if stateViewHasFocusableAction, !stateView.isHidden {
            return [stateView]
        }
        // Route the focus update at restoration time toward the right cell.
        if let target = pendingPreviewRestore,
           let indexPath = indexPath(for: target) {
            if indexPath.section < sectionsSnapshot.count,
               isShelfKind(sectionsSnapshot[indexPath.section].kind) {
                // Shelf rows: prefer the row cell; its own
                // preferredFocusEnvironments routes to the pending tile.
                if let row = collectionView.cellForItem(at: IndexPath(item: 0, section: indexPath.section)) {
                    return [row]
                }
            } else if let cell = collectionView.cellForItem(at: indexPath) {
                return [cell]
            }
        }
        // Launch focus: hero Play (see needsInitialHeroFocus).
        if needsInitialHeroFocus,
           let heroIndex = heroSectionIndex,
           let heroCell = collectionView.cellForItem(at: IndexPath(item: 0, section: heroIndex)) {
            return [heroCell]
        }
        // Staged Menu back on a heroless page (Search) — see returnToTopRow().
        if wantsTopFocus,
           let topCell = collectionView.cellForItem(at: IndexPath(item: 0, section: topSectionIndex)) {
            return [topCell]
        }
        return super.preferredFocusEnvironments
    }
}

// MARK: - Delegate

extension HomeViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        // The Select that dropped a moved tile must not also open it.
        if let entryMove, entryMove.swallowsNextSelect { entryMove.swallowsNextSelect = false; return }
        handleTap(at: indexPath)
    }

    /// After a letter jump, Left off the alphabet bar lands on the slot the
    /// jump revealed, not on the tile the collection remembers from before
    /// the jump (which would drag the grid straight back).
    func indexPathForPreferredFocusedView(in collectionView: UICollectionView) -> IndexPath? {
        guard let item = pendingGridFocusItem,
              let gridSection = sectionsSnapshot.firstIndex(where: { $0.kind == .grid })
        else { return nil }
        let path = IndexPath(item: item, section: gridSection)
        return collectionView.cellForItem(at: path) != nil ? path : nil
    }

    /// Shelf rows are containers — focus dives through to their tiles.
    func collectionView(_ collectionView: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool {
        guard indexPath.section < sectionsSnapshot.count else { return true }
        let kind = sectionsSnapshot[indexPath.section].kind
        // Prompt and state cells take focus only when they hold a button, and redirect into it: a collection
        // offers its cells as focus items, so an unfocusable cell's buttons are never reached. Only on the
        // way in, or Left from its own button bounces back and never reaches the shell's edge catcher.
        if kind == .searchPrompt || kind == .searchState,
           let focused = UIFocusSystem.focusSystem(for: collectionView)?.focusedItem as? UIView,
           let cell = collectionView.cellForItem(at: indexPath), focused.isDescendant(of: cell) {
            return false
        }
        if kind == .searchPrompt { return !recentSearchItems.isEmpty }
        if kind == .searchState { return currentSearchState.hasFocusableAction }
        return !isShelfKind(kind)
    }

    /// Blocks a Left move that would escape to the sidebar while cells to the left in the row are
    /// scrolled off and out of the focus chain; scrolls to and focuses `item - 1` instead.
    func collectionView(_ collectionView: UICollectionView,
                        shouldUpdateFocusIn context: UICollectionViewFocusUpdateContext) -> Bool {
        guard context.focusHeading == .left,
              let prevIndexPath = context.previouslyFocusedIndexPath,
              prevIndexPath.section < sectionsSnapshot.count,
              prevIndexPath.item > 0
        else { return true }

        // Only intercept for orthogonally-scrolling rows. The grid is NOT
        // orthogonal (its offscreen-left cells stay in the focus chain), so
        // Left moves resolve normally — no interception.
        let section = sectionsSnapshot[prevIndexPath.section]
        switch section.kind {
        case .continueWatching, .recentlyAdded, .searchGrid, .searchPeople:
            break
        case .hero, .sortHeader, .grid, .searchPrompt, .searchState:
            return true
        }

        // Only intercept when focus is trying to leave the collection
        // view entirely (e.g. into the sidebar). If the next focus is
        // still inside our collection view, the engine has already
        // picked the right neighbour and we let it through.
        let nextIsInside = context.nextFocusedView?.isDescendant(of: collectionView) ?? false
        guard !nextIsInside else { return true }

        // Block the system update and bring the target cell into view.
        // The focus engine will re-poll on next runloop, find the
        // now-visible neighbour, and land focus there. We scroll the
        // orthogonal section non-animated so the cell is in the view
        // hierarchy by the time the engine runs again.
        let target = IndexPath(item: prevIndexPath.item - 1, section: prevIndexPath.section)
        collectionView.scrollToItem(at: target, at: .left, animated: false)
        DispatchQueue.main.async { [weak self] in
            self?.setNeedsFocusUpdate()
            self?.updateFocusIfNeeded()
        }
        return false
    }

    /// The grid's pages load as its slots display.
    func collectionView(_ collectionView: UICollectionView,
                        willDisplay cell: UICollectionViewCell,
                        forItemAt indexPath: IndexPath) {
        guard indexPath.section < sectionsSnapshot.count else { return }
        let section = sectionsSnapshot[indexPath.section]
        if let shelf = cell as? ShelfRowCell, isShelfKind(section.kind) { configureShelfRow(shelf, sectionID: section.id) }   // Remedia: tvOS shows a row it kept off screen again without asking for it, and only the rows on screen were given the page's new titles
        // A row coming back on screen follows the carousel's current state.
        (cell as? ShelfRowCell)?.tilesHiddenForPreview =
            previewHiddenRowID != nil && section.id.raw == previewHiddenRowID
        switch section.kind {
        case .hero, .sortHeader, .searchPrompt, .searchState, .searchGrid, .searchPeople,
             .continueWatching, .recentlyAdded:
            return
        case .grid:
            // Sparse grid: fetch the page this slot lives in, plus a
            // look-ahead either side so a held Down/Up does not reach blank
            // slots before their page lands (12 = the old tail threshold).
            loadGridPage(containing: indexPath.item)
            loadGridPage(containing: indexPath.item + 12)
            loadGridPage(containing: indexPath.item - 12)
        }
    }

    /// Select long-press on a library-grid tile → the tile action menu.
    /// Shelf-row tiles have their own recognizer (ShelfRowCell); this one
    /// only serves `.grid` sections, whose tiles are outer-collection cells.
    @objc private func handleGridLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, entryMove?.isMoving != true else { return }
        guard let indexPath = TileLongPress.focusedCell(in: collectionView),
              indexPath.section < sectionsSnapshot.count else { return }
        // Skeleton placeholder doesn't get a menu.
        if let itemID = dataSource.itemIdentifier(for: indexPath),
           itemID.itemID == HomeItemID.skeletonSentinel {
            return
        }
        let section = sectionsSnapshot[indexPath.section]
        if case .searchPrompt = section.kind {
            guard presentedViewController == nil,
                  let recent = (collectionView.cellForItem(at: indexPath) as? SearchRecentsCell)?.focusedRecent
            else { return }
            let remove = TileMenuAction(title: "Remove from Recently Searched", systemImage: "xmark") { [weak self] in
                self?.removeRecentSearchItem(recent.item)
            }
            present(TileMenuPopupViewController(sections: [[remove]], sourceFrame: recent.frame), animated: false)
            return
        }
        guard case .grid = section.kind, let item = section.items[safe: indexPath.item],
              !item.isGridPlaceholder else { return }
        presentTileMenu(for: item, isContinueWatching: false, gridIndex: indexPath.item)
    }

    // MARK: - Tile menu builder

    /// A tile on the playlists grid: Play and Shuffle, then Rename (regular only) and Delete.
    private func playlistTileMenuSections(for item: MediaItem) -> [[TileMenuAction]] {
        guard let playlist = listedPlaylist(for: item) else { return [] }
        let actions = PlaylistMenus.playlistTileActions(isSmart: playlist.isSmart).map { action in
            switch action {
            case .play:
                TileMenuAction(title: "Play", systemImage: "play") { [weak self] in
                    self?.playPlaylist(playlist, shuffled: false)
                }
            case .shuffle:
                TileMenuAction(title: "Shuffle", systemImage: "shuffle") { [weak self] in
                    self?.playPlaylist(playlist, shuffled: true)
                }
            case .rename:
                TileMenuAction(title: "Rename", systemImage: "pencil") { [weak self] in
                    guard let self else { return }
                    PlaylistMenus.presentRename(playlist, from: self)
                }
            case .delete:
                TileMenuAction(title: "Delete", systemImage: "trash", destructive: true) { [weak self] in
                    guard let self else { return }
                    PlaylistMenus.confirmDelete(playlist, from: self)
                }
            }
        }
        return [Array(actions.prefix(2)), Array(actions.dropFirst(2))]
    }

    private func playPlaylist(_ playlist: MediaPlaylist, shuffled: Bool) {
        guard let provider = MediaProviderRegistry.shared.provider(for: playlist.item.ref.providerID) else { return }
        Task { @MainActor [weak self] in
            do {
                let entries = try await provider.playlistEntries(playlist.item.ref).entries
                self?.startPlaylist(entries, at: 0, shuffled: shuffled, title: playlist.item.title)
            } catch {
                guard let self else { return }
                PlaylistMenus.reportFailure(error, from: self)
            }
        }
    }

    /// The playlist page's entry rows, by grid position: a title can be in the list twice.
    private func playlistEntryActions(at index: Int, item: MediaItem) -> [TileMenuAction]? {
        guard case .playlist(let playlist) = mode, playlistEntries[safe: index]?.item.ref == item.ref else { return nil }
        return PlaylistMenus.entryActions(isSmart: playlistIsSmart).compactMap { action in
            switch action {
            case .playFromHere:
                TileMenuAction(title: "Play from Here", systemImage: "play") { [weak self] in
                    guard let self, playlistEntries[safe: index]?.item.ref == item.ref,
                          let queue = PlaylistMenus.playFromHereQueue(playlistEntries, at: index) else { return }
                    playQueue(queue)
                }
            case .move:
                TileMenuAction(title: "Move", systemImage: "arrow.up.and.down.and.arrow.left.and.right") {
                    [weak self] in self?.beginEntryMove(at: index, item: item)
                }
            case .remove:
                TileMenuAction(title: "Remove from Playlist", systemImage: "minus.circle", destructive: true) {
                    [weak self] in self?.removePlaylistEntry(at: index, item: item, from: playlist)
                }
            }
        }
    }

    /// Optimistic: the tile goes at once. A refusal puts it back where it was and says why.
    private func removePlaylistEntry(at index: Int, item: MediaItem, from playlist: MediaItem) {
        // The list can have reloaded since the menu opened: act only on the tile it was opened on.
        guard playlistEntries[safe: index]?.item.ref == item.ref,
              let provider = MediaProviderRegistry.shared.provider(for: playlist.ref.providerID) else { return }
        var remaining = playlistEntries
        let removed = remaining.remove(at: index)
        // A page-0 fetch already in flight holds the old list: the new generation discards it.
        gridGeneration += 1
        gridPagesRequested = [0]
        showPlaylistEntries(remaining)
        let generation = gridGeneration
        Task { @MainActor [weak self] in
            do {
                try await provider.removeFromPlaylist(playlist.ref, entryID: removed.entryID)
                // The refresh reloads the entries: Jellyfin drops every copy of a duplicate.
                NotificationCenter.default.post(name: .watchStateChanged, object: nil)
            } catch {
                guard let self else { return }
                if gridGeneration == generation {
                    var restored = playlistEntries
                    restored.insert(removed, at: min(index, restored.count))
                    showPlaylistEntries(restored)
                } else {
                    reloadLoadedGridPages()
                }
                PlaylistMenus.reportFailure(error, from: self)
            }
        }
    }

    private func installEntryMove() {
        entryMove = GrabReorderController(
            view: collectionView, axis: .grid(columns: MediaRowMetrics.posterFullCount),
            count: { [weak self] in self?.playlistEntries.count ?? 0 },
            canMove: { _, _ in true },
            onStep: { [weak self] from, to in
                guard let self else { return }
                var entries = playlistEntries
                entries.insert(entries.remove(at: from), at: to)
                showPlaylistEntries(entries)
                // Slots are positional: the held entry is now in another cell, so focus follows it.
                pendingGridFocusItem = to
                focusPendingGridSlot()
                updateEntryMoveWiggle()
            },
            onDrop: { [weak self] original, final in self?.finishEntryMove(from: original, to: final) },
            onCancel: { [weak self] original in
                guard let self else { return }
                showPlaylistEntries(entriesBeforeMove)
                pendingGridFocusItem = original
                focusPendingGridSlot()
                updateEntryMoveWiggle()
                reloadIfHeldDuringMove()
            })
    }

    /// Move from the tile menu: that tile wiggles and the arrows carry it until Select or Menu.
    private func beginEntryMove(at index: Int, item: MediaItem) {
        guard let entryMove, !entryMove.isMoving, playlistEntries[safe: index]?.item.ref == item.ref else { return }
        entriesBeforeMove = playlistEntries
        // A load landing mid-move would reorder the grid under the held tile: drop it, reload after.
        gridGeneration += 1
        refreshAfterMove = true
        entryMove.begin(at: index)
        pendingGridFocusItem = index
        focusPendingGridSlot()
        updateEntryMoveWiggle()
    }

    /// A real drop posts its own refresh; a cancel or a no-op drop runs the one held back.
    private func reloadIfHeldDuringMove() {
        guard refreshAfterMove else { return }
        refreshAfterMove = false
        reloadLoadedGridPages()
    }

    private func updateEntryMoveWiggle() {
        guard let grid = gridSectionIndex else { return }
        let held = entryMove?.isMoving == true ? entryMove?.index : nil
        for path in collectionView.indexPathsForVisibleItems where path.section == grid {
            collectionView.cellForItem(at: path)?.contentView.setReorderWiggle(path.item == held)
        }
    }

    /// One move call on drop. The grid already shows the new order; a refusal puts the old one back.
    private func finishEntryMove(from original: Int, to final: Int) {
        updateEntryMoveWiggle()
        let before = entriesBeforeMove
        guard original != final, case .playlist(let playlist) = mode, let moved = before[safe: original],
              let provider = MediaProviderRegistry.shared.provider(for: playlist.ref.providerID) else {
            reloadIfHeldDuringMove()
            return
        }
        // A refresh held during the move still runs if the move fails.
        let heldRefresh = refreshAfterMove
        refreshAfterMove = false
        // A page-0 fetch already in flight holds the old order: the new generation discards it.
        gridGeneration += 1
        gridPagesRequested = [0]
        let generation = gridGeneration
        Task { @MainActor [weak self] in
            do {
                try await provider.movePlaylistEntry(playlist.ref, entryID: moved.entryID,
                                                     toIndex: final, in: before)
                NotificationCenter.default.post(name: .watchStateChanged, object: nil)
            } catch {
                guard let self else { return }
                if gridGeneration == generation {
                    showPlaylistEntries(before)
                    if heldRefresh { reloadLoadedGridPages() }
                } else {
                    reloadLoadedGridPages()
                }
                PlaylistMenus.reportFailure(error, from: self)
            }
        }
    }

    /// Puts edited entries on the playlist page in place; slot ids are positional, so reconfigure.
    private func showPlaylistEntries(_ entries: [PlaylistEntry]) {
        playlistEntries = entries
        gridItems = entries.map(\.item)
        totalGridCount = entries.count
        applySnapshot(animated: false)
        reconfigureGridSlots(0..<gridItems.count)
        updateHomeState()
    }

    /// The season page on the episode; the show page keyed to it when the season can't be read.
    private func goToEpisode(_ episode: MediaItem) {
        SeasonDetailViewController.open(focusing: episode, from: self) { [weak self] in
            self?.presentStandaloneExpandedDetail(episode)
        }
    }

    private func openShowDetail(of episode: MediaItem) {
        guard let showRef = episode.grandparentRef else { return }
        PreviewCarouselViewController.openShowDetail(showRef, from: self)
    }

    /// A merged Continue Watching card's menu: Mark as Watched and Remove reach
    /// every server's copy, or the copy left behind brings the card back.
    private func tileMenuSections(for item: MediaItem,
                                  isContinueWatching: Bool,
                                  canRefreshMetadata: Bool = true) -> [[TileMenuAction]] {
        let sections = singleServerTileMenuSections(for: item, isContinueWatching: isContinueWatching,
                                                    canRefreshMetadata: canRefreshMetadata)
        guard isContinueWatching, let others = mergedCWOthers[item.ref] else { return sections }
        return sections.map { group in
            group.map { action in
                switch action.title {
                case String(localized: "Mark as Watched"):
                    return TileMenuAction(verbatim: action.title, systemImage: action.systemImage,
                                          destructive: action.destructive) {
                        action.handler()
                        Self.changeOnServer {
                            for copy in others {
                                try? await MediaProviderRegistry.shared.provider(for: copy.ref.providerID)?.markPlayed(copy.ref)
                            }
                        }
                    }
                case String(localized: "Remove from Continue Watching"):
                    return TileMenuAction(verbatim: action.title, systemImage: action.systemImage,
                                          destructive: action.destructive) {
                        action.handler()
                        Self.changeOnServer { for copy in others { await Self.removeFromContinueWatching(copy) } }
                    }
                default:
                    return action
                }
            }
        }
    }

    /// Takes one server's copy out of its Continue Watching, the way its server does it.
    private static func removeFromContinueWatching(_ copy: MediaItem) async {
        try? await MediaProviderRegistry.shared.provider(for: copy.ref.providerID)?.removeFromContinueWatching(copy)
    }

    /// The canonical long-press menu for home rows and the library grid, one sub-array per divider group.
    /// CW rows swap the watched group for Remove from CW and Go to Show.
    private func singleServerTileMenuSections(for item: MediaItem,
                                              isContinueWatching: Bool,
                                              canRefreshMetadata: Bool = true)
        -> [[TileMenuAction]] {
        // A collection opens its page on Select and has nothing to play or mark.
        if item.kind == .collection { return [] }
        if item.kind == .playlist { return playlistTileMenuSections(for: item) }
        // Read now: the frame is gone once the menu covers the tile.
        let tileFrame = focusedTileFrame()
        guard let provider = MediaProviderRegistry.shared.provider(for: item.ref.providerID) else { return [] }
        return Self.providerTileMenuSections(
            for: item, provider: provider, isContinueWatching: isContinueWatching,
            canRefreshMetadata: canRefreshMetadata,
            onWatchFromBeginning: { [weak self] in self?.playItem(item, fromBeginning: true) },
            onMoreInfo: { [weak self] in self?.selectMediaItem(item) },
            onGoToEpisode: { [weak self] in self?.goToEpisode(item) },
            onGoToShow: { [weak self] in self?.openShowDetail(of: item) },
            onPlayVersion: { [weak self] in self?.presentVersionPicker(for: item, from: tileFrame) },
            onAddToPlaylist: { [weak self] in
                guard let self else { return }
                PlaylistMenus.presentAddToPlaylist(for: item, from: self, sourceFrame: tileFrame)
            },
            // Remedia
            onFindLine: { [weak self] in self.map { RemediaFindLine.offer(for: item, from: $0, sourceFrame: tileFrame) } })
    }

    /// "Play Version" for a movie or episode with more than one file.
    static func playVersionAction(for item: MediaItem, handler: (() -> Void)?) -> TileMenuAction? {
        guard let handler, (item.versionCount ?? 0) >= 2, item.kind == .movie || item.kind == .episode else {
            return nil
        }
        return TileMenuAction(title: "Play Version", systemImage: "square.stack", handler: handler)
    }

    /// Tile menu "Play Version": fetch the versions, then play the pick.
    private func presentVersionPicker(for item: MediaItem, from tileFrame: CGRect?) {
        guard let provider = MediaProviderRegistry.shared.provider(for: item.ref.providerID) else { return }
        Task { @MainActor [weak self] in
            guard let self, let detail = try? await provider.fullDetail(for: item.ref) else { return }
            VersionPicker.present(VersionPicker.versions(in: detail), from: self, sourceFrame: tileFrame) {
                [weak self] sourceID in self?.playItem(item, sourceID: sourceID)
            }
        }
    }

    /// The tile menu, every server call through the item's provider.
    /// [Watch from Beginning, More Info, Go to Episode, Go to Show] | [watched state,
    /// Remove from Continue Watching] | [Refresh Metadata].
    /// Remove is offered only where the provider can do it (`canRemoveFromContinueWatching`),
    /// Refresh Metadata only where the account may (`canRefreshMetadata`).
    static func providerTileMenuSections(
        for item: MediaItem,
        provider: any MediaProvider,
        isContinueWatching: Bool,
        canRefreshMetadata: Bool = true,
        onWatchFromBeginning: @escaping () -> Void,
        onMoreInfo: @escaping () -> Void,
        onGoToEpisode: (() -> Void)? = nil,
        onGoToShow: (() -> Void)? = nil,
        onPlayVersion: (() -> Void)? = nil,
        onAddToPlaylist: (() -> Void)? = nil,
        onFindLine: (() -> Void)? = nil   // Remedia
    ) -> [[TileMenuAction]] {
        var first = [
            TileMenuAction(title: "Watch from Beginning", systemImage: "arrow.counterclockwise",
                           handler: onWatchFromBeginning),
            TileMenuAction(title: "More Info", systemImage: "info.circle", handler: onMoreInfo)
        ]
        if let version = playVersionAction(for: item, handler: onPlayVersion) { first.insert(version, at: 1) }
        // Unwired on the show's own page, where both lead back to it.
        if item.kind == .episode, item.grandparentRef?.itemID.isEmpty == false,
           let onGoToEpisode, let onGoToShow {
            first.append(TileMenuAction(title: "Go to Episode", systemImage: "list.and.film", handler: onGoToEpisode))
            first.append(TileMenuAction(title: "Go to Show", systemImage: "tv", handler: onGoToShow))
        }
        if let onAddToPlaylist, PlaylistMenus.canAdd(item, provider: provider) {
            first.append(TileMenuAction(title: "Add to Playlist", systemImage: "text.badge.plus",
                                        handler: onAddToPlaylist))
        }
        // Remedia: a film or a show can be set aside on the Shortlist, and an episode or a season as its show.
        if let shortlist = RemediaShortlistMenu.action(for: item, provider: provider) { first.append(shortlist) }
        // Remedia: a film's or an episode's line, found by words the viewer remembers.
        if let onFindLine, item.kind == .movie || item.kind == .episode {
            first.append(TileMenuAction(title: "Find a Line", systemImage: "quote.bubble", handler: onFindLine))
        }
        let ref = item.ref
        var middle: [TileMenuAction] = []
        if !item.isWatched || item.watchProgress != nil {
            middle.append(TileMenuAction(title: "Mark as Watched", systemImage: "eye.fill") {
                changeOnServer { try await provider.markPlayed(ref) }
            })
        }
        if item.isWatched {
            middle.append(TileMenuAction(title: "Mark as Unwatched", systemImage: "eye.slash.fill") {
                changeOnServer { try await provider.markUnplayed(ref) }
            })
        }
        if isContinueWatching, provider.canRemoveFromContinueWatching(item) {
            middle.append(TileMenuAction(title: "Remove from Continue Watching", systemImage: "trash",
                                         destructive: true) {
                changeOnServer { try await provider.removeFromContinueWatching(item) }
            })
        }
        let last = canRefreshMetadata ? [TileMenuAction(title: "Refresh Metadata", systemImage: "arrow.clockwise") {
            changeOnServer { try await provider.refreshMetadata(ref) }
        }] : []
        return [first, middle, last].filter { !$0.isEmpty }
    }

    /// Posts `.watchStateChanged` after the server call, failed or not, so
    /// every surface repaints from server truth (CLAUDE.md "Watch State").
    private static func changeOnServer(_ change: @escaping () async throws -> Void) {
        Task { @MainActor in
            try? await change()
            NotificationCenter.default.post(name: .watchStateChanged, object: nil)
        }
    }

    // MARK: - Scrolling

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let offset = scrollView.contentOffset.y
        let shelfTop = Self.heroBackdropFloor
        backdropView.applyScrollOffset(offset, shelfTop: shelfTop)
        let showcase = HeroBackdropView.showcasePercentage(offset, shelfTop: shelfTop)
        for case let heroCell as HeroOverlayCell in collectionView.visibleCells {
            heroCell.overlay.applyShowcase(showcase)
        }
    }

    /// Centres the focused row vertically as focus moves.
    func collectionView(_ collectionView: UICollectionView,
                        didUpdateFocusIn context: UICollectionViewFocusUpdateContext,
                        with coordinator: UIFocusAnimationCoordinator) {
        // The engine acts on an arrow BEFORE the press reaches the responder
        // chain, so by the time a press hand-off runs, any move it made has
        // already happened here. Recording it is the only way that hand-off can
        // tell "the engine moved me up a row" from "the engine declined and I
        // have not moved at all" — the two look identical from the press.
        if context.nextFocusedView !== context.previouslyFocusedView {
            engineMovedFocus = true
        }
        // Resolve the section that owns the newly-focused view.
        guard let nextSectionIndex = focusedSectionIndex(in: context) else {
            // The alphabet bar counts as the grid for chrome purposes: the
            // page stays below-top and the bar stays up while focus walks
            // its letters.
            if context.nextFocusedView?.isDescendant(of: alphabetBar) == true {
                // The collection's remembered path names the tile from before
                // the jump, off-screen now; armed, it makes Left off the strip
                // find nothing to enter and fall through to the sidebar. Off
                // while on the strip, back on once the grid has focus again.
                collectionView.remembersLastFocusedIndexPath = false
                scheduleStripIdleReturn()
                return
            }
            // tvOS's fast-scroll index bar: the one focusable thing inside
            // the collection that is not in a cell. Fast mode begins.
            if let next = context.nextFocusedView, next.isDescendant(of: collectionView),
               !sequence(first: next, next: { $0.superview }).contains(where: { $0 is UICollectionViewCell }) {
                // Remedia: under a title sort the letters take the fast scroll (RemediaLetterStrip).
                if RemediaLetterStrip.takeFastScroll(context, held: heldArrow, centre: centerGridIndexPath(),
                                                    index: alphabetIndex, strip: alphabetBar, page: self) { return }
                isOnSystemIndexBar = true
                offsetLink?.invalidate()
                offsetLink = nil
                setAlphabetBarVisible(false)
                if heldArrow != nil { startFastScroll() }
                return
            }
            isOnSystemIndexBar = false
            stopFastScroll()
            stripIdleWork?.cancel()
            setAlphabetBarVisible(false)
            updateLeftEdgeGuide(for: nil)
            // Preserve the shell's chrome while focus is away, and report the
            // page's position again on return, even if it has not changed.
            focusBelowTop = nil
            // Focus may still be inside the page if the section lookup failed (a tile in a shelf row's
            // nested collection). Nothing else scrolls for us, so reveal it from its own frame.
            if let next = context.nextFocusedView, next.isDescendant(of: collectionView) {
                revealFocusedView(next)
            }
            return
        }
        postFocusBelowTop(nextSectionIndex > topSectionIndex)
        isOnSystemIndexBar = false
        stopFastScroll()
        // Kept AFTER focus leaves the page, so a press hand-off can still say
        // which row it came from. `focusedSectionForHandoff` is nil by then.
        lastFocusedSection = nextSectionIndex
        let kind: HomeSectionKind? = sectionsSnapshot.indices.contains(nextSectionIndex)
            ? sectionsSnapshot[nextSectionIndex].kind
            : nil
        // The Menu-back landed; stop routing focus to the top. A directional move clears it too, or the flag
        // could latch and yank focus on a later update. Armed only from inside the collection.
        if wantsTopFocus, nextSectionIndex == topSectionIndex || !context.focusHeading.isEmpty {
            wantsTopFocus = false
        }
        // Initial-hero routing ends once the hero has focus or the user moves within the page. Entries from
        // the sidebar don't count: on Discover they arrive before the hero exists.
        if needsInitialHeroFocus {
            let prevInside = context.previouslyFocusedView?.isDescendant(of: collectionView) == true
            if kind == .hero || (prevInside && !context.focusHeading.isEmpty) {
                needsInitialHeroFocus = false
            }
        }
        setAlphabetBarVisible(kind == .grid)
        switch kind {
        case .hero:
            scrollHeroIntoView()
        case .grid:
            // Focus is in the grid, so any letter jump has been consumed.
            pendingGridFocusItem = nil
            stripIdleWork?.cancel()
            collectionView.remembersLastFocusedIndexPath = true
            if let slot = context.nextFocusedIndexPath?.item {
                alphabetBar.entryIndex = alphabetIndex?.entryIndex(containing: slot)
            }
            // Multi-row grid: centring the SECTION (its first item) would
            // pin the viewport to the grid's top — centre the focused
            // cell's own row instead. Grid cells are NOT orthogonal, so
            // `nextFocusedIndexPath` resolves at the collection level.
            if let indexPath = context.nextFocusedIndexPath {
                scrollGridCellIntoView(at: indexPath)
            }
        default:
            // The first row under the hero collapses the hero to a FIXED,
            // hero-derived band (not a centre of the row), so the hero's
            // resting position is self-contained — identical on every page
            // regardless of whether row 1 is Continue Watching (277pt) or a
            // poster row (444pt). Centring couples the hero's height to the
            // row's height (~84pt drift). Deeper rows centre as usual.
            scrollSectionToRest(sectionIndex: nextSectionIndex)
        }
        updateLeftEdgeGuide(for: context.nextFocusedIndexPath)
    }

    /// Re-aim the leading-edge `UIFocusGuide` based on the newly-focused
    /// cell. See property doc on `leftEdgeFocusGuide` for the bug it
    /// prevents.
    private func updateLeftEdgeGuide(for indexPath: IndexPath?) {
        guard let indexPath,
              indexPath.section < sectionsSnapshot.count,
              indexPath.item > 0
        else {
            // No cell focused, or focus is on item 0 of a row, or out of
            // bounds — let the guide be transparent so Left can escape.
            leftEdgeFocusGuide.preferredFocusEnvironments = []
            return
        }
        let section = sectionsSnapshot[indexPath.section]
        switch section.kind {
        case .continueWatching, .recentlyAdded, .grid, .searchGrid, .searchPeople:
            // Orthogonal rows AND the grid get the walk-back redirect:
            // point at the previous cell when it's already on screen
            // (ported from MediaLibraryViewController.updateLeftEdgeGuide).
            break
        case .hero, .sortHeader, .searchPrompt, .searchState:
            leftEdgeFocusGuide.preferredFocusEnvironments = []
            return
        }
        let target = IndexPath(item: indexPath.item - 1, section: indexPath.section)
        // Point the guide at the previous cell if it is on screen. Do not scroll the row to bring it in:
        // this runs on every focus update and keeps re-centering the row. Otherwise `shouldUpdateFocusIn`
        // handles the Left.
        if let cell = collectionView.cellForItem(at: target) {
            leftEdgeFocusGuide.preferredFocusEnvironments = [cell]
        } else {
            leftEdgeFocusGuide.preferredFocusEnvironments = []
        }
    }

    /// Returns the section index of the newly-focused view, looking either
    /// at the focused cell's indexPath (orthogonal rows) or — for the hero
    /// — at whichever section's overlay contains the focused button.
    private func focusedSectionIndex(in context: UICollectionViewFocusUpdateContext) -> Int? {
        if let nextIndexPath = context.nextFocusedIndexPath {
            return nextIndexPath.section
        }
        // `nextFocusedIndexPath` is nil for the hero (its buttons live in a subview) and for shelf-row
        // tiles, so read the section from the focused view's enclosing cell. Without it, Up and Down
        // between rows would fail to centre, since nothing else scrolls the page.
        return sectionIndex(forFocusedView: context.nextFocusedView)
    }

    /// Walk a focused view's superview chain to its enclosing collection-view
    /// cell and read that cell's section.
    private func sectionIndex(forFocusedView view: UIView?) -> Int? {
        var v: UIView? = view
        while let current = v {
            if let cell = current as? UICollectionViewCell,
               let ip = self.collectionView.indexPath(for: cell) {
                return ip.section
            }
            v = current.superview
        }
        return nil
    }
}

// MARK: - Staged Menu back

extension HomeViewController: MenuBackHandling, SidebarTabReselecting {
    /// A Menu press below the top row snaps the page back to it. At the top row this declines, so the
    /// system reveals the sidebar, and `TVSidebarView.onExitCommand` returns to Home from there.
    func handleMenuBack() -> Bool {
        // Collection page mid blur-fade: asked before the library under it,
        // whose tile may still hold focus. Drop the press. Before the window
        // guard, because the page's view may not be in the window yet.
        if isDrillInPage, !hasMarkedFirstFrame { return true }
        guard isViewLoaded, let window = view.window, window.isKeyWindow else { return false }
        // Move mode: Menu puts the order back, but only while the held tile has focus.
        if let entryMove, entryMove.isMoving {
            guard let focused = UIFocusSystem.focusSystem(for: collectionView)?.focusedItem as? UIView,
                  focused.isDescendant(of: collectionView) else { return false }
            entryMove.cancel()
            return true
        }
        // From the A–Z strip or the (hidden) fast-scroll bar, Menu goes back
        // to a tile, never out to the sidebar.
        if let focused = UIFocusSystem.focusSystem(for: collectionView)?.focusedItem as? UIView {
            if focused.isDescendant(of: alphabetBar) {
                leaveStrip()
                return true
            }
            if isOnSystemIndexBar {
                landFocusOnCenterTile()
                return true
            }
        }
        // Focus must be inside THIS page's collection. When a player, detail
        // carousel, tile menu or Settings page is up, focus lives inside it —
        // this page declines and Menu keeps its normal meaning there.
        guard let focused = UIFocusSystem.focusSystem(for: collectionView)?.focusedItem as? UIView,
              focused.isDescendant(of: collectionView) else { return false }
        // Remedia: a collection's page closes on Menu from any of its rows, as it did from its grid.
        if isDrillInPage, gridSectionIndex == nil { return false }
        guard StagedMenuBack.shouldReturnToTop(
            focusedSection: sectionIndex(forFocusedView: focused),
            topSection: topSectionIndex
        ) else { return false }

        returnToTopRow()
        return true
    }

    /// Animates the page to its top on the shared focus-scroll curve, for the Search hand-off: it plays
    /// alongside the keyboard expanding. Safe to animate because focus is leaving the collection.
    func animateToContentTop() {
        let top = -collectionView.adjustedContentInset.top
        guard abs(collectionView.contentOffset.y - top) > 1 else { return }
        animateContentOffset(toY: top)
    }

    /// Jump the page to its resting top offset and lay out, so the first
    /// section's cell exists. No animation: the focus engine re-resolves
    /// mid-flight and lands on whatever row is passing.
    private func scrollToContentTop() {
        // Cancel any in-flight focus-scroll so it can't animate back over us.
        offsetLink?.invalidate()
        offsetLink = nil
        collectionView.contentOffset = CGPoint(x: 0, y: -collectionView.adjustedContentInset.top)
        collectionView.layoutIfNeeded()
        scrollViewDidScroll(collectionView)   // Remedia: the jump was heard before this layout brought the top picture's cell back, so its words kept the lift they left with
    }

    /// Scrolls to the top row and marks it the preferred focus target without requesting an update, for
    /// a requester that contains focus (`SearchContainerViewController`).
    func aimFocusAtTopRow() {
        scrollToContentTop()

        // Hero modes reuse the launch routing so focus lands on Play; Search
        // has no hero, so `wantsTopFocus` aims at its first section instead.
        if heroSectionIndex != nil {
            needsInitialHeroFocus = true
        } else {
            wantsTopFocus = true
        }
    }

    func reselectSidebarTab() {
        returnToTopRow()
    }

    private func returnToTopRow() {
        ScrollToTopTransition.perform(in: collectionView) {
            aimFocusAtTopRow()
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
        } completion: { [weak self] in
            self?.nudgeInitialHeroFocusIfNeeded()
        }
        // The hero's buttons may not be focusable until the next runloop turn; re-assert once they are.
        DispatchQueue.main.async { [weak self] in
            self?.nudgeInitialHeroFocusIfNeeded()
        }
    }
}
