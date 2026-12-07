// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

/// A network's, a genre's and a mood's page, as the Apple TV draws them: a top picture, the rows,
/// the badge's count, and All Titles with its letters.
@MainActor
final class VisionRowsPageTests: XCTestCase {
    private let server = "jellyfin:srv"

    private func title(_ id: String, kind: MediaKind = .movie, added: String? = nil, rating: Double? = nil,
                       genres: [String] = [], studio: String = "", backdrop: Bool = false, played: Bool = false) -> RemediaNetworkTitle {
        let item = MediaItem(
            ref: MediaItemRef(providerID: server, itemID: id), kind: kind, title: id, sortTitle: nil, overview: nil,
            year: nil, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: played, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: backdrop ? URL(string: "https://x/\(id)") : nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil, genres: genres)
        return RemediaNetworkTitle(item: item, studios: [studio], added: added, rating: rating)
    }

    private func seerr(_ id: String) -> MediaItem {
        let item = title(id).item
        return MediaItem(ref: MediaItemRef(providerID: RemediaSeerrRows.providerID, itemID: "movie:\(id)"), kind: .movie, title: id,
                         sortTitle: nil, overview: nil, year: nil, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil,
                         seasonNumber: nil, childProgress: nil, userState: item.userState, artwork: item.artwork,
                         parentArtwork: nil, grandparentArtwork: nil)
    }

    private var network: RemediaNetwork { RemediaNetworks.all.first { $0.group == .service }! }

    /// Seven rated dramas of the network, one in progress.
    private func networkTitles() -> [RemediaNetworkTitle] {
        (1...7).map { title("t\($0)", added: "2026-0\($0)-01", rating: Double($0), genres: ["Drama"], studio: network.name, backdrop: true) }
    }

    func test_aNetworksPage_underATopPicture_listsContinueWatchingTopRatedAndItsGenres_notRecentlyAdded() {
        let titles = networkTitles()
        let rows = VisionRowsPageModel.libraryRows(of: .network(network), titles: titles, watching: [titles[2].item])
        let key = network.key
        XCTAssertEqual(VisionRowsPageModel.shown(rows, of: .network(network), underAHero: true, recentRows: true).map(\.id),
                       ["\(key).continueWatching", "\(key).topRated", "\(key).genre.Drama"])
        XCTAssertEqual(VisionRowsPageModel.shown(rows, of: .network(network), underAHero: false, recentRows: true).map(\.id),
                       ["\(key).continueWatching", "\(key).recentlyAdded", "\(key).topRated", "\(key).genre.Drama"],
                       "with no top picture its Recently Added row is the only place its newest are")
        XCTAssertFalse(VisionRowsPageModel.shown(rows, of: .network(network), underAHero: false, recentRows: false)
            .contains { $0.id.hasSuffix("recentlyAdded") }, "the Recent Rows switch takes it off too")
    }

    func test_aGenresPage_listsTopUnwatchedMoviesThenShows() throws {
        let genre = try XCTUnwrap(RemediaGenres.genre(key: "drama"))
        let titles = [title("m1", rating: 8, genres: ["Drama"]), title("s1", kind: .show, rating: 9, genres: ["Drama"]),
                      title("m2", rating: 9, genres: ["Drama"], played: true), title("c1", genres: ["Comedy"])]
        let rows = VisionRowsPageModel.libraryRows(of: .way(.genre(genre)), titles: RemediaWayIn.genre(genre).titles(among: titles), watching: [])
        XCTAssertEqual(rows.map(\.id), ["drama.unwatchedMovies", "drama.unwatchedShows"])
        XCTAssertEqual(rows.first?.items.map(\.ref.itemID), ["m1"], "a watched film is not in it, nor is another genre's")
    }

    func test_theTopPicture_isTheNewestTitlesWithAWidePicture_tenAtMost() {
        var titles = (1...12).map { title("t\($0)", added: String(format: "2026-01-%02d", $0), backdrop: true) }
        titles.append(title("bare", added: "2026-02-01"))
        let top = VisionRowsPageModel.topPicture(of: titles)
        XCTAssertEqual(top.count, 10)
        XCTAssertEqual(top.first?.ref.itemID, "t12", "the newest first; a title with no wide picture is passed over")
    }

    func test_aHolidaysTopPicture_isItsBestRatedFilms_asOnTheAppleTV() {
        let titles = [title("newShow", kind: .show, added: "2026-12-01", rating: 9.5, backdrop: true),
                      title("newFilm", added: "2026-11-30", rating: 6, backdrop: true),
                      title("bestFilm", added: "2026-01-01", rating: 8.4, backdrop: true),
                      title("goodFilm", added: "2026-02-01", rating: 7.9, backdrop: true)]
        XCTAssertEqual(VisionRowsPageModel.topPicture(ofHoliday: titles).map(\.ref.itemID), ["bestFilm", "goodFilm", "newFilm"],
                       "its films alone, the best rated first, as the section's large card is a film")
        let showsOnly = [title("a", kind: .show, rating: 7, backdrop: true), title("b", kind: .show, rating: 9, backdrop: true)]
        XCTAssertEqual(VisionRowsPageModel.topPicture(ofHoliday: showsOnly).map(\.ref.itemID), ["b", "a"],
                       "a holiday with no film takes its series, still the best rated first")
    }

    func test_theBadgesCount_saysTitlesInTheLibrary_andInAllWhenSeerrListsMore() {
        XCTAssertEqual(VisionRowsPageModel.countLine(own: 1, inAll: nil), "1 title in your library")
        XCTAssertEqual(VisionRowsPageModel.countLine(own: 38, inAll: nil), "38 titles in your library")
        XCTAssertEqual(VisionRowsPageModel.countLine(own: 38, inAll: 120), "38 in your library, 120 in all")
        XCTAssertEqual(VisionRowsPageModel.countLine(own: 38, inAll: 20), "38 titles in your library")
    }

    func test_allTitles_isAToZ_withItsLetters() async {
        let titles = [title("Mango"), title("Apple"), title("Zebra")]
        guard case .plain(let items, let letters) = await VisionRowsPageModel.list(titles, by: .titleAsc, judges: false) else {
            return XCTFail("a plain list")
        }
        XCTAssertEqual(items.map(\.title), ["Apple", "Mango", "Zebra"])
        XCTAssertEqual(letters.map(\.title), ["A", "M", "Z"])
    }

    func test_aProfileWithLimits_isShownOnlySeerrsTitlesThatWereJudged_andNoLetters() async {
        let own = [title("Apple")]
        let listed = own + [RemediaNetworkTitle(item: seerr("Banana"), studios: [], added: nil, rating: nil),
                            RemediaNetworkTitle(item: seerr("Cherry"), studios: [], added: nil, rating: nil)]
        var judged: [String] = []
        let list = await VisionRowsPageModel.list(listed, by: .titleAsc, judges: true,
                                                  judge: { judged += $0.map(\.title) },
                                                  shows: { $0.title != "Banana" })
        guard case .judged(let pages) = list else { return XCTFail("a judged list, with no letters") }
        XCTAssertTrue(judged.isEmpty, "nothing is judged before the page asks")
        let first = await pages.page(Page(offset: 0, limit: 60))
        XCTAssertEqual(first.items.map(\.title), ["Apple", "Cherry"], "a title over the limit is left out")
        XCTAssertEqual(judged, ["Apple", "Banana", "Cherry"])
        guard case .plain = await VisionRowsPageModel.list(own, by: .titleAsc, judges: true) else {
            return XCTFail("a list with nothing of Seerr's is not judged")
        }
    }

    func test_twoOverlappingAsksForMore_appendTheNextPageOnce() async {
        let titles = (0..<200).map { seerr("s\($0)") }
        let list = RemediaJudgedList(titles, judge: { _ in try? await Task.sleep(for: .milliseconds(50)) }, shows: { _ in true })
        let loader = VisionRowsPageLoader(subject: .network(network))
        await loader.show(.judged(list))
        XCTAssertEqual(loader.items?.count, 60)
        async let first: Void = loader.more()
        async let second: Void = loader.more()
        _ = await (first, second)
        let ids = loader.items?.map(\.ref.itemID) ?? []
        XCTAssertEqual(ids.count, Set(ids).count, "no title twice")
        XCTAssertEqual(ids.count, 120, "the grid reaching its end twice asks for one page")
    }

    func test_aListSwappedWhileAPageIsAskedFor_stillLoadsTheNewListsFirstPage() async {
        let old = RemediaJudgedList((0..<200).map { seerr("old\($0)") },
                                    judge: { _ in try? await Task.sleep(for: .milliseconds(50)) }, shows: { _ in true })
        let new = RemediaJudgedList((0..<200).map { seerr("new\($0)") }, judge: { _ in }, shows: { _ in true })
        let loader = VisionRowsPageLoader(subject: .network(network))
        await loader.show(.judged(old))
        async let paging: Void = loader.more()
        await Task.yield()
        await loader.show(.judged(new))
        _ = await paging
        let ids = loader.items?.map(\.ref.itemID) ?? []
        XCTAssertEqual(ids.count, 60, "a sort change or new limits during paging shows the new list's first page")
        XCTAssertTrue(ids.allSatisfy { $0.contains("new") })
    }

    func test_comingBackToThePage_doesNotReadItAgain_untilTheWatchStateOrTheSignInChanges() async throws {
        let genre = try XCTUnwrap(RemediaGenres.genre(key: "drama"))
        let loader = VisionRowsPageLoader(subject: .way(.genre(genre)))
        func provider() -> JellyfinProvider {
            JellyfinProvider(serverID: "srv", displayName: "NAS", userID: "u1",
                             client: JellyfinClient(baseURL: URL(string: "https://jellyfin.invalid")!, token: "tok",
                                                    transport: { _ in throw URLError(.notConnectedToInternet) }))
        }
        let server = provider()
        await loader.load(server: server, libraries: [], watching: [], sort: .titleAsc, revision: 0)
        XCTAssertEqual(loader.own, 0)
        await loader.load(server: server, libraries: [], watching: [], sort: .titleAsc, revision: 0)
        XCTAssertEqual(loader.reads, 1, "back from a title's page, the visit's answer stands")
        await loader.load(server: server, libraries: [], watching: [], sort: .titleAsc, revision: 1)
        XCTAssertEqual(loader.reads, 2, "a watch mark reads it again")
        await loader.load(server: provider(), libraries: [], watching: [], sort: .titleAsc, revision: 1)
        XCTAssertEqual(loader.reads, 3, "another sign-in reads it again")
    }
}
