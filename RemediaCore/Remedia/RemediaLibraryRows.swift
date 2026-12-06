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
//  Three switches of Settings, Appearance say more: a movie library's page and a show
//  library's each list their own Continue Watching row only when switched on, and a movie
//  library's page lists its Collections row unless switched off. Poster View lists a show
//  library's shows as posters, where they are wide cards.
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

/// What a movie library's page and a show library's page list, each switch the Apple TV's own
/// (not carried by iCloud). A key never set reads as the app comes.
nonisolated enum RemediaLibrarySwitch: String, CaseIterable, Sendable {
    case moviesContinueWatching = "remediaMoviesContinueWatching"
    case showsContinueWatching = "remediaShowsContinueWatching"
    case moviesCollectionsRow = "remediaMoviesCollectionsRow"
    case showsPosters = "remediaShowsPosters"

    var key: String { rawValue }
    /// Only the Collections row is on as the app comes.
    var asTheAppComes: Bool { self == .moviesCollectionsRow }
    func isOn(defaults: UserDefaults = .standard) -> Bool { defaults.object(forKey: key) as? Bool ?? asTheAppComes }
    func set(_ on: Bool, defaults: UserDefaults = .standard) { defaults.set(on, forKey: key) }
}

extension RemediaLibraryRows {
    /// A movie library's page and a show library's list their own Continue Watching row only with
    /// their switch on. Any other page (a mixed library, a network's) lists it as before.
    static func listsContinueWatching(in library: MediaLibrary, defaults: UserDefaults = .standard) -> Bool {
        switch library.kind {
        case .movies: RemediaLibrarySwitch.moviesContinueWatching.isOn(defaults: defaults)
        case .shows: RemediaLibrarySwitch.showsContinueWatching.isOn(defaults: defaults)
        default: true
        }
    }

    /// A movie library's page lists its Collections row unless switched off. Its Collections view
    /// is the list and stays either way.
    static func listsCollectionsRow(in library: MediaLibrary, defaults: UserDefaults = .standard) -> Bool {
        library.kind != .movies || RemediaLibrarySwitch.moviesCollectionsRow.isOn(defaults: defaults)
    }
}

nonisolated extension RemediaLibraryRows {
    /// A "recent" library row: Recently Added, Recently Released, Newest Releases. Gated by the Recent
    /// Rows setting. Titles are translated, so identifiers decide; titles only catch a row whose
    /// identifier is unknown.
    static func isRecent(identifier: String?, title: String) -> Bool {
        let id = (identifier ?? "").lowercased()
        let title = title.lowercased()
        return id.contains("recentlyadded") || title.contains("recently added")
            || id.contains("recentlyreleased") || id.contains("recentlyaired") || title.contains("recently released")
            || id.contains("newestreleases") || title.contains("newest releases")
    }

    /// Where the Collections row goes among a library's rows: right after the LAST Continue Watching
    /// or recent row, else first. Keyed on the last essential row so a genre or promoted-collection
    /// row an admin moved above them cannot pull Collections up with it.
    static func collectionsRowIndex(rows: [(isContinueWatching: Bool, isRecent: Bool)]) -> Int {
        rows.lastIndex { $0.isContinueWatching || $0.isRecent }.map { $0 + 1 } ?? 0
    }
}
