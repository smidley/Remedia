// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

@MainActor
final class VisionLibraryTests: XCTestCase {
    private let server = "jellyfin:srv"

    private func item(_ id: String, kind: MediaKind = .movie, title: String? = nil, year: Int? = nil, runtime: TimeInterval? = nil,
                      played: Bool = false, offset: TimeInterval = 0, watched: TimeInterval? = nil, show: String? = nil) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: server, itemID: id),
            kind: kind, title: title ?? id, sortTitle: nil, overview: nil, year: year, runtime: runtime,
            parentRef: nil, grandparentRef: show.map { MediaItemRef(providerID: server, itemID: $0) },
            episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: played, viewOffset: offset, isFavorite: false,
                                      lastViewedAt: watched.map { Date(timeIntervalSince1970: $0) }),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    private func defaults() -> UserDefaults {
        let name = "VisionLibraryTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func library(_ kind: MediaLibrary.LibraryKind) -> MediaLibrary {
        MediaLibrary(id: "lib", providerID: server, title: "Library", kind: kind)
    }

    func test_library_opensAToZ_unlessASortWasChosen() {
        let defaults = defaults()
        let movies = library(.movies)
        XCTAssertEqual(VisionLibraryModel.sort(for: movies, defaults: defaults), .titleAsc)
        defaults.set(LibrarySortOption.addedAtDesc.rawValue, forKey: VisionLibraryModel.sortKey(movies))
        XCTAssertEqual(VisionLibraryModel.sort(for: movies, defaults: defaults), .addedAtDesc, "the chosen sort is remembered")
        let other = MediaLibrary(id: "other", providerID: server, title: "Other", kind: .movies)
        XCTAssertEqual(VisionLibraryModel.sort(for: other, defaults: defaults), .titleAsc, "per library")
    }

    func test_library_continueWatching_isOffUnlessSwitchedOn_andListsFifteenAShowOnce() {
        let defaults = defaults()
        let shows = library(.shows)
        var episodes = (0..<20).map { item("e\($0)", kind: .episode, offset: 10, watched: TimeInterval(100 + $0), show: "show\($0)") }
        episodes.append(item("again", kind: .episode, offset: 10, watched: 9000, show: "show0"))
        let hub = MediaHub(id: "lib.continueWatching", providerID: server, title: "Continue Watching", style: .shelf, items: episodes)
        XCTAssertTrue(VisionLibraryModel.rows([hub], in: shows, defaults: defaults).isEmpty, "off unless switched on")
        RemediaLibrarySwitch.showsContinueWatching.set(true, defaults: defaults)
        let rows = VisionLibraryModel.rows([hub], in: shows, defaults: defaults)
        XCTAssertEqual(rows.first?.items.count, RemediaContinueWatching.libraryLimit)
        XCTAssertEqual(Set(rows.first?.items.map { $0.grandparentRef ?? $0.ref } ?? []).count, 15, "a show once")
        XCTAssertEqual(rows.first?.items.first?.ref.itemID, "again", "watched last first")
    }

    func test_library_showLibrary_listsCards_unlessPosterView() {
        let defaults = defaults()
        XCTAssertEqual(VisionLibraryModel.tile(in: library(.shows), defaults: defaults), .card)
        XCTAssertEqual(VisionLibraryModel.tile(in: library(.movies), defaults: defaults), .poster)
        RemediaLibrarySwitch.showsPosters.set(true, defaults: defaults)
        XCTAssertEqual(VisionLibraryModel.tile(in: library(.shows), defaults: defaults), .poster)
    }

    func test_library_collectionsRow_followsItsSwitch_fromAToZ() {
        let defaults = defaults()
        let boxes = [item("b", kind: .collection, title: "Beta"), item("a", kind: .collection, title: "Alpha")]
        XCTAssertEqual(VisionLibraryModel.collectionsRow(boxes, in: library(.movies), defaults: defaults).map(\.title), ["Alpha", "Beta"])
        RemediaLibrarySwitch.moviesCollectionsRow.set(false, defaults: defaults)
        XCTAssertTrue(VisionLibraryModel.collectionsRow(boxes, in: library(.movies), defaults: defaults).isEmpty)
    }

    func test_library_letter_jumpsToTheSumOfTheLettersBefore() {
        let counts = [LibraryFirstCharacter(title: "#", size: 2), LibraryFirstCharacter(title: "A", size: 5),
                      LibraryFirstCharacter(title: "B", size: 3)]
        XCTAssertEqual(VisionLibraryModel.offset(of: "B", in: counts), 7)
    }

    func test_collection_playTitle_saysTimeLeft() {
        let members = [item("a", year: 2001, runtime: 7200, played: true),
                       item("b", title: "Film B", year: 2003, runtime: 7200, offset: 1800)]
        let title = RemediaCollection.playTitle(members)
        XCTAssertTrue(title.contains("Resume") && title.contains("Film B") && title.contains("left"), title)
        let done = members.map { item($0.ref.itemID, runtime: 7200, played: true) }
        XCTAssertEqual(RemediaCollection.playTitle(done), "Play Again")
    }

    func test_collection_play_startsTheTitleToWatchNext_withTheFilmsAfterIt() {
        let members = [item("a", runtime: 7200, played: true), item("b", runtime: 7200), item("c", runtime: 7200)]
        guard case .films(let films, let place)? = RemediaCollection.start(members) else { return XCTFail("a film queue") }
        XCTAssertEqual(films.map(\.ref.itemID), ["a", "b", "c"])
        XCTAssertEqual(PlayQueue(entries: films, startingAt: place)?.current.ref.itemID, "b")
    }

    func test_aNetworkPage_listsItsTitlesAToZ() throws {
        let network = try XCTUnwrap(RemediaNetworks.all.first { $0.group == .service })
        func title(_ name: String, studio: String) -> RemediaNetworkTitle {
            RemediaNetworkTitle(item: item(name, kind: .show), studios: [studio], added: nil, rating: nil)
        }
        let listing = [title("Mango", studio: network.name), title("Apple", studio: network.name),
                       title("Zebra", studio: network.name), title("Other", studio: "Nobody Studios")]
        XCTAssertEqual(VisionNetworkModel.titles(of: network, among: listing).items.map(\.title), ["Apple", "Mango", "Zebra"])
        XCTAssertEqual(VisionNetworkModel.titles(of: network, among: listing).letters.map(\.title), ["A", "M", "Z"])
    }

    func test_playlist_playFromTheTop_asksOnlyWhenPartWatched() {
        XCTAssertNil(VisionPlaylistRules.continuePoint([item("a"), item("b")]))
        XCTAssertEqual(VisionPlaylistRules.continuePoint([item("a", played: true), item("b")]), 1)
    }

    func test_rowOfShows_isCards_unlessAFilmACollectionTwoEpisodesOfOneShow_orPosterView() {
        let a = item("a", kind: .show), b = item("b", kind: .show)
        XCTAssertTrue(VisionShowCard.isRow([a, b], posters: false))
        XCTAssertFalse(VisionShowCard.isRow([a, b], posters: true), "Poster View puts them back")
        XCTAssertFalse(VisionShowCard.isRow([a, item("m", kind: .movie)], posters: false))
        XCTAssertFalse(VisionShowCard.isRow([a, item("c", kind: .collection)], posters: false))
        XCTAssertFalse(VisionShowCard.isRow([], posters: false))
        let e1 = item("e1", kind: .episode, show: "a"), e2 = item("e2", kind: .episode, show: "a")
        XCTAssertFalse(VisionShowCard.isRow([e1, e2], posters: false), "two episodes of one show")
        XCTAssertTrue(VisionShowCard.isRow([e1, b], posters: false), "a lone episode stands for its show")
    }

    func test_loneEpisode_isDrawnAsItsShow() {
        let art = MediaArtwork(poster: nil, backdrop: URL(string: "https://x/show-backdrop"), thumbnail: nil, logo: nil)
        var episode = item("e1", kind: .episode, title: "Pilot", show: "a")
        episode = MediaItem(ref: episode.ref, kind: .episode, title: "Pilot", sortTitle: nil, overview: nil, year: nil, runtime: nil,
                            parentRef: nil, grandparentRef: episode.grandparentRef, seriesTitle: "The Show",
                            episodeNumber: 1, seasonNumber: 1, childProgress: nil, userState: episode.userState,
                            artwork: episode.artwork, parentArtwork: nil, grandparentArtwork: art)
        let shown = VisionShowCard.shown(episode)
        XCTAssertEqual(shown.kind, .show)
        XCTAssertEqual(shown.ref.itemID, "a")
        XCTAssertEqual(shown.title, "The Show")
        XCTAssertEqual(shown.artwork.backdrop, art.backdrop)
        let show = item("s", kind: .show)
        XCTAssertEqual(VisionShowCard.shown(show).ref, show.ref, "a show is itself")
    }

    func test_seerrRowOfSeries_isCards_andTheMarkIsAPlusOrAClockByRequestState() {
        func tmdb(_ id: String, kind: MediaKind, requested: Bool? = nil) -> MediaItem {
            var m = item(id, kind: kind)
            m = MediaItem(ref: MediaItemRef(providerID: TMDBMediaMapper.providerID, itemID: id), kind: kind, title: id, sortTitle: nil,
                          overview: nil, year: nil, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil,
                          seasonNumber: nil, childProgress: nil, userState: m.userState, artwork: m.artwork,
                          parentArtwork: nil, grandparentArtwork: nil)
            m.isRequested = requested
            return m
        }
        let series = [tmdb("t1", kind: .show), tmdb("t2", kind: .show, requested: true)]
        XCTAssertTrue(VisionShowCard.isRow(series, posters: false), "a series-only Seerr row is cards")
        XCTAssertFalse(VisionShowCard.isRow(series + [tmdb("f", kind: .movie)], posters: false))
        XCTAssertEqual(VisionRequestMark.state(for: series[0]), .plus)
        XCTAssertEqual(VisionRequestMark.state(for: series[1]), .requested)
        XCTAssertEqual(VisionRequestMark.state(for: series[0], asked: true), .requested, "asked from the app")
        XCTAssertNil(VisionRequestMark.state(for: item("own", kind: .show)), "a title the library has has no mark")
    }
}
