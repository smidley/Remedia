// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaChapterCaption.swift
//  Remedia
//
//  Where a chapter's name stands while a title is scrubbed.
//
//  The bar as built (`PlayerProgressBarView`) writes "CHAPTER 3 · NAME" over the scrub picture, as
//  wide as its whole text in one line and centred on the picture. The picture stops at the bar's
//  ends, and the caption went on past them: a name of thirty letters is wider than the picture, so
//  a long name of a first or a last chapter ran off the readable screen.
//
//  Here the caption is placed by itself. It is centred over the picture wherever all of it then
//  stands on the bar, and at either end it is moved inward just as far as it must be. It is no wider
//  than `widest`: a longer name takes a second line, and a name too long for two is cut at its end.
//  Its foot stays where it was, so a second line grows upward. Nothing else of the bar is placed
//  by it: the needle, the picture and the times stand where they did.
//
//  The bar's own width is what a caption is held to. Both players pin the bar 80 pt in from each
//  side of the screen (`PlayerRailView.sideInset`), which is no less than the margin tvOS keeps
//  there (a test measures it), and the scrub picture stops at the same two ends.
//
//  And the last chapter's name stays up at the bar's very end (`holds`). The bar gave a chapter its
//  start and not its end, so the title's last instant was no chapter's, and that is where a
//  fast-forward stops: the name went just as the scrub reached the bar's right end.
//
//  Nothing is animated here: the caption moves in the bar's own moves, as it did.
//

import CoreGraphics
import Foundation

nonisolated enum RemediaChapterCaption {
    /// The lines a caption may take, where the bar as built has one.
    static let lines = 2
    /// The widest a caption is drawn: one and a half scrub pictures, which is "CHAPTER 3 · " and a
    /// name of about forty letters in one line, and about ninety in two.
    static let widest: CGFloat = 600

    /// The room a caption is measured in: `widest` and no more than the bar, and as high as it likes
    /// (the label keeps it to `lines`). In whole points, so that a measure rounded up to the screen's
    /// dots is never wider than its room.
    static func room(in bar: CGFloat) -> CGSize {
        CGSize(width: min(widest, bar).rounded(.down), height: .greatestFiniteMagnitude)
    }

    /// The caption's frame in the bar. `size` is the caption as measured, `centre` the middle of the
    /// scrub picture and `bottom` where the caption's foot stands, both in the bar's own coordinates,
    /// and `bar` the bar's width.
    static func frame(of size: CGSize, over centre: CGFloat, bottom: CGFloat, in bar: CGFloat) -> CGRect {
        let width = min(size.width, room(in: bar).width)
        let left = min(max(centre - width / 2, 0), bar - width)
        return CGRect(x: left, y: bottom - size.height, width: width, height: size.height)
    }

    /// Whether a scrub at `time` is in the chapter that runs from `start` to `end`, in a title of
    /// `length` (all in seconds). A chapter holds its start and not its end, which is the next
    /// chapter's start. The title's last instant is the chapter's that runs to the title's end.
    static func holds(_ time: TimeInterval, from start: TimeInterval, to end: TimeInterval, of length: TimeInterval) -> Bool {
        time >= start && (time < end || (length > 0 && time >= length && end >= length))
    }
}
