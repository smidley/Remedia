// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaScrubUnfoldTests.swift
//  Remedia
//
//  The scrub picture's box unfolds upward from the needle once a scrub has its first picture.
//  Until then there is no box: the bar showed an empty grey one, all through a scrub of a title with no
//  pictures. After the first picture the box keeps its size and each new picture is simply put in it, so a
//  fast scrub both ways never starts the unfold again. A picture that lands after the scrub is over raises
//  nothing, and with Reduce Motion the first picture is simply there.
//
//  The player's own bar, 1,760 pt wide as both players lay it out, in a window of the test's own, so that
//  it animates. Nothing here signs in to anything or plays anything.
//

import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaScrubUnfoldTests: XCTestCase {

    /// A film's length here, in seconds.
    private let length: TimeInterval = 6000
    private var reduced: (() -> Bool)!

    override func setUp() async throws {
        reduced = RemediaMotion.isReduced
        RemediaMotion.isReduced = { false }
    }

    override func tearDown() async throws {
        RemediaMotion.isReduced = reduced
    }

    // MARK: Helpers

    /// The player's bar, in a window of its own so that it is on screen and animates.
    private func shownBar() throws -> PlayerProgressBarView {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let host = UIViewController()
        window.rootViewController = host
        let bar = PlayerProgressBarView(frame: CGRect(x: PlayerRailView.sideInset, y: 900,
                                                      width: 1920 - 2 * PlayerRailView.sideInset, height: 72))
        host.view.addSubview(bar)
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }
        var turns = 0
        while window.layer.presentation() == nil, turns < 150 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            turns += 1
        }
        XCTAssertNotNil(bar.window, "premise: the bar is on screen")
        return bar
    }

    /// A picture of a scrub step: a plain colour, one of its own each time.
    private func picture(_ shade: CGFloat = 0.5) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 32, height: 18)).image { context in
            UIColor(white: shade, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 18))
        }
    }

    private func draw(_ bar: PlayerProgressBarView, scrubbing: Bool = true, at time: TimeInterval, picture: UIImage? = nil,
                      chapters: [TitleChapter] = []) {
        bar.update(currentTime: length / 2, duration: length, isScrubbing: scrubbing, scrubTime: time,
                   scrubThumbnail: picture, markers: [], chapters: chapters)
    }

    private func box(of bar: PlayerProgressBarView) throws -> UIView {
        try XCTUnwrap(bar.subviews.first { $0.bounds.size == CGSize(width: 400, height: 225) }, "the scrub picture's box")
    }

    private func imageView(of bar: PlayerProgressBarView) throws -> UIImageView {
        try XCTUnwrap(try box(of: bar).subviews.compactMap { $0 as? UIImageView }.first, "the scrub picture")
    }

    private func needle(of bar: PlayerProgressBarView) throws -> UIView {
        try XCTUnwrap(bar.subviews.first { !($0 is UILabel) && $0.frame.width == 2 && $0.alpha == 1 }, "the scrub's needle")
    }

    /// Where the box was drawn as its unfold began, in the bar: its frame under the motion's first transform.
    private func foldedFrame(of box: UIView) throws -> CGRect {
        let motion = try XCTUnwrap(box.layer.animation(forKey: "transform") as? CABasicAnimation, "the box unfolds")
        let from = try XCTUnwrap(motion.fromValue as? NSValue, "the unfold starts from a transform").caTransform3DValue
        let start = CATransform3DGetAffineTransform(from)
        let centre = box.center
        let local = CGRect(x: -box.bounds.width / 2, y: -box.bounds.height / 2, width: box.bounds.width, height: box.bounds.height)
        return local.applying(start).offsetBy(dx: centre.x, dy: centre.y)
    }

    // MARK: Tests

    func test_aScrubWithNoPicture_showsNoBox_soATitleWithNoPicturesRaisesNoneAtAll() throws {
        let bar = try shownBar()
        let box = try box(of: bar)
        for time in stride(from: 600.0, through: 4200, by: 600) {
            draw(bar, at: time)
            XCTAssertEqual(box.alpha, 0, "an empty box is up with the scrub at \(time) s and no picture")
            XCTAssertEqual(try needle(of: bar).frame.midX, bar.bounds.width * CGFloat(time / length), accuracy: 0.01,
                           "the needle is not on the time asked for")
        }
        XCTAssertEqual(bar.remediaUnfold.unfolds, 0)
    }

    func test_theFirstPicture_unfoldsTheBoxUpwardFromTheNeedle() throws {
        let bar = try shownBar()
        let box = try box(of: bar)
        draw(bar, at: 3000)
        XCTAssertEqual(box.alpha, 0, "premise: no box before the picture")

        let first = picture()
        draw(bar, at: 3000, picture: first)
        XCTAssertEqual(bar.remediaUnfold.unfolds, 1)
        XCTAssertEqual(box.alpha, 1, "the first picture's box is not up")
        XCTAssertTrue(box.transform.isIdentity, "the box ends at its own size")
        XCTAssertIdentical(try imageView(of: bar).image, first)

        // It starts small, at the needle's tip, and grows upward from there.
        let tip = try needle(of: bar).frame
        let folded = try foldedFrame(of: box)
        XCTAssertLessThan(folded.width, box.bounds.width / 4, "the unfold does not start small")
        XCTAssertEqual(folded.midX, tip.midX, accuracy: 0.5, "the unfold does not start at the needle")
        XCTAssertEqual(folded.maxY, tip.minY, accuracy: 0.5, "the unfold does not start at the needle's tip")
        XCTAssertEqual(box.frame.maxY, tip.minY, accuracy: 0.5, "premise: the box stands on the needle")
    }

    /// A paused title's bar is drawn only when the scrub moves, so its first picture most often lands between two draws.
    func test_aFirstPictureThatLandsBetweenTwoDrawsOfTheBar_unfoldsTheBoxToo() throws {
        let bar = try shownBar()
        let box = try box(of: bar)
        draw(bar, at: 3000)
        XCTAssertEqual(box.alpha, 0, "premise: no box before the picture")
        let first = picture()
        bar.remediaShow(scrubPicture: first)
        XCTAssertEqual(bar.remediaUnfold.unfolds, 1, "a picture that lands between two draws does not unfold the box")
        XCTAssertEqual(box.alpha, 1)
        XCTAssertIdentical(try imageView(of: bar).image, first)
        let folded = try foldedFrame(of: box), tip = try needle(of: bar).frame
        XCTAssertEqual(folded.maxY, tip.minY, accuracy: 0.5, "the unfold does not start at the needle's tip")
    }

    func test_aFastScrubBothWays_neverStartsTheUnfoldAgain_andEachPictureIsSimplyPutInTheBox() throws {
        let bar = try shownBar()
        let box = try box(of: bar), image = try imageView(of: bar)
        draw(bar, at: 3000, picture: picture(0.1))
        let unfold = try XCTUnwrap(box.layer.animation(forKey: "transform"), "premise: the first picture unfolds")

        var time: TimeInterval = 3000
        for step in 0..<40 {
            time += step < 20 ? 120 : -120
            let next = picture(CGFloat(step) / 40)
            if step.isMultiple(of: 2) {
                draw(bar, at: time, picture: next)
            } else {
                bar.remediaShow(scrubPicture: next)    // a picture that lands between two draws of the bar
                draw(bar, at: time)
            }
            XCTAssertIdentical(image.image, next, "a picture is not put in the box at once, step \(step)")
            XCTAssertEqual(box.bounds.size, CGSize(width: 400, height: 225))
            XCTAssertTrue(box.transform.isIdentity, "the box is not at its own size, step \(step)")
            XCTAssertEqual(box.alpha, 1)
        }
        XCTAssertEqual(bar.remediaUnfold.unfolds, 1, "the unfold started again in the middle of a scrub")
        let now = box.layer.animation(forKey: "transform")
        XCTAssertTrue(now == nil || now === unfold, "another unfold was put on the box")
        XCTAssertNil(image.layer.animation(forKey: "contents"), "a picture fades in")
    }

    func test_aScrubThatEnds_putsTheBoxAway_andTheNextScrubUnfoldsItsOwnFirstPicture() throws {
        let bar = try shownBar()
        let box = try box(of: bar), image = try imageView(of: bar)
        draw(bar, at: 3000, picture: picture())
        draw(bar, scrubbing: false, at: 3000)
        XCTAssertEqual(box.alpha, 0)

        // The next scrub opens on no box, not on the last one's picture.
        draw(bar, at: 1000)
        XCTAssertEqual(box.alpha, 0, "the next scrub opens on a box")
        XCTAssertNil(image.image, "the next scrub holds the last one's picture")
        draw(bar, at: 1000, picture: picture(0.8))
        XCTAssertEqual(bar.remediaUnfold.unfolds, 2, "the next scrub's first picture does not unfold")
        XCTAssertEqual(box.alpha, 1)
    }

    func test_aPictureThatLandsAfterTheScrubIsOver_raisesNothing() throws {
        let bar = try shownBar()
        let box = try box(of: bar)
        draw(bar, at: 3000)
        draw(bar, scrubbing: false, at: 3000)

        bar.remediaShow(scrubPicture: picture())
        draw(bar, scrubbing: false, at: 3000, picture: picture())
        XCTAssertEqual(box.alpha, 0, "a late picture raised a box")
        XCTAssertEqual(bar.remediaUnfold.unfolds, 0)

        // Nor does the next scrub open on it.
        draw(bar, at: 2000)
        XCTAssertEqual(box.alpha, 0, "the next scrub opens on the late picture")
    }

    func test_withReduceMotion_theFirstPictureIsSimplyThere() throws {
        RemediaMotion.isReduced = { true }
        let bar = try shownBar()
        let box = try box(of: bar)
        draw(bar, at: 3000, picture: picture())
        XCTAssertEqual(box.alpha, 1)
        XCTAssertTrue(box.transform.isIdentity)
        XCTAssertNil(box.layer.animation(forKey: "transform"), "the box unfolds with Reduce Motion on")
    }

    func test_offScreen_theFirstPictureIsSimplyThere() throws {
        let bar = PlayerProgressBarView(frame: CGRect(x: 0, y: 0, width: 1760, height: 72))
        let box = try box(of: bar)
        draw(bar, at: 3000, picture: picture())
        XCTAssertEqual(box.alpha, 1)
        XCTAssertTrue(box.transform.isIdentity)
        XCTAssertNil(box.layer.animation(forKey: "transform"))
    }

    func test_atTheTitlesStartAndEnd_theBoxUnfoldsInsideTheBar_theNeedleOnItsTime_andTheCaptionOverIt() throws {
        let chapters = [TitleChapter(id: nil, tag: "The Road Back From the Mountain", index: 1, startTimeOffset: 0,
                                     endTimeOffset: 3_000_000, thumb: nil),
                        TitleChapter(id: nil, tag: "The Road Back From the Mountain", index: 2, startTimeOffset: 3_000_000,
                                     endTimeOffset: nil, thumb: nil)]
        for time in [0, 15, length - 15, length] {
            let bar = try shownBar()
            let box = try box(of: bar)
            let caption = try XCTUnwrap(bar.subviews.compactMap { $0 as? UILabel }.first { $0.font.pointSize == 16 }, "the caption")
            draw(bar, at: time, picture: picture(), chapters: chapters)
            let folded = try foldedFrame(of: box), tip = try needle(of: bar).frame
            for (name, frame) in [("folded", folded), ("open", box.frame), ("caption", caption.frame)] {
                XCTAssertGreaterThanOrEqual(frame.minX, -0.5, "the \(name) frame runs off the bar's left end at \(time) s")
                XCTAssertLessThanOrEqual(frame.maxX, bar.bounds.width + 0.5, "the \(name) frame runs off the bar's right end at \(time) s")
            }
            XCTAssertEqual(tip.midX, bar.bounds.width * CGFloat(time / length), accuracy: 0.01, "the needle is off its time at \(time) s")
            // Held to the bar's end, the box grows about the needle where it stands on the box's foot, not its middle.
            XCTAssertTrue(folded.minX - 0.5 <= tip.midX && tip.midX <= folded.maxX + 0.5, "the unfold does not start at the needle at \(time) s")
            XCTAssertEqual(folded.maxY, tip.minY, accuracy: 0.5, "the unfold does not start at the needle's tip at \(time) s")
            XCTAssertEqual((tip.midX - folded.minX) / folded.width, (tip.midX - box.frame.minX) / box.frame.width, accuracy: 0.01,
                           "the box does not grow about the needle at \(time) s")
            XCTAssertEqual(caption.alpha, 1, "premise: a chapter's caption at \(time) s")
            XCTAssertEqual(caption.frame.maxY, box.frame.minY - 8, accuracy: 0.01, "the caption is not over the box at \(time) s")
        }
    }
}
