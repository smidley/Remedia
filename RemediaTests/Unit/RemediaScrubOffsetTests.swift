// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaScrubOffsetTests.swift
//  Remedia
//
//  While a title is scrubbed, the row of times says how far the scrub is from where the film is, signed,
//  beside the time the scrub is at: "−0:35" behind, "+2:10" ahead. It is measured from the scrub's
//  origin tick, so it keeps its origin as the scrub turns back, changes sign as it crosses it, says
//  nothing on it, and goes with its scrub. Near either end of the bar it stands on the side that has room.
//
//  The first tests are of the rule. The others draw the player's own bar, 1,760 pt wide, in no window.
//

import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaScrubOffsetTests: XCTestCase {

    private let length: TimeInterval = 6000
    private let width: CGFloat = 1760

    // MARK: The rule

    func test_theOffset_isSigned_inMinutesAndSeconds() {
        XCTAssertEqual(RemediaScrubOffset.text(from: 2538, to: 2503), "\u{2212}0:35")
        XCTAssertEqual(RemediaScrubOffset.text(from: 2538, to: 2668), "+2:10")
        XCTAssertEqual(RemediaScrubOffset.text(from: 100, to: 3823), "+1:02:03")
        XCTAssertEqual(RemediaScrubOffset.text(from: 3823, to: 100), "\u{2212}1:02:03")
    }

    func test_noOffset_atZero() {
        XCTAssertNil(RemediaScrubOffset.text(from: 2538, to: 2538))
        XCTAssertNil(RemediaScrubOffset.text(from: 2538.2, to: 2538.9), "under a second the two times read alike")
    }

    /// The offset is what the two times on screen differ by, whole second for whole second.
    func test_theOffset_isTheDifferenceOfTheTimesShown() {
        XCTAssertEqual(RemediaScrubOffset.text(from: 10.9, to: 11.1), "+0:01")
        XCTAssertEqual(RemediaScrubOffset.text(from: 11.1, to: 10.9), "\u{2212}0:01")
    }

    func test_theOffset_standsAfterTheTime_orBeforeItWhereTheBarEnds() {
        // Room on the right: after the time, a gap on.
        XCTAssertEqual(RemediaScrubOffset.left(of: 80, after: 900, before: 820, in: width), 912)
        // At the bar's right end: before the time.
        XCTAssertEqual(RemediaScrubOffset.left(of: 80, after: 1757, before: 1680, in: width), 1588)
        // Never off the bar's left either.
        XCTAssertEqual(RemediaScrubOffset.left(of: 80, after: 1757, before: 40, in: 100), 0)
    }

    // MARK: The bar

    private func bar() -> PlayerProgressBarView {
        let bar = PlayerProgressBarView(frame: CGRect(x: 0, y: 0, width: width, height: 72))
        bar.layoutIfNeeded()
        return bar
    }

    private func draw(_ bar: PlayerProgressBarView, filmAt film: TimeInterval, scrubAt scrub: TimeInterval? = nil, ring: Bool = false) {
        bar.update(currentTime: film, duration: length, isScrubbing: scrub != nil, scrubTime: scrub ?? 0,
                   scrubThumbnail: nil, markers: [], chapters: [], isWheelScrubbing: ring)
    }

    private func shown(_ label: UILabel) -> String? { label.isHidden || label.alpha == 0 ? nil : label.text }

    func test_aScrub_saysHowFarItIsFromTheFilm_eitherWay_andNothingOnIt() {
        let bar = bar(), offset = bar.remediaOffset
        draw(bar, filmAt: 2538)
        XCTAssertNil(shown(offset), "an offset with no scrub")

        draw(bar, filmAt: 2538, scrubAt: 2668)
        XCTAssertEqual(shown(offset), "+2:10")
        XCTAssertTrue(offset.superview === bar)
        XCTAssertGreaterThan(offset.frame.width, 0, "an offset with no width")
        XCTAssertGreaterThan(offset.frame.minX, place(of: 2668), "the offset is not after the time")
        XCTAssertGreaterThanOrEqual(offset.frame.minY, 20, "the offset is not on the row of times")

        draw(bar, filmAt: 2538, scrubAt: 2503)   // turned back past the origin
        XCTAssertEqual(shown(offset), "\u{2212}0:35")
        draw(bar, filmAt: 2538, scrubAt: 2538)   // on it
        XCTAssertNil(shown(offset), "an offset of nothing")
    }

    func test_theOffset_goesWithItsScrub_andTheNextIsMeasuredFromItsOwnStart() {
        let bar = bar(), offset = bar.remediaOffset
        draw(bar, filmAt: 2538, scrubAt: 2668)
        draw(bar, filmAt: 2668)   // confirmed
        XCTAssertNil(shown(offset), "the offset stayed after its scrub was confirmed")
        draw(bar, filmAt: 2668, scrubAt: 2608)
        XCTAssertEqual(shown(offset), "\u{2212}1:00", "the next scrub was measured from the last one's start")
        draw(bar, filmAt: 2668)   // put away
        XCTAssertNil(shown(offset))
        draw(bar, filmAt: 2668, scrubAt: 2700)
        bar.resetFilmstrip()
        XCTAssertNil(shown(offset), "the offset of the title before")
    }

    func test_atEitherEnd_theOffsetAndTheTimeAreBothOnTheBar_andApart() {
        let bar = bar(), offset = bar.remediaOffset
        for scrub in [length, 0] {
            draw(bar, filmAt: 3000, scrubAt: scrub)
            XCTAssertNotNil(shown(offset))
            XCTAssertGreaterThanOrEqual(offset.frame.minX, 0, "off the bar's left at \(scrub)")
            XCTAssertLessThanOrEqual(offset.frame.maxX, width, "off the bar's right at \(scrub)")
            let times = bar.subviews.compactMap { $0 as? UILabel }.filter { $0 !== offset && $0.alpha > 0 && !$0.isHidden && $0.text != nil }
            for time in times where time.frame.minY < 60 {
                XCTAssertFalse(time.frame.intersects(offset.frame), "the offset lies over \(time.text ?? "") at \(scrub)")
            }
        }
    }

    func test_onLiveTV_aPausedChannelsScrub_hasItsOffsetToo() {
        let bar = bar(), offset = bar.remediaOffset
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        bar.updateLiveTimeline(startTime: start, currentTime: start.addingTimeInterval(600), endTime: start.addingTimeInterval(1800),
                               liveEdgeTime: start.addingTimeInterval(900), scrubTime: start.addingTimeInterval(300))
        XCTAssertEqual(shown(offset), "\u{2212}5:00")
    }

    private func place(of time: TimeInterval) -> CGFloat { width * CGFloat(time / length) }
}
