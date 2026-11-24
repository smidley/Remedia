// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProgressLine.swift
//  Remedia
//
//  What the line under a card says. In Continue Watching an episode not started and an
//  episode part watched could both read "S1, E2 · 35m": one meant the whole of the next episode,
//  the other the time left of this one. In that row the line now names which: "Next · S1, E2" for
//  an episode not started, and "S1, E2 · 35m left" ("35m left" for a film) for a title with a
//  position. Anywhere else the line is as it was: a poster shows its line only while its title is
//  part watched, so its time is the time left already, and it has about half a card's room.
//
//  A title has a position by `WatchProgressPolicy`'s judgement of a position alone: any position
//  counts. That is what a card does with one: its title plays from there, and the bar draws its
//  track for any progress short of the end. The resume prompt's thresholds (2% and 90%) are not
//  asked: an episode a minute in would say "Next" beside its own progress track.
//

import Foundation

nonisolated enum RemediaProgressLine {
    /// What the line says of a title. `season` and `episode` are an episode's numbers, `runtime`
    /// and `position` are seconds, and `inContinueWatching` is whether the card is one of a
    /// Continue Watching row, the one row that says "Next" and "left".
    static func text(season: Int?, episode: Int?, runtime: TimeInterval?, position: TimeInterval,
                     inContinueWatching: Bool) -> String {
        let started = WatchProgressPolicy.hasResumePoint(offsetSeconds: position)
        var parts: [String] = []
        if let season, let episode {
            // One literal for the whole line, so a language can put its words in its own order.
            if inContinueWatching, !started { return String(localized: "Next · S\(season), E\(episode)") }
            parts.append(String(localized: "S\(season), E\(episode)"))
        }
        if let runtime {
            let left = runtime - position
            if started, left > 0 {
                // Under a minute left names no time, as before.
                if let time = length(left) { parts.append(inContinueWatching ? String(localized: "\(time) left") : time) }
            } else if let time = length(runtime) {
                parts.append(time)
            }
        }
        return parts.joined(separator: " \u{00B7} ")
    }

    /// "1h 35m" or "35m", and nothing for under a minute.
    private static func length(_ seconds: TimeInterval) -> String? {
        let minutes = Int(seconds) / 60
        guard minutes > 0 else { return nil }
        return minutes >= 60 ? String(localized: "\(minutes / 60)h \(minutes % 60)m") : String(localized: "\(minutes)m")
    }
}
