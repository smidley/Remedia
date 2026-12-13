// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

/// The pure parts of the browse surfaces that Jellyfin items pass through.
@MainActor
final class JellyfinBrowseSurfaceTests: XCTestCase {
    private let provider = StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin)

    private func menu(_ item: MediaItem, continueWatching: Bool = false) -> [[TileMenuAction]] {
        HomeViewController.providerTileMenuSections(
            for: item, provider: provider, isContinueWatching: continueWatching,
            onWatchFromBeginning: {}, onMoreInfo: {}, onGoToEpisode: {}, onGoToShow: {}, onPlayVersion: {})
    }

    func test_posterCell_sourceBadge_clearsOnReuse() {
        let cell = PosterCell(frame: CGRect(x: 0, y: 0, width: 220, height: 400))
        cell.configure(item: JellyfinFixtures.mediaItem("m1"))
        cell.setSourceBadge("Jellyfin")
        XCTAssertEqual(cell.sourceBadgeText, "Jellyfin")
        cell.prepareForReuse()
        XCTAssertNil(cell.sourceBadgeText, "a recycled poster must not keep another item's server")
        cell.configure(item: JellyfinFixtures.mediaItem("m2"))
        XCTAssertNil(cell.sourceBadgeText, "configure alone never adds a badge")
    }

    func test_posterCell_noArtwork_showsTitle() {
        let cell = PosterCell(frame: CGRect(x: 0, y: 0, width: 220, height: 400))
        cell.configure(item: JellyfinFixtures.mediaItem("Some Show", kind: .show))
        XCTAssertEqual(cell.failureTitleShown, "Some Show")
        cell.prepareForReuse()
        XCTAssertNil(cell.failureTitleShown)
    }

    // MARK: - Provider ids

    func test_kindOfAProviderID_comesFromTheRegistry_elseTheIDsOwnPrefix() {
        let registry = MediaProviderRegistry.shared
        let extra = StubMediaProvider(id: "jellyfin:office", kind: .jellyfin)
        registry.register(extra)
        defer { registry.unregister(providerID: extra.id) }

        XCTAssertEqual(registry.kind(of: "jellyfin:office"), .jellyfin)
        XCTAssertEqual(registry.kind(of: "jellyfin:gone"), .jellyfin, "a signed-out server's tiles keep their kind")
        XCTAssertNil(registry.kind(of: "tmdb"))
        XCTAssertEqual(MediaProviderKind(providerID: "jellyfin:srv"), .jellyfin)
        XCTAssertNil(MediaProviderKind(providerID: "jellyfinish:srv"))
    }

    // MARK: - Tile menu

    func test_providerTileMenu_matchesThePlexMenu() {
        let episode = JellyfinFixtures.mediaItem("ep1", kind: .episode, played: true, grandparent: "show1")
        XCTAssertEqual(menu(episode).map { $0.map(\.title) },
                       [["Watch from Beginning", "More Info", "Go to Episode", "Go to Show"],
                        ["Mark as Unwatched"], ["Refresh Metadata"]])
        XCTAssertEqual(menu(JellyfinFixtures.mediaItem("m1")).map { $0.map(\.title) },
                       // Remedia: a film or a show can be set aside on the Shortlist.
                       [["Watch from Beginning", "More Info", "Add to Shortlist"], ["Mark as Watched"], ["Refresh Metadata"]])
    }

    func test_providerTileMenu_continueWatching_removeOnlyWhereJellyfinCanDoIt() {
        let movie = JellyfinFixtures.mediaItem("m1")
        XCTAssertEqual(menu(movie, continueWatching: true)[1].map(\.title),
                       ["Mark as Watched", "Remove from Continue Watching"])
        let episode = JellyfinFixtures.mediaItem("ep1", kind: .episode, grandparent: "show1")
        XCTAssertFalse(menu(episode, continueWatching: true).joined().contains { $0.title == "Remove from Continue Watching" },
                       "an episode cleared from Resume comes straight back as Next Up")
    }

    func test_providerTileMenu_actionsGoThroughTheProvider_thenRepaint() async {
        let movie = JellyfinFixtures.mediaItem("m1")
        let sections = menu(movie, continueWatching: true)

        let watched = expectation(forNotification: .watchStateChanged, object: nil)
        sections[1][0].handler()
        await fulfillment(of: [watched], timeout: 2)
        let removed = expectation(forNotification: .watchStateChanged, object: nil)
        sections[1][1].handler()
        await fulfillment(of: [removed], timeout: 2)
        let refreshed = expectation(forNotification: .watchStateChanged, object: nil)
        sections[2][0].handler()
        await fulfillment(of: [refreshed], timeout: 2)

        XCTAssertEqual(provider.markedPlayed, [movie.ref])
        XCTAssertEqual(provider.progressUpdates.map(\.0), [movie.ref])
        XCTAssertEqual(provider.progressUpdates.map(\.1), [0])
        XCTAssertEqual(provider.refreshed, [movie.ref])
    }

    // MARK: - Library page

    /// Jellyfin offers `LibrarySortOption.options(for:)` minus the resolution sorts.
    func test_sortOptions_jellyfinMatchesPlexMinusResolution() {
        let jellyfin = JellyfinProvider(serverID: "srv", displayName: "NAS", userID: "u",
                                        client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "t"))
        XCTAssertEqual(jellyfin.sortOptions(for: .movies),
                       LibrarySortOption.options(for: "movie").filter { $0 != .resolutionDesc && $0 != .resolutionAsc })
        XCTAssertEqual(jellyfin.sortOptions(for: .shows), LibrarySortOption.options(for: "show"))
        XCTAssertEqual(jellyfin.sortOptions(for: .mixed), LibrarySortOption.options(for: nil))
    }

    /// The views ask the provider through the protocol, so a server that can
    /// sort differently takes its own list.
    func test_sortOptions_aProviderCanOverrideTheDefault() {
        let custom = StubMediaProvider(id: "x:1", kind: .jellyfin)
        custom.sortOverride = [.titleAsc, .resolutionDesc]
        let asProtocol: any MediaProvider = custom
        XCTAssertEqual(asProtocol.sortOptions(for: .movies), [.titleAsc, .resolutionDesc])
    }

    func test_providerSort_mapsEveryOfferedOption() {
        let pairs: [(LibrarySortOption, SortOption)] = [
            (.addedAtDesc, .addedAtDesc), (.addedAtAsc, .addedAtAsc), (.titleAsc, .titleAsc),
            (.titleDesc, .titleDesc), (.releaseDateDesc, .releaseDateDesc), (.releaseDateAsc, .releaseDateAsc),
            (.ratingDesc, .ratingDesc), (.lastEpisodeAddedDesc, .lastContentAddedDesc)
        ]
        for (option, expected) in pairs {
            XCTAssertEqual(HomeViewController.providerSort(option), expected, "\(option)")
        }
        XCTAssertEqual(HomeViewController.providerSort(.resolutionDesc), .addedAtDesc,
                       "a resolution sort stored before cannot be sent; Jellyfin would silently sort by title")
    }

    func test_heroItems_recentlyAddedFirst_withBackdrops_capped() {
        func art(_ id: String, backdrop: Bool, kind: MediaKind = .movie) -> MediaItem {
            let base = JellyfinFixtures.mediaItem(id, kind: kind)
            return MediaItem(ref: base.ref, kind: kind, title: id, sortTitle: nil, overview: nil, year: nil,
                             runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil,
                             seasonNumber: nil, childProgress: nil, userState: base.userState,
                             artwork: MediaArtwork(poster: nil, backdrop: backdrop ? URL(string: "http://x/\(id)") : nil,
                                                   thumbnail: nil, logo: nil),
                             parentArtwork: nil, grandparentArtwork: nil)
        }
        let rows: CachedHomeRail = [
            CachedHomeHub(id: "cw", title: "Continue Watching", isContinueWatching: true, hubKey: nil,
                          hubIdentifier: nil, totalSize: nil, items: [art("c", backdrop: true)]),
            CachedHomeHub(id: "ra", title: "Recently Added in Movies", isContinueWatching: false, hubKey: nil,
                          hubIdentifier: nil, totalSize: nil,
                          items: [art("a", backdrop: true), art("b", backdrop: false)]
                              + (1...12).map { art("n\($0)", backdrop: true) })
        ]

        let hero = HomeViewController.heroItems(from: rows)

        XCTAssertEqual(hero.first?.ref.itemID, "a", "the newest additions lead")
        XCTAssertFalse(hero.contains { $0.ref.itemID == "b" }, "no backdrop, nothing to show behind the hero")
        XCTAssertFalse(hero.contains { $0.ref.itemID == "c" }, "Continue Watching has its own row")
        XCTAssertEqual(hero.count, 10)
    }

    /// A music library's Recently Added row lists albums; the hero leaves them out.
    func test_heroItems_skipAlbums() {
        func art(_ id: String, isMusic: Bool) -> MediaItem {
            let base = JellyfinFixtures.mediaItem(id)
            return MediaItem(ref: base.ref, kind: .movie, title: id, sortTitle: nil, overview: nil, year: nil,
                             runtime: nil, isMusic: isMusic, parentRef: nil, grandparentRef: nil, episodeNumber: nil,
                             seasonNumber: nil, childProgress: nil, userState: base.userState,
                             artwork: MediaArtwork(poster: nil, backdrop: URL(string: "http://x/\(id)"),
                                                   thumbnail: nil, logo: nil),
                             parentArtwork: nil, grandparentArtwork: nil)
        }
        let rows: CachedHomeRail = [
            CachedHomeHub(id: "mu", title: "Recently Added in Music", isContinueWatching: false, hubKey: nil,
                          hubIdentifier: nil, totalSize: nil, items: [art("album", isMusic: true)]),
            CachedHomeHub(id: "ra", title: "Recently Added in Movies", isContinueWatching: false, hubKey: nil,
                          hubIdentifier: nil, totalSize: nil, items: [art("movie", isMusic: false)])
        ]

        XCTAssertEqual(HomeViewController.heroItems(from: rows).map(\.ref.itemID), ["movie"])
    }

    func test_heroItems_trendingFirst_fallsBackToRecentWhenTooFew() {
        func art(_ id: String) -> MediaItem {
            let base = JellyfinFixtures.mediaItem(id, kind: .movie)
            return MediaItem(ref: base.ref, kind: .movie, title: id, sortTitle: nil, overview: nil, year: nil,
                             runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil,
                             seasonNumber: nil, childProgress: nil, userState: base.userState,
                             artwork: MediaArtwork(poster: nil, backdrop: URL(string: "http://x/\(id)"),
                                                   thumbnail: nil, logo: nil),
                             parentArtwork: nil, grandparentArtwork: nil)
        }
        let rows: CachedHomeRail = [
            CachedHomeHub(id: "ra", title: "Recently Added in Movies", isContinueWatching: false, hubKey: nil,
                          hubIdentifier: nil, totalSize: nil, items: [art("new")])
        ]

        let trending = HomeViewController.heroItems(trending: [[art("m1"), art("m2")], [art("s1")]], rows: rows)
        XCTAssertEqual(trending.map(\.ref.itemID), ["m1", "s1", "m2"], "one library at a time")

        let few = HomeViewController.heroItems(trending: [[art("m1")], [art("s1")]], rows: rows)
        XCTAssertEqual(few.map(\.ref.itemID), ["new"], "two matches are too few for a hero")
    }

    // MARK: - Home

    private func row(_ id: String, cw: Bool = false) -> CachedHomeHub {
        CachedHomeHub(id: id, title: id, isContinueWatching: cw, hubKey: nil,
                      hubIdentifier: id, totalSize: nil, items: [])
    }

    private func lib(_ id: String, _ key: String?) -> CachedHomeHub {
        var hub = row(id)
        hub.libraryKey = key
        return hub
    }

    func test_homeRail_followsTheLibraryOrderAcrossServers() {
        let rail = HomeViewController.homeRail(
            otherServers: [row("jellyfin:a|cw", cw: true), lib("a-movies", "jellyfin:a/1"), lib("a-tv", "jellyfin:a/2"),
                           lib("b-movies", "jellyfin:b/1")],
            libraryOrder: ["jellyfin:a/1", "jellyfin:b/1", "jellyfin:a/2"])
        XCTAssertEqual(rail.map(\.row.id), ["jellyfin:a|cw", "a-movies", "b-movies", "a-tv"])
    }

    func test_homeRail_continueWatchingLeads_thenEachServersLibraryRows() {
        let rail = HomeViewController.homeRail(
            otherServers: [row("jellyfin:a|movies"), row("jellyfin:a|cw", cw: true), row("jellyfin:b|movies")])
        XCTAssertEqual(rail.map(\.row.id), ["jellyfin:a|cw", "jellyfin:a|movies", "jellyfin:b|movies"])
        XCTAssertEqual(rail.map(\.kind), [.jellyfin, .jellyfin, .jellyfin])
    }

    /// Favorites follow their library's rows; a hidden library's are dropped;
    /// pinned playlists come after every library row.
    func test_homeRail_personalRows_favoritesWithTheirLibrary_playlistsLast() {
        let rail = HomeViewController.homeRail(
            otherServers: [row("jellyfin:a|cw", cw: true), lib("a-movies", "jellyfin:a/1"), lib("a-tv", "jellyfin:a/2"),
                           lib("test-movies", "jellyfin:test/m")],
            personal: [lib("fav-movies", "jellyfin:a/1"), lib("fav-hidden", "jellyfin:a/3"),
                       lib("fav-test", "jellyfin:test/m"), row("playlist")],
            libraryOrder: ["jellyfin:a/1", "jellyfin:test/m", "jellyfin:a/2"])
        XCTAssertEqual(rail.map(\.row.id),
                       ["jellyfin:a|cw", "a-movies", "fav-movies", "test-movies", "fav-test", "a-tv", "playlist"])
    }

    func test_providerTileMenu_playVersion_onlyWithTwoVersions() {
        func titles(_ json: String) -> [String] {
            let item = JellyfinMediaMapper.item(JellyfinFixtures.decode(json), providerID: "jellyfin:srv",
                                                baseURL: JellyfinFixtures.baseURL)
            return menu(item).flatMap { $0 }.map(\.title)
        }
        XCTAssertTrue(titles(#"{"Id":"m1","Name":"Heat","Type":"Movie","MediaSourceCount":2}"#)
            .contains("Play Version"))
        XCTAssertFalse(titles(#"{"Id":"m1","Name":"Heat","Type":"Movie","MediaSourceCount":1}"#)
            .contains("Play Version"))
    }

    func test_sourceBadge_onlyWhileServersAreLabelled() {
        let jellyfin = MediaItemRef(providerID: "jellyfin:srv", itemID: "1")
        XCTAssertEqual(HomeViewController.sourceBadge(for: jellyfin, labelsServers: true), "Jellyfin")
        XCTAssertNil(HomeViewController.sourceBadge(for: jellyfin, labelsServers: false))
    }

    func test_sourceBadge_namesTheRegisteredServer() {
        let provider = StubMediaProvider(id: "jellyfin:named", kind: .jellyfin)
        MediaProviderRegistry.shared.register(provider)
        defer { MediaProviderRegistry.shared.unregister(providerID: provider.id) }
        let ref = MediaItemRef(providerID: provider.id, itemID: "1")
        XCTAssertEqual(HomeViewController.sourceBadge(for: ref, labelsServers: true), "Stub")
        XCTAssertEqual(HomeViewController.serverName(providerID: nil, kind: .jellyfin), "Stub")
    }

    /// Without an id, a kind with several servers must not name an arbitrary one.
    func test_serverName_withoutAnID_doesNotPickBlindlyAmongSeveral() {
        let registry = MediaProviderRegistry.shared
        let first = StubMediaProvider(id: "jellyfin:one", kind: .jellyfin)
        let second = StubMediaProvider(id: "jellyfin:two", kind: .jellyfin)
        registry.register(first)
        registry.register(second)
        defer { registry.unregister(providerID: first.id); registry.unregister(providerID: second.id) }

        XCTAssertEqual(HomeViewController.serverName(providerID: nil, kind: .jellyfin), "Jellyfin")
        XCTAssertEqual(HomeViewController.serverName(providerID: "jellyfin:two", kind: .jellyfin), "Stub (Jellyfin)",
                       "two servers with one name say their type")
        XCTAssertEqual(HomeViewController.serverName(providerID: "jellyfin:missing", kind: .jellyfin), "Jellyfin",
                       "a server no longer registered is not swapped for another of its kind")
    }

    // MARK: - Settings server headers

    func test_serverRunHeaders_suffixOnlyWhenNamesMatch() {
        XCTAssertEqual(SettingsContent.serverRunHeaders([("Media", .jellyfin), ("Media", .jellyfin)]),
                       ["Media (Jellyfin)", "Media (Jellyfin)"])
        XCTAssertEqual(SettingsContent.serverRunHeaders([("Den", .jellyfin), ("Office", .jellyfin)]),
                       ["Den", "Office"])
    }

    func test_sourceBadgeView_hidesWithoutText() {
        let badge = SourceBadgeView(style: .inline)
        XCTAssertTrue(badge.isHidden)
        badge.text = "Jellyfin"
        XCTAssertFalse(badge.isHidden)
        XCTAssertEqual(badge.accessibilityLabel, "Jellyfin")
        badge.text = nil
        XCTAssertTrue(badge.isHidden)
    }

    func test_hubHeader_showsAndClearsTheBadge() {
        let header = HubHeaderView(frame: CGRect(x: 0, y: 0, width: 800, height: 60))
        header.configure(title: "Continue Watching", style: .swiftUIInfiniteRow, sourceBadge: "Jellyfin")
        XCTAssertEqual(header.sourceBadgeText, "Jellyfin")
        header.configure(title: "Recently Added", style: .swiftUIInfiniteRow, sourceBadge: nil)
        XCTAssertNil(header.sourceBadgeText, "a reused header must not keep the last row's badge")
    }
}
