// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeasonFlow.swift
//  Remedia
//
//  How the season line moves: the progress of a season's episodes animates as one continuous
//  flow, not as one flow for each episode. The line is one progress bar that
//  happens to be drawn in pieces, one stretch per card. So when it fills, a single front runs
//  along it, through the episodes in order, and each stretch shows only what the front has
//  passed. This is the arithmetic. The stretches are `RemediaSeasonLineView`.
//

import Foundation

nonisolated enum RemediaSeasonFlow {
    /// One card's stretch of the line, measured along the rail: where its line starts and ends,
    /// and where its point sits between them.
    struct Stretch: Equatable, Sendable {
        var start: CGFloat
        var point: ClosedRange<CGFloat>
        var end: CGFloat

        /// How far along the rail the stretch is filled when its episode is in `state`: to its
        /// end once the episode is watched, else part of the way to its point.
        func filled(_ state: RemediaSeasonProgress.Point) -> CGFloat {
            state.isWatched ? end : start + (point.lowerBound - start) * CGFloat(state.reached)
        }

        /// What shows of the stretch when it is filled as far as `front`.
        func parts(filledTo front: CGFloat) -> Parts {
            func passed(_ from: CGFloat, _ to: CGFloat) -> CGFloat { min(max(front, from), to) - from }
            return Parts(before: passed(start, point.lowerBound), point: passed(point.lowerBound, point.upperBound),
                         after: passed(point.upperBound, end))
        }
    }

    /// How much of a stretch is filled: of the line before its point, of the point itself, and
    /// of the line after it.
    struct Parts: Equatable, Sendable {
        var before: CGFloat = 0
        var point: CGFloat = 0
        var after: CGFloat = 0
    }

    /// One motion of the line.
    struct Travel: Equatable, Sendable {
        /// Where the front starts and where it ends, along the rail.
        var from: CGFloat
        var to: CGFloat
        /// For each stretch, the two places its fill moves between. nil for a stretch that takes
        /// no part.
        var spans: [ClosedRange<CGFloat>?]

        /// How far each stretch is filled while the front is at `front`: as far as the front has
        /// come, and never outside the two places the stretch moves between.
        func filled(at front: CGFloat) -> [CGFloat?] {
            spans.map { span in span.map { min(max(front, $0.lowerBound), $0.upperBound) } }
        }
    }

    /// The motion that takes the line from one set of fills to another: how far each stretch is
    /// filled, along the rail, before and after. nil when nothing moves.
    ///
    /// The front starts at the first place something changes and ends at the last. It runs
    /// forward when any stretch gains, and back when progress is only taken away. A stretch that
    /// goes the other way takes no part: the caller sets it at once.
    static func travel(from old: [CGFloat], to new: [CGFloat]) -> Travel? {
        let forward = zip(old, new).contains { $0 < $1 }
        let spans = zip(old, new).map { was, now -> ClosedRange<CGFloat>? in
            if forward { return was < now ? was...now : nil }
            return now < was ? now...was : nil
        }
        let moving = spans.compactMap { $0 }
        guard let first = moving.map(\.lowerBound).min(), let last = moving.map(\.upperBound).max() else { return nil }
        return Travel(from: forward ? first : last, to: forward ? last : first, spans: spans)
    }
}
