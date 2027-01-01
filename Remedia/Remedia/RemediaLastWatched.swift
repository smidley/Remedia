// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// When a title was last watched, as its page says it.
enum RemediaLastWatched {
    /// A film or an episode that is watched or part way through. One marked unwatched again keeps its date on
    /// the server, which is not said.
    static func date(of item: MediaItem) -> Date? {
        item.userState.isPlayed || item.userState.viewOffset > 0 ? item.userState.lastViewedAt : nil
    }

    /// A show or a season has no date of its own on a server: its newest watched episode's.
    @MainActor
    static func ofEpisodes(_ item: MediaItem) async -> Date? {
        let server = MediaProviderRegistry.shared.provider(for: item.ref.providerID) as? JellyfinProvider
        return await server?.remediaLastWatch(ofShow: item.ref.itemID)
    }

    static func line(_ date: Date) -> String {
        String(localized: "Last watched \(date.formatted(date: .abbreviated, time: .omitted))")
    }
}
