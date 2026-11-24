// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import UIKit
import XCTest
@testable import Remedia

/// The rows set in under a movie library are joined to it by a fine line, and while one
/// of them is in focus its library's row is a little brighter than a row at rest.
///
/// No test here asks a server: the rows are handed to the sidebar as the app hands them over.
@MainActor
final class RemediaSidebarBranchTests: XCTestCase {
    private static let longName = "Films in 4K, Restored and Remastered From the Negatives"

    private var films: SidebarTab { .providerLibrary(providerID: "jellyfin:srv", libraryID: "films") }
    private var shows: SidebarTab { .providerLibrary(providerID: "jellyfin:srv", libraryID: "shows") }
    private var more: SidebarTab { .providerLibrary(providerID: "jellyfin:srv", libraryID: "films-4k") }
    private var collections: SidebarTab { .remediaCollections(providerID: "jellyfin:srv", libraryID: "films") }
    private var timeMachine: SidebarTab { .remediaTimeMachine(providerID: "jellyfin:srv", libraryID: "films") }
    private var moreTimeMachine: SidebarTab { .remediaTimeMachine(providerID: "jellyfin:srv", libraryID: "films-4k") }

    /// How a row's name is drawn: at rest, in focus, and a little brighter.
    private let rest: [Double] = [1, 0.7]
    private let dark: [Double] = [0, 1]
    private var lit: [Double] { [1, ((0.7 + Double(RemediaSidebarBranch.lift)) * 100).rounded() / 100] }

    /// The sidebar a test has on screen (`open`): the page that sends focus into it, its window, its
    /// list of rows, and the rows it was last given.
    private var sidebar: ShellSidebarViewController!
    private var host: FocusSender!
    private var shownIn: UIWindow!
    private var list: UICollectionView!
    private var given: [ShellSidebarSection] = []

    override func tearDown() async throws {
        sidebar = nil
        host = nil
        shownIn = nil
        list = nil
        given = []
        try await super.tearDown()
    }

    // MARK: - Stand-ins

    /// The sidebar's rows before Remedia's own are set in: two movie libraries with a show library between them.
    private func libraries(shows name: String = "Shows") -> [ShellSidebarSection] {
        [
            ShellSidebarSection(title: nil, items: [ShellSidebarItem(tab: .account, title: "name-u1", icon: "person.crop.circle.fill")]),
            ShellSidebarSection(title: nil, items: [ShellSidebarItem(tab: .home, title: "Home", icon: "house.fill")]),
            ShellSidebarSection(title: nil, items: [ShellSidebarItem(tab: films, title: "Films", icon: "film.fill"),
                                                    ShellSidebarItem(tab: shows, title: name, icon: "tv.fill"),
                                                    ShellSidebarItem(tab: more, title: Self.longName, icon: "film.fill")]),
            ShellSidebarSection(title: nil, items: [ShellSidebarItem(tab: .settings, title: "Settings", icon: "gearshape.fill")]),
        ]
    }

    /// The rows as the app hands them to the sidebar. The first movie library has collections and the
    /// journeys, and each movie library has its Time Machine.
    private func rows(shows name: String = "Shows", journeys: Bool = true) -> [ShellSidebarSection] {
        RemediaCollectionsRow.added(to: libraries(shows: name), under: ["jellyfin:srv/films"],
                                    timeMachineLibraries: ["jellyfin:srv/films", "jellyfin:srv/films-4k"],
                                    journeysLibrary: journeys ? "jellyfin:srv/films" : nil)
    }

    private var scene: UIWindowScene {
        get throws { try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first) }
    }

    private func eventually(_ what: String, within seconds: Double = 2, _ holds: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !holds(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(holds(), what)
    }

    /// A window of a test's own, shown, with `page` in it, once UIKit has told the page it appeared.
    @discardableResult
    private func window(showing page: UIViewController) async throws -> UIWindow {
        let window = UIWindow(windowScene: try scene)
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
        }
        await eventually("the page is on screen", within: 5) { window.layer.presentation() != nil && page.viewIfLoaded?.window != nil }
        try await Task.sleep(for: .milliseconds(100))
        return window
    }

    private func views<T: UIView>(_ type: T.Type, in view: UIView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }

    /// The parts of the line that `view` shows.
    private func lines(in view: UIView) -> [RemediaSidebarBranch.Line] {
        views(RemediaSidebarBranch.Line.self, in: view).filter { !$0.isHidden && $0.alpha > 0 }
    }

    /// A colour as how white it is and how much of it there is, to two places.
    private func shade(_ color: UIColor?) -> [Double] {
        var white: CGFloat = 0, alpha: CGFloat = 0
        guard let color, color.getWhite(&white, alpha: &alpha) else { return [] }
        return [(Double(white) * 100).rounded() / 100, (Double(alpha) * 100).rounded() / 100]
    }

    /// A page that sends focus where a test says.
    private final class FocusSender: UIViewController {
        private var target: UIView?
        override var preferredFocusEnvironments: [UIFocusEnvironment] { target.map { [$0] } ?? children }

        func sendFocus(to view: UIView) {
            target = view
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
            target = nil
        }
    }

    // MARK: - The sidebar on screen

    /// Puts the sidebar on screen, open, with `rows`. A request for focus is heard only from whatever
    /// holds focus, so the sidebar is in a page that sends focus on.
    private func open(_ rows: [ShellSidebarSection]) async throws {
        let sidebar = ShellSidebarViewController()
        let host = FocusSender()
        host.addChild(sidebar)
        sidebar.view.frame = host.view.bounds
        host.view.addSubview(sidebar.view)
        sidebar.didMove(toParent: host)
        shownIn = try await window(showing: host)
        sidebar.setSections(rows)
        sidebar.setExpanded(true, animated: false)
        list = try XCTUnwrap(sidebar.focusTarget as? UICollectionView)
        list.layoutIfNeeded()
        self.sidebar = sidebar
        self.host = host
        given = rows
    }

    /// Hands the sidebar `rows`, as the app does each time what it lists may have changed.
    private func give(_ rows: [ShellSidebarSection]) async throws {
        given = rows
        sidebar.setSections(rows)
        try await settled()
    }

    /// Time for the list to fill its rows in and for focus to come to rest.
    private func settled() async throws {
        list.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(400))
        list.layoutIfNeeded()
    }

    private func item(at path: IndexPath) -> ShellSidebarItem? {
        guard given.indices.contains(path.section), given[path.section].items.indices.contains(path.item) else { return nil }
        return given[path.section].items[path.item]
    }

    private func cell(_ tab: SidebarTab) throws -> UICollectionViewCell {
        let section = try XCTUnwrap(given.firstIndex { $0.items.contains { $0.tab == tab } }, "\(tab) is no row")
        let item = try XCTUnwrap(given[section].items.firstIndex { $0.tab == tab })
        return try XCTUnwrap(list.cellForItem(at: IndexPath(item: item, section: section)), "\(tab) has no row on screen")
    }

    private func focus(_ tab: SidebarTab) async {
        await eventually("focus is on the row of \(tab)") {
            guard let row = try? self.cell(tab) else { return false }
            if !row.isFocused {
                if !self.shownIn.isKeyWindow { self.shownIn.makeKey() }
                self.host.sendFocus(to: row)
            }
            return row.isFocused
        }
    }

    /// How a row's name is drawn.
    private func letters(_ tab: SidebarTab) throws -> [Double] {
        let title = given.flatMap(\.items).first { $0.tab == tab }?.title
        let label = try XCTUnwrap(views(UILabel.self, in: try cell(tab)).first { $0.text == title }, "the name of \(tab)")
        return shade(label.textColor)
    }

    private func icon(_ tab: SidebarTab) throws -> [Double] {
        shade(try XCTUnwrap(views(UIImageView.self, in: try cell(tab)).first, "the icon of \(tab)").tintColor)
    }

    /// The colour of a row's capsule: the one view of a row that is as wide as the row.
    private func capsule(_ tab: SidebarTab) throws -> UIColor? {
        let content = try cell(tab).contentView
        return try XCTUnwrap(content.subviews.first { $0.frame.width == content.bounds.width }, "the capsule of \(tab)").backgroundColor
    }

    /// The names of the rows that show a part of the line, as the sidebar lists them.
    private func joined() -> [String] {
        given.flatMap(\.items).filter { item in (try? cell(item.tab)).map { !lines(in: $0).isEmpty } ?? false }.map(\.title)
    }

    /// Where a row draws its part of the line, in the list of rows: half the line's weight to either side of where it runs.
    private func line(_ tab: SidebarTab) throws -> CGRect {
        let view = try XCTUnwrap(lines(in: try cell(tab)).first, "\(tab) has no part of the line")
        let path = try XCTUnwrap((view.layer as? CAShapeLayer)?.path, "\(tab): a part of the line that draws nothing")
        return view.convert(path.boundingBoxOfPath.insetBy(dx: -RemediaSidebarBranch.weight / 2, dy: 0), to: list)
    }

    /// The rows on screen that stand on a line, a row to a line of text: its name, how its name is
    /// drawn, and whether its part of the line shows.
    private func asDrawn() -> [String] {
        list.indexPathsForVisibleItems.sorted().compactMap { path -> String? in
            guard let row = self.item(at: path), row.remediaBranch != nil, let cell = list.cellForItem(at: path) else { return nil }
            let label = views(UILabel.self, in: cell).first { $0.text == row.title }
            let part = views(RemediaSidebarBranch.Line.self, in: cell).first
            let shows = part.map { $0.isHidden ? "none" : $0.alpha > 0 ? "shown" : "hidden" } ?? "none"
            return "\(row.title): name \(shade(label?.textColor)), part \(shows)"
        }
    }

    /// How those rows are due to be drawn for where focus is: the row in focus dark, with no part of
    /// the line on it; a library's row a little brighter while a row set in under it is in focus;
    /// and every other row at rest, with its part of the line.
    private func asDue() -> [String] {
        let paths = list.indexPathsForVisibleItems.sorted()
        let inFocus = paths.first { list.cellForItem(at: $0)?.isFocused == true }.flatMap { self.item(at: $0) }
        return paths.compactMap { path -> String? in
            guard let row = self.item(at: path), let place = row.remediaBranch, let cell = list.cellForItem(at: path) else { return nil }
            let brighter = place.part == .start && inFocus?.tab != row.tab && inFocus?.remediaBranch?.library == row.tab
            let tone = cell.isFocused ? dark : brighter ? lit : rest
            return "\(row.title): name \(tone), part \(cell.isFocused ? "hidden" : "shown")"
        }
    }

    // MARK: - The rows

    /// Each row of a library that has rows set in under it says whose line it stands on, and
    /// where: the library's own row at its start, the last row at its end. That is what the line
    /// is drawn from. A library with no row set in under it, and any other row, says nothing.
    func test_theRowsOfALibrary_sayWhoseLineTheyStandOn_andWhere() {
        typealias Place = RemediaSidebarBranch.Place
        let listed = rows().flatMap(\.items)
        XCTAssertEqual(listed.map(\.title), ["name-u1", "Home", "Films", "Collections", "Time Machine", "Journeys", "Shows",
                                             Self.longName, "Time Machine", "Settings"], "premise: the rows as the sidebar lists them")
        XCTAssertEqual(listed.map(\.remediaBranch), [
            nil, nil,
            Place(library: films, part: .start), Place(library: films, part: .through), Place(library: films, part: .through),
            Place(library: films, part: .end),
            nil,
            Place(library: more, part: .start), Place(library: more, part: .end),
            nil,
        ])
        // A row that stands alone under its library is where the line ends, whichever row it is.
        let alone = RemediaCollectionsRow.added(to: libraries(), under: ["jellyfin:srv/films"]).flatMap(\.items)
        XCTAssertEqual(alone.first { $0.tab == collections }?.remediaBranch, Place(library: films, part: .end))
        XCTAssertEqual(alone.first { $0.tab == films }?.remediaBranch, Place(library: films, part: .start))
        XCTAssertEqual(alone.filter { $0.remediaBranch != nil }.count, 2, "and the other libraries have no line")
        XCTAssertEqual(RemediaCollectionsRow.added(to: libraries(), under: []), libraries(), "no row set in: the rows are as they came")
    }

    // MARK: - The line

    /// One row's part of the line. In the library's own row: from under its icon down to the row's
    /// foot. In a row set in: from the row's top edge, where the row above ends, down to the
    /// row's middle and in toward its icon; a row that is not the last hands the line on to the
    /// row under it.
    func test_aRowsPartOfTheLine_startsUnderTheLibrarysIcon_turnsInAtEachRowSetIn_andEndsAtTheLast() {
        let weight = RemediaSidebarBranch.weight, reach = RemediaSidebarBranch.reach
        let start = RemediaSidebarBranch.path(.start, height: 78).boundingBoxOfPath
        let between = RemediaSidebarBranch.path(.through, height: 78).boundingBoxOfPath
        let last = RemediaSidebarBranch.path(.end, height: 78).boundingBoxOfPath

        XCTAssertGreaterThanOrEqual(start.minY, 39 + 17, "in the library's own row it starts under the row's icon, which is up to 34 points tall")
        XCTAssertLessThanOrEqual(start.minY, 39 + 25, "and close under it")
        XCTAssertEqual(start.maxY, 78, accuracy: 0.01, "down to the row's foot, where the first row set in begins")
        XCTAssertEqual(start.minX, weight / 2, accuracy: 0.01, "straight down")
        XCTAssertEqual(start.maxX, weight / 2, accuracy: 0.01)

        XCTAssertEqual(last.minY, 0, accuracy: 0.01, "in a row set in it starts at the row's top edge")
        XCTAssertEqual(last.maxY, 39, accuracy: 0.01, "and ends level with the row's middle, where its icon is")
        XCTAssertEqual(last.minX, weight / 2, accuracy: 0.01, "straight under the part above")
        XCTAssertEqual(last.maxX, weight / 2 + reach, accuracy: 0.01, "and turned in toward the icon")
        XCTAssertEqual(between.minY, 0, accuracy: 0.01)
        XCTAssertEqual(between.maxY, 78, accuracy: 0.01, "a row that is not the last hands the line on to the row under it")
        XCTAssertEqual(between.maxX, last.maxX, accuracy: 0.01, "with the same turn")
        XCTAssertGreaterThanOrEqual(reach, 5, "a turn that can be seen")
        XCTAssertLessThanOrEqual(weight, 2, "a fine line")
    }

    /// A row has its part of the line inside its own row, clear of its icon and its name, under
    /// the middle of where a library's icon stands. A row that is on no line has none, and
    /// neither has a cell that is used again for one. The line takes no focus and no press.
    func test_aRowsPartOfTheLine_isInsideItsOwnRow_clearOfItsIconAndItsName_andARowOnNoLineHasNone() throws {
        let cell = ShellSidebarRowCell(frame: CGRect(x: 0, y: 0, width: 320, height: 78))
        /// Where `item`'s row draws its icon, its name and its part of the line (nil: none), in the row.
        func drawn(_ item: ShellSidebarItem) throws -> (icon: CGRect, name: CGRect, line: CGRect?) {
            cell.configure(item: item, isSelectedTab: false)
            cell.layoutIfNeeded()
            let icon = try XCTUnwrap(views(UIImageView.self, in: cell).first, "the row's icon")
            let name = try XCTUnwrap(views(UILabel.self, in: cell).first { $0.text == item.title }, "the row's name")
            var line: CGRect?
            if let view = lines(in: cell).first {
                let path = try XCTUnwrap((view.layer as? CAShapeLayer)?.path, "a part of the line that draws nothing")
                // Half the line's weight to either side of where it runs.
                line = view.convert(path.boundingBoxOfPath.insetBy(dx: -RemediaSidebarBranch.weight / 2, dy: 0), to: cell)
            }
            return (icon.convert(icon.bounds, to: cell), name.convert(name.bounds, to: cell), line)
        }
        let listed = rows().flatMap(\.items)
        let plain = ShellSidebarItem(tab: shows, title: Self.longName, icon: "tv.fill")
        let atMargin = try drawn(plain)
        XCTAssertNil(atMargin.line, "a library with no row set in under it has no line, however long its name")

        // The library's own row: the line starts under its icon, however long its name.
        let libraries = listed.filter { $0.remediaBranch?.part == .start }
        XCTAssertEqual(libraries.map(\.title), ["Films", Self.longName], "premise: the two movie libraries")
        for item in libraries {
            let row = try drawn(item)
            let line = try XCTUnwrap(row.line, "\(item.title) has no part of the line")
            XCTAssertTrue(cell.bounds.contains(line), "\(item.title): inside its own row: \(line)")
            XCTAssertGreaterThanOrEqual(line.minY, row.icon.maxY + 4, "\(item.title): under the row's icon, and clear of it")
            XCTAssertEqual(line.midX, row.icon.midX, accuracy: 0.5, "\(item.title): under the icon's middle")
            XCTAssertLessThan(line.maxX, row.name.minX, "\(item.title): clear of its name")
            XCTAssertLessThanOrEqual(row.name.maxX, cell.bounds.maxX, "\(item.title): premise: a long name is cut at the row's edge")
            XCTAssertEqual(line.maxY, cell.bounds.maxY, accuracy: 0.5, "\(item.title): down to the row's foot")
        }

        // The rows set in, with the icons the app gives them.
        let setIn = listed.filter { $0.remediaBranch != nil && $0.remediaBranch?.part != .start }
        XCTAssertEqual(setIn.map(\.title), ["Collections", "Time Machine", "Journeys", "Time Machine"], "premise: the rows set in")
        for item in setIn {
            let row = try drawn(item)
            let line = try XCTUnwrap(row.line, "\(item.title) has no part of the line")
            XCTAssertTrue(cell.bounds.contains(line), "\(item.title): inside its own row, so it is over no other row: \(line)")
            XCTAssertLessThanOrEqual(line.maxX, row.icon.minX - 2, "\(item.title): clear of the row's icon")
            XCTAssertLessThan(line.maxX, row.name.minX, "\(item.title): and of its name")
            XCTAssertEqual(line.minX + RemediaSidebarBranch.weight / 2, atMargin.icon.midX, accuracy: 0.5,
                           "\(item.title): it comes down under the middle of where a library's icon stands")
            XCTAssertEqual(line.minY, 0, accuracy: 0.5, "\(item.title): from the row's top edge")
            XCTAssertEqual(line.maxY, item.remediaBranch?.part == .end ? cell.bounds.midY : cell.bounds.maxY, accuracy: 0.5,
                           "\(item.title): to its middle when it is the last, and on to its foot when it is not")
        }

        XCTAssertNil(try drawn(plain).line, "a cell used again for a row on no line has none")
        XCTAssertNil(try drawn(ShellSidebarItem(tab: .home, title: "Home", icon: "house.fill")).line)
        let view = try XCTUnwrap(views(RemediaSidebarBranch.Line.self, in: cell).first, "the row's part of the line, hidden")
        XCTAssertFalse(view.isUserInteractionEnabled, "it takes no press")
        XCTAssertFalse(view.canBecomeFocused, "and is no stop for focus")
    }

    // MARK: - In the sidebar

    /// While a row set in under a library is in focus, that library's row is a little brighter than
    /// a row at rest, with no capsule, and no other library's row is. The row in focus is the white
    /// capsule with dark letters, as any row in focus is, with no line on it.
    func test_whileARowSetInIsInFocus_itsLibrarysRowIsALittleBrighter_andNoOtherLibrarysIs() async throws {
        try await open(rows())
        let inFocus = UIColor.white.withAlphaComponent(0.91)
        XCTAssertGreaterThanOrEqual(lit[1], rest[1] + 0.1, "brighter at a glance")
        XCTAssertLessThanOrEqual(lit[1], 0.9, "and short of the white of the row whose page is open")

        // Focus on a row that is on no line: each movie library is joined to the rows set in under it, and no other row is.
        await focus(shows)
        XCTAssertEqual(joined(), ["Films", "Collections", "Time Machine", "Journeys", Self.longName, "Time Machine"])
        for tab in [films, collections, timeMachine, .remediaJourneys, more, moreTimeMachine] {
            let part = try XCTUnwrap(lines(in: try cell(tab)).first, "\(tab) has no part of the line")
            XCTAssertTrue(try cell(tab).frame.contains(part.convert(part.bounds, to: list)),
                          "\(tab): the view is inside its own row's frame, so it is over no other row")
        }
        // One line from under the library's icon to the last row set in: each row's part meets the next row's.
        let first = [films, collections, timeMachine, .remediaJourneys]
        for (above, below) in zip(first, first.dropFirst()) {
            XCTAssertEqual(try line(above).maxY, try line(below).minY, accuracy: 0.5, "\(above) and \(below)")
            XCTAssertEqual(try line(above).minX, try line(below).minX, accuracy: 0.5, "\(above) and \(below)")
        }
        XCTAssertEqual(try line(more).maxY, try line(moreTimeMachine).minY, accuracy: 0.5, "the second library's own line")
        XCTAssertLessThan(try line(.remediaJourneys).maxY, try cell(shows).frame.minY, "the line ends at the last row set in")
        XCTAssertEqual(try letters(films), rest, "premise: a library's row at rest")
        XCTAssertEqual(try letters(more), rest)

        // Onto the second library's Time Machine: that library's row, and no other.
        await focus(moreTimeMachine)
        await eventually("the library's row is a little brighter") { (try? self.letters(self.more)) == self.lit }
        XCTAssertEqual(try icon(more), lit, "its icon with its name")
        XCTAssertEqual(try capsule(more), .clear, "with no capsule: it is not taken for the row in focus")
        XCTAssertEqual(try letters(moreTimeMachine), dark, "the row in focus is a white capsule with dark letters, as any row in focus is")
        XCTAssertEqual(try capsule(moreTimeMachine), inFocus)
        XCTAssertEqual(try letters(films), rest, "the other movie library's row is a row at rest")
        XCTAssertEqual(try letters(shows), rest)
        XCTAssertEqual(joined(), ["Films", "Collections", "Time Machine", "Journeys", Self.longName],
                       "the row in focus is its capsule, with no line on it, and the line still comes down to it from its library's icon")

        // Onto a row of the first library. The Journeys row names no library of its own: it is the library's it stands under.
        await focus(.remediaJourneys)
        await eventually("the first library's row is a little brighter") { (try? self.letters(self.films)) == self.lit }
        XCTAssertEqual(try letters(more), rest, "and the second library's row is back at rest")
        XCTAssertEqual(joined(), ["Films", "Collections", "Time Machine", Self.longName, "Time Machine"])

        // From one row of a library to another: its library's row stays as it is.
        await focus(collections)
        await eventually("the library's row is still a little brighter") { (try? self.letters(self.films)) == self.lit }
        XCTAssertEqual(try icon(films), lit)

        // Onto the library's own row: it is the row in focus, a capsule with no line on it, and its rows are joined as before.
        await focus(films)
        await eventually("the library's own row in focus has dark letters") { (try? self.letters(self.films)) == self.dark }
        XCTAssertEqual(try capsule(films), inFocus)
        XCTAssertEqual(joined(), ["Collections", "Time Machine", "Journeys", Self.longName, "Time Machine"])

        // Away from the library and its rows.
        await focus(timeMachine)
        await eventually("the library's row is a little brighter again") { (try? self.letters(self.films)) == self.lit }
        await focus(shows)
        await eventually("the library's row is a row at rest once focus has left its rows") { (try? self.letters(self.films)) == self.rest }
        XCTAssertEqual(try icon(films), rest)
    }

    /// Closed, the sidebar is its capsule and shows no row: the line is in the list of rows, so it is gone with them.
    func test_theClosedSidebar_drawsNoLine() async throws {
        let sidebar = ShellSidebarViewController()
        try await window(showing: sidebar)
        sidebar.setSections(rows())
        sidebar.setExpanded(true, animated: false)
        let list = try XCTUnwrap(sidebar.focusTarget as? UICollectionView)
        list.layoutIfNeeded()
        // Counted by the rows that have a part, not by the parts that show: the row in focus has its part and shows none of it.
        let parts = list.visibleCells.flatMap { views(RemediaSidebarBranch.Line.self, in: $0) }.filter { !$0.isHidden }
        XCTAssertEqual(parts.count, 6, "premise: open, the two movie libraries and the four rows set in have their parts of the line, wherever focus is")

        sidebar.setExpanded(false, animated: false)

        XCTAssertTrue(list.isHidden, "premise: the closed sidebar does not show its list of rows")
        XCTAssertTrue(views(RemediaSidebarBranch.Line.self, in: sidebar.view).allSatisfy { $0.isDescendant(of: list) },
                      "every part of the line is in the list of rows")
    }

    // MARK: - A row the list keeps

    /// A sidebar long enough to scroll lets a library's row leave the screen while focus is among
    /// the rows set in under it. The list hides such a row and keeps it, and shows it again as it
    /// is, without asking the sidebar for it. So the row is drawn again while it is away, and
    /// comes back drawn for where focus is by then.
    func test_aLibrarysRowThatHasLeftTheScreen_comesBackDrawnForWhereFocusIs() async throws {
        try await open(rows())
        let top = list.contentOffset
        /// The list is moved on until the library's row is just past its top edge.
        func away() throws {
            let row = try cell(films)
            list.setContentOffset(CGPoint(x: top.x, y: row.frame.maxY + 1), animated: false)
            list.layoutIfNeeded()
            XCTAssertTrue(row.isHidden, "premise: the list hides a row that has left the screen")
        }
        func back() {
            list.setContentOffset(top, animated: false)
            list.layoutIfNeeded()
        }

        // Focus leaves the library's rows while its own row is away.
        await focus(timeMachine)
        await eventually("premise: the library's row is a little brighter") { (try? self.letters(self.films)) == self.lit }
        try away()
        await focus(shows)
        back()
        await eventually("the library's row comes back a row at rest") { (try? self.letters(self.films)) == self.rest }
        XCTAssertEqual(asDrawn(), asDue(), "focus left the library's rows while its own row was away")

        // And focus comes to one of its rows while its own row is away.
        try away()
        await focus(timeMachine)
        back()
        await eventually("the library's row comes back a little brighter") { (try? self.letters(self.films)) == self.lit }
        XCTAssertEqual(asDrawn(), asDue(), "focus came to one of the library's rows while its own row was away")
    }

    // MARK: - The rows set again

    /// Whatever is done to the list while a row set in is in focus, nothing of it is left behind:
    /// afterwards a library's row is a little brighter only while one of its rows is in focus, and
    /// only the row in focus has its part of the line hidden.
    func test_afterTheRowsAreSetAgain_andTheSidebarIsClosedAndOpened_nothingIsLeftBrighterOrHidden() async throws {
        try await open(rows())
        await focus(timeMachine)
        await eventually("premise: the library's row is a little brighter") { (try? self.letters(self.films)) == self.lit }
        XCTAssertEqual(joined(), ["Films", "Collections", "Journeys", Self.longName, "Time Machine"], "premise: and the row in focus has no line on it")

        // The same rows again: nothing is touched.
        try await give(rows())
        XCTAssertTrue(try cell(timeMachine).isFocused, "the same rows set again leave focus where it is")
        XCTAssertEqual(try letters(films), lit, "and the library's row as it is")
        XCTAssertEqual(asDrawn(), asDue(), "after the same rows were set again")

        // One row renamed: the list fills every row in again.
        try await give(rows(shows: "Series"))
        XCTAssertNotNil(views(UILabel.self, in: try cell(shows)).first { $0.text == "Series" }, "premise: the rows were set again")
        XCTAssertEqual(asDrawn(), asDue(), "after the rows were set again with one renamed")

        // One row fewer, from a row set in once more.
        await focus(collections)
        await eventually("premise: the library's row is a little brighter again") { (try? self.letters(self.films)) == self.lit }
        try await give(rows(shows: "Series", journeys: false))
        XCTAssertEqual(list.numberOfItems(inSection: 2), 6, "premise: the rows were set again, with one fewer")
        XCTAssertEqual(asDrawn(), asDue(), "after the rows were set again with one fewer")

        // Closed and opened, from a row set in once more.
        await focus(timeMachine)
        await eventually("premise: the library's row is a little brighter once more") { (try? self.letters(self.films)) == self.lit }
        sidebar.setExpanded(false, animated: false)
        try await settled()
        XCTAssertTrue(list.isHidden, "premise: closed, the sidebar does not show its rows")
        sidebar.setExpanded(true, animated: false)
        try await settled()
        XCTAssertFalse(list.isHidden, "premise: and open, it does")
        XCTAssertEqual(asDrawn(), asDue(), "after the sidebar was closed and opened")

        // With focus on a row that is on no line, every library's row is a row at rest and every part of the line shows.
        await focus(shows)
        await eventually("the library's row is a row at rest") { (try? self.letters(self.films)) == self.rest }
        XCTAssertEqual(try letters(more), rest, "and so is the other library's")
        XCTAssertEqual(joined(), ["Films", "Collections", "Time Machine", Self.longName, "Time Machine"],
                       "no part of the line is left hidden on a row that is not in focus")
        XCTAssertEqual(asDrawn(), asDue())
    }

    // MARK: - No round

    /// Only a row set in has its library's row drawn again. A library's own row has no row drawn
    /// again, so no two rows can dress each other in a round.
    func test_aLibrarysOwnRow_hasNoOtherRowDrawnAgain() throws {
        // Two cells side by side in one view, as the list holds its rows' cells.
        let held = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 156))
        let own = ShellSidebarRowCell(frame: CGRect(x: 0, y: 0, width: 320, height: 78))
        let other = ShellSidebarRowCell(frame: CGRect(x: 0, y: 78, width: 320, height: 78))
        held.addSubview(own)
        held.addSubview(other)
        let library = try XCTUnwrap(rows().flatMap(\.items).first { $0.tab == films }, "the first movie library's own row")
        XCTAssertEqual(library.remediaBranch?.part, .start, "premise: the library's own row is where its line starts")
        // A second cell that carries the library's tab, as a cell the list has put away does once the rows are set again.
        other.configure(item: ShellSidebarItem(tab: films, title: "Films", icon: "film.fill"), isSelectedTab: false)
        let name = try XCTUnwrap(views(UILabel.self, in: other).first { $0.text == "Films" }, "the other cell's name")
        name.textColor = .red   // a colour the sidebar gives no row: it is gone once the row is drawn again

        own.configure(item: library, isSelectedTab: false)

        XCTAssertEqual(name.textColor, .red, """
            the guard `place.part != .start` in RemediaSidebarBranch.dress: a library's own row has no other row drawn again. \
            Without it two cells that carry one library's tab, as the list's put-away cells do when the rows are set again, \
            dress each other without end
            """)
    }

    // MARK: - A little brighter

    /// A little brighter is more of the row's own colour. The row of the page that is open and a
    /// row in focus are drawn whole already, and stay as they are.
    func test_aLittleBrighter_isMoreOfTheRowsOwnColour_andLeavesAWholeColourAsItIs() {
        let lift = Double(RemediaSidebarBranch.lift)
        XCTAssertEqual(shade(RemediaSidebarBranch.lit(UIColor.white.withAlphaComponent(0.7))), [1, ((0.7 + lift) * 100).rounded() / 100],
                       "a row at rest")
        XCTAssertEqual(shade(RemediaSidebarBranch.lit(.white)), [1, 1], "the row of the page that is open")
        XCTAssertEqual(shade(RemediaSidebarBranch.lit(.black)), [0, 1], "a row in focus")
        XCTAssertGreaterThan(lift, 0)
    }
}
