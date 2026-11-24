// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  IOSFixPassTests.swift
//  RemediaTests
//
//  The review fixes after stages 3b to 3d: the watched rule, library sorts, More Like This,
//  hero dedupe, extras order and a failing server.
//

import XCTest
@testable import Remedia

@MainActor
final class IOSFixPassTests: XCTestCase {
    private func item(_ id: String, kind: MediaKind = .movie, provider: String = "jellyfin:a", title: String? = nil, year: Int? = nil,
                      ids: [String: String]? = nil, played: Bool = false, offset: TimeInterval = 0, runtime: TimeInterval = 6000) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: provider, itemID: id), kind: kind, title: title ?? id, sortTitle: nil, overview: nil,
            year: year, runtime: runtime, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil,
            childProgress: nil,
            userState: MediaUserState(isPlayed: played, viewOffset: offset, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil, externalIDs: ids)
    }

    // MARK: - Watched rule

    func test_countsAsWatched_aResumePointOutranksTheWatchedFlag() {
        XCTAssertTrue(item("a", played: true).countsAsWatched)
        XCTAssertFalse(item("b", played: true, offset: 1800).countsAsWatched, "a rewatch in progress is not watched yet")
        XCTAssertFalse(item("c", played: false).countsAsWatched)
        XCTAssertFalse(item("d", played: true, offset: 10).countsAsWatched, "any partial progress counts, as tvOS's menu does")
        XCTAssertTrue(item("e", played: true, offset: 0).countsAsWatched)
    }

    func test_nextUp_skipsAWatchedEpisodeOnlyWithoutAResumePoint() {
        let rewatch = item("a", kind: .episode, played: true, offset: 1800)
        let unwatched = item("b", kind: .episode)
        XCTAssertEqual(MediaItem.nextUp(in: [rewatch, unwatched])?.ref.itemID, "a")
    }

    // MARK: - Sorts

    func test_librarySorts_aServerOffersWhatItCanApply() {
        XCTAssertEqual(IOSLibrarySorts.menu(offered: [.titleAsc, .addedAtDesc]), [.titleAsc, .addedAtDesc])
    }

    // MARK: - More Like This

    func test_moreLikeThis_defaultIsTheRelatedRow() async throws {
        let stub = StubMediaProvider()
        stub.relatedContent = RelatedContent(items: [item("r1")], collection: nil)
        let items = try await stub.moreLikeThis(for: MediaItemRef(providerID: "stub", itemID: "1"), kind: .movie)
        XCTAssertEqual(items.map(\.ref.itemID), ["r1"])
    }

    // MARK: - Extras

    func test_orderedExtras_trailersFirst_thenByKind() {
        func extra(_ id: String, _ subtype: ExtraSubtype) -> MediaItemDetail.Extra {
            MediaItemDetail.Extra(id: id, title: id, thumbnailURL: nil, duration: nil, playbackKey: id, providerID: "jellyfin:a", subtype: subtype)
        }
        let detail = MediaItemDetail(
            item: item("m"), tagline: nil, genres: [], studios: [], cast: [], directors: [], writers: [], chapters: [],
            mediaSources: [], trailerURL: nil, contentRating: nil, nextEpisode: nil, collections: [],
            extras: [extra("f", .featurette), extra("u", .unknown), extra("t1", .trailer), extra("b", .behindTheScenes), extra("t2", .trailer)])
        XCTAssertEqual(detail.orderedExtras.map(\.id), ["t1", "t2", "f", "b", "u"])
    }

    // MARK: - Hero dedupe

    func test_hero_deduplicated_sameTitleOnTwoServersIsOneSlide_theFirstCopy() {
        let selected = item("p1", title: "Dune", year: 2021, ids: ["tmdb": "438631", "imdb": "tt1160419"])
        let other = item("j1", provider: "jellyfin:s", title: "Dune", year: 2021, ids: ["tmdb": "438631"])
        let different = item("j2", provider: "jellyfin:s", title: "Heat", year: 1995, ids: ["tmdb": "949"])
        XCTAssertEqual(HomeHero.deduplicated([selected, other, different]).map(\.ref.itemID), ["p1", "j2"])
    }

    func test_hero_deduplicated_withoutSharedIds_matchesOnKindTitleAndYear() {
        let a = item("p1", title: "The  Dune", year: 2021)
        let b = item("j1", provider: "jellyfin:s", title: "the dune", year: 2021)
        let otherYear = item("j2", provider: "jellyfin:s", title: "The Dune", year: 1984)
        XCTAssertEqual(HomeHero.deduplicated([a, b, otherYear]).map(\.ref.itemID), ["p1", "j2"])
    }

    func test_hero_deduplicated_aMovieAndAShowSharingANumberAreDifferentTitles() {
        let movie = item("m", kind: .movie, ids: ["tmdb": "1"])
        let show = item("s", kind: .show, provider: "jellyfin:s", ids: ["tmdb": "1"])
        XCTAssertEqual(HomeHero.deduplicated([movie, show]).count, 2)
    }

    @MainActor
    func test_heroSource_dedupesAcrossServers() async {
        let first = StubMediaProvider(id: "jellyfin:a", kind: .jellyfin)
        let jf = StubMediaProvider(id: "jellyfin:s", kind: .jellyfin)
        func withArt(_ base: MediaItem) -> MediaItem {
            MediaItem(ref: base.ref, kind: base.kind, title: base.title, sortTitle: nil, overview: nil, year: base.year, runtime: nil,
                      parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                      userState: base.userState,
                      artwork: MediaArtwork(poster: nil, backdrop: URL(string: "http://x/a.jpg"), thumbnail: nil, logo: nil),
                      parentArtwork: nil, grandparentArtwork: nil, externalIDs: base.externalIDs)
        }
        first.ownedItemsResult = [withArt(item("p1", title: "Dune", ids: ["tmdb": "5"]))]
        jf.ownedItemsResult = [withArt(item("j1", provider: "jellyfin:s", title: "Dune", ids: ["tmdb": "5"])),
                               withArt(item("j2", provider: "jellyfin:s", title: "Heat", ids: ["tmdb": "6"]))]
        let sources = HomeHeroSources()
        sources.trendingTitles = { (1...5).map { TitleMatch(kind: .movie, externalIDs: ["tmdb": "\($0)"]) } }
        let items = await sources.trending(providers: [first, jf])
        XCTAssertEqual(items.map(\.ref.itemID), ["p1", "j2"])
    }

    // MARK: - A failing server

    private func library(_ id: String, provider: String) -> MediaLibrary {
        MediaLibrary(id: id, providerID: provider, title: "Lib \(id)", kind: .movies)
    }

    @MainActor
    func test_loader_aFailingServerDoesNotBlankTheOthers() async throws {
        let first = StubMediaProvider(id: "jellyfin:a", kind: .jellyfin)
        first.librariesError = MediaProviderError.unreachable
        let jf = StubMediaProvider(id: "jellyfin:s", kind: .jellyfin)
        jf.libraryList = [library("m", provider: "jellyfin:s")]
        jf.hubsByLibrary = ["m": [MediaHub(id: "m.recentlyAdded", providerID: "jellyfin:s", title: "R", style: .shelf, items: [item("j1", provider: "jellyfin:s")])]]
        let loader = HomeFeedLoader()
        var latest: HomeFeed.Assembled?
        loader.onChange = { latest = $0 }

        try await loader.load([first, jf])
        await loader.finishSecondary()

        XCTAssertEqual(latest?.shelves.map(\.id), ["jellyfin:s|m.recentlyAdded"])
        XCTAssertEqual(latest?.libraries.map(\.id), ["m"])
        XCTAssertEqual(latest?.failures.keys.sorted(), ["jellyfin:a"], "a server's error is for its part only")
    }

    @MainActor
    func test_loader_aFailureClearsWhenTheServerAnswersAgain() async throws {
        let first = StubMediaProvider(id: "jellyfin:a", kind: .jellyfin)
        first.librariesError = MediaProviderError.unreachable
        let jf = StubMediaProvider(id: "jellyfin:s", kind: .jellyfin)
        let loader = HomeFeedLoader()
        var latest: HomeFeed.Assembled?
        loader.onChange = { latest = $0 }
        try await loader.load([first, jf])
        await loader.finishSecondary()
        XCTAssertFalse(latest?.failures.isEmpty ?? true)

        first.librariesError = nil
        first.libraryList = [library("1", provider: "jellyfin:a")]
        try await loader.load([first, jf])
        await loader.finishSecondary()
        XCTAssertEqual(latest?.failures.count, 0)
        XCTAssertEqual(latest?.libraries.map(\.id), ["1"])
    }

    @MainActor
    func test_loader_aFailingSecondaryIsReportedToo() async throws {
        let first = StubMediaProvider(id: "jellyfin:a", kind: .jellyfin)
        first.libraryList = [library("1", provider: "jellyfin:a")]
        let jf = StubMediaProvider(id: "jellyfin:s", kind: .jellyfin)
        jf.librariesError = MediaProviderError.unauthorized
        let loader = HomeFeedLoader()
        var latest: HomeFeed.Assembled?
        loader.onChange = { latest = $0 }
        try await loader.load([first, jf])
        await loader.finishSecondary()
        XCTAssertEqual(latest?.failures.keys.sorted(), ["jellyfin:s"])
    }
}
