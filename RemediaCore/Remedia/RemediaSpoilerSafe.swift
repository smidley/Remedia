// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSpoilerSafe.swift
//  Remedia
//
//  Spoiler-safe episodes. With the preference on, an episode nobody has watched shows the series' wide
//  picture and its number, and not its still, its title or its plot, until the viewer asks to see it.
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

    /// Whether the rule protects an episode at all: only an episode has a plot to give away, and only one never
    /// watched is held back. Only a protected episode can be revealed, and hidden again.
    static func protects(_ episode: MediaItem, isOn: Bool = isOn()) -> Bool {
        isOn && episode.kind == .episode && !episode.isWatched
    }

    /// Whether an episode is shown without its still, its title and its plot: a protected episode the viewer has not
    /// asked to see (`revealed`, by id). Asking to see an episode changes nothing of its watch state.
    static func conceals(_ episode: MediaItem, revealed: Set<String>, isOn: Bool = isOn()) -> Bool {
        protects(episode, isOn: isOn) && !revealed.contains(episode.ref.itemID)
    }

    /// The picture in place of the still, for every place that holds one back: the series' wide picture (its
    /// backdrop, 16:9 as the show cards are), else the season's own wide or thumbnail picture, else the season's
    /// poster, else the show's poster. Never the episode's own still. A picture that is not 16:9 is fitted on the
    /// card's dark ground by the card.
    static func art(of episode: MediaItem) -> URL? {
        episode.grandparentArtwork?.backdrop
            ?? episode.parentArtwork?.backdrop ?? episode.parentArtwork?.thumbnail
            ?? episode.parentArtwork?.poster
            ?? episode.grandparentArtwork?.poster
    }
}
