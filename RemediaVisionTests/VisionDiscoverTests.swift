// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

@MainActor
final class VisionDiscoverTests: XCTestCase {
    private let server = "jellyfin:srv"

    private func item(_ id: String, kind: MediaKind = .movie, title: String? = nil, year: Int? = nil,
                      played: Bool = false, offset: TimeInterval = 0) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: server, itemID: id),
            kind: kind, title: title ?? id, sortTitle: nil, overview: nil, year: year, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: played, viewOffset: offset, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    private func moodTiles(_ count: Int) -> [RemediaMoods.Tile] {
        RemediaMoods.all.prefix(count).map { RemediaMoods.Tile(mood: $0.key, count: 9, picture: nil) }
    }

    func test_search_underTwoLetters_isDiscover() {
        XCTAssertTrue(VisionSearchModel.showsDiscover(""))
        XCTAssertTrue(VisionSearchModel.showsDiscover("a"))
        XCTAssertTrue(VisionSearchModel.showsDiscover("  a  "), "spaces are not counted")
        XCTAssertFalse(VisionSearchModel.showsDiscover("ab"))
        XCTAssertFalse(VisionSearchModel.showsDiscover("a b"))
    }

    func test_search_recents_keepTenOpenedTitles_newestFirst_eachOnce() {
        var recents: [MediaItem] = []
        for index in 0..<12 { recents = VisionSearchModel.remembering(item("m\(index)"), in: recents) }
        recents = VisionSearchModel.remembering(item("m5"), in: recents)
        XCTAssertEqual(recents.count, 10)
        XCTAssertEqual(recents.first?.ref.itemID, "m5")
        XCTAssertEqual(Set(recents.map(\.ref)).count, 10)
    }

    func test_moodsRow_needsThreeCards() {
        func sections(_ moods: Int) -> [VisionDiscoverSection] {
            VisionDiscoverModel.sections(.init(moods: moodTiles(moods)))
        }
        XCTAssertFalse(sections(2).contains(.moods))
        XCTAssertTrue(sections(3).contains(.moods))
    }

    func test_discover_rowsStandInTheAppleTVsOrder() {
        let movies = RemediaNetworkPage.Row(id: "discover.unwatchedMovies", title: "Top Unwatched Movies", items: [item("a")])
        let shows = RemediaNetworkPage.Row(id: "discover.unwatchedShows", title: "Top Unwatched Shows", items: [item("b", kind: .show)])
        let seerr = RemediaNetworkPage.Row(id: "discover.trending", title: "Trending", items: [item("c")])
        let genres = RemediaGenres.all.prefix(3).map { RemediaGenres.Tile(genre: $0.key, count: 9, picture: nil) }
        let tiles = RemediaNetworks.all.prefix(1).map { RemediaNetworks.Tile(network: $0, count: 3, posters: []) }
        let input = VisionDiscoverModel.Input(
            recents: [item("r")], hasHoliday: true, moods: moodTiles(3), genres: genres, topRows: [movies, shows],
            seerrRows: [seerr], networks: tiles, studios: [])
        XCTAssertEqual(VisionDiscoverModel.sections(input),
                       [.recents, .holiday, .moods, .topRow(movies), .genres, .topRow(shows), .seerr(seerr), .networks])
    }

    func test_discover_journeysRow_isThereOnlyWhenTheySitOnThePage() {
        let tile = RemediaJourneys.Tile(journey: RemediaJourneys.all[0].key, count: 5, picture: nil)
        XCTAssertFalse(VisionDiscoverModel.sections(.init(journeys: [tile], journeysOnPage: false)).contains(.journeys))
        XCTAssertTrue(VisionDiscoverModel.sections(.init(journeys: [tile], journeysOnPage: true)).contains(.journeys))
    }

    func test_funnel_answerComesBackTicked() {
        let model = VisionFunnelModel(load: { [] }, episodes: { _ in [] })
        model.chooseKind(.show)
        model.chooseTime(60)
        model.goBack()
        XCTAssertEqual(model.step, .time)
        XCTAssertTrue(model.isChosen(minutes: 60))
        XCTAssertFalse(model.isChosen(minutes: 30))
        model.goBack()
        XCTAssertTrue(model.isChosen(kind: .show))
        model.chooseKind(.show)
        XCTAssertTrue(model.isChosen(minutes: 60), "the same answer again keeps the answers after it")
        model.goBack()
        model.chooseKind(.movie)
        XCTAssertFalse(model.isChosen(minutes: 60), "another answer forgets them")
    }

    func test_journeyPage_playSaysContinueWith() {
        let journey = RemediaJourneys.all[0]
        let stops = [item("f1", title: "First", year: 1990, played: true), item("f2", title: "Second", year: 1995),
                     item("f3", title: "Third", year: 2000)]
        let path = RemediaJourneys.Path(journey: journey, stops: stops)
        XCTAssertEqual(path.playLabel, "Continue with Second")
        XCTAssertEqual(path.plays?.ref.itemID, "f2")
        XCTAssertEqual(VisionJourneysModel.progress(of: path), 1.0 / 3.0, accuracy: 0.001)
        let fresh = RemediaJourneys.Path(journey: journey, stops: stops.map { item($0.ref.itemID, title: $0.title) })
        XCTAssertEqual(fresh.playLabel, "Start with First")
    }
}
