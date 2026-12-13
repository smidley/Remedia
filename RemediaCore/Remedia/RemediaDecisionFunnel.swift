// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// Picks from the signed-in user's library. A time limit always describes the file Play starts,
/// including the first regular episode of a new show. No recommendation changes watch state.
nonisolated enum RemediaDecisionFunnel {
    enum Kind: Equatable, Sendable { case movie, show }
    enum Mood: Equatable, Sendable { case any, feelGood, suspense }

    /// "Finish by": the clock time the viewer wants to be done by, and the moment the question was
    /// answered. Every estimate counts from `now`, so one visit's picks all promise against the same clock.
    struct Deadline: Equatable, Sendable {
        let now: Date
        let by: Date
    }

    struct Choices: Equatable, Sendable {
        var kind: Kind = .movie
        var minutes: Int?
        /// Set instead of `minutes`: the time question was answered with a clock time.
        var deadline: Deadline?
        var mood: Mood = .any
    }

    /// When a pick would end if it started now, and where Play starts it: `resumeAt` is the saved position
    /// the estimate counted from, nil for a start from the beginning.
    struct Landing: Equatable, Sendable {
        let at: Date
        let resumeAt: TimeInterval?
    }

    struct Pick: Sendable {
        let title: RemediaNetworkTitle
        let playable: MediaItem
        /// Only for a pick made under a deadline.
        var landing: Landing?
    }

    /// Stable within a visit; a new seed changes the order within each quality band. Ratings
    /// still matter: 8+ first, then 7+, then the rest, with unrated titles last.
    static func candidates(_ titles: [RemediaNetworkTitle], for choices: Choices, seed: UInt64) -> [RemediaNetworkTitle] {
        let kind: MediaKind = choices.kind == .movie ? .movie : .show
        // Under a deadline a film left part way counts: Resume plays only what is left. A show is still
        // one never started, timed by its first episode.
        let partWayCounts = choices.deadline != nil && kind == .movie
        let matching = titles.filter {
            $0.item.kind == kind
                && (partWayCounts ? !$0.item.userState.isPlayed : RemediaDiscoverPage.unwatched($0.item))
                && fitsMood($0, choices.mood)
                && (kind == .show || fits($0.item, choices))
        }.sorted { lhs, rhs in
            let left = band(lhs.rating), right = band(rhs.rating)
            if left != right { return left > right }
            let a = order(lhs.item.ref, seed: seed), b = order(rhs.item.ref, seed: seed)
            if a != b { return a < b }
            return identity(lhs.item.ref) < identity(rhs.item.ref)
        }
        // The shared catalog removes copies with external ids. Also remove identical item refs:
        // mixed/overlapping libraries can list a title that has no TMDB, IMDb or TVDB id twice.
        var seen = Set<MediaItemRef>()
        return RemediaNetworks.unique(matching).filter { seen.insert($0.item.ref).inserted }
    }

    static func fitsTime(_ item: MediaItem, minutes: Int?) -> Bool {
        guard let minutes else { return true }
        guard minutes > 0, let runtime = item.runtime, runtime.isFinite, runtime > 0 else { return false }
        return runtime <= Double(minutes) * 60
    }

    /// The time answer, whichever form it took: minutes up to a limit, or a finish-by clock time.
    static func fits(_ item: MediaItem, _ choices: Choices) -> Bool {
        guard let deadline = choices.deadline else { return fitsTime(item, minutes: choices.minutes) }
        return landing(of: item, for: deadline) != nil
    }

    /// Where playing `item` from `Play` would end, or nil when it is not known or comes after the
    /// deadline. A saved position counts only when it is a resume point (`WatchProgressPolicy`): any other
    /// position is started from the beginning, which is what Play is then told. Dates, never minutes since
    /// midnight, so a deadline after midnight is no different.
    static func landing(of item: MediaItem, for deadline: Deadline) -> Landing? {
        guard !item.userState.isPlayed, let runtime = item.runtime, runtime.isFinite, runtime > 0 else { return nil }
        let offset = item.userState.viewOffset
        let resumeAt = WatchProgressPolicy.hasResumePoint(offsetSeconds: offset, runtimeSeconds: runtime) ? offset : nil
        let end = deadline.now.addingTimeInterval(runtime - (resumeAt ?? 0))
        return end <= deadline.by ? Landing(at: end, resumeAt: resumeAt) : nil
    }

    /// The times offered for Finish by: the next four whole hours that are at least an hour away.
    /// At 8:40 p.m.: 10, 11, midnight, 1 a.m. Nothing under an hour is offered: no film is that short.
    static func deadlines(from now: Date, calendar: Calendar = .current) -> [Date] {
        let hour = DateComponents(minute: 0, second: 0)
        guard let first = calendar.nextDate(after: now.addingTimeInterval(3_599), matching: hour,
                                            matchingPolicy: .nextTime) else { return [] }
        return (0..<4).compactMap { calendar.date(byAdding: .hour, value: $0, to: first) }
    }

    /// What Play is told for a pick. Under a deadline that is exactly what the estimate counted from: the saved
    /// position, or the beginning. Any other pick is played as it always was, by the player's own rule.
    static func start(of pick: Pick) -> (fromBeginning: Bool, offset: TimeInterval?) {
        guard let landing = pick.landing else { return (false, nil) }
        return (landing.resumeAt == nil, landing.resumeAt)
    }

    /// "1 hr 15 min left · Ends at 10:00 PM": the pause screen's own line and clock format, counted from the
    /// position Play will start at.
    static func finishLine(for pick: Pick, deadline: Deadline) -> String? {
        guard let runtime = pick.playable.runtime else { return nil }
        return PauseScreenText.timeLine(position: pick.landing?.resumeAt ?? 0, duration: runtime, now: deadline.now)
    }

    /// Never skip a long pilot to recommend a shorter later episode. A show started elsewhere
    /// since the catalog was loaded is Continue Watching's, even when its series counts are stale.
    static func firstEpisode(in episodes: [MediaItem]) -> MediaItem? {
        let episodes = episodes.filter { $0.kind == .episode }
        guard !episodes.contains(where: { $0.userState.isPlayed || $0.isInProgress }) else { return nil }
        return episodes.enumerated()
            .filter { $0.element.seasonNumber != 0 }
            .min { lhs, rhs in
                let a = (lhs.element.seasonNumber ?? Int.max, lhs.element.episodeNumber ?? Int.max, lhs.offset)
                let b = (rhs.element.seasonNumber ?? Int.max, rhs.element.episodeNumber ?? Int.max, rhs.offset)
                return a < b
            }?.element
    }

    static func fitsMood(_ title: RemediaNetworkTitle, _ mood: Mood) -> Bool {
        let key: String
        switch mood {
        case .any: return true
        case .feelGood: key = "feel-good"
        case .suspense: key = "edge-of-your-seat"
        }
        return RemediaMoods.all.first { $0.key == key }?.fits(title) == true
    }

    private static func band(_ rating: Double?) -> Int {
        guard let rating, rating.isFinite, rating > 0 else { return 0 }
        if rating >= 8 { return 3 }
        if rating >= 7 { return 2 }
        return 1
    }

    private static func identity(_ ref: MediaItemRef) -> String { ref.providerID + "|" + ref.itemID }

    private static func order(_ ref: MediaItemRef, seed: UInt64) -> UInt64 {
        var value = UInt64(0xCBF2_9CE4_8422_2325) ^ seed
        for byte in identity(ref).utf8 { value = (value ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
