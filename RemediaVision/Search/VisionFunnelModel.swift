// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// Find Something to Watch: three questions, then up to three titles that can be played now. A
/// question that comes back shows the answer it was given; the same answer again keeps the answers
/// after it, another one forgets them (a show's 30 minutes are no answer for a film).
@MainActor
final class VisionFunnelModel: ObservableObject {
    enum Step { case kind, time, mood, results }

    @Published private(set) var step = Step.kind
    @Published private(set) var choices = RemediaDecisionFunnel.Choices()
    @Published private(set) var picks: [RemediaDecisionFunnel.Pick] = []
    @Published private(set) var hasMore = false
    @Published private(set) var isLoading = false
    @Published private(set) var failed = false

    /// How many of the three questions, from the first, have an answer that still stands.
    private var answered = 0
    private let seed = UInt64.random(in: .min ... .max)
    private let load: () async throws -> [RemediaNetworkTitle]
    private let episodes: RemediaFunnelSearch.EpisodeLoader
    private var titles: [RemediaNetworkTitle]?
    private var search: RemediaFunnelSearch?
    private var task: Task<Void, Never>?

    init(load: @escaping () async throws -> [RemediaNetworkTitle], episodes: @escaping RemediaFunnelSearch.EpisodeLoader) {
        self.load = load
        self.episodes = episodes
    }

    func isChosen(kind: RemediaDecisionFunnel.Kind) -> Bool { answered > 0 && choices.kind == kind }
    /// No minutes is an answer too: any length.
    func isChosen(minutes: Int?) -> Bool { answered > 1 && choices.minutes == minutes }
    func isChosen(mood: RemediaDecisionFunnel.Mood) -> Bool { answered > 2 && choices.mood == mood }

    func chooseKind(_ kind: RemediaDecisionFunnel.Kind) {
        if answered < 1 || choices.kind != kind {
            choices = .init(kind: kind)
            answered = 1
        }
        step = .time
    }

    func chooseTime(_ minutes: Int?) {
        if answered < 2 || choices.minutes != minutes {
            choices.minutes = minutes
            answered = 2
        }
        step = .mood
    }

    func chooseMood(_ mood: RemediaDecisionFunnel.Mood) {
        choices.mood = mood
        answered = 3
        picks = []
        search = nil
        findPicks()
    }

    /// One question back; from the first there is nowhere to go.
    func goBack() {
        task?.cancel()
        isLoading = false
        switch step {
        case .kind: break
        case .time: step = .kind
        case .mood: step = .time
        case .results: step = .mood
        }
    }

    func changeChoices() {
        task?.cancel()
        isLoading = false
        search = nil
        picks = []
        step = .kind
    }

    /// Watch marks may have changed: the next search reads the library again.
    func stale() {
        search = nil
        titles = nil
    }

    func findPicks() {
        guard !isLoading else { return }
        step = .results
        isLoading = true
        failed = false
        task = Task { [weak self] in
            guard let self else { return }
            do {
                if search == nil {
                    let loaded: [RemediaNetworkTitle]
                    if let titles { loaded = titles } else { loaded = try await load() }
                    try Task.checkCancellation()
                    titles = loaded
                    search = RemediaFunnelSearch(titles: loaded, choices: choices, seed: seed, episodes: episodes)
                }
                guard let batch = try await search?.next() else { return }
                try Task.checkCancellation()
                picks = batch.picks
                hasMore = batch.hasMore
                isLoading = false
            } catch {
                guard !Task.isCancelled else { return }
                isLoading = false
                failed = true
                if search == nil { titles = nil }
            }
        }
    }

    /// "1h 30m" and, for an episode, "S1, E2".
    static func reason(for pick: RemediaDecisionFunnel.Pick) -> String {
        var parts: [String] = []
        if let runtime = pick.playable.runtime, runtime.isFinite, runtime > 0 {
            let formatter = DateComponentsFormatter()
            formatter.allowedUnits = [.hour, .minute]
            formatter.unitsStyle = .short
            if let time = formatter.string(from: runtime) { parts.append(time) }
        }
        if pick.playable.kind == .episode, let code = pick.playable.episodeCode { parts.append(code) }
        if let year = pick.title.item.year { parts.append(String(year)) }
        return parts.joined(separator: " · ")
    }
}
