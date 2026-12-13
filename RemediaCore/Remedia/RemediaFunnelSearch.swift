// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// A visit's ordered candidates and episode lookups. At most four shows are asked together;
/// successful lookups are reused by Another Three. Cancellation/failure consumes no picks.
@MainActor
final class RemediaFunnelSearch {
    typealias EpisodeLoader = @MainActor @Sendable (MediaItemRef) async throws -> [MediaItem]

    struct Batch {
        let picks: [RemediaDecisionFunnel.Pick]
        let hasMore: Bool
    }

    private enum Episode { case first(MediaItem), none }
    private let titles: [RemediaNetworkTitle]
    private let seed: UInt64
    private var candidates: [RemediaNetworkTitle]?
    private let choices: RemediaDecisionFunnel.Choices
    private let episodes: EpisodeLoader
    private var kept: [MediaItemRef: Episode] = [:]
    private var cursor = 0
    private var generation = 0

    init(titles: [RemediaNetworkTitle], choices: RemediaDecisionFunnel.Choices, seed: UInt64,
         episodes: @escaping EpisodeLoader) {
        self.titles = titles
        self.seed = seed
        self.choices = choices
        self.episodes = episodes
    }

    func next() async throws -> Batch {
        generation += 1
        let asked = generation
        let candidates: [RemediaNetworkTitle]
        if let ready = self.candidates {
            candidates = ready
        } else {
            candidates = await Self.rank(titles, choices: choices, seed: seed)
            try Task.checkCancellation()
            guard asked == generation else { throw CancellationError() }
            self.candidates = candidates
        }
        var next = cursor
        var picks: [RemediaDecisionFunnel.Pick] = []
        // ponytail: no limit on how many shows one press examines. Under a time limit few pilots meet, every
        // unwatched show of the mood is asked for its episodes, four at a time, before the answer: hundreds of
        // requests on a library of hundreds of shows. If that shows, pass over a series whose own running time
        // (Jellyfin's typical episode length) is well over the limit before asking for its episodes.
        while next < candidates.count, picks.count < 3 {
            try Task.checkCancellation()
            if choices.kind == .show, kept[candidates[next].item.ref] == nil {
                let refs = candidates[next..<min(next + 4, candidates.count)].map(\.item.ref)
                    .filter { kept[$0] == nil }
                let load = episodes
                let answers = try await withThrowingTaskGroup(of: (MediaItemRef, MediaItem?).self) { group in
                    for ref in refs {
                        group.addTask {
                            let listed = try await load(ref)
                            try Task.checkCancellation()
                            return (ref, RemediaDecisionFunnel.firstEpisode(in: listed))
                        }
                    }
                    var answers: [(MediaItemRef, MediaItem?)] = []
                    for try await answer in group { answers.append(answer) }
                    return answers
                }
                try Task.checkCancellation()
                guard asked == generation else { throw CancellationError() }
                for (ref, item) in answers { kept[ref] = item.map(Episode.first) ?? Episode.none }
            }
            let title = candidates[next]
            let playable: MediaItem?
            if choices.kind == .movie {
                playable = title.item
            } else if let cached = kept[title.item.ref], case .first(let episode) = cached {
                playable = episode
            } else {
                playable = nil
            }
            if let playable, RemediaDecisionFunnel.fits(playable, choices) {
                picks.append(.init(title: title, playable: playable,
                                   landing: choices.deadline.flatMap { RemediaDecisionFunnel.landing(of: playable, for: $0) }))
            }
            next += 1
        }
        try Task.checkCancellation()
        guard asked == generation else { throw CancellationError() }
        cursor = next
        return Batch(picks: picks, hasMore: cursor < candidates.count)
    }

    /// A large library must not block remote navigation while its matches are ranked.
    @concurrent
    private static func rank(_ titles: [RemediaNetworkTitle], choices: RemediaDecisionFunnel.Choices,
                             seed: UInt64) async -> [RemediaNetworkTitle] {
        RemediaDecisionFunnel.candidates(titles, for: choices, seed: seed)
    }
}
