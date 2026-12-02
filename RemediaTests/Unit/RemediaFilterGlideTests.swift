// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaFilterGlideTests.swift
//  RemediaTests
//
//  When a library's filter changes, the posters on screen that the new list keeps glide
//  to their new places, tracked by the title, and the posters new to the screen fade in.
//
//  The page's own tests open a movie library's page on a stand-in server of sixty titles, with a
//  Genre menu of five: Sci-Fi lists titles 0, 3, 7 and 59, Horror titles 7, 1 and 30, Silent none,
//  Half titles 0 and 5, and Long a hundred, titles 30 to 129 (for a library of 130). A title here
//  has no picture, so its poster shows its name, which is how a test reads what a place in the list
//  holds. The page is in a window of the test's own that never takes focus: focus is in the View
//  button's menu when a filter is chosen, never in the list. One test asks where focus can go, and
//  its window is the key one.
//

import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaFilterGlideTests: XCTestCase {
    private let server = FakeJellyfinServer()
    private var wasReduced: (() -> Bool)!

    override func setUp() async throws {
        wasReduced = RemediaMotion.isReduced
        RemediaMotion.isReduced = { false }
    }

    override func tearDown() async throws {
        RemediaMotion.isReduced = wasReduced
        RemediaFilterGlide.wait = RemediaMotion.settle
    }

    // MARK: - The rule

    private func ref(_ id: String) -> MediaItemRef { MediaItemRef(providerID: "jellyfin:srv", itemID: id) }

    func test_aTitleThatWasOnScreenElsewhere_glidesFromThere() {
        let before = [ref("alien"): CGPoint(x: 900, y: 200)]
        XCTAssertEqual(RemediaFilterGlide.move(of: ref("alien"), at: CGPoint(x: 150, y: 200), from: before),
                       .glides(from: CGVector(dx: 750, dy: 0)), "from fourth place to first: it starts 750 pt to the right of its place")
        XCTAssertEqual(RemediaFilterGlide.move(of: ref("alien"), at: CGPoint(x: 900, y: 645), from: before),
                       .glides(from: CGVector(dx: 0, dy: -445)), "a row down: it starts a row above its place")
    }

    func test_aTitleWhereItWas_stays_andOneThatWasNotOnScreen_fadesIn() {
        let before = [ref("alien"): CGPoint(x: 900, y: 200)]
        XCTAssertEqual(RemediaFilterGlide.move(of: ref("alien"), at: CGPoint(x: 900, y: 200), from: before), .stays)
        XCTAssertEqual(RemediaFilterGlide.move(of: ref("alien"), at: CGPoint(x: 900.2, y: 200), from: before), .stays,
                       "a fraction of a point is no move")
        XCTAssertEqual(RemediaFilterGlide.move(of: ref("arrival"), at: CGPoint(x: 900, y: 200), from: before), .fadesIn,
                       "another title in the place: tracked by the title, not by the place")
    }

    // MARK: - The glide, on a list of the test's own

    @MainActor
    private final class Shelf: NSObject, UICollectionViewDataSource {
        var count = 0
        /// How many times a test's held list gave way to the emptied one.
        var emptied = 0
        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { count }
        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            collectionView.dequeueReusableCell(withReuseIdentifier: "tile", for: indexPath)
        }
    }

    /// A window of the test's own with `root` in it, on screen: a motion is made only in a window the
    /// screen has drawn. Never key unless it is to take focus, which is in the key window alone.
    @discardableResult
    private func shown(_ root: UIViewController, takingFocus: Bool = false) async throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let own = UIWindow(windowScene: scene)
        own.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        own.overrideUserInterfaceStyle = .dark
        own.rootViewController = root
        if takingFocus { own.makeKeyAndVisible() } else { own.isHidden = false }
        addTeardownBlock { @MainActor in own.isHidden = true }
        await until { own.layer.presentation() != nil }
        XCTAssertNotNil(own.layer.presentation(), "premise: the screen has drawn the test's window")
        return own
    }

    /// A list of tiles 100 pt square, six to a row, on screen.
    private func shelf(of count: Int) async throws -> (list: UICollectionView, tiles: Shelf) {
        let layout = UICollectionViewFlowLayout()
        layout.itemSize = CGSize(width: 100, height: 100)
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 0
        layout.sectionInset = .zero
        let list = UICollectionView(frame: CGRect(x: 0, y: 0, width: 600, height: 300), collectionViewLayout: layout)
        list.contentInsetAdjustmentBehavior = .never
        list.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "tile")
        let tiles = Shelf()
        tiles.count = count
        list.dataSource = tiles
        let host = UIViewController()
        host.view.addSubview(list)
        try await shown(host)
        list.layoutIfNeeded()
        return (list, tiles)
    }

    private func grid(_ ids: [String]) -> [HomeSectionData] { [.grid(items: ids.map { JellyfinFixtures.mediaItem($0) })] }

    private func tile(_ place: Int, in list: UICollectionView) throws -> UICollectionViewCell {
        try XCTUnwrap(list.cellForItem(at: IndexPath(item: place, section: 0)), "no tile in place \(place)")
    }

    private func middles(of places: Range<Int>, in list: UICollectionView) throws -> [CGPoint] {
        try places.map { try XCTUnwrap(list.layoutAttributesForItem(at: IndexPath(item: $0, section: 0)), "no place \($0)").center }
    }

    /// The heart of it: each title's own cell starts where the title stood and ends in its place,
    /// its frame its place in the new list all along; a glide can be ended where it lands; and with
    /// no place to start from nothing moves.
    func test_aGlide_startsEachTitleWhereItStood_leavesEachCellInItsPlace_andCanBeEndedThere() async throws {
        let (list, tiles) = try await shelf(of: 4)
        let glide = RemediaFilterGlide()
        let was = try middles(of: 0..<4, in: list)
        XCTAssertTrue(glide.holds(list, showing: grid(["a", "b", "c", "d"]), emptied: {}), "a list with titles on screen is held")
        let before = try XCTUnwrap(glide.places(in: list, showing: grid(["a", "b", "c", "d"])), "where each title stands")
        XCTAssertEqual(before, [ref("a"): was[0], ref("b"): was[1], ref("c"): was[2], ref("d"): was[3]])

        tiles.count = 3
        list.reloadData()
        list.layoutIfNeeded()
        let now = grid(["c", "a", "e"])
        let isNow = try middles(of: 0..<3, in: list)
        XCTAssertNotEqual(was[2], isNow[0], "premise: third place and first are two places")
        let fromThird = CGVector(dx: was[2].x - isNow[0].x, dy: was[2].y - isNow[0].y)
        let fromFirst = CGVector(dx: was[0].x - isNow[1].x, dy: was[0].y - isNow[1].y)

        let moving = glide.stage(from: before, in: list, showing: now)
        let c = try tile(0, in: list), a = try tile(1, in: list), e = try tile(2, in: list)
        XCTAssertEqual(Set(moving.map { ObjectIdentifier($0) }), Set([c, a, e].map { ObjectIdentifier($0) }), "all three move")
        XCTAssertEqual(c.center, isNow[0], "a cell's frame is its place in the new list")
        XCTAssertEqual(c.transform, CGAffineTransform(translationX: fromThird.dx, y: fromThird.dy),
                       "the title kept from third place is shown where it stood")
        XCTAssertEqual(a.transform, CGAffineTransform(translationX: fromFirst.dx, y: fromFirst.dy),
                       "and so is the one from first place, now second")
        XCTAssertEqual(c.alpha, 1)
        XCTAssertEqual(e.alpha, 0, "a title new to the screen starts unseen")
        XCTAssertTrue(e.transform.isIdentity, "in its own place")
        XCTAssertEqual(glide.last, [ref("c"): .glides(from: fromThird), ref("a"): .glides(from: fromFirst), ref("e"): .fadesIn])

        glide.glide(from: before, in: list, showing: now)
        for cell in [c, a, e] {
            XCTAssertTrue(cell.transform.isIdentity, "under way, each cell is in its place as far as focus and a press go")
            XCTAssertEqual(cell.alpha, 1)
            XCTAssertFalse(cell.layer.animationKeys()?.isEmpty ?? true, "and is on its way there on screen")
        }

        glide.end()
        for cell in [c, a, e] {
            XCTAssertTrue(cell.layer.animationKeys()?.isEmpty ?? true, "ended, nothing is on its way")
            XCTAssertTrue(cell.transform.isIdentity)
            XCTAssertEqual(cell.alpha, 1)
        }

        XCTAssertNil(glide.places(in: list, showing: now), "no list is held now: there is no place to glide from")
        XCTAssertTrue(glide.stage(from: [:], in: list, showing: now).isEmpty,
                      "a held list that was gone from the screen: the new one is drawn plainly, with no fade")
        XCTAssertEqual(e.alpha, 1)
    }

    /// As the next list lands: where each title stands is read first; then the held list gives way to
    /// the emptied one, as a list always did before its new one, so that no cell of it is kept for the
    /// new list; and a glide still under way is ended where it lands, so each cell is handed on at rest.
    func test_asTheNextListLands_thePlacesAreRead_thenTheHeldListIsEmptied_andAGlideUnderWayIsEnded() async throws {
        let (list, tiles) = try await shelf(of: 4)
        let glide = RemediaFilterGlide()
        let was = try middles(of: 0..<4, in: list)
        let held = grid(["a", "b", "c", "d"])
        XCTAssertTrue(glide.holds(list, showing: held, emptied: {
            tiles.emptied += 1
            tiles.count = 0
            list.reloadData()
            list.layoutIfNeeded()
        }))
        XCTAssertEqual(tiles.emptied, 0, "held: the list on screen stays")
        let before = try XCTUnwrap(glide.places(in: list, showing: held), "the new list lands")
        XCTAssertEqual(before, [ref("a"): was[0], ref("b"): was[1], ref("c"): was[2], ref("d"): was[3]],
                       "where each title stood, read while the held list is still drawn")
        XCTAssertEqual(tiles.emptied, 1, "then the held list gives way to the emptied one")
        XCTAssertTrue(list.visibleCells.isEmpty, "and no cell of it is kept for the new list")

        tiles.count = 3
        list.reloadData()
        list.layoutIfNeeded()
        let now = grid(["c", "a", "e"])
        let isNow = try middles(of: 0..<3, in: list)
        glide.glide(from: before, in: list, showing: now)
        let cells = try (0..<3).map { try tile($0, in: list) }
        XCTAssertTrue(cells.allSatisfy { !($0.layer.animationKeys() ?? []).isEmpty }, "premise: all three are on their way")

        // The next filter is chosen as they glide. Its hold only counts, and leaves the cells in the
        // list: taken out of it they could lose what is on its way with them, whoever ended it.
        XCTAssertTrue(glide.holds(list, showing: now, emptied: { tiles.emptied += 1 }))
        XCTAssertTrue(cells.allSatisfy { !($0.layer.animationKeys() ?? []).isEmpty }, "the choice stops nothing: no title jumps at the press")
        let landed = try XCTUnwrap(glide.places(in: list, showing: now), "its list lands")
        XCTAssertEqual(landed, [ref("c"): isNow[0], ref("a"): isNow[1], ref("e"): isNow[2]],
                       "the next glide starts where the first one lands")
        for cell in cells {
            XCTAssertTrue(cell.layer.animationKeys()?.isEmpty ?? true, "the glide under way is ended as the next list lands")
            XCTAssertTrue(cell.transform.isIdentity)
            XCTAssertEqual(cell.alpha, 1)
            XCTAssertTrue(cell.isUserInteractionEnabled, "and each cell is handed on taking focus")
        }
        XCTAssertEqual(tiles.emptied, 2)

        try await Task.sleep(for: .milliseconds(Int(RemediaFilterGlide.wait * 1000) + 200))
        XCTAssertEqual(tiles.emptied, 2, "a hold that ended as its list landed empties nothing when its wait would have been over")
    }

    // MARK: - The library's page

    /// Stands where the shell does, as the page's parent, and can send focus to one view of the
    /// page: tvOS takes a focus request only from something that holds focus.
    private final class FocusHost: UIViewController {
        var target: UIView?
        override var preferredFocusEnvironments: [UIFocusEnvironment] { target.map { [$0] } ?? children }

        func sendFocus(to view: UIView) {
            target = view
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
            target = nil
        }
    }

    @MainActor
    private struct Library {
        let page: HomeViewController
        let list: UICollectionView
        let provider: String
        /// The page's parent and its window, when the library was opened to take focus.
        var host: FocusHost?
        var window: UIWindow?
        var glide: RemediaFilterGlide { page.remediaFilterGlide }
        func ref(_ title: Int) -> MediaItemRef { MediaItemRef(providerID: provider, itemID: "title\(title)") }
    }

    /// Holds a page of a list back while it is shut, as a slow server does.
    private actor Gate {
        private(set) var isShut = false
        func shut() { isShut = true }
        func open() { isShut = false }
    }

    /// The server behind a gate that holds back the page of a list that begins at `start`: its first, unless said.
    private func transport(behind gate: Gate, holding start: String = "0") -> JellyfinClient.Transport {
        let server = self.server
        return { request in
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if query.contains(URLQueryItem(name: "startIndex", value: start)) {
                while await gate.isShut { try await Task.sleep(for: .milliseconds(10)) }
            }
            return try await server.transport(request)
        }
    }

    /// Waits for `arrived`, five seconds at most, and asks it no more once it has said yes: a test's
    /// may send focus somewhere each time it is asked.
    private func until(_ arrived: () -> Bool) async {
        for _ in 0..<250 {
            if arrived() { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// The views of a type under `root`. A hidden view is left out, with everything in it: a list
    /// keeps the cells it is not using in the hierarchy, hidden.
    private func views<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        ((root as? T).map { [$0] } ?? []) + root.subviews.filter { !$0.isHidden }.flatMap { views(type, in: $0) }
    }

    private func actions(in menu: UIMenu?) -> [UIAction] {
        (menu?.children ?? []).flatMap { ($0 as? UIAction).map { [$0] } ?? actions(in: $0 as? UIMenu) }
    }

    /// The row of the View button's menu with this name, and its button.
    private func row(_ name: String, in list: UICollectionView) -> (action: UIAction, button: SortButton)? {
        for button in views(SortButton.self, in: list) {
            if let action = actions(in: button.menu).first(where: { $0.title == name }) { return (action, button) }
        }
        return nil
    }

    /// A row of the View menu chosen, as Select on it chooses it.
    private func choose(_ name: String, in library: Library) throws {
        library.list.layoutIfNeeded()
        let found = try XCTUnwrap(row(name, in: library.list), "the View menu has no row \(name)")
        found.action.performWithSender(found.button, target: nil)
    }

    private func gridSection(of list: UICollectionView) -> Int? {
        (list.dataSource as? UICollectionViewDiffableDataSource<HomeSectionID, HomeItemID>)?
            .snapshot().sectionIdentifiers.firstIndex(of: .grid)
    }

    /// How many titles the page's list holds.
    private func listed(_ list: UICollectionView) -> Int { gridSection(of: list).map { list.numberOfItems(inSection: $0) } ?? -1 }

    private func poster(_ place: Int, in list: UICollectionView) -> PosterCell? {
        gridSection(of: list).flatMap { list.cellForItem(at: IndexPath(item: place, section: $0)) as? PosterCell }
    }

    /// The places of the list that are on screen.
    private func placesOnScreen(_ list: UICollectionView) -> Set<Int> {
        guard let grid = gridSection(of: list) else { return [] }
        return Set(list.indexPathsForVisibleItems.filter { $0.section == grid }.map(\.item))
    }

    /// The posters on screen, in the list's order, each with the name it shows.
    private func posters(in list: UICollectionView) -> [(place: Int, cell: PosterCell, name: String?)] {
        list.layoutIfNeeded()
        return placesOnScreen(list).sorted().compactMap { place -> (place: Int, cell: PosterCell, name: String?)? in
            guard let cell = poster(place, in: list) else { return nil }
            return (place: place, cell: cell, name: cell.failureTitleShown)
        }
    }

    /// The names the posters on screen show, in the list's order.
    private func names(in list: UICollectionView) -> [String?] { posters(in: list).map { $0.name } }

    /// The middle of each of the list's first eight places, where the layout puts it.
    private func middles(in list: UICollectionView) throws -> [CGPoint] {
        let grid = try XCTUnwrap(gridSection(of: list))
        return try (0..<8).map {
            try XCTUnwrap(list.layoutAttributesForItem(at: IndexPath(item: $0, section: grid)), "no place \($0)").center
        }
    }

    private func assertGlides(_ move: RemediaFilterGlide.Move?, from there: CGPoint, to here: CGPoint, _ why: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        guard case .glides(let from) = move else {
            return XCTFail("\(why): \(String(describing: move)) is no glide", file: file, line: line)
        }
        XCTAssertEqual(from.dx, there.x - here.x, accuracy: 0.5, why, file: file, line: line)
        XCTAssertEqual(from.dy, there.y - here.y, accuracy: 0.5, why, file: file, line: line)
    }

    /// Every poster on screen is in its place, seen, and takes focus.
    private func assertAtRest(_ library: Library, _ why: String, file: StaticString = #filePath, line: UInt = #line) {
        let onScreen = posters(in: library.list)
        XCTAssertFalse(onScreen.isEmpty, "\(why): no poster on screen", file: file, line: line)
        for (place, cell, _) in onScreen {
            XCTAssertTrue(cell.transform.isIdentity, "\(why): place \(place) is in its place", file: file, line: line)
            XCTAssertEqual(cell.alpha, 1, "\(why): place \(place) is seen", file: file, line: line)
            XCTAssertTrue(cell.isUserInteractionEnabled, "\(why): place \(place) takes focus", file: file, line: line)
        }
    }

    /// The fill of the progress bar a poster shows, nil when it shows none: the bar's track is the
    /// second view of its row, and the fill lies in the track's rounded background.
    private func barFill(of cell: PosterCell) -> UIView? {
        guard let bar = views(MediaProgressInfoBar.self, in: cell).first,
              let row = bar.subviews.compactMap({ $0 as? UIStackView }).first, row.arrangedSubviews.count > 1 else { return nil }
        let track = row.arrangedSubviews[1]
        return track.isHidden ? nil : track.subviews.first?.subviews.first
    }

    /// The widths a view is on its way from, by the motions on it: none when it is simply there.
    private func startWidths(of view: UIView) -> [CGFloat] {
        (view.layer.animationKeys() ?? []).compactMap { key -> CGFloat? in
            guard let move = view.layer.animation(forKey: key) as? CABasicAnimation, let from = move.fromValue as? NSValue else { return nil }
            let width: CGFloat
            switch move.keyPath {
            case "bounds.size": width = from.cgSizeValue.width
            case "bounds": width = from.cgRectValue.width
            default: return nil
            }
            // UIKit makes a size's motion as a difference from where it ends, added to that.
            return move.isAdditive ? view.bounds.width + width : width
        }
    }

    /// What has focus, for a failure to say where it went.
    private func focusNamed(in library: Library) -> String {
        guard let focused = UIFocusSystem.focusSystem(for: library.page.view)?.focusedItem as? UIView else { return "nothing" }
        guard focused.window === library.page.view.window else { return "\(type(of: focused)) in another window" }
        let cell = sequence(first: focused, next: \.superview).first { $0 is UICollectionViewCell }
        return "\(type(of: focused))" + (cell.map { " in \(type(of: $0))" } ?? "")
    }

    /// A movie library's page on screen, its first page listed and its Genre menu read. The library has
    /// `count` titles, each two hours long and the part of it watched that `watched` says. With
    /// `takingFocus` the page is in a parent that can send focus to a view of it, in the key window.
    private func openLibrary(transport: JellyfinClient.Transport? = nil, count: Int = 60, watched: [Int: Double] = [:],
                             takingFocus: Bool = false) async throws -> Library {
        func titles(_ ids: [Int], of total: Int? = nil) -> String {
            let items = ids.map { id -> String in
                let progress = watched[id].map {
                    #","RunTimeTicks":72000000000,"UserData":{"PlaybackPositionTicks":\#(Int64($0 * 72_000_000_000)),"Played":false}"#
                } ?? ""
                return #"{"Id":"title\#(id)","Name":"Title \#(id)","Type":"Movie"\#(progress)}"#
            }.joined(separator: ",")
            return #"{"Items":[\#(items)],"TotalRecordCount":\#(total ?? ids.count)}"#
        }
        server.respond("/Genres", body: """
            {"Items":[{"Id":"g-scifi","Name":"Sci-Fi"},{"Id":"g-horror","Name":"Horror"},{"Id":"g-silent","Name":"Silent"},
            {"Id":"g-half","Name":"Half"},{"Id":"g-long","Name":"Long"}],"TotalRecordCount":5}
            """)
        server.respond("/Items", query: ["genreIds": "g-scifi"], body: titles([0, 3, 7, 59]))
        server.respond("/Items", query: ["genreIds": "g-horror"], body: titles([7, 1, 30]))
        server.respond("/Items", query: ["genreIds": "g-silent"], body: titles([]))
        server.respond("/Items", query: ["genreIds": "g-half"], body: titles([0, 5]))
        server.respond("/Items", query: ["genreIds": "g-long", "startIndex": "60"], body: titles(Array(90..<130), of: 100))
        server.respond("/Items", query: ["genreIds": "g-long"], body: titles(Array(30..<90), of: 100))
        for start in stride(from: 0, to: count, by: 60) {
            server.respond("/Items", query: ["includeItemTypes": "Movie", "startIndex": "\(start)"],
                           body: titles(Array(start..<min(start + 60, count)), of: count))
        }
        server.respond("/Items/Latest", body: "[]")
        server.respond("", body: #"{"Items":[],"TotalRecordCount":0}"#)
        // A server of its own each time: the page keeps a library's filter for the session.
        let jellyfin = JellyfinProvider(
            serverID: "glide-\(UUID().uuidString)", displayName: "NAS", userID: "user-1",
            client: JellyfinClient(baseURL: URL(string: "http://remedia-test.invalid")!, token: "tok",
                                   transport: transport ?? server.transport))
        let films = MediaLibrary(id: "lib", providerID: jellyfin.id, title: "Films", kind: .movies)
        MediaProviderRegistry.shared.register(jellyfin)
        addTeardownBlock { @MainActor in
            MediaProviderRegistry.shared.unregister(providerID: jellyfin.id)
            LibrarySettingsManager.shared.librarySortOptions[films.settingsKey] = nil
        }

        let page = HomeViewController(mode: .library(key: films.settingsKey, title: films.title), providerLibrary: films)
        var host: FocusHost?
        var window: UIWindow?
        if takingFocus {
            let parent = FocusHost()
            parent.addChild(page)
            parent.view.addSubview(page.view)
            page.view.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
            page.didMove(toParent: parent)
            window = try await shown(parent, takingFocus: true)
            host = parent
        } else {
            try await shown(page)
        }
        let list = try XCTUnwrap(page.view.subviews.compactMap { $0 as? UICollectionView }.first)
        await until {
            list.layoutIfNeeded()
            return !list.isHidden && self.listed(list) == count && self.poster(0, in: list)?.failureTitleShown == "Title 0"
                && self.row("Sci-Fi", in: list) != nil
        }
        XCTAssertEqual(listed(list), count, "premise: the library's titles are listed")
        XCTAssertNotNil(row("Sci-Fi", in: list), "premise: the View menu has the server's genres")
        XCTAssertFalse(list.isHidden, "premise: the page is up")
        let onScreen = placesOnScreen(list)
        XCTAssertTrue(onScreen.isSuperset(of: [0, 1, 2, 3, 7]), "premise: the list's first rows are on screen, not only \(onScreen.sorted())")
        XCTAssertFalse(onScreen.contains(30) || onScreen.contains(59), "premise: places 30 and 59 are under the fold")
        return Library(page: page, list: list, provider: jellyfin.id, host: host, window: window)
    }

    /// The example of the issue: a title the filter keeps is followed from fourth place. Sci-Fi
    /// keeps title 0 where it is, brings title 3 from fourth place to second and title 7 up from
    /// the second row, and title 59 from under the fold. Cleared, each goes back.
    func test_aFilterChosen_andCleared_glidesTheTitlesItKeeps_fromWhereTheyStood_andFadesInTheOnesNewToTheScreen() async throws {
        RemediaFilterGlide.wait = 30   // the list lands within the wait, whatever else the Mac is doing
        let library = try await openLibrary()
        let list = library.list
        let place = try middles(in: list)

        try choose("Sci-Fi", in: library)
        await until { self.listed(list) == 4 }
        XCTAssertEqual(names(in: list), ["Title 0", "Title 3", "Title 7", "Title 59"], "the filter's titles")
        var did = library.glide.last
        XCTAssertEqual(did[library.ref(0)], .stays, "a title where it was does not move")
        assertGlides(did[library.ref(3)], from: place[3], to: place[1], "the title from fourth place starts there")
        assertGlides(did[library.ref(7)], from: place[7], to: place[2], "the title from the second row starts there")
        XCTAssertEqual(did[library.ref(59)], .fadesIn, "a title from under the fold is new to the screen")
        XCTAssertEqual(did.count, 4)
        assertAtRest(library, "the filter's list")

        try choose("All", in: library)
        await until { self.listed(list) == 60 }
        XCTAssertEqual(Array(names(in: list).prefix(4)), ["Title 0", "Title 1", "Title 2", "Title 3"], "the whole list again")
        did = library.glide.last
        XCTAssertEqual(did[library.ref(0)], .stays)
        assertGlides(did[library.ref(3)], from: place[1], to: place[3], "cleared, the title goes back to fourth place from second")
        assertGlides(did[library.ref(7)], from: place[2], to: place[7], "and the other back to the second row")
        XCTAssertEqual(did[library.ref(1)], .fadesIn, "the titles the filter left out are new to the screen")
        XCTAssertNil(did[library.ref(59)], "and the one gone under the fold is no longer on it")
        assertAtRest(library, "the whole list")
    }

    /// The list on screen is what the glide starts from, so it stays drawn while the new list is
    /// read, and takes no focus meanwhile. A new list that is slow is drawn as it always was: the
    /// emptied list once the wait is over, and its titles plainly when they land.
    func test_theListOnScreen_staysWhileTheNewOneIsRead_andASlowOne_isDrawnAsBefore() async throws {
        let gate = Gate()
        addTeardownBlock { await gate.open() }
        let library = try await openLibrary(transport: transport(behind: gate))
        let list = library.list
        let first = try XCTUnwrap(poster(0, in: list))

        await gate.shut()
        let chosen = Date()
        try choose("Sci-Fi", in: library)
        XCTAssertEqual(listed(list), 60, "a filter is chosen: the list on screen stays")
        XCTAssertTrue(library.glide.isHolding)
        XCTAssertFalse(first.isUserInteractionEnabled, "and takes no focus: it is about to change")
        list.layoutIfNeeded()
        XCTAssertTrue(views(UILabel.self, in: list).contains { $0.text == "0 items" }, "the header counts the new list, as before")

        await until { self.listed(list) == 0 }
        XCTAssertEqual(listed(list), 0, "the new list is slow: the emptied list is drawn, as before")
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(chosen), RemediaFilterGlide.wait - 0.05, "once the wait is over, not sooner")
        XCTAssertFalse(library.glide.isHolding)
        XCTAssertTrue(first.isUserInteractionEnabled, "a cell the list hands on takes focus again")
        XCTAssertFalse(list.isHidden, "and the page is still up")

        await gate.open()
        await until { self.listed(list) == 4 }
        XCTAssertEqual(names(in: list), ["Title 0", "Title 3", "Title 7", "Title 59"])
        XCTAssertTrue(library.glide.last.isEmpty, "and its titles are drawn plainly when they land")
        assertAtRest(library, "a list that was slow")
    }

    /// Filters changed quickly: the last one chosen is the list, and the titles glide to it from
    /// the list that was on screen, whatever was chosen in between.
    func test_aSecondFilterChosen_whileTheFirstIsRead_wins_andTheListGlidesToItFromTheOneOnScreen() async throws {
        RemediaFilterGlide.wait = 30
        let gate = Gate()
        addTeardownBlock { await gate.open() }
        let library = try await openLibrary(transport: transport(behind: gate))
        let list = library.list
        let place = try middles(in: list)

        await gate.shut()
        try choose("Sci-Fi", in: library)
        try choose("Horror", in: library)
        XCTAssertEqual(listed(list), 60, "the list on screen stays through both")
        await gate.open()
        await until { self.listed(list) == 3 }

        XCTAssertEqual(names(in: list), ["Title 7", "Title 1", "Title 30"], "the last filter chosen is the list")
        let did = library.glide.last
        assertGlides(did[library.ref(7)], from: place[7], to: place[0], "from its place in the list that was on screen")
        XCTAssertEqual(did[library.ref(1)], .stays, "second in both")
        XCTAssertEqual(did[library.ref(30)], .fadesIn)
        XCTAssertNil(did[library.ref(3)], "the first filter's list was never drawn")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(names(in: list), ["Title 7", "Title 1", "Title 30"], "and its answer changes nothing when it lands")
        assertAtRest(library, "the last filter's list")
    }

    /// A second filter chosen as the first one's titles glide: they are put where they land, and
    /// the next glide starts from there.
    func test_aSecondFilterChosen_asTheFirstGlides_startsFromWhereThatGlideLands() async throws {
        RemediaFilterGlide.wait = 30
        let library = try await openLibrary()
        let list = library.list
        let place = try middles(in: list)

        try choose("Sci-Fi", in: library)
        await until { self.listed(list) == 4 }
        // What the first glide put on each cell, to see that none of it is left once the second list
        // has landed. Nothing, if the Mac was slow enough for the glide to be over.
        let first = posters(in: list).map { $0.cell }
        let firstGlide = first.map { cell in (cell.layer.animationKeys() ?? []).compactMap { cell.layer.animation(forKey: $0) } }
        try choose("Horror", in: library)
        await until { self.listed(list) == 3 }

        XCTAssertEqual(names(in: list), ["Title 7", "Title 1", "Title 30"])
        let did = library.glide.last
        assertGlides(did[library.ref(7)], from: place[2], to: place[0], "from third place, where the first filter put it")
        XCTAssertEqual(did[library.ref(1)], .fadesIn, "a title the first filter left out is new to the screen")
        XCTAssertEqual(did[library.ref(30)], .fadesIn)
        for (cell, glide) in zip(first, firstGlide) {
            let left = (cell.layer.animationKeys() ?? []).compactMap { cell.layer.animation(forKey: $0) }
            XCTAssertFalse(left.contains { still in glide.contains { $0 === still } },
                           "the first glide is ended as the second list lands: none of it is left on a cell handed on")
        }
        assertAtRest(library, "the second filter's list")
    }

    /// A filter that matches nothing empties the list when its answer lands, and cleared, the list
    /// is drawn plainly: no title is on screen to glide from, so nothing fades either.
    func test_aFilterThatMatchesNothing_emptiesTheList_andCleared_theListIsDrawnPlainly() async throws {
        RemediaFilterGlide.wait = 30
        let gate = Gate()
        addTeardownBlock { await gate.open() }
        let library = try await openLibrary(transport: transport(behind: gate))
        let list = library.list

        await gate.shut()
        try choose("Silent", in: library)
        XCTAssertEqual(listed(list), 60, "the list on screen stays while the filter's is read")
        await gate.open()
        await until { self.listed(list) == 0 }
        XCTAssertEqual(listed(list), 0, "nothing matches")
        XCTAssertTrue(library.glide.last.isEmpty, "and nothing moved")
        XCTAssertFalse(library.glide.isHolding)
        XCTAssertFalse(list.isHidden, "the page is still up")
        list.layoutIfNeeded()
        XCTAssertTrue(views(UILabel.self, in: list).contains { $0.text == "0 items" }, "with the header that clears the filter")

        try choose("All", in: library)
        XCTAssertFalse(library.glide.isHolding, "with no title on screen there is no list to hold")
        await until { self.listed(list) == 60 }
        XCTAssertEqual(listed(list), 60, "cleared, the whole list again")
        XCTAssertTrue(library.glide.last.isEmpty, "drawn plainly: nothing was on screen to glide from")
        assertAtRest(library, "the whole list")
    }

    /// With Reduce Motion on nothing is held and nothing moves: the emptied list at once, and the
    /// new list at once when it lands, as before.
    func test_withReduceMotion_theListIsEmptiedAtOnce_andTheNewOneIsSimplyThere() async throws {
        RemediaFilterGlide.wait = 30
        let gate = Gate()
        addTeardownBlock { await gate.open() }
        let library = try await openLibrary(transport: transport(behind: gate))
        let list = library.list

        await gate.shut()
        try choose("Sci-Fi", in: library)
        XCTAssertEqual(listed(list), 60, "premise: with motion, the list on screen stays while the filter's is read")
        await gate.open()
        await until { self.listed(list) == 4 }
        XCTAssertFalse(library.glide.last.isEmpty, "premise: and its titles glide")

        RemediaMotion.isReduced = { true }
        await gate.shut()
        try choose("All", in: library)
        XCTAssertEqual(listed(list), 0, "with Reduce Motion the list is emptied the moment the filter is chosen")
        XCTAssertFalse(library.glide.isHolding)
        await gate.open()
        await until { self.listed(list) == 60 }
        XCTAssertEqual(Array(names(in: list).prefix(4)), ["Title 0", "Title 1", "Title 2", "Title 3"])
        XCTAssertTrue(library.glide.last.isEmpty, "and nothing glides or fades when the new list lands")
        assertAtRest(library, "the whole list")
    }

    // MARK: - The page drawn again while its list is held

    /// A library's page is drawn again whenever its rows and its collections land, and they land when
    /// they land: here while the list is held for a filter's new one. The page's own list is empty
    /// by then. The held list stays through that draw, and its titles glide when the new list lands.
    /// Seen on a busy Mac, 2026-11-22: that draw emptied the held list, the new one was then drawn
    /// plainly, and two tests of this file found no title's move, once each.
    func test_theListHeld_staysWhenThePageIsDrawnAgain_andItsTitlesStillGlide() async throws {
        RemediaFilterGlide.wait = 30
        let collections = Gate(), filtered = Gate()
        addTeardownBlock {
            await collections.open()
            await filtered.open()
        }
        let server = self.server
        let library = try await openLibrary(transport: { request in
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if query.contains(URLQueryItem(name: "includeItemTypes", value: "BoxSet")) {
                while await collections.isShut { try await Task.sleep(for: .milliseconds(10)) }
            }
            if query.contains(where: { $0.name == "genreIds" }) {
                while await filtered.isShut { try await Task.sleep(for: .milliseconds(10)) }
            }
            return try await server.transport(request)
        })
        let list = library.list
        let place = try middles(in: list)

        await filtered.shut()
        await collections.shut()   // the library's collections, read again, are slow: the page is drawn again when they land
        try choose("Sci-Fi", in: library)
        XCTAssertTrue(library.glide.isHolding, "premise: the list on screen is held")
        let drawn = library.page.remediaPageApplies
        NotificationCenter.default.post(name: .watchStateChanged, object: nil)   // the page reads its rows and collections again
        try await Task.sleep(for: .milliseconds(200))
        await collections.open()
        await until { library.page.remediaPageApplies > drawn }
        XCTAssertGreaterThan(library.page.remediaPageApplies, drawn, "premise: the page is drawn again, its collections having landed")
        XCTAssertEqual(listed(list), 60, "the held list stays when the page is drawn again")
        XCTAssertTrue(library.glide.isHolding, "and is held still")
        XCTAssertEqual(Array(names(in: list).prefix(4)), ["Title 0", "Title 1", "Title 2", "Title 3"], "with its titles")

        await filtered.open()
        await until { self.listed(list) == 4 }
        XCTAssertEqual(names(in: list), ["Title 0", "Title 3", "Title 7", "Title 59"], "the filter's titles")
        let did = library.glide.last
        XCTAssertEqual(did[library.ref(0)], .stays, "a title where it was does not move")
        assertGlides(did[library.ref(3)], from: place[3], to: place[1], "the title from fourth place still starts there")
        assertGlides(did[library.ref(7)], from: place[7], to: place[2], "and so does the one from the second row")
        XCTAssertEqual(did[library.ref(59)], .fadesIn, "a title from under the fold is new to the screen")
        assertAtRest(library, "the filter's list")
    }

    // MARK: - A list that lands within the wait is drawn over the emptied list, as a list always was

    /// A list that lands over the one held keeps no cell of it. A place both lists have keeps its
    /// name in the list, and a cell kept for it is given its new title only when its page lands. Seen
    /// past the new list's first page, with the list's second page on screen: those places are not
    /// asked again when the first page lands, so a cell kept for one went on showing the old title.
    func test_aListThatLandsWithinTheWait_keepsNoCellOfTheListHeld() async throws {
        RemediaFilterGlide.wait = 30
        let gate = Gate()
        addTeardownBlock { await gate.open() }
        let library = try await openLibrary(transport: transport(behind: gate, holding: "60"), count: 130)
        let list = library.list
        let long = try XCTUnwrap(row("Long", in: list), "the View menu has no row Long")
        let grid = try XCTUnwrap(gridSection(of: list))

        // Down the list, where its second page is on screen.
        let sixtyFirst = try XCTUnwrap(list.layoutAttributesForItem(at: IndexPath(item: 60, section: grid)), "no place 60").frame
        list.contentOffset.y = sixtyFirst.minY - 100
        await until {
            list.layoutIfNeeded()
            return self.poster(60, in: list)?.failureTitleShown == "Title 60"
        }
        XCTAssertEqual(poster(60, in: list)?.failureTitleShown, "Title 60", "premise: the list's second page is on screen")

        await gate.shut()   // the second page of the next list is slow
        long.action.performWithSender(long.button, target: nil)
        XCTAssertEqual(listed(list), 130, "premise: the list on screen stays while the filter's is read")
        XCTAssertTrue(library.glide.isHolding)
        await until { self.listed(list) == 100 }
        XCTAssertEqual(listed(list), 100, "the filter's list has landed, its first page read")

        // Long lists titles 30 to 129: its place p holds Title 30 + p, and nothing yet past its first page.
        let onScreen = posters(in: list)
        XCTAssertFalse(onScreen.isEmpty, "premise: the list is on screen")
        for (place, _, name) in onScreen {
            XCTAssertTrue(name == nil || name == "Title \(30 + place)",
                          "place \(place) shows \(name ?? "nothing"), which the new list does not have there: a cell of the list held was kept")
        }
    }

    /// A poster's progress bar is its own title's. A title that is part watched, in a place whose
    /// title was part watched to another length, shows its own length and does not get there from
    /// the other's: a bar handed on is simply there, or fills in from empty.
    func test_aPartWatchedTitle_inAPlaceWhoseTitleWasWatchedToAnotherLength_showsItsOwnBar_notAGlideFromTheOthers() async throws {
        RemediaFilterGlide.wait = 30
        // The second title is 30% watched and the sixth 70%. Half lists the first and the sixth.
        let library = try await openLibrary(watched: [1: 0.3, 5: 0.7])
        let list = library.list
        let place = try middles(in: list)
        let track: CGFloat = 34   // the bar's track, of which the fill is the part watched
        let second = try XCTUnwrap(poster(1, in: list), "no poster in second place")
        await until {
            list.layoutIfNeeded()
            guard let fill = self.barFill(of: second) else { return false }
            return abs(fill.bounds.width - track * 0.3) < 0.5 && self.startWidths(of: fill).isEmpty
        }
        let was = try XCTUnwrap(barFill(of: second), "premise: the title in second place shows its bar")
        XCTAssertEqual(was.bounds.width, track * 0.3, accuracy: 0.5, "premise: 30% of the track")

        try choose("Half", in: library)
        await until { self.listed(list) == 2 }
        XCTAssertEqual(names(in: list), ["Title 0", "Title 5"], "the filter's titles")
        assertGlides(library.glide.last[library.ref(5)], from: place[5], to: place[1],
                     "premise: the list landed over the one held, and the sixth title glides to second place")
        let now = try XCTUnwrap(poster(1, in: list), "no poster in second place")
        let fill = try XCTUnwrap(barFill(of: now), "the title now in second place shows its bar")
        for start in startWidths(of: fill) {
            XCTAssertNotEqual(start, track * 0.3, accuracy: 1,
                              "its bar is on its way from \(start) pt, the length of the title that was in its place")
        }
        await until {
            list.layoutIfNeeded()
            return abs(fill.bounds.width - track * 0.7) < 0.5
        }
        XCTAssertEqual(fill.bounds.width, track * 0.7, accuracy: 0.5, "and is its own length: 70% of the track")
    }

    // MARK: - A held list takes no focus

    /// While the list is held its posters take no focus, whoever asks: sent to one, focus does not go
    /// into the list. The new list's posters take it again.
    func test_aHeldPoster_takesNoFocus_andTheNewListsPosters_takeItAgain() async throws {
        RemediaFilterGlide.wait = 30
        let gate = Gate()
        addTeardownBlock { await gate.open() }
        let library = try await openLibrary(transport: transport(behind: gate), takingFocus: true)
        let list = library.list
        let host = try XCTUnwrap(library.host), own = try XCTUnwrap(library.window)
        // The header's buttons take focus only from under them: from the last title of the list's first row.
        let under = try XCTUnwrap(poster(5, in: list), "no poster in sixth place")
        await until {
            // The app's own window can take key back while the app starts up, and focus goes with it.
            if !own.isKeyWindow { own.makeKey() }
            host.sendFocus(to: under)
            return under.isFocused
        }
        XCTAssertTrue(under.isFocused, "premise: a poster of a list that is not held takes the focus it is sent, not \(focusNamed(in: library))")
        // The View button is looked for each time: the list keeps a header it has not laid out yet hidden.
        var viewButton: SortButton?
        await until {
            list.layoutIfNeeded()
            viewButton = self.row("Sci-Fi", in: list)?.button
            guard let viewButton else { return false }
            host.sendFocus(to: viewButton)
            return viewButton.isFocused
        }
        XCTAssertTrue(viewButton?.isFocused == true, "premise: focus is on the View button, where it is when its menu closes, not on \(focusNamed(in: library))")
        try await Task.sleep(for: .milliseconds(600))   // the page slides to where its header rests, and is at rest before its list is held

        await gate.shut()
        try choose("Sci-Fi", in: library)
        XCTAssertTrue(library.glide.isHolding, "premise: the list on screen is held")
        XCTAssertTrue(posters(in: list).contains { $0.cell === under }, "premise: with the poster in sixth place on screen, one of its posters")
        host.sendFocus(to: under)
        try await Task.sleep(for: .milliseconds(300))   // where a focus update would have landed by now
        XCTAssertTrue(library.glide.isHolding, "premise: and is held still")
        XCTAssertFalse(under.isFocused, "a held poster does not take the focus it is sent")
        let focused = UIFocusSystem.focusSystem(for: library.page.view)?.focusedItem as? UIView
        XCTAssertTrue(focused?.isDescendant(of: library.page.view) == true, "premise: focus is still on the page, not on \(focusNamed(in: library))")
        XCTAssertFalse(posters(in: list).contains { focused?.isDescendant(of: $0.cell) == true },
                       "focus does not go into a held list: it is on \(focusNamed(in: library))")

        await gate.open()
        await until { self.listed(list) == 4 }
        XCTAssertEqual(listed(list), 4, "the filter's list")
        let first = try XCTUnwrap(poster(0, in: list), "no poster in first place")
        await until {
            host.sendFocus(to: first)
            return first.isFocused
        }
        XCTAssertTrue(first.isFocused, "the new list's posters take focus again, not \(focusNamed(in: library))")
    }
}
