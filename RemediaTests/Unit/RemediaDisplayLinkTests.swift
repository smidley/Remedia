// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import QuartzCore
import UIKit
import XCTest
@testable import Remedia

/// A view or an object whose display link is running when it is let go is freed: the link holds it weakly,
/// and ends at its next tick.
@MainActor
final class RemediaDisplayLinkTests: XCTestCase {
    private var quiet: (() -> Bool)!

    override func setUp() {
        super.setUp()
        quiet = RemediaTimeGlint.quiet
        RemediaTimeGlint.quiet = { false }
    }

    override func tearDown() {
        RemediaTimeGlint.quiet = quiet
        super.tearDown()
    }

    func test_aRimLightFollowingAKnob_isFreedWhenLetGo() {
        weak var gone: RemediaTimeRimLight?
        let knob = CALayer()
        autoreleasepool {
            let glint = RemediaTimeRimLight(on: CALayer())
            glint.follow(knob)
            gone = glint
        }
        XCTAssertNil(gone)
    }

    func test_aDetailPageScrolling_isFreedWhenLetGo() {
        weak var gone: ExpandedDetailContainerView?
        autoreleasepool {
            let page = ExpandedDetailContainerView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
            page.animateScroll(to: 400, duration: 10) {}
            gone = page
        }
        XCTAssertNil(gone)
    }
}
