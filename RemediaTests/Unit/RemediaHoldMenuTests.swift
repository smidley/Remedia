// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaHoldMenuTests.swift
//  RemediaTests
//
//  The menu a held Select opens stays inside the part of the screen every TV shows: tvOS's
//  safe area, 60 pt from the top and bottom and 80 pt from the sides. A menu too tall for it
//  is cut to it and scrolls, and its list starts at the panel's top.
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

    /// The menu over a page of its own, at rest once its first row holds focus.
    private func shownMenu(_ sections: [[TileMenuAction]], beside tile: CGRect) async throws -> TileMenuPopupViewController {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        self.window = window
        let menu = TileMenuPopupViewController(sections: sections, sourceFrame: tile)
        window.rootViewController?.present(menu, animated: false)
        for _ in 0..<60 where !menu.rows[0].isFocused {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(menu.rows[0].isFocused, "premise: the menu opens with focus on its first row")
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
}
