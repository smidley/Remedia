// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeasonTickTests.swift
//  RemediaTests
//
//  An episode card in focus brightens its title and draws a short tick from its point on
//  the season line toward its still. The ring of the episode to watch next stays where the viewer
//  is. Two cards in a key window, with tvOS's own focus moved between them.
//

import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaSeasonTickTests: XCTestCase {
    /// A page that sends focus where it is told.
    private final class FocusHost: UIViewController {
        var wanted: UIView?
        override var preferredFocusEnvironments: [UIFocusEnvironment] { wanted.map { [$0] } ?? super.preferredFocusEnvironments }
    }

    private struct Card {
        let cell: RemediaEpisodeCardCell
        let line: RemediaSeasonLineView
        let title: UILabel
        var face: UIView { cell.preferredFocusEnvironments.first as! UIView }
    }

    private var host: FocusHost!
    private var window: UIWindow!

    private func episode(_ id: String, number: Int) -> MediaItem {
        let ref = { MediaItemRef(providerID: "jellyfin:srv", itemID: $0) }
        return MediaItem(
            ref: ref(id), kind: .episode, title: "Title \(id)", sortTitle: nil, overview: nil, year: nil, runtime: 2400,
            parentRef: ref("s1"), grandparentRef: ref("show"), episodeNumber: number, seasonNumber: 1, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    /// Episode 3, up next, and episode 7 beside it, on the page of a key window.
    private func twoCards() throws -> (three: Card, seven: Card) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        window = UIWindow(windowScene: scene)
        host = FocusHost()
        window.rootViewController = host
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor [window] in window?.isHidden = true; appWindow?.makeKey() }

        func card(_ id: String, number: Int, point: RemediaSeasonProgress.Point, x: CGFloat) throws -> Card {
            let cell = RemediaEpisodeCardCell(frame: CGRect(origin: CGPoint(x: x, y: 300), size: RemediaSeasonTimeline.cellSize))
            host.view.addSubview(cell)
            cell.configure(episode: episode(id, number: number), point: point)
            cell.layoutIfNeeded()
            let line = try XCTUnwrap(views(RemediaSeasonLineView.self, in: cell).first)
            let title = try XCTUnwrap(views(UILabel.self, in: cell).first { $0.text == "Title \(id)" })
            return Card(cell: cell, line: line, title: title)
        }
        let three = try card("e3", number: 3, point: RemediaSeasonProgress.Point(isNext: true, reached: 0.4), x: 80)
        let seven = try card("e7", number: 7, point: RemediaSeasonProgress.Point(), x: 80 + RemediaSeasonTimeline.cellSize.width + 80)
        return (three, seven)
    }

    private func views<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        root.subviews.flatMap { ([$0 as? T].compactMap { $0 }) + views(type, in: $0) }
    }

    /// Moves tvOS's own focus onto `card`.
    private func focus(_ card: Card) async throws {
        host.wanted = card.face
        for _ in 0..<150 where !card.face.isFocused {
            if !window.isKeyWindow { window.makeKey() }
            host.setNeedsFocusUpdate()
            host.updateFocusIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
        host.wanted = nil
        try XCTSkipUnless(card.face.isFocused, "this simulator gave the test's window no focus")
    }

    private func rest() async { try? await Task.sleep(for: .seconds(RemediaMotion.settle + 0.15)) }

    private func shows(_ tick: UIView) -> Bool {
        tick.superview != nil && !tick.isHidden && tick.alpha == 1 && tick.transform == .identity && tick.frame.height > 10
    }
    private func gone(_ tick: UIView) -> Bool { tick.alpha == 0 }

    /// The acceptance's first case: episode 3 up next, focus on 7. The ring stays on 3 and the tick
    /// is on 7; back on 3, its ring and its tick both read, one under the other.
    func test_theFocusedEpisode_hasATickUnderItsPoint_andTheRingStaysOnTheNext() async throws {
        let (three, seven) = try twoCards()
        try await focus(seven)
        await rest()
        XCTAssertTrue(shows(seven.line.focusTick), "the tick marks the episode in focus")
        XCTAssertTrue(gone(three.line.focusTick), "and no other")
        XCTAssertTrue(three.line.point.isNext, "the ring stays on the episode to watch next")
        XCTAssertEqual(seven.title.alpha, 1, "the focused episode's title is bright")
        XCTAssertLessThan(three.title.alpha, 1, "another's is not")

        // From its point down toward the still, never over the card: a view over the card's frame
        // would keep focus from it.
        let tick = seven.line.focusTick.frame, point = seven.line.pointFrame
        XCTAssertEqual(tick.midX, point.midX, accuracy: 0.5, "under the point")
        XCTAssertGreaterThan(tick.minY, point.maxY, "starting below the point")
        XCTAssertLessThanOrEqual(tick.maxY, RemediaSeasonTimeline.lineHeight, "and ending before the card")
        XCTAssertGreaterThan(tick.height, 10, "a tick that reads")

        try await focus(three)
        await rest()
        XCTAssertTrue(shows(three.line.focusTick), "back on 3, the tick is there")
        XCTAssertTrue(gone(seven.line.focusTick), "and gone from 7")
        XCTAssertTrue(three.line.point.isNext, "the ring is still on 3")
        XCTAssertGreaterThan(three.line.focusTick.frame.minY, three.line.pointFrame.maxY, "under the ring, not over it")
        XCTAssertEqual(three.title.alpha, 1)
        XCTAssertLessThan(seven.title.alpha, 1)
    }

    /// The acceptance's second case: a card handed on to another episode (a long season scrolled, a
    /// season switched, the row left) keeps no tick: not one it still had because it was never told
    /// focus left it (a rail that drops its cards under focus), nor one on its way out.
    func test_aCardHandedOn_keepsNoTick() async throws {
        let (three, seven) = try twoCards()
        try await focus(seven)
        await rest()
        XCTAssertTrue(shows(seven.line.focusTick))

        seven.cell.prepareForReuse()   // with focus still on it
        seven.cell.configure(episode: episode("e9", number: 9), point: RemediaSeasonProgress.Point())
        XCTAssertTrue(gone(seven.line.focusTick), "a card handed on keeps no tick")
        XCTAssertLessThan(seven.title.alpha, 1, "nor a bright title")

        try await focus(three)
        XCTAssertFalse((three.line.focusTick.layer.animationKeys() ?? []).isEmpty, "the tick on 3 is on its way in")
        try await focus(seven)
        three.cell.prepareForReuse()   // as it fades out
        three.cell.configure(episode: episode("e10", number: 10), point: RemediaSeasonProgress.Point())
        XCTAssertTrue(gone(three.line.focusTick), "nor one on its way out")
        XCTAssertEqual(three.line.focusTick.layer.animationKeys() ?? [], [])
        XCTAssertEqual(three.title.layer.animationKeys() ?? [], [])
    }

    /// The acceptance's third case: with Reduce Motion the tick is simply there.
    func test_withReduceMotion_theTickIsSimplyThere() async throws {
        let reduced = RemediaMotion.isReduced
        RemediaMotion.isReduced = { true }
        addTeardownBlock { @MainActor in RemediaMotion.isReduced = reduced }
        let (_, seven) = try twoCards()
        XCTAssertTrue(gone(seven.line.focusTick), "no tick before focus")
        try await focus(seven)
        XCTAssertTrue(shows(seven.line.focusTick), "at once")
        XCTAssertEqual(seven.title.alpha, 1, "and the title bright at once")
        XCTAssertEqual(seven.line.focusTick.layer.animationKeys() ?? [], [], "with no motion")
    }
}
