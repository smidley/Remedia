// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import AVFoundation
import UIKit
import XCTest
@testable import Remedia

/// What used to be polled is heard, and what still ticks ticks no more often than it must.
@MainActor
final class RemediaPollingTests: XCTestCase {
    private let key = "remediaPollingTestSwitch"
    private let ref = MediaItemRef(providerID: "jellyfin:poll", itemID: "one")
    private let clip: URL = {
        let bundle = Bundle(for: RemediaPollingTests.self)
        return bundle.url(forResource: "hero-theme", withExtension: "mp4")
            ?? bundle.url(forResource: "hero-theme", withExtension: "mp4", subdirectory: "Fixtures")
            ?? URL(fileURLWithPath: "/missing.mp4")
    }()

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: key)
        super.tearDown()
    }

    /// A switch in Settings is a write to the app's defaults: the clip stops on the write, not at the
    /// next of the three polls a second (which an unlucky write waited 300 ms for).
    func test_aSettingSwitchedOff_stopsTheClipAtOnce_notAtTheNextPoll() async throws {
        let key = key
        UserDefaults.standard.set(true, forKey: key)
        let clip = clip
        let backdrop = ThemeBackdrop(
            resolve: { _ in clip },
            systemAllows: { UserDefaults.standard.bool(forKey: key) },
            isForeground: { true }
        )
        backdrop.isCovered = { false }
        backdrop.item = ref
        backdrop.isActive = true
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while backdrop.layer.player == nil, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(backdrop.layer.player, "the clip plays")

        UserDefaults.standard.set(false, forKey: key)
        try await Task.sleep(for: .milliseconds(15))
        XCTAssertNil(backdrop.layer.player, "stopped on the write itself")
        backdrop.isActive = false
    }

    func test_theGuidesClock_ticksJustAfterTheNextWholeMinute() throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-02T12:34:56Z"))
        let next = EPGContainerView.remediaNextTick(after: date)
        let minute = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-02T12:35:00Z"))
        XCTAssertGreaterThanOrEqual(next, minute)
        XCTAssertLessThan(next.timeIntervalSince(minute), 0.5)
        XCTAssertEqual(EPGContainerView.remediaNextTick(after: minute).timeIntervalSince(minute), 60.05, accuracy: 0.001)
    }

    func test_theGuidesClock_waitsForTheMinute_withSomeTolerance() {
        let guide = EPGContainerView()
        let layout = UICollectionViewFlowLayout()
        guide.install(collectionView: UICollectionView(frame: .zero, collectionViewLayout: layout))
        let timer = guide.clockTimer
        XCTAssertNotNil(timer)
        XCTAssertGreaterThan(timer?.tolerance ?? 0, 0)
        XCTAssertGreaterThan(timer?.fireDate.timeIntervalSinceNow ?? 0, 0)
        XCTAssertLessThanOrEqual(timer?.fireDate.timeIntervalSinceNow ?? 99, 60.1)
        XCTAssertEqual((timer?.fireDate.timeIntervalSinceReferenceDate ?? 0).truncatingRemainder(dividingBy: 60), 0.05, accuracy: 0.001)
        timer?.invalidate()
    }
}
