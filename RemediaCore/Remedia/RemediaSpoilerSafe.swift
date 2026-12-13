// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSpoilerSafe.swift
//  Remedia
//
//  Spoiler-safe episodes. With the preference on, an episode nobody has watched shows its season's
//  artwork and its number, and not its still, its title or its plot, until the viewer asks to see it.
//  An episode that is watched is shown as it is, and an episode in progress is held back like one not
//  started: a resume point is not a watch (`WatchProgressPolicy`), though its card keeps what says how far on it is.
//  The preference is each profile's own, as the watch state is.
//

import Foundation

nonisolated enum RemediaSpoilerSafe {
    /// The preference's key. A profile other than the first keeps it under its own (`RemediaProfiles.scoped`).
    /// The Apple TV's own, and not carried by iCloud.
    static let key = "remediaSpoilerSafeEpisodes"

    /// Off as the app comes.
    static func isOn(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: RemediaProfiles.scoped(key))
    }

    static func set(_ on: Bool, defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: RemediaProfiles.scoped(key))
    }

    /// Whether an episode is shown without its still, its title and its plot: only an episode has a plot to give
    /// away, only one never watched is held back, and one the viewer has asked to see (`revealed`, by id) is shown.
    /// Asking to see an episode changes nothing of its watch state.
    static func conceals(_ episode: MediaItem, revealed: Set<String>, isOn: Bool = isOn()) -> Bool {
        isOn && episode.kind == .episode && !episode.isWatched && !revealed.contains(episode.ref.itemID)
    }

    /// The picture in place of the still: the season's, else the show's wide one, else the show's poster.
    /// `wide` is for a place that fills a wide frame (Up Next's card), where a poster would be cut to its middle:
    /// the show's wide picture comes first.
    static func art(of episode: MediaItem, wide: Bool = false) -> URL? {
        wide
            ? episode.grandparentArtwork?.backdrop ?? episode.parentArtwork?.poster ?? episode.grandparentArtwork?.poster
            : episode.parentArtwork?.poster ?? episode.grandparentArtwork?.backdrop ?? episode.grandparentArtwork?.poster
    }
}
