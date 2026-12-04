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
}
