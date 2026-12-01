// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
import UIKit
@testable import Remedia

/// The switches that say what a movie library's page and a show library's page list: each page's own
/// Continue Watching row (off unless switched on), a movie library's Collections row (on unless switched
/// off), and shows as posters where they were wide cards (off unless switched on).
@MainActor
final class RemediaLibrarySwitchesTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    override func tearDown() async throws {
        for one in RemediaLibrarySwitch.allCases { UserDefaults.standard.removeObject(forKey: one.key) }
        try await super.tearDown()
    }

    // MARK: - The switches

    func test_eachSwitch_isAsTheAppComes_isKeptUnderItsKey_andStaysOnThisAppleTV() throws {
        XCTAssertEqual(RemediaLibrarySwitch.allCases.map(\.key), ["remediaMoviesContinueWatching", "remediaShowsContinueWatching",
                                                                  "remediaMoviesCollectionsRow", "remediaShowsPosters"])
        XCTAssertEqual(RemediaLibrarySwitch.allCases.filter(\.asTheAppComes), [.moviesCollectionsRow],
                       "Continue Watching and posters are off unless switched on; the Collections row is on unless switched off")
        let name = "remedia-library-switches-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        for one in RemediaLibrarySwitch.allCases {
            XCTAssertEqual(one.isOn(defaults: defaults), one.asTheAppComes, "\(one.key)")
            XCTAssertNil(defaults.object(forKey: one.key), "\(one.key): nothing is written until it is switched")
            one.set(!one.asTheAppComes, defaults: defaults)
            XCTAssertEqual(defaults.object(forKey: one.key) as? Bool, !one.asTheAppComes, "\(one.key): kept")
            XCTAssertEqual(one.isOn(defaults: defaults), !one.asTheAppComes, "\(one.key): read back")
            XCTAssertFalse(SyncCatalog.isSynced(one.key), "\(one.key): iCloud does not carry it")
        }
    }

    func test_whichRowsALibrarysPageLists_goByItsKind() throws {
        let name = "remedia-library-switches-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        func library(_ kind: MediaLibrary.LibraryKind) -> MediaLibrary {
            MediaLibrary(id: "lib", providerID: "jellyfin:x", title: "A library", kind: kind)
        }
        XCTAssertFalse(RemediaLibraryRows.listsContinueWatching(in: library(.movies), defaults: defaults))
        XCTAssertFalse(RemediaLibraryRows.listsContinueWatching(in: library(.shows), defaults: defaults))
        XCTAssertTrue(RemediaLibraryRows.listsContinueWatching(in: library(.mixed), defaults: defaults), "a mixed library is as it was")
        XCTAssertTrue(RemediaLibraryRows.listsCollectionsRow(in: library(.movies), defaults: defaults))

        RemediaLibrarySwitch.moviesContinueWatching.set(true, defaults: defaults)
        XCTAssertTrue(RemediaLibraryRows.listsContinueWatching(in: library(.movies), defaults: defaults))
        XCTAssertFalse(RemediaLibraryRows.listsContinueWatching(in: library(.shows), defaults: defaults), "each kind its own switch")
        RemediaLibrarySwitch.showsContinueWatching.set(true, defaults: defaults)
        XCTAssertTrue(RemediaLibraryRows.listsContinueWatching(in: library(.shows), defaults: defaults))

        RemediaLibrarySwitch.moviesCollectionsRow.set(false, defaults: defaults)
        XCTAssertFalse(RemediaLibraryRows.listsCollectionsRow(in: library(.movies), defaults: defaults))
        XCTAssertTrue(RemediaLibraryRows.listsCollectionsRow(in: library(.shows), defaults: defaults), "a show library keeps its row")
        XCTAssertTrue(RemediaLibraryRows.listsCollectionsRow(in: library(.mixed), defaults: defaults))
    }

    /// With Poster View on, a show library lists its shows as posters, and a row of shows anywhere is posters.
    func test_posterView_makesShowsPosters_inTheListAndInARowOfShows() {
        XCTAssertEqual(RemediaLibraryList.tile(in: .shows, collections: false), .card, "as the app comes")
        XCTAssertEqual(RemediaLibraryList.tile(in: .shows, collections: false, posters: true), .poster)
        XCTAssertEqual(RemediaLibraryList.tile(in: .movies, collections: false, posters: false), .poster)

        let shows = (0..<4).map { JellyfinFixtures.mediaItem("show-\($0)", kind: .show) }
        let row = HomeSectionData.hub(id: HomeSectionID(raw: "jellyfin:x|lib.recentlyAdded"), title: "Recently Added in Shows",
                                      items: shows, isContinueWatching: false, hubKey: nil, hubIdentifier: nil)
        XCTAssertTrue(RemediaShowCard.isRow(row), "premise: a row of shows is cards")
        RemediaLibrarySwitch.showsPosters.set(true)
        XCTAssertFalse(RemediaShowCard.isRow(row), "with Poster View on it is posters")
    }

    // MARK: - Settings

    private func signInPutBack() {
        let was = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        addTeardownBlock { @MainActor in
            if let was { UserDefaults.standard.set(was, forKey: JellyfinSession.accountKey) }
            else { UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey) }
        }
    }

    private func signIn() throws {
        let account = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "library-switches-test",
                                              serverName: "Den", userID: "u1", userName: "viewer")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
    }

    private func views<T: UIView>(_ type: T.Type, in view: UIView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }

    /// Settings, Appearance lists the four switches under the library's own rows, under a header for each
    /// kind of library, each with its words for the left panel, and each row sets its own switch.
    func test_settingsAppearance_hasTheLibrarySwitches_underTheLibrarysRows_withAJellyfinSignIn() throws {
        signInPutBack()
        let ids = ["moviesContinueWatching", "moviesCollectionsRow", "showsContinueWatching", "showsPosters"]
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        XCTAssertFalse(SettingsContent.remediaRows(for: .appearance).contains { ids.contains($0.id) }, "no server, no rows to switch")

        try signIn()
        let rows = SettingsContent.remediaRows(for: .appearance)
        let after = try XCTUnwrap(rows.firstIndex { $0.id == "recentRows" }, "Appearance lists the library's rows: \(rows.map(\.id))")
        XCTAssertEqual(rows[(after + 1)...].prefix(6).map(\.id),
                       ["hdr_Movie Libraries", ids[0], ids[1], "hdr_TV Show Libraries", ids[2], ids[3]])
        let switches: [String: RemediaLibrarySwitch] = [ids[0]: .moviesContinueWatching, ids[1]: .moviesCollectionsRow,
                                                        ids[2]: .showsContinueWatching, ids[3]: .showsPosters]
        let titles = ["Continue Watching", "Collections Row", "Continue Watching", "Poster View"]
        for (id, title) in zip(ids, titles) {
            let row = try XCTUnwrap(rows.first { $0.id == id })
            let its = try XCTUnwrap(switches[id])
            XCTAssertEqual(row.title, title)
            XCTAssertNotNil(SettingsDescriptorStore.remediaDescriptor(for: id), "\(id): the left panel says what it does")
            guard case .toggle(let get, let set, _) = row.kind else { XCTFail("\(id) is a switch"); continue }
            XCTAssertEqual(get(), its.asTheAppComes, "\(id): as the app comes")
            set(!its.asTheAppComes)
            XCTAssertEqual(its.isOn(), !its.asTheAppComes, "\(id) sets its own switch")
            XCTAssertEqual(RemediaLibrarySwitch.allCases.filter { $0.isOn() != $0.asTheAppComes }, [its], "\(id) sets no other")
            set(its.asTheAppComes)
        }
    }

    /// The new names fit their rows beside On and Off, in every language the app carries.
    func test_theSwitchesNames_fitTheirRows_inEveryLanguage() async throws {
        signInPutBack()
        try signIn()
        let settings = SettingsContainerViewController(rootPage: .appearance)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = settings
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
        }
        func row() -> SettingsCell? {
            settings.view.layoutIfNeeded()
            return views(SettingsCell.self, in: settings.view).first { row in
                views(UILabel.self, in: row).contains { $0.text == "Startup Video" }
            }
        }
        let end = ContinuousClock.now + .seconds(5)
        while row() == nil, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(20)) }
        let cell = try XCTUnwrap(row(), "Appearance shows a row to measure in")
        func fits(_ name: String, beside value: String) -> Bool {
            cell.configure(title: name, value: value, showsChevron: false, destructive: false)
            cell.layoutIfNeeded()
            guard let label = views(UILabel.self, in: cell).first(where: { $0.text == name }) else { return false }
            return label.bounds.width >= label.intrinsicContentSize.width
        }
        XCTAssertFalse(fits(String(repeating: "Poster View ", count: 8), beside: "Off"), "premise: a name the row has no room for is found cut")

        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(languages.count, 8, "premise: the app carries its languages: \(languages)")
        for language in languages {
            let bundle = language == "en" ? nil : try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            func shown(_ english: String) -> String { bundle?.localizedString(forKey: english, value: english, table: nil) ?? english }
            for name in ["Continue Watching", "Collections Row", "Poster View", "Movie Libraries", "TV Show Libraries"] {
                XCTAssertTrue(language == "en" || shown(name) != name, "\(language) shows the English of \(name)")
            }
            for name in ["Continue Watching", "Collections Row", "Poster View"] {
                for value in ["On", "Off"] {
                    XCTAssertTrue(fits(shown(name), beside: shown(value)), "\(language): \"\(shown(name))\" is cut beside \"\(shown(value))\"")
                }
            }
        }
    }

    // MARK: - A library's page

    private typealias Opened = (window: UIWindow, page: HomeViewController, list: UICollectionView)

    private func eventually(_ seconds: Double = 5, _ condition: () -> Bool) async {
        let end = ContinuousClock.now + .seconds(seconds)
        while !condition(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// The page's sections below its hero, top to bottom: its rows, the list's header and the list.
    private func sections(of list: UICollectionView) -> [String] {
        let source = list.dataSource as? UICollectionViewDiffableDataSource<HomeSectionID, HomeItemID>
        return (source?.snapshot().sectionIdentifiers ?? []).map { $0.raw.components(separatedBy: ".").last ?? $0.raw }
            .filter { $0 != "hero" }
    }

    /// A library's page on a Jellyfin server: twelve titles with no artwork, so no hero, the server's
    /// Continue Watching row and its Recently Added row, and `collections` collections.
    private func openedPage(_ kind: MediaLibrary.LibraryKind, collections: Int = 0) async throws -> Opened {
        let server = StubMediaProvider(id: "jellyfin:library-switches-\(kind)", kind: .jellyfin)
        let library = MediaLibrary(id: "lib", providerID: server.id, title: kind == .shows ? "Shows" : "Films", kind: kind)
        let titles = (0..<12).map { JellyfinFixtures.mediaItem("title-\($0)", kind: kind == .shows ? .show : .movie, providerID: server.id) }
        let watching = kind == .shows
            ? (0..<3).map { JellyfinFixtures.mediaItem("episode-\($0)", kind: .episode, providerID: server.id, grandparent: "title-\($0)") }
            : Array(titles.prefix(3))
        server.libraryList = [library]
        server.libraryItems = titles
        server.hubsByLibrary[library.id] = [
            MediaHub(id: "lib.continueWatching", providerID: server.id, title: "Continue Watching", style: .shelf, items: watching),
            MediaHub(id: "lib.recentlyAdded", providerID: server.id, title: "Recently Added in \(library.title)", style: .shelf,
                     items: Array(titles.prefix(6)))]
        server.collectionsByLibrary[library.id] = (0..<collections).map {
            JellyfinFixtures.mediaItem("collection-\($0)", kind: .collection, providerID: server.id)
        }
        MediaProviderRegistry.shared.register(server)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: server.id) }

        let page = HomeViewController(mode: .library(key: library.settingsKey, title: library.title), providerLibrary: library)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = screen
        window.backgroundColor = .black
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in window.isHidden = true }
        let list = try XCTUnwrap(page.view.subviews.compactMap { $0 as? UICollectionView }.first)
        await eventually {
            let sections = self.sections(of: list)
            return sections.contains("recentlyAdded") && sections.last == "grid" && list.numberOfItems(inSection: list.numberOfSections - 1) == 12
        }
        return (window, page, list)
    }

    private func expect(_ list: UICollectionView, _ expected: [String], _ message: String,
                        file: StaticString = #filePath, line: UInt = #line) async {
        await eventually { self.sections(of: list) == expected }
        XCTAssertEqual(sections(of: list), expected, message, file: file, line: line)
    }

    func test_aMovieLibrarysPage_listsItsContinueWatchingRow_onlyWithItsSwitchOn() async throws {
        let opened = try await openedPage(.movies)
        await expect(opened.list, ["recentlyAdded", "sortHeader", "grid"], "as the app comes, no Continue Watching row")
        RemediaLibrarySwitch.moviesContinueWatching.set(true)
        await expect(opened.list, ["continueWatching", "recentlyAdded", "sortHeader", "grid"], "switched on, the row is there")
        RemediaLibrarySwitch.showsContinueWatching.set(true)
        RemediaLibrarySwitch.moviesContinueWatching.set(false)
        await expect(opened.list, ["recentlyAdded", "sortHeader", "grid"], "the TV switch is not this page's")
    }

    func test_aShowLibrarysPage_listsItsContinueWatchingRow_onlyWithItsSwitchOn() async throws {
        let opened = try await openedPage(.shows)
        await expect(opened.list, ["recentlyAdded", "sortHeader", "grid"], "as the app comes, no Continue Watching row")
        RemediaLibrarySwitch.showsContinueWatching.set(true)
        await expect(opened.list, ["continueWatching", "recentlyAdded", "sortHeader", "grid"], "switched on, the row is there")
        RemediaLibrarySwitch.moviesContinueWatching.set(true)
        RemediaLibrarySwitch.showsContinueWatching.set(false)
        await expect(opened.list, ["recentlyAdded", "sortHeader", "grid"], "the movie switch is not this page's")
    }

    func test_aMovieLibrarysCollectionsRow_goesWithItsSwitch_andItsCollectionsViewStays() async throws {
        let opened = try await openedPage(.movies, collections: 4)
        await expect(opened.list, ["recentlyAdded", "collections", "sortHeader", "grid"], "as the app comes, the Collections row is there")
        RemediaLibrarySwitch.moviesCollectionsRow.set(false)
        await expect(opened.list, ["recentlyAdded", "sortHeader", "grid"], "switched off, the row goes")
        opened.page.setGridShowsCollections(true)
        await eventually { opened.list.numberOfItems(inSection: opened.list.numberOfSections - 1) == 4 }
        XCTAssertEqual(opened.list.numberOfItems(inSection: opened.list.numberOfSections - 1), 4, "the list's Collections view still lists them")
        RemediaLibrarySwitch.moviesCollectionsRow.set(true)
        opened.page.setGridShowsCollections(false)
        await expect(opened.list, ["recentlyAdded", "collections", "sortHeader", "grid"], "on again, the row is back")
    }

    func test_aShowLibrarysCollectionsRow_staysWithTheMovieSwitchOff() async throws {
        RemediaLibrarySwitch.moviesCollectionsRow.set(false)
        let opened = try await openedPage(.shows, collections: 2)
        await expect(opened.list, ["recentlyAdded", "collections", "sortHeader", "grid"], "the movie switch is not this page's")
    }

    /// The width of the list's first tile, as the list lays it out.
    private func firstTileWidth(_ list: UICollectionView) -> CGFloat? {
        list.collectionViewLayout.layoutAttributesForItem(at: IndexPath(item: 0, section: list.numberOfSections - 1))?.frame.width
    }

    /// The list's first tile as it is drawn, brought on screen.
    private func firstTile(_ list: UICollectionView) -> UICollectionViewCell? {
        let first = IndexPath(item: 0, section: list.numberOfSections - 1)
        list.scrollToItem(at: first, at: .top, animated: false)
        list.layoutIfNeeded()
        return list.cellForItem(at: first)
    }

    func test_posterView_makesAShowLibrarysListPosters_andCardsAgainWhenOff() async throws {
        let opened = try await openedPage(.shows)
        let cardWidth = try XCTUnwrap(firstTileWidth(opened.list))
        XCTAssertTrue(firstTile(opened.list) is RemediaShowCardCell, "premise: a show library's list is cards")

        RemediaLibrarySwitch.showsPosters.set(true)
        await eventually { (self.firstTileWidth(opened.list) ?? cardWidth) < cardWidth - 1 && self.firstTile(opened.list) is PosterCell }
        XCTAssertTrue(firstTile(opened.list) is PosterCell, "Poster View on: posters, \(String(describing: firstTile(opened.list)))")
        XCTAssertLessThan(try XCTUnwrap(firstTileWidth(opened.list)), cardWidth - 1, "laid out as posters, narrower than a card")
        XCTAssertEqual(opened.list.numberOfItems(inSection: opened.list.numberOfSections - 1), 12, "the list is all there")

        RemediaLibrarySwitch.showsPosters.set(false)
        await eventually { abs((self.firstTileWidth(opened.list) ?? 0) - cardWidth) < 1 && self.firstTile(opened.list) is RemediaShowCardCell }
        XCTAssertTrue(firstTile(opened.list) is RemediaShowCardCell, "off again: cards")
        XCTAssertEqual(try XCTUnwrap(firstTileWidth(opened.list)), cardWidth, accuracy: 1)
    }
}
