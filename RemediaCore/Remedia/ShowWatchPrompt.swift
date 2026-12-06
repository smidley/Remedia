// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// What the show page's Watched prompt says: the watched count, and only the
/// choices that would change an episode. Without counts it offers both.
struct ShowWatchPrompt: Equatable {
    struct Choice: Equatable {
        let title: String
        let markWatched: Bool
    }

    static let markWatched = Choice(title: String(localized: "Mark All Watched"), markWatched: true)
    static let markUnwatched = Choice(title: String(localized: "Mark All Unwatched"), markWatched: false)

    let message: String?
    let choices: [Choice]

    init(progress: ChildProgress?) {
        guard let progress, progress.total > 0, progress.unplayedOnly != true else {
            message = nil
            choices = [Self.markWatched, Self.markUnwatched]
            return
        }
        let total = progress.total
        let played = min(max(progress.played, 0), total)
        message = String(localized: "\(played) of \(total) episodes watched.")
        choices = (played < total ? [Self.markWatched] : []) + (played > 0 ? [Self.markUnwatched] : [])
    }
}
