// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLibraryList.swift
//  Remedia
//
//  How a library's list shows its titles: a show library lists its shows as landscape cards.
//  Before, every library was listed as posters, six across.
//

import Foundation

nonisolated enum RemediaLibraryList {
    /// What a list shows a title as: its poster, or a landscape card.
    enum Tile: Equatable, Sendable { case poster, card }

    /// How many cards fit across the Apple TV's screen: Continue Watching's number, so the list's
    /// columns stand under that row's.
    static let cardsAcross = RemediaContinueWatching.across

    /// The tile of a library's list. A show library's shows are cards. Its Collections view
    /// (`collections`) lists collections, which have a poster and often no wide picture: they
    /// stay posters, and so does every other kind of library.
    static func tile(in kind: MediaLibrary.LibraryKind, collections: Bool) -> Tile {
        kind == .shows && !collections ? .card : .poster
    }

    /// What a show's card says of watching it, which is what its poster said: how many episodes
    /// are left, or that none is. Nothing for a show whose episodes the server did not count.
    enum Watching: Equatable, Sendable { case unwatched(Int), watched, nothing }

    static func watching(_ show: MediaItem) -> Watching {
        if let episodes = show.childProgress, episodes.total > 0 {
            return episodes.played < episodes.total ? .unwatched(episodes.total - episodes.played) : .watched
        }
        return show.userState.isPlayed ? .watched : .nothing
    }
}
