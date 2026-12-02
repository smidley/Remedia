// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import QuartzCore
import UIKit
import XCTest
@testable import Remedia

/// The light the Time Machine dial's knurled rim catches from the cockpit window as the knob turns. The light
/// stands where the window is, leans a little the way the knob turns, grows with the turn's speed, flickers as
/// the teeth pass under it, and is gone once the knob is still. With Reduce Motion or Dim Flashing Lights the
/// rim keeps one still highlight.
@MainActor
final class RemediaTimeGlintTests: XCTestCase {
    private var reduced: (() -> Bool)!
    private var quiet: (() -> Bool)!

    override func setUp() {
        super.setUp()
        reduced = RemediaMotion.isReduced
        quiet = RemediaTimeGlint.quiet
        RemediaMotion.isReduced = { false }
        RemediaTimeGlint.quiet = { false }
    }

    override func tearDown() {
        RemediaMotion.isReduced = reduced
        RemediaTimeGlint.quiet = quiet
        super.tearDown()
    }

    // MARK: The rule

    func test_aKnobAtRest_catchesNoLight() {
        XCTAssertNil(RemediaTimeGlint.light(at: 1.3, turning: 0))
        XCTAssertNil(RemediaTimeGlint.light(at: 1.3, turning: RemediaTimeGlint.rest / 2), "a knob all but still still glints")
    }

    func test_theLight_standsAtTheWindow_andLeansALittleTheWayTheKnobTurns() throws {
        let window = RemediaTimeGlint.window
        let clockwise = try XCTUnwrap(RemediaTimeGlint.light(at: 0, turning: 3))
        let back = try XCTUnwrap(RemediaTimeGlint.light(at: 0, turning: -3))
        XCTAssertGreaterThan(clockwise.center, window, "a clockwise turn does not drag the light clockwise")
        XCTAssertLessThan(back.center, window, "a reversed turn does not drag the light back")
        for speed in [-40, -6, -1, 1, 6, 40] as [CGFloat] {
            let light = try XCTUnwrap(RemediaTimeGlint.light(at: 0.4, turning: speed))
            XCTAssertLessThanOrEqual(abs(light.center - window), RemediaTimeGlint.furthestLean + 0.0001,
                                     "at \(speed) rad/s the light wanders from the window as if its source moved")
        }
    }

    func test_aQuickerTurn_glintsBrighter_upToTheFullLight() throws {
        // Measured on a crest of the teeth, so only the speed differs.
        let slow = try XCTUnwrap(RemediaTimeGlint.light(at: 0, turning: 1))
        let quick = try XCTUnwrap(RemediaTimeGlint.light(at: 0, turning: 5))
        let wild = try XCTUnwrap(RemediaTimeGlint.light(at: 0, turning: 80))
        XCTAssertGreaterThan(quick.strength, slow.strength, "a quick turn glints no brighter than a slow one")
        XCTAssertGreaterThan(slow.strength, 0.1, "a slow turn barely glints")
        XCTAssertLessThanOrEqual(wild.strength, 1)
        XCTAssertGreaterThan(quick.span, slow.span, "a quick turn's light is not drawn out")
        XCTAssertLessThan(wild.span, .pi / 3, "the light is no narrow one")
    }

    func test_theLight_flickers_asTheTeethPassUnderIt() throws {
        let tooth = 2 * CGFloat.pi / CGFloat(RemediaTimeGlint.teeth)
        let crest = try XCTUnwrap(RemediaTimeGlint.light(at: 0, turning: 1))
        let between = try XCTUnwrap(RemediaTimeGlint.light(at: tooth / 2, turning: 1))
        let next = try XCTUnwrap(RemediaTimeGlint.light(at: tooth, turning: 1))
        XCTAssertGreaterThan(crest.strength, between.strength + 0.1, "the light does not follow the knob's angle")
        XCTAssertEqual(crest.strength, next.strength, accuracy: 0.0001)
        XCTAssertGreaterThan(between.strength, 0, "between two teeth the light goes out")
    }

    func test_aTurnTooQuickForTheFrameRate_doesNotStrobe() throws {
        // At 4 rad/s and 60 frames a second more than half a tooth passes each frame.
        let tooth = 2 * CGFloat.pi / CGFloat(RemediaTimeGlint.teeth)
        let crest = try XCTUnwrap(RemediaTimeGlint.light(at: 0, turning: 4, frame: 1.0 / 60))
        let between = try XCTUnwrap(RemediaTimeGlint.light(at: tooth / 2, turning: 4, frame: 1.0 / 60))
        XCTAssertEqual(crest.strength, between.strength, accuracy: 0.0001, "a coarse sampling of the teeth strobes")
    }

    func test_theLightOnThePanel_isFaint() throws {
        for speed in [1, 5, 80] as [CGFloat] {
            let light = try XCTUnwrap(RemediaTimeGlint.light(at: 0, turning: speed))
            XCTAssertLessThanOrEqual(light.spill, light.strength * 0.15 + 0.0001, "the panel glows as bright as the rim")
        }
        XCTAssertLessThanOrEqual(RemediaTimeGlint.still.spill, RemediaTimeGlint.still.strength * 0.15 + 0.0001)
    }

    // MARK: The dial

    func test_turningTheDial_glintsWhileTheKnobMoves_andSettlesOnceItStops() async throws {
        let (dial, window) = try dialOnScreen()
        defer { window.isHidden = true }
        let decades = [1950, 1960, 1970, 1980, 1990, 2000, 2010, 2020]
        dial.show(decades, at: 2, exact: false)
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertEqual(dial.rimLight.strength, 0, "a dial at rest glints")
        dial.show(decades, at: 3, exact: false)
        var lit = false
        let started = CACurrentMediaTime()
        while CACurrentMediaTime() - started < RemediaMotion.settle, !lit {
            if dial.rimLight.strength > 0 { lit = true }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(lit, "the rim caught no light while the knob turned")
        let resting = CACurrentMediaTime()
        while dial.rimLight.strength > 0, CACurrentMediaTime() - resting < 5 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(dial.rimLight.strength, 0, "the light never settled")
        XCTAssertLessThan(CACurrentMediaTime() - resting, 1.5, "the light lingers long after the knob stopped")
        func views(in view: UIView) -> [UIView] { view.subviews + view.subviews.flatMap(views(in:)) }
        XCTAssertFalse(views(in: dial).contains { $0.canBecomeFocused }, "the light holds a focus stop of its own")
    }

    func test_quiet_theRimKeepsOneStillHighlight_whateverTheKnobDoes() async throws {
        RemediaTimeGlint.quiet = { true }
        let (dial, window) = try dialOnScreen()
        defer { window.isHidden = true }
        let decades = [1950, 1960, 1970, 1980, 1990, 2000, 2010, 2020]
        dial.show(decades, at: 2, exact: false)
        XCTAssertEqual(dial.rimLight.strength, RemediaTimeGlint.still.strength, accuracy: 0.0001, "the rim has no still highlight")
        dial.show(decades, at: 5, exact: false)
        let started = CACurrentMediaTime()
        while CACurrentMediaTime() - started < 0.4 {
            XCTAssertEqual(dial.rimLight.strength, RemediaTimeGlint.still.strength, accuracy: 0.0001, "the still highlight moved with the knob")
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    // MARK: Helpers

    /// The window is the app's scene's, so the knob is drawn and its motion runs.
    private func dialOnScreen() throws -> (RemediaTimeDial, UIWindow) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let page = UIViewController()
        window.rootViewController = page
        window.isHidden = false
        let dial = RemediaTimeDial(frame: CGRect(x: 80, y: 813, width: 1760, height: 200))
        page.view.addSubview(dial)
        dial.layoutIfNeeded()
        return (dial, window)
    }
}
