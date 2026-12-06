// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

/// A library's page as the Apple TV draws it: a top picture of its newest titles, its rows under it
/// with Recently Added left to the picture, the Collections row after the last Continue Watching or
/// recent row, every sort the server offers kept where the Apple TV keeps it, the Titles and
/// Collections views, and a cover set in type for a film or show with no poster.
@MainActor
final class VisionLibraryPageTests: XCTestCase {
    private let server = "jellyfin:srv"

    private func item(_ id: String, kind: MediaKind = .movie, title: String? = nil, year: Int? = nil,
                      backdrop: Bool = true) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: server, itemID: id),
            kind: kind, title: title ?? id, sortTitle: nil, overview: nil, year: year, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: backdrop ? URL(string: "https://example.invalid/\(id)/b") : nil,
                                  thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    private func hub(_ id: String, _ items: [MediaItem], title: String? = nil) -> MediaHub {
        MediaHub(id: id, providerID: server, title: title ?? id, style: .shelf, items: items)
    }

    private func defaults() -> UserDefaults {
        let name = "VisionLibraryPageTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private let movies = MediaLibrary(id: "lib", providerID: "jellyfin:srv", title: "Films", kind: .movies)

    // MARK: - Sort

    func test_aChosenSort_isKeptWhereTheAppleTVKeepsIt_byTheLibrarysSettingsKey() throws {
        let defaults = defaults()
        XCTAssertEqual(VisionLibraryModel.sort(for: movies, defaults: defaults), .titleAsc, "a library opens A to Z")
        VisionLibraryModel.setSort(.releaseDateAsc, for: movies, defaults: defaults)
        let data = try XCTUnwrap(defaults.data(forKey: "librarySortOptions"))
        let kept = try JSONDecoder().decode([String: LibrarySortOption].self, from: data)
        XCTAssertEqual(kept, [movies.settingsKey: .releaseDateAsc])
        VisionLibraryModel.setSort(.ratingDesc, for: MediaLibrary(id: "other", providerID: server, title: "O", kind: .shows),
                                   defaults: defaults)
        XCTAssertEqual(VisionLibraryModel.sort(for: movies, defaults: defaults), .releaseDateAsc, "each library its own")
    }

    func test_aSortTheAppleTVChose_opensTheLibraryHere() throws {
        let defaults = defaults()
        let data = try JSONEncoder().encode([movies.settingsKey: LibrarySortOption.addedAtAsc])
        defaults.set(data, forKey: "librarySortOptions")
        XCTAssertEqual(VisionLibraryModel.sort(for: movies, defaults: defaults), .addedAtAsc)
    }

    func test_theSortMenu_isEverySortTheServerOffers() {
        XCTAssertEqual(VisionLibraryModel.sorts(for: movies, provider: nil),
                       [.addedAtDesc, .addedAtAsc, .titleAsc, .titleDesc, .releaseDateDesc, .releaseDateAsc, .ratingDesc])
        let shows = MediaLibrary(id: "s", providerID: server, title: "Shows", kind: .shows)
        XCTAssertEqual(VisionLibraryModel.sorts(for: shows, provider: nil),
                       [.addedAtDesc, .addedAtAsc, .titleAsc, .titleDesc, .lastEpisodeAddedDesc, .ratingDesc])
    }

    func test_lettersJump_inATitleSortEitherWay_withNoFilter_andNotInTheCollectionsView() {
        let letters = [LibraryFirstCharacter(title: "A", size: 2), LibraryFirstCharacter(title: "B", size: 1)]
        XCTAssertTrue(VisionLibraryModel.jumpsByLetter(sort: .titleAsc, filtered: false, collectionsView: false, letters: letters))
        XCTAssertTrue(VisionLibraryModel.jumpsByLetter(sort: .titleDesc, filtered: false, collectionsView: false, letters: letters))
        XCTAssertFalse(VisionLibraryModel.jumpsByLetter(sort: .addedAtDesc, filtered: false, collectionsView: false, letters: letters))
        XCTAssertFalse(VisionLibraryModel.jumpsByLetter(sort: .titleAsc, filtered: true, collectionsView: false, letters: letters))
        XCTAssertFalse(VisionLibraryModel.jumpsByLetter(sort: .titleAsc, filtered: false, collectionsView: true, letters: letters))
    }

    // MARK: - Top picture and rows

    func test_theTopPicture_isTheRowsTitlesWithAWidePicture_notContinueWatchings_tenAtMost() {
        let watching = hub("lib.continueWatching", [item("w")])
        let recent = hub("lib.recentlyAdded", [item("n0", backdrop: false)] + (1...12).map { item("n\($0)") })
        let hero = VisionLibraryModel.hero([watching, recent])
        XCTAssertEqual(hero.map(\.ref.itemID), (1...10).map { "n\($0)" })
    }

    func test_underATopPicture_aMovieLibraryListsNoRecentlyAddedRow_andRecentRowsOffListsNone() {
        let defaults = defaults()
        let recent = hub("lib.recentlyAdded", [item("n")])
        let genre = hub("lib.genre.drama", [item("d")])
        XCTAssertEqual(VisionLibraryModel.rows([recent, genre], in: movies, underAHero: true, defaults: defaults).map(\.id),
                       ["lib.genre.drama"])
        XCTAssertEqual(VisionLibraryModel.rows([recent, genre], in: movies, underAHero: false, defaults: defaults).map(\.id),
                       ["lib.recentlyAdded", "lib.genre.drama"], "with no top picture the row is the only place they are")
        defaults.set(false, forKey: "showLibraryRecentRows")
        XCTAssertEqual(VisionLibraryModel.rows([recent, genre], in: movies, underAHero: false, defaults: defaults).map(\.id),
                       ["lib.genre.drama"])
    }

    func test_theCollectionsRow_standsAfterTheLastContinueWatchingOrRecentRow_andNotOverTheCollectionsView() {
        let defaults = defaults()
        RemediaLibrarySwitch.moviesContinueWatching.set(true, defaults: defaults)
        let rows = VisionLibraryModel.rows([hub("lib.genre.a", [item("g")]), hub("lib.continueWatching", [item("w")]),
                                            hub("lib.recentlyAdded", [item("n")]), hub("lib.genre.b", [item("h")])],
                                           in: movies, underAHero: false, defaults: defaults)
        let boxes = [item("c", kind: .collection, title: "C")]
        let sections = VisionLibraryModel.sections(rows: rows, collections: boxes, collectionsView: false)
        XCTAssertEqual(sections.map(\.id), ["lib.genre.a", "lib.continueWatching", "lib.recentlyAdded",
                                            VisionLibraryRow.collectionsID, "lib.genre.b"])
        XCTAssertFalse(VisionLibraryModel.sections(rows: rows, collections: boxes, collectionsView: true)
            .contains { $0.id == VisionLibraryRow.collectionsID })
        XCTAssertFalse(VisionLibraryModel.sections(rows: rows, collections: [], collectionsView: false)
            .contains { $0.id == VisionLibraryRow.collectionsID })
    }

    func test_aContinueWatchingRow_isDrawnWithContinueWatchingCards_onALibrarysPageAndANetworksPage() {
        XCTAssertTrue(VisionLibraryRow.isContinueWatching(id: "lib.continueWatching"))
        XCTAssertTrue(VisionLibraryRow.isContinueWatching(id: "netflix.continueWatching"), "a network's own row")
        XCTAssertFalse(VisionLibraryRow.isContinueWatching(id: "netflix.recentlyAdded"))
    }

    /// Episodes of twenty shows, each watched in progress, and one more of the first show, watched last.
    private func inProgress() -> [MediaItem] {
        func episode(_ id: String, show: String, watched: TimeInterval) -> MediaItem {
            MediaItem(ref: MediaItemRef(providerID: server, itemID: id), kind: .episode, title: id, sortTitle: nil, overview: nil,
                      year: nil, runtime: 1000, parentRef: nil, grandparentRef: MediaItemRef(providerID: server, itemID: show),
                      episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                      userState: MediaUserState(isPlayed: false, viewOffset: 10, isFavorite: false,
                                                lastViewedAt: Date(timeIntervalSince1970: watched)),
                      artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                      parentArtwork: nil, grandparentArtwork: nil)
        }
        return (0..<20).map { episode("e\($0)", show: "show\($0)", watched: TimeInterval(100 + $0)) }
            + [episode("again", show: "show0", watched: 9000)]
    }

    func test_rows_knowContinueWatchingByItsIdSuffix_andTrimItToFifteenAShowOnce() {
        let defaults = defaults()
        let shows = MediaLibrary(id: "lib", providerID: server, title: "Shows", kind: .shows)
        let watching = hub("lib.continueWatching", inProgress())
        let other = hub("lib.genre.continued", [item("c")])
        XCTAssertEqual(VisionLibraryModel.rows([watching, other], in: shows, defaults: defaults).map(\.id), ["lib.genre.continued"],
                       "a row that only says continue is no Continue Watching row")
        RemediaLibrarySwitch.showsContinueWatching.set(true, defaults: defaults)
        let rows = VisionLibraryModel.rows([watching, other], in: shows, defaults: defaults)
        XCTAssertEqual(rows.first?.items.count, RemediaContinueWatching.libraryLimit)
        XCTAssertEqual(rows.first?.items.first?.ref.itemID, "again", "watched last first, a show once")
    }

    func test_aNetworksContinueWatchingRow_isTrimmedToFifteenAShowOnce() throws {
        let network = try XCTUnwrap(RemediaNetworks.all.first)
        let row = RemediaNetworkPage.Row(id: "\(network.key).continueWatching", title: "Continue Watching", items: inProgress())
        let shown = VisionRowsPageModel.shown([row], of: .network(network), underAHero: true, recentRows: true)
        XCTAssertEqual(shown.first?.items.count, RemediaContinueWatching.libraryLimit)
        XCTAssertEqual(shown.first?.items.first?.ref.itemID, "again")
    }

    func test_theLetterMenu_followsTheSortsDirection() {
        let letters = [LibraryFirstCharacter(title: "#", size: 2), LibraryFirstCharacter(title: "A", size: 5),
                       LibraryFirstCharacter(title: "B", size: 3)]
        XCTAssertEqual(VisionLibraryModel.letterEntries(letters, descending: false).map(\.title), ["#", "A", "B"])
        let down = VisionLibraryModel.letterEntries(letters, descending: true)
        XCTAssertEqual(down.map(\.title), ["B", "A", "#"])
        XCTAssertEqual(down.map(\.offset), [0, 3, 8])
    }

    // MARK: - Cover set in type

    func test_aFilmOrShowWithNoPoster_wearsACoverOfItsTitleAndYear_onAMutedGround() {
        XCTAssertEqual(VisionTypeCover.words(for: item("f", title: " The Lantern ", year: 1998))?.title, "The Lantern")
        XCTAssertEqual(VisionTypeCover.words(for: item("f", title: "The Lantern", year: 1998))?.year, "1998")
        XCTAssertNil(VisionTypeCover.words(for: item("e", kind: .episode, title: "Pilot")), "an episode keeps its placeholder")
        let ground = VisionTypeCover.ground(red: 1, green: 0, blue: 0)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ground.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        XCTAssertLessThanOrEqual(s, RemediaTypeCoverRules.saturationCap + 0.001)
        XCTAssertTrue(RemediaTypeCoverRules.brightness.contains(b.rounded(toPlaces: 3)))
    }
}

private extension CGFloat {
    func rounded(toPlaces places: Int) -> CGFloat {
        let factor = pow(10, CGFloat(places))
        return (self * factor).rounded() / factor
    }
}
