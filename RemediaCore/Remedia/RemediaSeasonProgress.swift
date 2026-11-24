// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeasonProgress.swift
//  Remedia
//
//  The season line on a show's page: you move along a season's timeline, on which completed
//  episodes are marked and the next episode is highlighted. One point per
//  episode, lined up with its card. Before, each card had a tick or a bar, and there was no line.
//

import Foundation

nonisolated enum RemediaSeasonProgress {
    /// One episode's place on its season's line.
    struct Point: Equatable, Sendable {
        /// Ticked, and the line after the point is filled. A resume point outranks the watched
        /// flag (`WatchProgressPolicy`), so an episode being rewatched is not ticked.
        var isWatched = false
        /// The episode to watch next. A show has one, or none once every episode is watched.
        var isNext = false
        /// How much of the line leading up to the point is filled, 0 to 1.
        var reached = 0.0
        /// The first and last episode of a season: where that season's line starts and ends.
        var startsLine = false
        var endsLine = false
    }

    /// The points of a show's episodes, in the order given: every season, as the page's rail
    /// holds them. `starts` are the places of the episodes that begin a new stretch of the rail,
    /// after the first: a line runs from one to the next. The rail names them, so the line
    /// breaks where the rail's season dividers are and nowhere else.
    static func points(for episodes: [MediaItem], linesStartAt starts: Set<Int> = []) -> [Point] {
        var points = episodes.map { episode -> Point in
            // The cards' rule for drawing a bar: any position short of the end.
            let fraction = episode.watchProgress ?? 0
            let partial = fraction > 0 && fraction < 1
            let watched = episode.isWatched && !partial
            return Point(isWatched: watched, reached: partial ? fraction : (watched ? 1 : 0))
        }
        for index in episodes.indices {
            points[index].startsLine = index == 0 || starts.contains(index)
            points[index].endsLine = index == episodes.count - 1 || starts.contains(index + 1)
        }
        if let next = nextIndex(episodes, points) { points[next].isNext = true }
        return points
    }

    /// The episode the timeline rests on, at its leading edge, so that episode `index` of a
    /// season shows among the `across` on screen: the season's first when that shows it, else the
    /// one that puts it just past the middle, with the episodes before it in view, and never
    /// past the season's last screenful.
    static func leadingIndex(showing index: Int, in season: ClosedRange<Int>, across: Int) -> Int {
        let lastScreenful = max(season.lowerBound, season.upperBound - (across - 1))
        return min(max(index - across / 2, season.lowerBound), lastScreenful)
    }

    /// The episode in progress (the one watched last when there are several), else the first
    /// unwatched one after the last watched, else the first unwatched one. Specials (season 0)
    /// wait their turn, as in the server's Next Up, which the page's Play button follows: one
    /// is next only while it is in progress, or once no other episode is left.
    private static func nextIndex(_ episodes: [MediaItem], _ points: [Point]) -> Int? {
        let inProgress = points.indices.filter { !points[$0].isWatched && points[$0].reached > 0 }
        func viewed(_ index: Int) -> Date { episodes[index].userState.lastViewedAt ?? .distantPast }
        if let latest = inProgress.max(by: { viewed($0) < viewed($1) }) { return latest }
        let regular = points.indices.filter { episodes[$0].seasonNumber != 0 }
        for listed in [regular, Array(points.indices)] {
            let unwatched = listed.filter { !points[$0].isWatched }
            guard !unwatched.isEmpty else { continue }
            guard let lastWatched = listed.last(where: { points[$0].isWatched }) else { return unwatched.first }
            return unwatched.first { $0 > lastWatched } ?? unwatched.first
        }
        return nil
    }
}
