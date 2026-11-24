// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// Picks from the signed-in user's library. A time limit always describes the file Play starts,
/// including the first regular episode of a new show. No recommendation changes watch state.
nonisolated enum RemediaDecisionFunnel {
    enum Kind: Equatable, Sendable { case movie, show }
    enum Mood: Equatable, Sendable { case any, feelGood, suspense }

    struct Choices: Equatable, Sendable {
        var kind: Kind = .movie
        var minutes: Int?
        var mood: Mood = .any
    }

    struct Pick: Sendable {
        let title: RemediaNetworkTitle
        let playable: MediaItem
    }

    /// Stable within a visit; a new seed changes the order within each quality band. Ratings
    /// still matter: 8+ first, then 7+, then the rest, with unrated titles last.
    static func candidates(_ titles: [RemediaNetworkTitle], for choices: Choices, seed: UInt64) -> [RemediaNetworkTitle] {
        let kind: MediaKind = choices.kind == .movie ? .movie : .show
        let matching = titles.filter {
            $0.item.kind == kind && RemediaDiscoverPage.unwatched($0.item)
                && fitsMood($0, choices.mood)
                && (kind == .show || fitsTime($0.item, minutes: choices.minutes))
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
