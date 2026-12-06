// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaChapterPlaying.swift
//  Remedia
//
//  Which chapter a title is in, and how far through it: the rule behind the line on the tvOS
//  player's chapter card (`RemediaChapterLine`) and the visionOS player's chapter list.
//

import Foundation

/// Which chapter a title is in, and how far through it.
nonisolated enum RemediaChapterProgress {
    /// The chapter of `chapters` that plays at `time`, by its place in the list, and how much of it has
    /// played, from 0 to 1. `length` is the title's. Both are in seconds; a chapter's own times are in
    /// milliseconds. A chapter ends where the next one starts, and a chapter with no end, the last one,
    /// where the title does. `part` is nil where it cannot be told: the chapter has no end and the
    /// title's length is not known, or the chapter has no length.
    static func playing(at time: TimeInterval, in chapters: [TitleChapter], of length: TimeInterval) -> (index: Int, part: Double?)? {
        for (index, chapter) in chapters.enumerated() {
            guard let from = chapter.startTimeOffset.map({ TimeInterval($0) / 1000 }) else { continue }
            let next = chapter.endTimeOffset.map { TimeInterval($0) / 1000 }
            guard RemediaChapterCaption.holds(time, from: from, to: next ?? .infinity, of: length) else { continue }
            let to = next ?? length
            guard to > from, to.isFinite else { return (index, nil) }
            return (index, min(max((time - from) / (to - from), 0), 1))
        }
        return nil
    }
}
