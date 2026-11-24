// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaMenuCapsuleTests.swift
//  RemediaTests
//
//  A menu's highlight is one capsule that glides to a neighbouring row, is made at once
//  for a long jump, keeps the text under it dark and the text beside it light, and is red only
//  over a destructive row.
//

import XCTest
@testable import Remedia

@MainActor
final class RemediaMenuCapsuleTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        try await super.tearDown()
    }

    private func row(_ title: String, destructive: Bool = false) -> TileMenuAction {
        TileMenuAction(verbatim: title, systemImage: "star", destructive: destructive) {}
    }

    /// The menu over a page of its own, at rest once its first row holds focus.
    private func shownMenu(_ sections: [[TileMenuAction]]) async throws -> TileMenuPopupViewController {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        self.window = window
        let menu = TileMenuPopupViewController(sections: sections, sourceFrame: CGRect(x: 200, y: 200, width: 260, height: 390))
        window.rootViewController?.present(menu, animated: false)
        for _ in 0..<60 where !(menu.rows.first?.isFocused ?? false) {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(menu.rows.first?.isFocused ?? false, "premise: the menu opens with focus on its first row")
        return menu
    }

    private func list(of menu: TileMenuPopupViewController) throws -> UIView {
        try XCTUnwrap(menu.rows.first?.superview)
    }

    /// The capsule each row's ink shows, in the list's coordinates.
    private func capsules(_ menu: TileMenuPopupViewController) throws -> [CGRect] {
        let list = try list(of: menu)
        return menu.rows.map { $0.ink.capsule(in: list) }
    }

    /// Where the capsule rests on `row`: across the row, 74 pt tall, on its middle.
    private func resting(on row: MenuRowButton) -> CGRect {
        row.frame.insetBy(dx: 0, dy: (row.frame.height - 74) / 2)
    }

    private func labels(in view: UIView) -> [UILabel] {
        ((view as? UILabel).map { [$0] } ?? []) + view.subviews.flatMap(labels(in:))
    }

    func test_theMenuOpens_withOneCapsule_onItsFirstRow_madeAtOnce() async throws {
        let menu = try await shownMenu([[row("Play"), row("More Info"), row("Go to Show")]])
        let capsules = try capsules(menu)
        for capsule in capsules {
            XCTAssertEqual(capsule, resting(on: menu.rows[0]), "every row shows the one capsule, on the first row")
        }
        XCTAssertFalse(menu.rows.contains { $0.ink.isGliding }, "the first place is no glide")
    }

    func test_aMoveToTheNextRow_glides_andALongJump_isMadeAtOnce_evenMidGlide() async throws {
        let menu = try await shownMenu([[row("A"), row("B"), row("C"), row("D")]])
        let rows = menu.rows

        menu.remediaFocusMoved(to: rows[1], from: rows[0])
        XCTAssertTrue(rows.allSatisfy { $0.ink.isGliding }, "to a neighbour, the capsule glides")
        XCTAssertEqual(try capsules(menu), Array(repeating: resting(on: rows[1]), count: 4), "headed for the second row")

        // A second press before the glide is over: it carries on from where it is.
        menu.remediaFocusMoved(to: rows[2], from: rows[1])
        XCTAssertTrue(rows.allSatisfy { $0.ink.isGliding })
        XCTAssertEqual(try capsules(menu), Array(repeating: resting(on: rows[2]), count: 4))

        menu.remediaFocusMoved(to: rows[0], from: rows[2])
        XCTAssertFalse(rows.contains { $0.ink.isGliding }, "a long jump is made at once, and the glide it cut is gone")
        XCTAssertEqual(try capsules(menu), Array(repeating: resting(on: rows[0]), count: 4))
    }

    func test_withReduceMotion_theCapsuleIsPlacedOnItsRow_withNoGlide() async throws {
        let menu = try await shownMenu([[row("A"), row("B")]])
        let saved = RemediaMotion.isReduced
        RemediaMotion.isReduced = { true }
        defer { RemediaMotion.isReduced = saved }

        menu.remediaFocusMoved(to: menu.rows[1], from: menu.rows[0])
        XCTAssertFalse(menu.rows.contains { $0.ink.isGliding }, "no glide")
        XCTAssertEqual(try capsules(menu), Array(repeating: resting(on: menu.rows[1]), count: 2), "the capsule is on its row")
    }

    func test_redIsTheDestructiveRowsOwn_andTheTextUnderTheCapsuleIsAlwaysDark() async throws {
        let menu = try await shownMenu([[row("Play"), row("Delete Rule", destructive: true)]])
        let (plain, destructive) = (menu.rows[0], menu.rows[1])

        XCTAssertEqual(plain.ink.backgroundColor, .white, "the capsule over a row is white")
        XCTAssertEqual(destructive.ink.backgroundColor, .systemRed, "and red only over the destructive row")
        func colors(_ view: UIView) -> [UIColor?] { labels(in: view).map(\.textColor) }
        XCTAssertEqual(colors(plain.ink), [.black], "under the capsule: dark on white")
        XCTAssertEqual(colors(destructive.ink), [.white], "white on red")
        XCTAssertEqual(labels(in: plain).map(\.textColor).filter { $0 != .black }, [.white], "beside it: white on the glass")
        XCTAssertTrue(labels(in: destructive).map(\.textColor).contains(.systemRed), "red on the glass")

        // The inks of two rows overlap. The row the capsule goes to lies in front, so its neighbour's colour
        // never edges it: here the red of the row under it, once the capsule is back on the first row.
        menu.remediaFocusMoved(to: destructive, from: plain)
        menu.remediaFocusMoved(to: plain, from: destructive)
        XCTAssertTrue(plain.superview?.subviews.last === plain, "the row the capsule rests on lies in front")
    }

    /// Mid-glide the capsule spans two rows. Wherever it is, it shows a row's ink: never the glass.
    func test_theInksOfNeighbouringRows_leaveNoGap_acrossADivider_either() async throws {
        let menu = try await shownMenu([[row("A"), row("B")], [row("C")]])
        let list = try list(of: menu)
        let inks = menu.rows.map { $0.ink.convert($0.ink.bounds, to: list) }
        for (upper, lower) in zip(inks, inks.dropFirst()) {
            XCTAssertGreaterThanOrEqual(upper.maxY, lower.minY, "one ink reaches the next")
        }
        // In one section a white row can touch a red one. The capsule resting on either overhangs the
        // other by 4 pt, and no ink reaches further: so mid-glide the split between the two colours is
        // never further than that from the edge between the rows.
        let (a, b) = (menu.rows[0].frame, menu.rows[1].frame)
        XCTAssertEqual(a.maxY, b.minY, "premise: the first two rows touch")
        XCTAssertLessThanOrEqual(inks[0].maxY, b.minY + 4, "the upper row's ink reaches 4 pt into the lower row")
        XCTAssertGreaterThanOrEqual(inks[1].minY, a.maxY - 4, "the lower row's ink reaches 4 pt into the upper row")
        XCTAssertTrue(menu.rows.allSatisfy { $0.ink.backgroundColor.map { $0.cgColor.alpha == 1 } ?? false },
                      "and covers the row's own light text where the capsule is")
        let layers = list.subviews
        let lastDivider = try XCTUnwrap(layers.lastIndex { !($0 is MenuRowButton) && $0.bounds.height < 30 }, "premise: a divider")
        let firstRow = try XCTUnwrap(layers.firstIndex { $0 is MenuRowButton })
        XCTAssertLessThan(lastDivider, firstRow, "a divider's hairline lies under the capsule, not across it")
    }

    /// VoiceOver, and anything that reads the menu, finds each title once.
    func test_eachTitleIsReadOnce() async throws {
        let menu = try await shownMenu([[row("Play"), row("More Info")]])
        XCTAssertTrue(menu.rows.allSatisfy { $0.ink.accessibilityElementsHidden })
    }
}
