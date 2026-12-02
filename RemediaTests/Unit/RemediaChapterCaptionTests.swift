// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaChapterCaptionTests.swift
//  Remedia
//
//  Where a chapter's name stands while a title is scrubbed. The caption over the scrub
//  picture ("CHAPTER 3 · NAME") was as wide as its whole text in one line and centred on the picture,
//  and the picture stops at the bar's ends. So a long name of a first or a last chapter ran off the
//  readable screen, though the picture fitted. Now the caption is placed by itself: over the picture
//  where there is room, moved inward at either end of the bar, no wider than
//  `RemediaChapterCaption.widest`, on a second line when its name is longer than that, and cut at its
//  end after two. And the last chapter's name stays up at the bar's very end, where a fast-forward
//  stops: the bar gave the title's last instant to no chapter.
//
//  The first five tests are of the rule. The others draw the player's own bar, 1,760 pt wide as both
//  players lay it out, in no window: off screen the bar lays itself out at once, with no motion.
//  Nothing here signs in to anything or plays anything.
//

import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaChapterCaptionTests: XCTestCase {

    // MARK: The rule

    func test_whereThereIsRoom_theCaptionIsCentredOverThePicture() {
        let short = RemediaChapterCaption.frame(of: CGSize(width: 230, height: 20), over: 880, bottom: -254, in: 1760)
        XCTAssertEqual(short, CGRect(x: 765, y: -274, width: 230, height: 20))

        // Wider than the picture, which is 400 pt: still centred on it while both of its ends are on the bar.
        let wide = RemediaChapterCaption.frame(of: CGSize(width: 500, height: 20), over: 880, bottom: -254, in: 1760)
        XCTAssertEqual(wide, CGRect(x: 630, y: -274, width: 500, height: 20))

        // And a caption no wider than the picture is centred on it at the bar's very end too.
        let atTheEnd = RemediaChapterCaption.frame(of: CGSize(width: 230, height: 20), over: 200, bottom: -254, in: 1760)
        XCTAssertEqual(atTheEnd.midX, 200, accuracy: 0.01)
    }

    func test_atEitherEnd_theCaptionMovesInward_justAsFarAsItMust() {
        // The picture stops at the bar's ends, so its centre is never nearer than 200 pt to one.
        let size = CGSize(width: 500, height: 20)
        let left = RemediaChapterCaption.frame(of: size, over: 200, bottom: -254, in: 1760)
        XCTAssertEqual(left, CGRect(x: 0, y: -274, width: 500, height: 20), "the caption runs off the bar's left end")
        let right = RemediaChapterCaption.frame(of: size, over: 1560, bottom: -254, in: 1760)
        XCTAssertEqual(right, CGRect(x: 1260, y: -274, width: 500, height: 20), "the caption runs off the bar's right end")

        // It leaves the end as soon as it has room, and not in a jump.
        XCTAssertEqual(RemediaChapterCaption.frame(of: size, over: 250, bottom: -254, in: 1760).minX, 0, accuracy: 0.01)
        XCTAssertEqual(RemediaChapterCaption.frame(of: size, over: 251, bottom: -254, in: 1760).minX, 1, accuracy: 0.01)
        XCTAssertEqual(RemediaChapterCaption.frame(of: size, over: 1509, bottom: -254, in: 1760).maxX, 1759, accuracy: 0.01)
    }

    func test_aCaptionIsNoWiderThanItMayBe_norThanANarrowBar() {
        XCTAssertGreaterThan(RemediaChapterCaption.widest, 400, "a caption may be wider than the picture, or it would never have to move")
        XCTAssertLessThan(RemediaChapterCaption.widest, 1760, "and far narrower than the bar, or a long name would never take a second line")

        XCTAssertEqual(RemediaChapterCaption.room(in: 1760).width, RemediaChapterCaption.widest, "the room a caption is measured in")
        let capped = RemediaChapterCaption.frame(of: CGSize(width: 2000, height: 39), over: 880, bottom: -254, in: 1760)
        XCTAssertEqual(capped.width, RemediaChapterCaption.widest, "a caption wider than it may be")
        XCTAssertEqual(capped.midX, 880, accuracy: 0.01)

        // A bar narrower than that: the caption has the bar's width and no more.
        XCTAssertEqual(RemediaChapterCaption.room(in: 300).width, 300)
        let narrow = RemediaChapterCaption.frame(of: CGSize(width: 2000, height: 39), over: 200, bottom: -254, in: 300)
        XCTAssertEqual(narrow, CGRect(x: 0, y: -293, width: 300, height: 39))
    }

    func test_aCaptionHasTwoLinesAtMost_andTheSecondGrowsUpward() {
        XCTAssertEqual(RemediaChapterCaption.lines, 2)
        let one = RemediaChapterCaption.frame(of: CGSize(width: 500, height: 20), over: 880, bottom: -254, in: 1760)
        let two = RemediaChapterCaption.frame(of: CGSize(width: 500, height: 39), over: 880, bottom: -254, in: 1760)
        XCTAssertEqual(one.maxY, -254, accuracy: 0.01)
        XCTAssertEqual(two.maxY, -254, accuracy: 0.01, "a second line moves the caption's foot")
        XCTAssertEqual(two.minY, -293, accuracy: 0.01)
    }

    func test_aChapterHoldsItsStartAndNotItsEnd_andTheTitlesLastInstantIsItsLastChapters() {
        XCTAssertTrue(RemediaChapterCaption.holds(0, from: 0, to: 1500, of: 6000))
        XCTAssertTrue(RemediaChapterCaption.holds(1499.9, from: 0, to: 1500, of: 6000))
        XCTAssertFalse(RemediaChapterCaption.holds(1500, from: 0, to: 1500, of: 6000), "a chapter's end is the next chapter's start")
        XCTAssertTrue(RemediaChapterCaption.holds(1500, from: 1500, to: 3500, of: 6000))
        XCTAssertFalse(RemediaChapterCaption.holds(1000, from: 1500, to: 3500, of: 6000))

        XCTAssertTrue(RemediaChapterCaption.holds(6000, from: 4500, to: 6000, of: 6000), "the title's last instant is no chapter's")
        XCTAssertFalse(RemediaChapterCaption.holds(6000, from: 3000, to: 5000, of: 6000), "a chapter that ended before the title did holds its end")
        XCTAssertFalse(RemediaChapterCaption.holds(0, from: 0, to: 0, of: 0), "a title whose length is not known has a last instant")
    }

    // MARK: The bar

    /// A film's length here, in seconds.
    private let length: TimeInterval = 6000
    /// A name wider than the picture in the caption's letters (about 490 pt with its "CHAPTER 1 · "), and
    /// narrower than a caption may be.
    private let long = "The Road Back From the Mountain"
    /// A name of more than two lines of a caption at its widest.
    private let endless = "A Name That Goes On Well Past the Width of the Picture and Then On Again Through All of a Second Line "
        + "and Into a Third One and a Fourth Before Whoever Named This Chapter Was Done With It"

    /// The player's bar as both players lay it out: the screen's 1,920 pt less the rail's inset at each side.
    private func playersBar() -> PlayerProgressBarView {
        PlayerProgressBarView(frame: CGRect(x: 0, y: 0, width: 1920 - 2 * PlayerRailView.sideInset, height: 72))
    }

    private func chapter(_ index: Int, _ name: String?, from start: Int, to end: Int?) -> TitleChapter {
        TitleChapter(id: nil, tag: name, index: index, startTimeOffset: start * 1000,
                     endTimeOffset: end.map { $0 * 1000 }, thumb: nil)
    }

    /// A film in four chapters: its first and its last named as given, one that holds the middle of the
    /// bar, short unless named, and one with no name.
    private func film(first: String, middle: String = "Interlude", last: String) -> [TitleChapter] {
        [chapter(1, first, from: 0, to: 1500), chapter(2, middle, from: 1500, to: 3500),
         chapter(3, nil, from: 3500, to: 4500), chapter(4, last, from: 4500, to: nil)]
    }

    /// The bar as it is drawn for a scrub at `time`, of a film that plays at its middle.
    private func scrub(_ bar: PlayerProgressBarView, to time: TimeInterval, in chapters: [TitleChapter], ring: Bool = false) {
        bar.update(currentTime: length / 2, duration: length, isScrubbing: true, scrubTime: time,
                   scrubThumbnail: nil, markers: [], chapters: chapters, isWheelScrubbing: ring)
    }

    /// The chapter's caption: the one label of the bar that is centred, in 16 pt (the times are 23 pt).
    private func captionLabel(of bar: PlayerProgressBarView) throws -> UILabel {
        try XCTUnwrap(bar.subviews.compactMap { $0 as? UILabel }.first { $0.textAlignment == .center || $0.font.pointSize == 16 },
                      "the chapter's caption")
    }

    /// The box of the scrub picture, 400 by 225.
    private func pictureBox(of bar: PlayerProgressBarView) throws -> UIView {
        try XCTUnwrap(bar.subviews.first { $0.bounds.size == CGSize(width: 400, height: 225) }, "the scrub picture's box")
    }

    /// The needle of a scrub: 2 pt wide, and shown while a title is scrubbed, when the playhead's own mark is not.
    private func scrubNeedle(of bar: PlayerProgressBarView) throws -> UIView {
        try XCTUnwrap(bar.subviews.first { !($0 is UILabel) && $0.frame.width == 2 && $0.alpha == 1 }, "the scrub's needle")
    }

    func test_aLongFirstOrLastChaptersName_staysInsideTheBar_atEitherEnd() throws {
        let bar = playersBar(), chapters = film(first: long, last: long)
        let caption = try captionLabel(of: bar), picture = try pictureBox(of: bar)
        scrub(bar, to: 1750, in: chapters)
        let oneLine = caption.frame.height
        XCTAssertGreaterThan(oneLine, 0, "premise: a short name's caption is one line")

        scrub(bar, to: 0, in: chapters)
        XCTAssertEqual(caption.alpha, 1, "premise: the first chapter has a caption")
        XCTAssertEqual(caption.text?.contains(long.uppercased()), true, "premise: the caption is the first chapter's")
        XCTAssertEqual(picture.frame.minX, 0, accuracy: 0.01, "premise: the picture stops at the bar's left end")
        XCTAssertGreaterThan(caption.frame.width, picture.frame.width, "premise: the name is wider than the picture")
        XCTAssertEqual(caption.frame.height, oneLine, accuracy: 0.01, "a name that fits in what a caption may be keeps to one line")
        XCTAssertEqual(caption.frame.minX, 0, accuracy: 0.01,
                       "at the bar's left end a long name's caption starts where the bar does")
        XCTAssertEqual(caption.frame.maxY, picture.frame.minY - 8, accuracy: 0.01, "and stands 8 pt over the picture, as it did")

        scrub(bar, to: length - 10, in: chapters)
        XCTAssertEqual(caption.alpha, 1, "premise: the last chapter has a caption")
        XCTAssertEqual(picture.frame.maxX, bar.bounds.width, accuracy: 0.01, "premise: the picture stops at the bar's right end")
        XCTAssertGreaterThan(caption.frame.width, picture.frame.width, "premise: the name is wider than the picture")
        XCTAssertEqual(caption.frame.maxX, bar.bounds.width, accuracy: 0.01,
                       "at the bar's right end a long name's caption ends where the bar does")
        XCTAssertEqual(caption.frame.maxY, picture.frame.minY - 8, accuracy: 0.01)
    }

    func test_whereverTheScrubIs_theCaptionIsInsideTheBar_andOverThePictureWhereThereIsRoom() throws {
        let bar = playersBar(), chapters = film(first: long, middle: long, last: endless)
        let caption = try captionLabel(of: bar), picture = try pictureBox(of: bar)
        var captions = 0, centred = 0, moved = 0
        var offTheBar: [TimeInterval] = [], offThePicture: [TimeInterval] = []
        for time in stride(from: 0, to: length, by: 20) {
            scrub(bar, to: time, in: chapters)
            guard caption.alpha == 1 else { continue }
            captions += 1
            if caption.frame.minX < -0.01 || caption.frame.maxX > bar.bounds.width + 0.01 { offTheBar.append(time) }
            let half = caption.frame.width / 2
            if picture.frame.midX - half >= 0, picture.frame.midX + half <= bar.bounds.width {
                centred += 1
                if abs(caption.frame.midX - picture.frame.midX) > 0.01 { offThePicture.append(time) }
            } else {
                moved += 1
            }
        }
        XCTAssertEqual(offTheBar, [], "the caption runs off the bar with the scrub at these seconds")
        XCTAssertEqual(offThePicture, [], "the caption has room over the picture and is not centred on it, at these seconds")
        XCTAssertEqual(captions, 250, "premise: every chapter but the one with no name has a caption")
        XCTAssertGreaterThan(centred, 100, "premise: most of the bar has room for a long name over the picture")
        XCTAssertGreaterThan(moved, 10, "premise: its ends do not")
    }

    func test_aShortChapterInTheMiddle_isCentredOverThePicture_andOverTheNeedle() throws {
        let bar = playersBar()
        scrub(bar, to: 3000, in: film(first: long, last: long))
        let caption = try captionLabel(of: bar), picture = try pictureBox(of: bar), needle = try scrubNeedle(of: bar)

        XCTAssertEqual(caption.alpha, 1)
        XCTAssertEqual(caption.text?.contains("INTERLUDE"), true, "premise: the caption is the middle chapter's")
        XCTAssertLessThan(caption.frame.width, picture.frame.width, "premise: a short name")
        XCTAssertEqual(needle.frame.midX, 880, accuracy: 0.01, "premise: the scrub is at the bar's middle")
        XCTAssertEqual(picture.frame.midX, 880, accuracy: 0.01)
        XCTAssertEqual(caption.frame.midX, 880, accuracy: 0.01)
        XCTAssertEqual(caption.frame.maxY, picture.frame.minY - 8, accuracy: 0.01)
    }

    func test_anUnnamedChapter_showsNoCaption() throws {
        let bar = playersBar(), chapters = film(first: endless, last: long)
        let caption = try captionLabel(of: bar)
        scrub(bar, to: 0, in: chapters)
        XCTAssertEqual(caption.alpha, 1, "premise: a named chapter has a caption")

        scrub(bar, to: 4000, in: chapters)
        XCTAssertEqual(caption.alpha, 0, "a chapter with no name shows a caption")

        // Nor one whose name is spaces, nor a film with no chapters.
        scrub(bar, to: 0, in: film(first: "   ", last: long))
        XCTAssertEqual(caption.alpha, 0)
        scrub(bar, to: 3000, in: [])
        XCTAssertEqual(caption.alpha, 0)
    }

    func test_aNameWiderThanACaptionMayBe_takesTwoLines_andIsCutAtItsEnd() throws {
        let bar = playersBar(), chapters = film(first: endless, last: endless)
        let caption = try captionLabel(of: bar), picture = try pictureBox(of: bar)
        scrub(bar, to: 1750, in: chapters)
        let oneLine = caption.frame.height

        // At the bar's left end, clear of both ends, and at its right end.
        for time in [0, 1400, length - 10] {
            scrub(bar, to: time, in: chapters)
            XCTAssertEqual(caption.alpha, 1)
            XCTAssertLessThanOrEqual(caption.frame.width, RemediaChapterCaption.widest + 0.01, "the caption is wider than it may be, at \(time) s")
            XCTAssertGreaterThan(caption.frame.width, picture.frame.width,
                                 "the caption is no wider than the picture: it was not measured in the room it has, at \(time) s")
            XCTAssertEqual(caption.frame.height, 2 * oneLine, accuracy: oneLine / 4, "a name too long for one line has two, at \(time) s")
            XCTAssertEqual(caption.frame.maxY, picture.frame.minY - 8, accuracy: 0.01,
                           "the second line grows upward: the caption's foot stays 8 pt over the picture")
            XCTAssertGreaterThanOrEqual(caption.frame.minX, -0.01, "the caption runs off the bar's left end at \(time) s")
            XCTAssertLessThanOrEqual(caption.frame.maxX, bar.bounds.width + 0.01, "the caption runs off the bar's right end at \(time) s")
        }
        scrub(bar, to: 1400, in: chapters)
        XCTAssertEqual(caption.frame.midX, picture.frame.midX, accuracy: 0.01, "with room at both sides, two lines are centred over the picture too")

        // Cut at its end, on purpose: the whole name needs more lines than the caption has at this width.
        // (Measured by a label made as the bar makes its own, with as many lines as it likes.)
        XCTAssertEqual(caption.numberOfLines, 2)
        XCTAssertEqual(caption.lineBreakMode, .byTruncatingTail)
        let whole = UILabel()
        whole.font = caption.font
        whole.numberOfLines = 0
        whole.attributedText = NSAttributedString(string: try XCTUnwrap(caption.text), attributes: [.kern: 16 * 0.12])
        let needed = whole.sizeThatFits(CGSize(width: caption.frame.width, height: .greatestFiniteMagnitude)).height
        XCTAssertGreaterThan(needed, caption.frame.height + oneLine / 2, "premise: the name does not fit in two lines")
    }

    func test_theNeedleThePictureAndTheTimes_standWhereTheyDid_whateverTheCaptionSays() throws {
        let bar = playersBar()
        let caption = try captionLabel(of: bar)
        func wholeFilm(named name: String) -> [TitleChapter] { [chapter(1, name, from: 0, to: nil)] }

        for time in [0, 40, 1234, 5990] as [TimeInterval] {
            var frames: [[CGRect]] = [], needles: [CGRect] = [], pictures: [CGRect] = []
            for name in ["Opening", long, endless] {
                scrub(bar, to: time, in: wholeFilm(named: name))
                XCTAssertEqual(caption.alpha, 1, "premise: \(name) has a caption")
                frames.append(bar.subviews.filter { $0 !== caption }.map(\.frame))
                needles.append(try scrubNeedle(of: bar).frame)
                pictures.append(try pictureBox(of: bar).frame)
            }
            XCTAssertEqual(needles[1], needles[0], "a long caption moved the needle at \(time) s")
            XCTAssertEqual(needles[2], needles[0], "a caption of two lines moved the needle at \(time) s")
            XCTAssertEqual(pictures[1], pictures[0], "a long caption moved the picture at \(time) s")
            XCTAssertEqual(pictures[2], pictures[0], "a caption of two lines moved the picture at \(time) s")
            XCTAssertEqual(frames[1], frames[0], "a long caption moved something of the bar (its track, its needle, its times) at \(time) s")
            XCTAssertEqual(frames[2], frames[0], "a caption of two lines moved something of the bar at \(time) s")
            XCTAssertEqual(needles[0].midX, bar.bounds.width * CGFloat(time / length), accuracy: 0.01,
                           "the needle is not on the time asked for, \(time) s")
        }

        // Among what was compared are the bar's two times: the scrub's own, and the time left.
        scrub(bar, to: 1234, in: wholeFilm(named: endless))
        let times = bar.subviews.compactMap { $0 as? UILabel }
            .filter { $0 !== caption && $0 !== bar.remediaOffset && $0.alpha == 1 && !$0.isHidden }   // the offset is no time
        XCTAssertEqual(times.count, 2, "premise: the bar shows two times in the middle of a scrub")
    }

    func test_withTheClickpadsRing_andWithNoPicture_theCaptionIsPlacedTheSameWay() throws {
        // The clickpad's ring lifts the picture 13 pt higher. The caption goes with it.
        let ringed = playersBar(), chapters = film(first: long, last: endless)
        var caption = try captionLabel(of: ringed), picture = try pictureBox(of: ringed)
        scrub(ringed, to: 0, in: chapters, ring: true)
        XCTAssertEqual(picture.frame.maxY, -34, accuracy: 0.01, "premise: the ring's layout")
        XCTAssertEqual(caption.alpha, 1)
        XCTAssertEqual(caption.frame.minX, 0, accuracy: 0.01, "with the ring, at the bar's left end")
        XCTAssertEqual(caption.frame.maxY, picture.frame.minY - 8, accuracy: 0.01)
        scrub(ringed, to: length - 10, in: chapters, ring: true)
        XCTAssertEqual(caption.frame.maxX, ringed.bounds.width, accuracy: 0.01, "with the ring, at the bar's right end")
        XCTAssertLessThanOrEqual(caption.frame.width, RemediaChapterCaption.widest + 0.01)
        XCTAssertEqual(caption.frame.maxY, picture.frame.minY - 8, accuracy: 0.01)

        // A bar that shows no picture keeps the caption where it had it, over the picture's place.
        let plain = playersBar()
        plain.showsScrubThumbnail = false
        caption = try captionLabel(of: plain)
        picture = try pictureBox(of: plain)
        scrub(plain, to: 0, in: chapters)
        XCTAssertEqual(picture.alpha, 0, "premise: no picture")
        XCTAssertEqual(caption.alpha, 1)
        XCTAssertEqual(caption.frame.minX, 0, accuracy: 0.01, "with no picture, at the bar's left end")
        XCTAssertEqual(caption.frame.maxY, picture.frame.minY - 8, accuracy: 0.01)
        scrub(plain, to: 3000, in: chapters)
        XCTAssertEqual(caption.frame.midX, 880, accuracy: 0.01)
    }

    /// A fast-forward stops at the title's very end, and every scrub is held to it. The bar gave that last instant to
    /// no chapter, so the last chapter's name went just as the scrub reached the bar's right end.
    func test_atTheBarsVeryEnd_theLastChaptersNameIsStillUp() throws {
        let bar = playersBar(), chapters = film(first: long, last: long)
        let caption = try captionLabel(of: bar)
        scrub(bar, to: length, in: chapters)
        XCTAssertEqual(try scrubNeedle(of: bar).frame.midX, bar.bounds.width, accuracy: 0.01, "premise: the scrub is at the bar's very end")
        XCTAssertEqual(caption.alpha, 1, "the last chapter's name is gone at the title's last instant")
        XCTAssertEqual(caption.text?.contains(long.uppercased()), true, "premise: the caption is the last chapter's")
        XCTAssertEqual(caption.frame.maxX, bar.bounds.width, accuracy: 0.01, "and it ends where the bar does")

        // Only the title's end is given to its last chapter. A chapter in the middle still ends where the next
        // begins, and a last chapter that ends before the title does names nothing after it.
        scrub(bar, to: 1500, in: chapters)
        XCTAssertEqual(caption.text?.contains("INTERLUDE"), true, "a chapter's last instant is the next chapter's first")
        let endsEarly = [chapter(1, long, from: 0, to: 3000), chapter(2, long, from: 3000, to: 5000)]
        scrub(bar, to: 5500, in: endsEarly)
        XCTAssertEqual(caption.alpha, 0, "premise: no chapter holds the title's last minutes")
        scrub(bar, to: length, in: endsEarly)
        XCTAssertEqual(caption.alpha, 0, "a chapter that ended before the title did is named at the title's end")
    }

    /// Both players pin the bar `PlayerRailView.sideInset` in from each side of the screen. That is no less than the
    /// margin tvOS keeps at the screen's sides, so a caption held to the bar's own width is inside the safe area.
    func test_theBarsOwnWidth_isInsideTheScreensSafeArea() throws {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        let margin = try XCTUnwrap(windows.map { max($0.safeAreaInsets.left, $0.safeAreaInsets.right) }.max(),
                                   "premise: the app has a window")
        XCTAssertGreaterThan(margin, 0, "premise: tvOS keeps a margin at the screen's sides")
        XCTAssertGreaterThanOrEqual(PlayerRailView.sideInset, margin,
                                    "the bar reaches past the screen's safe area, so its own width is not what a caption should be held to")
    }
}
