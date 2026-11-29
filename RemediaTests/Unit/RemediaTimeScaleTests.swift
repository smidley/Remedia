// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import QuartzCore
import UIKit
import XCTest
@testable import Remedia

/// The Time Machine's decade scale beside its dial, and the mark a case wears in focus. The scale travels
/// with the knob: one stop's width for one stop, a run through the stops between for more, from wherever
/// it is, and not at all with Reduce Motion. A case in focus is told by its title, not by its border.
@MainActor
final class RemediaTimeScaleTests: XCTestCase {
    private var reduced: (() -> Bool)!

    override func setUp() {
        super.setUp()
        reduced = RemediaMotion.isReduced
        RemediaMotion.isReduced = { false }
    }

    override func tearDown() {
        RemediaMotion.isReduced = reduced
        super.tearDown()
    }

    // MARK: The rule

    func test_oneStopLater_theScaleSlidesLeftByOneStopsWidth_onTheKnobsClock_withASlightOvershoot() throws {
        let travel = try XCTUnwrap(RemediaTimeScale.travel(from: 3, to: 4, reduced: false), "a turn of one stop moves nothing")
        XCTAssertEqual(travel.duration, RemediaMotion.settle, "the scale is not on the knob's clock")
        let pitch: CGFloat = 300
        // The stop that arrives starts one stop's width right of the pointer and comes left to it.
        XCTAssertEqual(RemediaTimeScale.offset(of: 4, at: travel.position(at: 0), pitch: pitch), pitch, accuracy: 0.001)
        XCTAssertEqual(RemediaTimeScale.offset(of: 4, at: travel.position(at: travel.duration), pitch: pitch), 0, accuracy: 0.001)
        XCTAssertEqual(RemediaTimeScale.offset(of: 4, at: travel.position(at: travel.duration * 3), pitch: pitch), 0, accuracy: 0.001)
        var last = pitch, furthest = pitch
        for step in 1...40 {
            let x = RemediaTimeScale.offset(of: 4, at: travel.position(at: travel.duration * Double(step) / 40), pitch: pitch)
            if Double(step) / 40 <= RemediaTimeScale.crest { XCTAssertLessThan(x, last, "the scale does not move left, at step \(step) of 40") }
            last = x
            furthest = min(furthest, x)
        }
        XCTAssertLessThan(furthest, 0, "the scale does not go past its stop before it rests")
        XCTAssertGreaterThan(furthest, -pitch * 0.1, "the overshoot is no slight one")
    }

    func test_oneStopEarlier_theScaleSlidesRight() throws {
        let travel = try XCTUnwrap(RemediaTimeScale.travel(from: 3, to: 2, reduced: false))
        XCTAssertEqual(RemediaTimeScale.offset(of: 2, at: travel.position(at: 0), pitch: 300), -300, accuracy: 0.001)
        XCTAssertGreaterThan(travel.position(at: travel.duration / 4), 2)
        XCTAssertEqual(travel.position(at: travel.duration), 2, accuracy: 0.0001)
    }

    func test_severalStops_areRunThrough_inNoMoreThanTheKnobsMotionAndOneQuick() throws {
        let travel = try XCTUnwrap(RemediaTimeScale.travel(from: 2, to: 7, reduced: false))
        XCTAssertGreaterThan(travel.duration, RemediaMotion.settle, "a run of several stops is no longer than one stop's slide")
        XCTAssertLessThanOrEqual(travel.duration, RemediaMotion.settle + RemediaMotion.quick)
        XCTAssertEqual(travel.duration, RemediaMotion.timeMachineScaleRun)
        var under: [Int] = []
        for step in 0...200 {
            let stop = Int(travel.position(at: travel.duration * Double(step) / 200).rounded())
            if under.last != stop { under.append(stop) }
        }
        XCTAssertEqual(under, [2, 3, 4, 5, 6, 7], "the stops between do not each pass under the pointer, in order")
        XCTAssertEqual(travel.position(at: travel.duration), 7, accuracy: 0.0001)
        let furthest = (0...200).map { travel.position(at: travel.duration * Double($0) / 200) }.max() ?? 0
        XCTAssertGreaterThan(furthest, 7, "a run does not overshoot")
        XCTAssertLessThan(furthest, 7.2, "a run overshoots by more than a slight amount")
    }

    func test_aNewTurnDuringTheMotion_goesOnFromWhereTheScaleIs() throws {
        let travel = try XCTUnwrap(RemediaTimeScale.travel(from: 3.4, to: 5, reduced: false))
        XCTAssertEqual(travel.position(at: 0), 3.4, accuracy: 0.0001)
        XCTAssertEqual(travel.position(at: travel.duration), 5, accuracy: 0.0001)
    }

    func test_withReduceMotion_orWithNowhereToGo_nothingTravels() {
        XCTAssertNil(RemediaTimeScale.travel(from: 3, to: 4, reduced: true))
        XCTAssertNil(RemediaTimeScale.travel(from: 2, to: 7, reduced: true))
        XCTAssertNil(RemediaTimeScale.travel(from: 4, to: 4, reduced: false))
    }

    func test_theStopUnderThePointer_isTheLargeAmberOne_andItsNeighboursTradePlacesAsTheScaleMoves() {
        XCTAssertEqual(RemediaTimeScale.emphasis(of: 4, at: 4), 1)
        XCTAssertEqual(RemediaTimeScale.emphasis(of: 3, at: 4), 0)
        XCTAssertEqual(RemediaTimeScale.emphasis(of: 6, at: 4), 0)
        // Midway between two stops, the one that leaves has shrunk as far as the one that arrives has grown.
        XCTAssertEqual(RemediaTimeScale.emphasis(of: 3, at: 3.5), RemediaTimeScale.emphasis(of: 4, at: 3.5), accuracy: 0.0001)
        XCTAssertGreaterThan(RemediaTimeScale.emphasis(of: 4, at: 3.75), RemediaTimeScale.emphasis(of: 4, at: 3.25))
    }

    func test_theRulersMarks_moveWithTheStops_andNeverByMoreThanTheirOwnPattern() {
        let pitch: CGFloat = 300, period: CGFloat = 150
        XCTAssertEqual(RemediaTimeScale.rulerShift(at: 4, pitch: pitch, period: period), 0, accuracy: 0.001)
        // A quarter of a stop later, the marks are a quarter of a stop's width further left.
        XCTAssertEqual(RemediaTimeScale.rulerShift(at: 4.25, pitch: pitch, period: period), -75, accuracy: 0.001)
        for step in 0...400 {
            let shift = RemediaTimeScale.rulerShift(at: CGFloat(step) / 40 - 3, pitch: pitch, period: period)
            XCTAssertLessThanOrEqual(shift, 0)
            XCTAssertGreaterThan(shift, -period)
        }
    }

    // MARK: The dial

    func test_theDialsScale_travelsToANewStop_insideItsWell_andStaysOneFocusStop() async throws {
        let (dial, window) = dialOnScreen()
        defer { window.isHidden = true }
        let decades = [1950, 1960, 1970, 1980, 1990, 2000, 2010, 2020]
        RemediaMotion.isReduced = { true }
        dial.show(decades, at: 4, exact: false)
        XCTAssertEqual(dial.scalePosition, 4, "with Reduce Motion, the scale is not simply at its stop")
        XCTAssertEqual(dial.accessibilityValue, "1990s")
        RemediaMotion.isReduced = { false }
        // A run lengthened to two seconds, so a busy Mac still sees the scale under way. How long the
        // motion takes is the rule's own test.
        let run = RemediaMotion.timeMachineScaleRun
        RemediaMotion.timeMachineScaleRun = 2
        defer { RemediaMotion.timeMachineScaleRun = run }
        dial.show(decades, at: 6, exact: false)
        XCTAssertEqual(dial.accessibilityValue, "2010s", "the value does not wait for the scale")
        XCTAssertEqual(dial.scalePosition, 4, "the scale cut to its new stop")
        var between = false
        let started = CACurrentMediaTime()
        while dial.scalePosition != 6, CACurrentMediaTime() - started < 10 {
            if dial.scalePosition > 4.02, dial.scalePosition < 5.98 { between = true }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(between, "the scale was never seen between its two stops")
        XCTAssertEqual(dial.scalePosition, 6, "the scale never came to rest on its stop")
        // One stop back, at once, for the look of a scale at rest.
        RemediaMotion.isReduced = { true }
        dial.show(decades, at: 5, exact: false)
        // At rest: the stop under the pointer is the large amber one, and its neighbours stand beside it.
        let well = try XCTUnwrap(dial.subviews.first { $0.subviews.contains { $0 is UILabel } }, "the stops are in no well")
        XCTAssertTrue(well.clipsToBounds, "a stop that comes in or leaves is drawn outside the well")
        let labels = well.subviews.compactMap { $0 as? UILabel }.filter { $0.text != nil }.sorted { $0.center.x < $1.center.x }
        XCTAssertEqual(labels.map(\.text), ["1970s", "1980s", "1990s", "2000s", "2010s", "2020s"], "the stops round the 2000s, with one waiting past each edge where there is one")
        let middle = try XCTUnwrap(labels.first { $0.text == "2000s" })
        XCTAssertEqual(middle.center.x, well.bounds.midX, accuracy: 0.5, "the stop the dial is on is not under the pointer")
        XCTAssertEqual(middle.textColor, RemediaTimeCabin.amber)
        let beside = try XCTUnwrap(labels.first { $0.text == "1990s" })
        XCTAssertLessThan(beside.frame.height, middle.frame.height, "the stop that left is as large as the one that arrived")
        XCTAssertNotEqual(beside.textColor, RemediaTimeCabin.amber)
        XCTAssertLessThan(try XCTUnwrap(labels.first { $0.text == "1970s" }).frame.maxX, 1, "the stop that waits is not past the well's edge")
        XCTAssertGreaterThan(try XCTUnwrap(labels.first { $0.text == "1980s" }).frame.minX, 0, "the first of the five stops is cut by the well's edge")
        XCTAssertTrue(dial.canBecomeFocused)
        func views(in view: UIView) -> [UIView] { view.subviews + view.subviews.flatMap(views(in:)) }
        XCTAssertFalse(views(in: dial).contains { $0.canBecomeFocused }, "the dial holds a second focus stop")
    }

    func test_aTurnDuringTheMotion_isTakenAtOnce_andTheScaleEndsOnTheLastStop() async throws {
        let (dial, window) = dialOnScreen()
        defer { window.isHidden = true }
        let decades = [1950, 1960, 1970, 1980, 1990, 2000, 2010, 2020]
        RemediaMotion.isReduced = { true }
        dial.show(decades, at: 2, exact: false)
        RemediaMotion.isReduced = { false }
        for index in [3, 4, 5, 6] {
            dial.show(decades, at: index, exact: false)
            try await Task.sleep(for: .milliseconds(40))
            XCTAssertEqual(dial.accessibilityValue, LibraryFilter.decadeTitle(decades[index]))
        }
        let started = CACurrentMediaTime()
        while dial.scalePosition != 6, CACurrentMediaTime() - started < 10 { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(dial.scalePosition, 6)
    }

    // MARK: A case in focus

    func test_aCaseInFocus_keepsItsRestingBorder_andIsToldByItsTitle() throws {
        for year in [1965, 1990, 2001, 2012] {
            let rest = RemediaTimeCaseCell(frame: CGRect(x: 0, y: 0, width: 300, height: 409))
            rest.configure(JellyfinFixtures.mediaItem("film\(year)"), year: year)
            rest.layoutIfNeeded()
            let held = rest.carried(held: true)
            held.layoutIfNeeded()
            let (resting, focused) = (try front(of: rest), try front(of: held))
            XCTAssertEqual(focused.layer.borderWidth, resting.layer.borderWidth, "a case of \(year) in focus wears a wider border")
            XCTAssertEqual(focused.layer.borderWidth, 1)
            XCTAssertEqual(focused.layer.borderColor, resting.layer.borderColor, "a case of \(year) in focus wears a highlighted border")
            let (plain, lit) = (try title(of: rest), try title(of: held))
            XCTAssertEqual(lit.textColor, RemediaTimeCabin.amber, "the title of a case of \(year) in focus is not highlighted")
            XCTAssertNotEqual(plain.textColor, RemediaTimeCabin.amber, "the title of a case of \(year) at rest is highlighted")
            var white: CGFloat = 0, alpha: CGFloat = 0
            XCTAssertTrue(plain.textColor.getWhite(&white, alpha: &alpha))
            XCTAssertLessThan(alpha, 1, "a title at rest is as bright as it can be, brighter than the highlight")
        }
    }

    // MARK: Helpers

    private func dialOnScreen() -> (RemediaTimeDial, UIWindow) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let page = UIViewController()
        window.rootViewController = page
        window.isHidden = false
        let dial = RemediaTimeDial(frame: CGRect(x: 80, y: 813, width: 1760, height: 200))
        page.view.addSubview(dial)
        dial.layoutIfNeeded()
        return (dial, window)
    }

    private func front(of cell: RemediaTimeCaseCell) throws -> UIView {
        let solid = try XCTUnwrap(cell.contentView.subviews.first { $0.layer is CATransformLayer }, "the case has no body")
        let lid = try XCTUnwrap(solid.subviews.first { $0.layer is CATransformLayer }, "the case has no lid")
        return try XCTUnwrap(lid.subviews.first { !($0 is RemediaTimeDiscTray) }, "the lid has no face")
    }

    private func title(of cell: RemediaTimeCaseCell) throws -> UILabel {
        try XCTUnwrap(cell.contentView.subviews.compactMap { $0 as? UILabel }.first, "the case has no title")
    }
}
