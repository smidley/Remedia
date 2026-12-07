// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import RealityKit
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

    func test_theSeatControl_isOnlyInTheCinemasScreen() {
        XCTAssertTrue(VisionCinemaRules.showsSeat(mode: .cinema, fallback: .attachment))
        XCTAssertFalse(VisionCinemaRules.showsSeat(mode: .cinema, fallback: .windowInDarkSpace))
        XCTAssertFalse(VisionCinemaRules.showsSeat(mode: .window, fallback: .attachment))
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

@MainActor
final class VisionCinemaRoomTests: XCTestCase {
    /// A stand-in for the attachment: a box 2 m wide.
    private func screen() -> Entity {
        ModelEntity(mesh: .generateBox(width: 2, height: 1.125, depth: 0.01))
    }

    func test_theSeat_isReadWhereTheScreenIsPlaced() {
        let room = VisionCinemaRoom()
        let screen = screen()
        room.hold(screen, seat: .middle)
        for seat in VisionCinemaSeat.allCases {
            room.sit(seat, animated: false)
            XCTAssertEqual(room.stage.position.z, -seat.distance, accuracy: 1e-4)
            XCTAssertEqual(screen.visualBounds(relativeTo: room.stage).extents.x, seat.screenWidth, accuracy: 1e-3)
            XCTAssertEqual(screen.position(relativeTo: room.stage).y, 1.7, accuracy: 1e-4)
        }
    }

    func test_theRoomMovesWithTheScreen_soItsBackWallStaysBehindIt() {
        let room = VisionCinemaRoom()
        room.hold(screen(), seat: .front)
        let wall = room.backWall.position(relativeTo: nil).z
        XCTAssertLessThan(wall, -VisionCinemaSeat.front.distance)
        room.sit(.back, animated: false)
        XCTAssertLessThan(room.backWall.position(relativeTo: nil).z, -VisionCinemaSeat.back.distance)
    }

    func test_theRoomIsDark_withNoLight_andTakesTheLightsColour() throws {
        let room = VisionCinemaRoom()
        let dark = try XCTUnwrap(room.tint(of: room.backWall))
        XCTAssertLessThanOrEqual(dark.max(), 0.05)
        room.light(VisionRoomLight(red: 0.2, green: 0.05, blue: 0.02), animated: false)
        let lit = try XCTUnwrap(room.tint(of: room.backWall))
        XCTAssertGreaterThan(lit.x, lit.y)
        XCTAssertGreaterThan(lit.x, dark.x)
        room.light(nil, animated: false)
        let off = try XCTUnwrap(room.tint(of: room.backWall))
        XCTAssertEqual(off.x, dark.x, accuracy: 1e-3)
    }
}

@MainActor
final class VisionCinemaLightTests: XCTestCase {
    private static func picture(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGImage {
        UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
            UIColor(red: red, green: green, blue: blue, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }.cgImage!
    }

    func test_noBackdrop_leavesTheRoomDark() async {
        let light = VisionCinemaLight { _ in Self.picture(1, 0, 0) }
        light.follow(nil)
        await light.settled()
        XCTAssertNil(light.colour)
    }

    func test_aBackdrop_lightsTheRoomInItsHue() async throws {
        let light = VisionCinemaLight { _ in Self.picture(0, 0, 1) }
        light.follow(URL(string: "https://example.invalid/blue")!)
        await light.settled()
        let colour = try XCTUnwrap(light.colour)
        XCTAssertGreaterThan(colour.blue, colour.red)
    }

    func test_aBackdropThatFails_leavesTheRoomDark() async {
        let light = VisionCinemaLight { _ in nil }
        light.follow(URL(string: "https://example.invalid/none")!)
        await light.settled()
        XCTAssertNil(light.colour)
    }

    /// The answer for a title that is no longer the session's is dropped: the next title's colour wins.
    func test_anAnswerForTheTitleBefore_isDropped() async throws {
        let slow = URL(string: "https://example.invalid/slow-red")!
        let light = VisionCinemaLight { url in
            if url == slow {
                try? await Task.sleep(for: .milliseconds(300))
                return Self.picture(1, 0, 0)
            }
            return Self.picture(0, 0, 1)
        }
        light.follow(slow)
        light.follow(URL(string: "https://example.invalid/blue")!)
        try await Task.sleep(for: .milliseconds(600))
        let colour = try XCTUnwrap(light.colour)
        XCTAssertGreaterThan(colour.blue, colour.red)
        light.follow(slow)
        light.follow(nil)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertNil(light.colour)
    }
}
