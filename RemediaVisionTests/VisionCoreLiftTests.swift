// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

final class VisionCoreLiftTests: XCTestCase {
    /// The Time Machine's catalog rules compile into the visionOS app.
    func test_theTimeMachineCatalog_isInTheVisionApp() {
        _ = RemediaCaseFormat(year: 1985)
        _ = RemediaTimeCatalog.yearlyPicks(from: [])
        XCTAssertNil(RemediaTimeAlmanac.anniversary(in: [], on: Date(), timeZone: .current))
        XCTAssertEqual(RemediaLibraryListing.lifetime, 600)
        XCTAssertNotNil(RemediaNetworkTitles.shared)
    }

    /// The genre, mood and Journeys store compiles into the visionOS app.
    @MainActor func test_theGenreStore_isInTheVisionApp() {
        _ = RemediaGenreStore.shared
    }

    /// The profile switch's rules compile into the visionOS app.
    @MainActor func test_theProfileRules_areInTheVisionApp() {
        XCTAssertEqual(RemediaProfileRules.away, 30)
        _ = RemediaProfileHooks(reload: {}, forget: { RemediaProfileRules.forgetShared() }, stopKeep: {})
    }
}

/// The content filter's language muting compiles into the visionOS app and needs no speech source.
@MainActor
final class VisionContentFilterTests: XCTestCase {
    private var keys: [String] {
        [ContentFilterManager.Keys.enabled, ContentFilterManager.Keys.profanityStrength,
         ContentFilterManager.Keys.listSourceURL, ContentFilterManager.Keys.customWords]
        + FilterCategory.allCases.map(\.enabledDefaultsKey)
    }

    override func setUp() {
        super.setUp()
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
    }

    override func tearDown() {
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        super.tearDown()
    }

    func test_withNoSpeechSource_aTextCueStillMutes() {
        UserDefaults.standard.set(true, forKey: ContentFilterManager.Keys.enabled)
        let manager = ContentFilterManager()
        manager.subtitleLinesDidChange([SubtitleLine(id: 1, start: 0.5, end: 3, text: "What the fuck")])
        _ = manager.timeDidUpdate(1)
        XCTAssertTrue(manager.isFilterMuting)
        _ = manager.timeDidUpdate(3.5)
        XCTAssertFalse(manager.isFilterMuting)
    }
}
