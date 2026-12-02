// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
import UIKit
@testable import Remedia

/// The sample shelf Settings' left panel shows while the Poster View row has focus: three of the
/// library's own shows, as wide cards or as posters as the switch says, at the real shelf's proportions.
@MainActor
final class RemediaPosterViewPreviewTests: XCTestCase {
    override func tearDown() async throws {
        UserDefaults.standard.removeObject(forKey: RemediaLibrarySwitch.showsPosters.key)
        RemediaMotion.isReduced = { UIAccessibility.isReduceMotionEnabled }
        try await super.tearDown()
    }

    private func row(_ id: String, _ items: [MediaItem], continueWatching: Bool = false) -> CachedHomeHub {
        CachedHomeHub(id: id, title: id, isContinueWatching: continueWatching, hubKey: nil, hubIdentifier: nil, totalSize: nil, items: items)
    }

    func test_theSample_isTheFirstThreeShows_ofTheRows_eachOnce_neverContinueWatching() {
        let show = { JellyfinFixtures.mediaItem($0, kind: .show) }
        let rows = [
            row("cw", [show("watching")], continueWatching: true),
            row("films", [JellyfinFixtures.mediaItem("a-film")]),
            row("shows", [show("one"), JellyfinFixtures.mediaItem("an-episode", kind: .episode, grandparent: "nine"),
                          JellyfinFixtures.mediaItem("one-new", kind: .episode, grandparent: "one"),
                          show("one"), show("two"), show("three")]),
        ]
        XCTAssertEqual(RemediaPosterViewPreview.shows(in: rows).map(\.title), ["one", "an-episode", "two"],
                       "a lone new episode stands for its show, as on a row of shows")
    }

    private func panel() -> SettingsLeftPanelView {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let panel = SettingsLeftPanelView(frame: CGRect(x: 90, y: 180, width: SettingsLeftPanelView.width, height: 654))
        window.addSubview(panel)
        window.isHidden = false
        addTeardownBlock { window.isHidden = true }
        return panel
    }

    func test_onThePosterViewRow_thePanelShowsTheSample_inPlaceOfItsIcon_andNowhereElse() {
        let panel = panel()
        panel.show(id: "showsContinueWatching")
        XCTAssertTrue(panel.remediaPosterPreview.isHidden, "another row has no sample")
        panel.show(id: RemediaPosterViewPreview.rowID)
        let preview = panel.remediaPosterPreview
        XCTAssertFalse(preview.isHidden, "the Poster View row shows the sample")
        XCTAssertFalse(preview.isUserInteractionEnabled, "the sample takes no focus: focus stays on the switch")
        XCTAssertTrue(preview.accessibilityElementsHidden, "VoiceOver reads the row's description, not the sample")
        panel.show(id: "showsContinueWatching")
        XCTAssertTrue(preview.isHidden)
    }

    func test_theSampleFollowsTheSwitch_withTheSameShowsInTheSameOrder() {
        RemediaMotion.isReduced = { true }
        let preview = RemediaPosterViewPreview()
        let shows = ["one", "two", "three"].map { JellyfinFixtures.mediaItem($0, kind: .show) }
        preview.show(shows)
        XCTAssertFalse(preview.showsPosters, "as the app comes: wide cards")
        XCTAssertEqual(preview.cards.map(\.accessibilityLabel), ["one", "two", "three"])

        RemediaLibrarySwitch.showsPosters.set(true)
        XCTAssertTrue(preview.showsPosters, "switched on: posters, at once with Reduce Motion")
        XCTAssertTrue(preview.cardRow.isHidden)
        XCTAssertFalse(preview.posterRow.isHidden)
        XCTAssertEqual(preview.shown.map(\.title), ["one", "two", "three"], "the same three, in the same order")

        RemediaLibrarySwitch.showsPosters.set(false)
        XCTAssertFalse(preview.showsPosters)
        XCTAssertFalse(preview.cardRow.isHidden)
    }

    func test_cardsAndPosters_areTheRealShelfsTiles_atOneScale_insideThePanel() {
        let preview = RemediaPosterViewPreview()
        XCTAssertEqual(preview.cardRow.transform, preview.posterRow.transform, "one scale for both, so the shelf's proportions hold")
        XCTAssertLessThan(preview.scale, 1)
        let cardRowWidth = preview.cardRow.bounds.width * preview.scale
        XCTAssertLessThanOrEqual(cardRowWidth, SettingsLeftPanelView.width)
        XCTAssertEqual(preview.cards.first?.bounds.size, RemediaShowCard.tile.frame)
        XCTAssertEqual(preview.posters.first?.bounds.size, MediaRowMetrics.poster.frame)
    }
}
