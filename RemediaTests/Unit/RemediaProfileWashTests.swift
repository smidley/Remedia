// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfileWashTests.swift
//  RemediaTests
//
//  Who's Watching lends the backdrop the colour of the face in focus.
//

import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaProfileWashTests: XCTestCase {
    private func hue(of colour: UIColor?) throws -> CGFloat {
        var hue: CGFloat = 0
        XCTAssertTrue(try XCTUnwrap(colour).getHue(&hue, saturation: nil, brightness: nil, alpha: nil))
        return hue * 360
    }

    private func alpha(of colour: UIColor?) throws -> CGFloat {
        var alpha: CGFloat = 0
        try XCTUnwrap(colour).getWhite(nil, alpha: &alpha)
        return alpha
    }

    private func picture(_ name: String) throws -> CGImage {
        let picture = try XCTUnwrap(RemediaProfilePictures.picture(named: name), "the app has no picture \(name)")
        return try XCTUnwrap(UIImage(contentsOfFile: picture.url.path)?.cgImage)
    }

    /// One colour all over.
    private func plain(_ colour: UIColor) -> CGImage {
        UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { context in
            colour.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }.cgImage!
    }

    func test_thePhoenix_isCopper_andTheSeaTurtle_teal() throws {
        XCTAssertEqual(try hue(of: RemediaProfileWash.tint(of: picture("0030-fire-phoenix"))), 15, accuracy: 15)
        XCTAssertEqual(try hue(of: RemediaProfileWash.tint(of: picture("0026-sea-turtle-explorer"))), 195, accuracy: 15)
    }

    func test_aGreyPicture_washesFainter_thanAColourfulOne() throws {
        let greyish = try alpha(of: RemediaProfileWash.tint(of: plain(UIColor(red: 0.55, green: 0.5, blue: 0.5, alpha: 1))))
        let red = try alpha(of: RemediaProfileWash.tint(of: plain(.red)))
        XCTAssertLessThan(greyish, red)
        XCTAssertLessThanOrEqual(red, 0.85, "no picture covers the glow whole")
    }

    /// A black-and-white photo has no hue to lend: it is no red.
    func test_aPictureWithNoColour_washesNothing() {
        XCTAssertNil(RemediaProfileWash.tint(of: plain(UIColor(white: 0.5, alpha: 1))))
        XCTAssertNil(RemediaProfileWash.tint(of: plain(.black)))
    }

    /// The shared rule reads a colour's hue, saturation and brightness as UIKit does.
    func test_theSharedRule_readsAColour_asUIKitDoes() {
        for (red, green, blue) in [(0.8, 0.3, 0.1), (0.2, 0.7, 0.4), (0.1, 0.2, 0.9), (0.9, 0.1, 0.6), (0.5, 0.5, 0.5), (0, 0, 0)] {
            var (hue, saturation, brightness): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
            UIColor(red: red, green: green, blue: blue, alpha: 1).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
            let shared = RemediaProfileTint.hsb(red: red, green: green, blue: blue)
            XCTAssertEqual(shared.hue, hue, accuracy: 0.0001)
            XCTAssertEqual(shared.saturation, saturation, accuracy: 0.0001)
            XCTAssertEqual(shared.brightness, brightness, accuracy: 0.0001)
        }
    }

    func test_onlyTheFaceFocusRestsOn_settlesItsColour() async throws {
        let wash = RemediaProfileWash(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        wash.rest = 0.1
        let copper = RemediaProfileWash.tint(hue: 15 / 360, colourful: 1)
        let teal = RemediaProfileWash.tint(hue: 195 / 360, colourful: 1)

        wash.rest(on: copper, at: { CGPoint(x: 600, y: 555) })
        wash.rest(on: teal, at: { CGPoint(x: 946, y: 555) })
        XCTAssertNil(wash.shown, "nothing is painted before focus has rested")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(wash.shown, teal)

        // A face focus only passes paints nothing.
        wash.rest(on: copper, at: { CGPoint(x: 600, y: 555) })
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(wash.shown, teal)
        wash.rest(on: teal, at: { CGPoint(x: 946, y: 555) })
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(wash.shown, teal)
    }
}
