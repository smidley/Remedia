// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
import UIKit
@testable import Remedia

/// A season change slides the episode rail in the direction of travel as it fades in.
@MainActor
final class RemediaSeasonSlideTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let perSeason = 8

    override func tearDown() {
        RemediaMotion.isReduced = { UIAccessibility.isReduceMotionEnabled }
        super.tearDown()
    }

    func test_start_isTheDistanceAwayInTheDirectionOfTravel_andGoesOnFromWhereTheRailIs() {
        let later = RemediaSeasonSlide.start(direction: 1, x: 0, alpha: 1)
        XCTAssertEqual(later.x, RemediaSeasonSlide.distance)
        XCTAssertEqual(later.alpha, RemediaSeasonSlide.dimmest)
        XCTAssertEqual(RemediaSeasonSlide.start(direction: -1, x: 0, alpha: 1).x, -RemediaSeasonSlide.distance)
        // Mid-slide a second change goes on from there: never further out than the distance, never brighter than it is.
        let again = RemediaSeasonSlide.start(direction: 1, x: 9, alpha: 0.5)
        XCTAssertEqual(again.x, RemediaSeasonSlide.distance)
        XCTAssertEqual(RemediaSeasonSlide.start(direction: -1, x: 9, alpha: 0.1).alpha, 0.1)
        XCTAssertEqual(RemediaSeasonSlide.start(direction: -1, x: 9, alpha: 0.1).x, -5)
    }

    func test_aLaterSeason_slidesInFromTheRight_anEarlierOneFromTheLeft_andTheRailIsThereAtOnce() throws {
        let (view, scroller) = try shownRail()
        let rest = scroller.contentOffset.x

        view.scrollEpisodesToSeason(seasonRefID: "s2", direction: 1)
        XCTAssertGreaterThan(scroller.contentOffset.x, rest + 100, "the rail glided instead of being put at the season")
        var tx: CGFloat = 0
        for _ in 0..<600 where tx <= 0.5 {   // the animation begins when the screen next updates, late now and then
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
            tx = scroller.layer.presentation()?.affineTransform().tx ?? 0
        }
        XCTAssertGreaterThan(tx, 0.5, "a later season did not come in from the right")
        XCTAssertLessThanOrEqual(tx, RemediaSeasonSlide.distance + 0.01)
        XCTAssertLessThan(scroller.layer.presentation()?.opacity ?? 1, 1)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: RemediaMotion.settle + 0.3))
        XCTAssertEqual(scroller.transform, .identity)
        XCTAssertEqual(scroller.alpha, 1)

        view.scrollEpisodesToSeason(seasonRefID: "s1", direction: -1)
        XCTAssertEqual(scroller.contentOffset.x, rest, accuracy: 2)
        tx = 0
        for _ in 0..<600 where tx >= -0.5 {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
            tx = scroller.layer.presentation()?.affineTransform().tx ?? 0
        }
        XCTAssertLessThan(tx, -0.5, "an earlier season did not come in from the left")
    }

    func test_aSecondChangeWhileOneSlides_goesOnFromWhereItIs_andEndsAtRest() throws {
        let (view, scroller) = try shownRail()
        view.scrollEpisodesToSeason(seasonRefID: "s2", direction: 1)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
        view.scrollEpisodesToSeason(seasonRefID: "s1", direction: -1)
        let tx = scroller.layer.presentation()?.affineTransform().tx ?? 0
        XCTAssertLessThanOrEqual(abs(tx), RemediaSeasonSlide.distance + 0.01)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: RemediaMotion.settle + 0.3))
        XCTAssertEqual(scroller.transform, .identity)
        XCTAssertEqual(scroller.alpha, 1)
    }

    func test_withReduceMotion_theRailIsSimplyThere() throws {
        RemediaMotion.isReduced = { true }
        let (view, scroller) = try shownRail()
        view.scrollEpisodesToSeason(seasonRefID: "s2", direction: 1)
        XCTAssertEqual(scroller.transform, .identity)
        XCTAssertEqual(scroller.alpha, 1)
        XCTAssertGreaterThan(scroller.contentOffset.x, 100)
    }

    func test_noDirection_isNoSlide() throws {
        let (view, scroller) = try shownRail()
        view.scrollEpisodesToSeason(seasonRefID: "s2")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertEqual(scroller.transform, .identity)
        XCTAssertEqual(scroller.alpha, 1)
    }

    // MARK: - Fixture

    private func shownRail() throws -> (BelowFoldCollectionView, UIScrollView) {
        let stub = StubMediaProvider()
        stub.childrenByParent["show"] = [item("s1", .season, parent: "show"), item("s2", .season, parent: "show")]
        stub.episodesByShow["show"] = (1...(2 * perSeason)).map { n in
            let first = n <= perSeason
            return item("e\(n)", .episode, parent: first ? "s1" : "s2", season: first ? 1 : 2, episode: n)
        }
        MediaProviderRegistry.shared.register(stub)
        addTeardownBlock { MediaProviderRegistry.shared.unregister(providerID: stub.id) }

        // On the app's scene: UIKit attaches no animation to a view whose window is on no screen.
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map(UIWindow.init(windowScene:)) ?? UIWindow()
        window.frame = screen
        let view = BelowFoldCollectionView(frame: screen)
        window.addSubview(view)
        window.isHidden = false
        addTeardownBlock { window.isHidden = true }
        let loaded = expectation(description: "show loaded")
        view.onSeasonsLoaded = { _, _ in loaded.fulfill() }
        view.configure(item: item("show", .show, parent: nil), detail: nil)
        wait(for: [loaded], timeout: 3)
        view.layoutIfNeeded()
        for _ in 0..<150 where window.layer.presentation() == nil { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }   // the screen has updated
        return (view, try XCTUnwrap(railScroller(in: view), "the episode rail's scroller was not realized"))
    }

    private func railScroller(in root: UIView) -> UIScrollView? {
        var stack: [UIView] = [root]
        while let v = stack.popLast() {
            if let scroll = v as? UIScrollView, !(scroll is UICollectionView), hasCard(in: scroll) { return scroll }
            stack.append(contentsOf: v.subviews)
        }
        return nil
    }

    private func hasCard(in root: UIView) -> Bool {
        var stack = root.subviews
        while let v = stack.popLast() {
            if v is RemediaEpisodeCardCell { return true }
            stack.append(contentsOf: v.subviews)
        }
        return false
    }

    private func item(_ id: String, _ kind: MediaKind, parent: String?, season: Int? = nil, episode: Int? = nil) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: "stub", itemID: id),
            kind: kind, title: id, sortTitle: nil, overview: nil, year: nil, runtime: nil,
            parentRef: parent.map { MediaItemRef(providerID: "stub", itemID: $0) }, grandparentRef: nil,
            episodeNumber: episode, seasonNumber: season, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil
        )
    }
}
