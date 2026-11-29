// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaHoldMenuTests.swift
//  RemediaTests
//
//  The menu a held Select opens stays inside the part of the screen every TV shows: tvOS's
//  safe area, 60 pt from the top and bottom and 80 pt from the sides. A menu too tall for it
//  is cut to it and scrolls, and its list starts at the panel's top. A cut menu's rows fade out
//  toward an edge of the panel while more rows lie beyond it (`RemediaMenuFade`); a menu whose
//  rows all fit has no fade.
//

import XCTest
@testable import Remedia

@MainActor
final class RemediaHoldMenuTests: XCTestCase {
    private var window: UIWindow?
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    /// What tvOS keeps clear of a TV's overscan: 80 pt at the sides, 60 pt at the top and bottom.
    private let safe = CGRect(x: 80, y: 60, width: 1760, height: 960)

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        try await super.tearDown()
    }

    private func rows(_ count: Int) -> [TileMenuAction] {
        (0..<count).map { TileMenuAction(verbatim: "Row \($0)", systemImage: "star") {} }
    }

    /// The menu over a page of its own, at rest once the row it opens on holds focus.
    private func shownMenu(_ sections: [[TileMenuAction]], beside tile: CGRect,
                           openingOn row: Int = 0) async throws -> TileMenuPopupViewController {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        self.window = window
        let menu = TileMenuPopupViewController(sections: sections, sourceFrame: tile)
        window.rootViewController?.present(menu, animated: false)
        for _ in 0..<60 where !menu.rows[row].isFocused {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(menu.rows[row].isFocused, "premise: the menu opens with focus on row \(row)")
        // The entrance is a spring of 0.42 s.
        try await Task.sleep(for: .milliseconds(700))
        return menu
    }

    private func panel(of menu: TileMenuPopupViewController) throws -> UIVisualEffectView {
        try XCTUnwrap(menu.view.subviews.compactMap { $0 as? UIVisualEffectView }.first)
    }

    private func list(of menu: TileMenuPopupViewController) throws -> UIScrollView {
        try XCTUnwrap(panel(of: menu).contentView.subviews.compactMap { $0 as? UIScrollView }.first)
    }

    /// The mask a cut menu's rows are shown through, and how much of them it shows at the panel's
    /// very top and at its very foot: 1 is all, 0 nothing.
    private func edges(of menu: TileMenuPopupViewController) throws -> (mask: CAGradientLayer, top: CGFloat, foot: CGFloat) {
        let mask = try XCTUnwrap(panel(of: menu).contentView.layer.mask as? CAGradientLayer,
                                 "a cut menu's rows are shown through a mask on the view around the list")
        let colors = (mask.colors ?? []).map { $0 as! CGColor }
        return (mask, try XCTUnwrap(colors.first).alpha, try XCTUnwrap(colors.last).alpha)
    }

    func test_whereverItsTileIs_aMenuIsPlacedInsideTheSafeArea() {
        let tiles = [
            CGRect(x: 80, y: 200, width: 260, height: 390),      // a poster in a row's first place
            CGRect(x: 1580, y: 200, width: 260, height: 390),    // and in its last
            CGRect(x: 80, y: 640, width: 410, height: 279),      // a card low on the screen
            CGRect(x: 80, y: 900, width: 260, height: 390),      // a tile that runs off the foot
            CGRect(x: 80, y: -200, width: 260, height: 390),     // and one that runs off the top
            CGRect(x: 80, y: 300, width: 1760, height: 600),     // a card as wide as the page
        ]
        for tile in tiles {
            for height in [98, 380, 600, 960, 1200, 1500] as [CGFloat] {
                let frame = TileMenuPlacement.place(panel: CGSize(width: 440, height: height), beside: tile, in: screen).frame
                XCTAssertTrue(safe.contains(frame), "a panel \(height) pt tall beside \(tile) is placed at \(frame)")
            }
        }
    }

    func test_aMenuTallerThanTheScreen_isCutToTheSafeArea() {
        let tile = CGRect(x: 80, y: 600, width: 260, height: 390)
        let frame = TileMenuPlacement.place(panel: CGSize(width: 440, height: 1418), beside: tile, in: screen).frame
        XCTAssertEqual(frame.minY, safe.minY)
        XCTAssertEqual(frame.maxY, safe.maxY)
    }

    func test_aMenuOfMoreRowsThanFit_isShownInsideTheSafeArea_itsListAtThePanelsTop() async throws {
        let menu = try await shownMenu([rows(21)], beside: CGRect(x: 80, y: 600, width: 260, height: 390))
        XCTAssertEqual(menu.view.safeAreaLayoutGuide.layoutFrame, safe, "premise: tvOS's own safe area")
        let panel = try panel(of: menu), list = try list(of: menu)
        XCTAssertTrue(safe.contains(panel.frame), "the panel is at \(panel.frame)")
        XCTAssertEqual(list.adjustedContentInset, .zero, "a panel inside the safe area is given no room of tvOS's own")
        XCTAssertEqual(list.contentOffset, .zero, "the list starts at the panel's top")
        let first = menu.rows[0].convert(menu.rows[0].bounds, to: panel)
        XCTAssertEqual(first.minY, 16, "the first row stands the panel's inset under its top")
        XCTAssertGreaterThan(list.contentSize.height, list.bounds.height, "premise: more rows than fit")
    }

    func test_aMenuLowOnTheScreen_showsEveryRowInsideThePanel() async throws {
        let menu = try await shownMenu([rows(4), rows(3)], beside: CGRect(x: 80, y: 900, width: 410, height: 279))
        let panel = try panel(of: menu), list = try list(of: menu)
        XCTAssertTrue(safe.contains(panel.frame), "the panel is at \(panel.frame)")
        XCTAssertEqual(list.contentOffset, .zero)
        XCTAssertEqual(list.contentSize.height, list.bounds.height, "a menu that fits has nothing to scroll")
        for row in menu.rows {
            XCTAssertTrue(panel.bounds.contains(row.convert(row.bounds, to: panel)), "every row is inside the panel")
        }
    }

    // MARK: - The fade at a cut menu's edges

    func test_theFadesStrengths_goByHowMuchOfTheRowsLiesBeyondAnEdge() {
        func strengths(_ offset: CGFloat, rows: CGFloat = 1418, panel: CGFloat = 960) -> [CGFloat] {
            let fade = RemediaMenuFade.strengths(offset: offset, rows: rows, panel: panel, padding: 16)
            return [fade.top, fade.foot]
        }
        XCTAssertEqual(RemediaMenuFade.full, 33, "premise: a fade is full once half a row lies beyond its edge")
        // 458 pt of the list are out of sight, 16 pt of them the padding under the last row.
        XCTAssertEqual(strengths(0), [0, 1], "at its start a list fades at the foot alone")
        XCTAssertEqual(strengths(16), [0, 1], "the padding over the first row hides no row")
        XCTAssertEqual(strengths(32.5), [0.5, 1], "a quarter of the first row gone is half a fade at the top")
        XCTAssertEqual(strengths(49), [1, 1], "half a row gone is all of it")
        XCTAssertEqual(strengths(200), [1, 1], "in the middle it fades at both edges")
        XCTAssertEqual(strengths(409), [1, 1], "half a row still hidden: all of the fade at the foot")
        XCTAssertEqual(strengths(425.5), [1, 0.5], "a quarter of a row, half of it")
        XCTAssertEqual(strengths(442), [1, 0], "the last row in sight: no fade at the foot")
        XCTAssertEqual(strengths(452.5), [1, 0], "where tvOS rests the list with its last row in focus")
        XCTAssertEqual(strengths(458), [1, 0], "at its end it fades at the top alone")
        XCTAssertEqual(strengths(-30), [0, 1], "pulled past its start")
        XCTAssertEqual(strengths(500), [1, 0], "and past its end")
        // A list only a little taller than its panel has only that much to hide.
        XCTAssertEqual(strengths(0, rows: 992.5), [0, 0.5])
        XCTAssertEqual(strengths(32.5, rows: 992.5), [0.5, 0])
        // Rows that fit have no fade, wherever the list is.
        XCTAssertEqual(strengths(0, rows: 960), [0, 0])
        XCTAssertEqual(strengths(0, rows: 380), [0, 0])
        XCTAssertEqual(strengths(40, rows: 380), [0, 0])
    }

    func test_aMenuOfMoreRowsThanFit_atItsStart_fadesAtTheFoot_andNotAtTheTop() async throws {
        let menu = try await shownMenu([rows(21)], beside: CGRect(x: 80, y: 600, width: 260, height: 390))
        let panel = try panel(of: menu), list = try list(of: menu)
        XCTAssertEqual(list.contentOffset.y, 0, "premise: the list is at its start")
        let fade = try edges(of: menu)
        XCTAssertEqual(fade.top, 1, "nothing lies over the first row, so the top edge shows all")
        XCTAssertEqual(fade.foot, 0, "rows lie under the foot, so they fade out there")
        // The mask is the panel's size and stands still, and a fade is two rows tall.
        XCTAssertEqual(fade.mask.frame, CGRect(origin: .zero, size: panel.bounds.size))
        XCTAssertEqual(panel.bounds.height, 960)
        XCTAssertEqual(fade.mask.startPoint.x, fade.mask.endPoint.x)
        XCTAssertEqual(fade.mask.startPoint.y, 0)
        XCTAssertEqual(fade.mask.endPoint.y, 1)
        let stops = (fade.mask.locations ?? []).map { CGFloat(truncating: $0) * 960 }
        XCTAssertEqual(stops.count, 4)
        for (stop, wanted) in zip(stops, [0, 132, 828, 960] as [CGFloat]) {
            XCTAssertEqual(stop, wanted, accuracy: 0.01)
        }
        XCTAssertNil(list.layer.mask, "the list itself has no mask: one would move with its rows")
    }

    func test_aMenuOfMoreRowsThanFit_openedOnItsLastRow_fadesAtTheTop_andNotAtTheFoot() async throws {
        var actions = rows(21)
        actions[20].startsInFocus = true
        let menu = try await shownMenu([actions], beside: CGRect(x: 80, y: 600, width: 260, height: 390), openingOn: 20)
        let list = try list(of: menu)
        // tvOS eases the list to the row in focus: wait until it rests there, not for a fixed time.
        for _ in 0..<50 where try edges(of: menu).foot < 1 { try await Task.sleep(for: .milliseconds(100)) }
        let panel = try panel(of: menu), last = menu.rows[20]
        XCTAssertTrue(panel.bounds.contains(last.convert(last.bounds, to: panel)),
                      "premise: tvOS has scrolled the list until the row in focus, its last, shows whole")
        XCTAssertGreaterThan(list.contentOffset.y, 400)
        let fade = try edges(of: menu)
        XCTAssertEqual(fade.top, 0, "rows lie over the top, so they fade out there")
        XCTAssertEqual(fade.foot, 1, "nothing lies under the last row, so the foot shows all")
    }

    func test_aMenuOfMoreRowsThanFit_inTheMiddle_fadesAtBothEdges_andByTheOffset() async throws {
        let menu = try await shownMenu([rows(21)], beside: CGRect(x: 80, y: 600, width: 260, height: 390))
        let list = try list(of: menu)
        let end = list.contentSize.height - list.bounds.height
        XCTAssertEqual(end, 458, "premise: 21 rows are 458 pt taller than the panel")

        list.contentOffset.y = 200
        var fade = try edges(of: menu)
        XCTAssertEqual(fade.top, 0)
        XCTAssertEqual(fade.foot, 0)

        list.contentOffset.y = 32.5
        fade = try edges(of: menu)
        XCTAssertEqual(fade.top, 0.5, accuracy: 0.01, "a quarter of the first row gone: the top edge shows half")
        XCTAssertEqual(fade.foot, 0)

        list.contentOffset.y = 16
        fade = try edges(of: menu)
        XCTAssertEqual(fade.top, 1, "only the padding over the first row has gone")

        list.contentOffset.y = end - 32.5
        fade = try edges(of: menu)
        XCTAssertEqual(fade.top, 0)
        XCTAssertEqual(fade.foot, 0.5, accuracy: 0.01)

        list.contentOffset.y = 0
        fade = try edges(of: menu)
        XCTAssertEqual(fade.top, 1, "back at its start, the top edge shows all again")
        XCTAssertEqual(fade.foot, 0)
    }

    func test_aMenuWhoseRowsAllFit_hasNoFade_noMask_andNoNewView() async throws {
        let menu = try await shownMenu([rows(5)], beside: CGRect(x: 80, y: 200, width: 260, height: 390))
        let panel = try panel(of: menu), list = try list(of: menu)
        XCTAssertNil(panel.contentView.layer.mask)
        XCTAssertNil(panel.layer.mask)
        XCTAssertNil(list.layer.mask)
        XCTAssertNil(list.delegate, "nothing follows a list that has nothing to scroll")
        XCTAssertEqual(panel.contentView.subviews, [list], "the list is all the panel holds")
        XCTAssertEqual(panel.frame.height, 5 * 66 + 32)
    }
}
