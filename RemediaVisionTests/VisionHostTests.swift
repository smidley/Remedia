// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

@MainActor
final class VisionHostTests: XCTestCase {
    /// The hosting app's init runs before any test: every request header carries these.
    func test_launch_setsTheVisionIdentity() {
        XCTAssertEqual(ClientIdentity.platform, "visionOS")
        XCTAssertEqual(ClientIdentity.deviceName, "Apple Vision Pro")
    }
}
