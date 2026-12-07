// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit
import XCTest
@testable import Remedia_Vision

@MainActor
final class VisionCinemaRulesTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "VisionCinemaRulesTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func test_seats_placeTheScreenAtThreeDistances_middleIsToday() {
        XCTAssertEqual(VisionCinemaSeat.middle.distance, 4.5)
        XCTAssertEqual(VisionCinemaSeat.middle.screenWidth, 4.5)
        XCTAssertLessThan(VisionCinemaSeat.front.distance, VisionCinemaSeat.middle.distance)
        XCTAssertLessThan(VisionCinemaSeat.middle.distance, VisionCinemaSeat.back.distance)
        XCTAssertLessThan(VisionCinemaSeat.front.screenWidth, VisionCinemaSeat.middle.screenWidth)
        XCTAssertLessThan(VisionCinemaSeat.middle.screenWidth, VisionCinemaSeat.back.screenWidth)
    }

    func test_aSeatValueNobodyKnows_readsAsMiddle() {
        XCTAssertEqual(VisionCinemaSeat.saved(in: defaults), .middle)
        defaults.set("balcony", forKey: VisionCinemaSeat.key)
        XCTAssertEqual(VisionCinemaSeat.saved(in: defaults), .middle)
    }

    func test_aSavedSeat_comesBack() {
        VisionCinemaSeat.back.save(in: defaults)
        XCTAssertEqual(VisionCinemaSeat.saved(in: defaults), .back)
        XCTAssertEqual(VisionCinemaSeat.key, "remediaVisionCinemaSeat")
    }

    func test_theRoomDims_onlyWhileATitleIsUp() {
        XCTAssertFalse(VisionCinemaRules.dimsRoom(hasSession: false, isOver: false))
        XCTAssertTrue(VisionCinemaRules.dimsRoom(hasSession: true, isOver: false))
        XCTAssertFalse(VisionCinemaRules.dimsRoom(hasSession: true, isOver: true))
    }

    func test_noBackdrop_noLight() {
        XCTAssertNil(VisionCinemaRules.roomLight(average: nil))
    }

    func test_aWhitePicture_givesADimLight() {
        let light = try! XCTUnwrap(VisionCinemaRules.roomLight(average: (1, 1, 1)))
        XCTAssertLessThanOrEqual(max(light.red, light.green, light.blue), 0.22 + 1e-4)
    }

    func test_aBlackPicture_stillGivesALight_thatIsDim() {
        let light = try! XCTUnwrap(VisionCinemaRules.roomLight(average: (0, 0, 0)))
        XCTAssertLessThanOrEqual(max(light.red, light.green, light.blue), 0.22 + 1e-4)
    }

    func test_aSaturatedPicture_keepsItsHue_butIsMuted() {
        let light = try! XCTUnwrap(VisionCinemaRules.roomLight(average: (1, 0, 0)))
        XCTAssertGreaterThan(light.red, light.green)
        XCTAssertGreaterThan(light.red, light.blue)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(red: CGFloat(light.red), green: CGFloat(light.green), blue: CGFloat(light.blue), alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        XCTAssertLessThanOrEqual(saturation, 0.6 + 1e-3)
        XCTAssertLessThanOrEqual(brightness, 0.22 + 1e-3)
    }
}
