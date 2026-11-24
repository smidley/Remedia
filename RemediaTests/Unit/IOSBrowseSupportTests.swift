// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  IOSBrowseSupportTests.swift
//  RemediaTests
//
//  The small rules the iOS browse screens lean on: the playback gate, show and season stubs,
//  hub families, sort mapping and episode order.
//

import XCTest
@testable import Remedia

final class IOSBrowseSupportTests: XCTestCase {
    private func episode(_ id: String, provider: String = "jellyfin:a", number: Int? = nil, season: Int? = nil) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: provider, itemID: id), kind: .episode, title: "Ep \(id)", sortTitle: nil,
            overview: nil, year: 2020, runtime: 1800,
            parentRef: MediaItemRef(providerID: provider, itemID: "season1"),
            grandparentRef: MediaItemRef(providerID: provider, itemID: "show1"),
            seriesTitle: "The Show", episodeNumber: number, seasonNumber: season, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: URL(string: "http://x/still.jpg"), logo: nil),
            parentArtwork: MediaArtwork(poster: URL(string: "http://x/season.jpg"), backdrop: nil, thumbnail: nil, logo: nil),
            grandparentArtwork: MediaArtwork(poster: URL(string: "http://x/show.jpg"), backdrop: URL(string: "http://x/art.jpg"),
                                             thumbnail: nil, logo: nil))
    }

    // MARK: - Gate

    func test_playbackGate_jellyfinPlays() {
        XCTAssertTrue(IOSPlaybackGate.canPlay(MediaItemRef(providerID: "jellyfin:s", itemID: "1")))
        XCTAssertFalse(IOSPlaybackGate.canPlay(MediaItemRef(providerID: "iptv:x", itemID: "1")))
    }

    func test_playlistQueue_keepsOrderAndPosition_andNamesRepeatsApart() {
        let a = episode("a", provider: "jellyfin:s"), b = episode("b", provider: "jellyfin:s")
        let queue = PlayQueue(entries: [a, b, a], startingAt: 2)!.playlistQueue
        XCTAssertEqual(queue.entries.map(\.item.ref.itemID), ["a", "b", "a"])
        XCTAssertEqual(Set(queue.entries.map(\.entryID)).count, 3)
        XCTAssertEqual(queue.index, 2)
        XCTAssertEqual(queue.current.item.ref.itemID, "a")
    }

    // MARK: - Stubs

    func test_showAndSeasonStubs_openTheirOwnDetail() {
        let ep = episode("e1", number: 1, season: 2)
        let show = ep.showStub
        XCTAssertEqual(show?.ref, MediaItemRef(providerID: "jellyfin:a", itemID: "show1"))
        XCTAssertEqual(show?.kind, .show)
        XCTAssertEqual(show?.title, "The Show")
        XCTAssertEqual(show?.artwork.poster?.lastPathComponent, "show.jpg")
        let season = ep.seasonStub
        XCTAssertEqual(season?.ref.itemID, "season1")
        XCTAssertEqual(season?.kind, .season)
        XCTAssertEqual(season?.seasonNumber, 2)
        XCTAssertEqual(season?.parentRef?.itemID, "show1")
    }

    func test_showStub_ofASeasonIsItsParent_andMoviesHaveNone() {
        let season = episode("e1", season: 1).seasonStub!
        XCTAssertEqual(season.showStub?.ref.itemID, "show1")
        XCTAssertNil(JellyfinFixtures.mediaItem("m").showStub)
        XCTAssertNil(JellyfinFixtures.mediaItem("m").seasonStub)
    }

    func test_logoOwner() {
        let ep = episode("e1")
        XCTAssertEqual(ep.logoOwner.itemID, "show1")
        XCTAssertEqual(ep.seasonStub?.logoOwner.itemID, "show1")
        XCTAssertEqual(JellyfinFixtures.mediaItem("m").logoOwner.itemID, "m")
    }

    // MARK: - Hubs, sorts, order

    func test_hubFamily_isMatchedOnTheIdentifier() {
        func hub(_ id: String) -> MediaHub { MediaHub(id: id, providerID: "p", title: "t", style: .shelf, items: []) }
        XCTAssertTrue(hub("home.continue").isContinueWatchingFamily)
        XCTAssertTrue(hub("m.continueWatching").isContinueWatchingFamily)
        XCTAssertTrue(hub("home.ondeck").isContinueWatchingFamily)
        XCTAssertTrue(hub("movie.inprogress.1").isContinueWatchingFamily)
        XCTAssertFalse(hub("movie.recentlyadded.1").isContinueWatchingFamily)
    }

    func test_librarySort_mapsToTheSeamsSort() {
        XCTAssertEqual(LibrarySortOption.titleAsc.seamSort, .titleAsc)
        XCTAssertEqual(LibrarySortOption.addedAtDesc.seamSort, .addedAtDesc)
        XCTAssertEqual(LibrarySortOption.releaseDateDesc.seamSort, .releaseDateDesc)
        XCTAssertEqual(LibrarySortOption.ratingDesc.seamSort, .ratingDesc)
        XCTAssertEqual(LibrarySortOption.lastEpisodeAddedDesc.seamSort, .lastContentAddedDesc)
    }

    func test_children_orderByNumber_keepingServerOrderWithoutOne() {
        let items = [episode("c", number: 3), episode("a", number: 1), episode("b", number: 2)]
        XCTAssertEqual(items.sortedByNumber().map(\.ref.itemID), ["a", "b", "c"])
        let seasons = [episode("s2", season: 2), episode("s0", season: 0), episode("s1", season: 1)]
        XCTAssertEqual(seasons.sortedByNumber().map(\.ref.itemID), ["s0", "s1", "s2"])
        let unnumbered = [episode("x"), episode("y")]
        XCTAssertEqual(unnumbered.sortedByNumber().map(\.ref.itemID), ["x", "y"])
    }

    func test_nextUp_resumePointFirst_thenFirstUnwatched_thenFirst() {
        func ep(_ id: String, played: Bool = false, offset: TimeInterval = 0) -> MediaItem {
            var item = episode(id)
            item.userState = MediaUserState(isPlayed: played, viewOffset: offset, isFavorite: false, lastViewedAt: nil)
            return item
        }
        XCTAssertEqual(MediaItem.nextUp(in: [ep("a", played: true), ep("b"), ep("c", offset: 600)])?.ref.itemID, "c")
        XCTAssertEqual(MediaItem.nextUp(in: [ep("a", played: true), ep("b"), ep("c")])?.ref.itemID, "b")
        XCTAssertEqual(MediaItem.nextUp(in: [ep("a", played: true), ep("b", played: true)])?.ref.itemID, "a")
        XCTAssertNil(MediaItem.nextUp(in: []))
    }

    func test_sidebarOrder_serversThenMoviesThenTitle() {
        func lib(_ id: String, _ title: String, _ kind: MediaLibrary.LibraryKind, _ provider: String) -> MediaLibrary {
            MediaLibrary(id: id, providerID: provider, title: title, kind: kind)
        }
        let all = [lib("1", "Zeta", .shows, "jellyfin:s"), lib("2", "TV", .shows, "jellyfin:a"), lib("3", "Movies 10", .movies, "jellyfin:a"),
                   lib("4", "Movies 2", .movies, "jellyfin:a"), lib("5", "Films", .mixed, "jellyfin:e2")]
        let ordered = all.sidebarOrder(servers: ["jellyfin:a", "jellyfin:s", "jellyfin:e2"])
        XCTAssertEqual(ordered.map(\.id), ["4", "3", "2", "1", "5"], "Movies 2 before Movies 10 (standard compare)")
    }

    func test_languageLabel_namesACode_andLeavesANameAlone() {
        let english = Locale(identifier: "en_US")
        XCTAssertEqual(LanguageLabel.display("eng", locale: english), "English")
        XCTAssertEqual(LanguageLabel.display("fr", locale: english), "French")
        XCTAssertEqual(LanguageLabel.display("English", locale: english), "English")
        XCTAssertEqual(LanguageLabel.display("Portuguese (Brazil)", locale: english), "Portuguese (Brazil)")
    }
}
