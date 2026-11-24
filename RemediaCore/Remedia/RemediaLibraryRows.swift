// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLibraryRows.swift
//  Remedia
//
//  The rows of a library's page as Remedia lists them: no Recently Added row on a movie
//  library's page or a show library's, whose hero shows those titles already. On a Jellyfin
//  library the hero is made of the Recently Added row: the first ten of its titles that have a
//  backdrop. Before, the row was listed under that hero as well.
//
//  A network's page follows the rule, as the movie and show pages do. Its top picture is the
//  network's newest titles, the first ten that have a wide picture, and its row was the newest
//  twenty.
//

import Foundation

nonisolated enum RemediaLibraryRows {
    /// The kinds of library whose page leaves its Recently Added row to its hero:
    /// movies and shows. A show library's row holds its newest episodes, and its hero is made
    /// of them the same way.
    static let recentlyAddedInHero: Set<MediaLibrary.LibraryKind> = [.movies, .shows]

    /// Whether a library's page lists its Recently Added row. Not under a hero, which shows the
    /// row's titles. A page with no hero keeps the row: the hero is switched off in Settings, or
    /// none of the newest titles has a backdrop, and the row is then the only place they are.
    /// A library that stands for a network is of the mixed kind and is named apart: a mixed
    /// library of the server's own keeps its row.
    static func listsRecentlyAdded(in library: MediaLibrary, underAHero: Bool) -> Bool {
        !(underAHero && (recentlyAddedInHero.contains(library.kind) || RemediaNetworkPage.isNetwork(library)))
    }
}
