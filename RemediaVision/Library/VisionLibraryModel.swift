// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// What a library's page shows, decided in one place so a test reads it without a view.
@MainActor
enum VisionLibraryModel {
    /// Where the Apple TV keeps each library's chosen sort: one list of a library's settings key and
    /// its sort (`LibrarySettingsManager.librarySortOptions`), which iCloud carries.
    static let sortsKey = "librarySortOptions"

    private static func chosenSorts(_ defaults: UserDefaults) -> [String: LibrarySortOption] {
        defaults.data(forKey: sortsKey).flatMap { try? JSONDecoder().decode([String: LibrarySortOption].self, from: $0) } ?? [:]
    }

    /// The sort the user chose for this library, on this device or on an Apple TV, if any.
    static func chosenSort(for library: MediaLibrary, defaults: UserDefaults = .standard) -> LibrarySortOption? {
        chosenSorts(defaults)[library.settingsKey]
    }

    /// A library opens from A to Z unless a sort was chosen for it.
    static func sort(for library: MediaLibrary, defaults: UserDefaults = .standard) -> LibrarySortOption {
        RemediaLibrarySort.opening(chosen: chosenSort(for: library, defaults: defaults))
    }

    /// Remembers `sort` for this library, beside every other library's.
    static func setSort(_ sort: LibrarySortOption, for library: MediaLibrary, defaults: UserDefaults = .standard) {
        var sorts = chosenSorts(defaults)
        guard sorts[library.settingsKey] != sort else { return }
        sorts[library.settingsKey] = sort
        if let data = try? JSONEncoder().encode(sorts) { defaults.set(data, forKey: sortsKey) }
    }

    /// The Sort menu: every sort the library's server offers, as the Apple TV's menu lists them.
    static func sorts(for library: MediaLibrary, provider: (any MediaProvider)?) -> [LibrarySortOption] {
        provider?.sortOptions(for: library.kind) ?? LibrarySortOption.expressible(for: library.kind)
    }

    /// Whether the letters jump: a list of titles by title, either way, with no filter.
    static func jumpsByLetter(sort: LibrarySortOption, filtered: Bool, collectionsView: Bool,
                              letters: [LibraryFirstCharacter]) -> Bool {
        (sort == .titleAsc || sort == .titleDesc) && !filtered && !collectionsView && letters.filter { $0.size > 0 }.count > 1
    }

    /// The top picture: the titles of every row but Continue Watching that have a wide picture, ten
    /// at most (the Apple TV's `HomeViewController.heroItems(from:)`). Made of every row, so a row the
    /// page leaves out still gives its titles to the picture.
    static func hero(_ hubs: [MediaHub]) -> [MediaItem] {
        Array(hubs.filter { !VisionLibraryRow.isContinueWatching(id: $0.id) }
            .flatMap(\.items)
            .filter { $0.isMusic != true && ($0.grandparentArtwork?.backdrop ?? $0.artwork.backdrop) != nil }
            .prefix(10))
    }

    /// The library's own rows as the page lists them. With Recent Rows off no recent row is listed; a
    /// movie or show library lists no Recently Added row under a top picture made of those titles.
    /// Its Continue Watching row is off unless the library's switch is on, and lists the fifteen
    /// watched last, a show once.
    static func rows(_ hubs: [MediaHub], in library: MediaLibrary, underAHero: Bool = false,
                     defaults: UserDefaults = .standard) -> [MediaHub] {
        let recentRows = defaults.object(forKey: "showLibraryRecentRows") as? Bool ?? true
        return hubs.compactMap { hub in
            guard !hub.items.isEmpty else { return nil }
            if VisionLibraryRow.isContinueWatching(id: hub.id) {
                guard RemediaLibraryRows.listsContinueWatching(in: library, defaults: defaults) else { return nil }
                let items = RemediaContinueWatching.listed(hub.items, limit: RemediaContinueWatching.libraryLimit)
                return items.isEmpty ? nil : MediaHub(id: hub.id, providerID: hub.providerID, title: hub.title, style: hub.style,
                                                      items: items, pagingKey: hub.pagingKey, isPromoted: hub.isPromoted)
            }
            if RemediaLibraryRows.isRecent(identifier: hub.id, title: hub.title),
               !recentRows || !RemediaLibraryRows.listsRecentlyAdded(in: library, underAHero: underAHero) { return nil }
            return hub
        }
    }

    /// The rows with the Collections row among them: after the last Continue Watching or recent row,
    /// else first. Not while the list itself is the collections.
    static func sections(rows: [MediaHub], collections: [MediaItem], collectionsView: Bool) -> [VisionLibraryRow] {
        var sections = rows.map(VisionLibraryRow.hub)
        guard !collections.isEmpty, !collectionsView else { return sections }
        let kinds = rows.map { (isContinueWatching: VisionLibraryRow.isContinueWatching(id: $0.id),
                                isRecent: RemediaLibraryRows.isRecent(identifier: $0.id, title: $0.title)) }
        sections.insert(.collections(collections), at: RemediaLibraryRows.collectionsRowIndex(rows: kinds))
        return sections
    }

    /// Posters, or landscape cards for a show library's shows unless Poster View is on.
    static func tile(in library: MediaLibrary, collections: Bool = false, defaults: UserDefaults = .standard) -> RemediaLibraryList.Tile {
        RemediaLibraryList.tile(in: library.kind, collections: collections,
                                posters: RemediaLibrarySwitch.showsPosters.isOn(defaults: defaults))
    }

    /// The library's Collections row: all its collections in the server's order, as the Apple TV lists
    /// them; empty when a movie library's switch is off.
    static func collectionsRow(_ collections: [MediaItem], in library: MediaLibrary, defaults: UserDefaults = .standard) -> [MediaItem] {
        RemediaLibraryRows.listsCollectionsRow(in: library, defaults: defaults) ? collections : []
    }

    /// The Letter menu's letters, in the order the list runs: Z to A for a list sorted Z to A, as the
    /// Apple TV's strip has them, each with the slot it jumps to.
    static func letterEntries(_ letters: [LibraryFirstCharacter], descending: Bool) -> [LibraryAlphabetIndex.Entry] {
        LibraryAlphabetIndex(characters: letters, descending: descending).entries
    }

    /// The grid slot a letter jumps to, by the library's letter counts, for a title-sorted list.
    static func offset(of letter: String, in counts: [LibraryFirstCharacter], descending: Bool = false) -> Int? {
        LibraryAlphabetIndex(characters: counts, descending: descending).entries.first { $0.title == letter }?.offset
    }
}

/// One of a library page's rows: a row of the server's, or the library's Collections row.
enum VisionLibraryRow: Identifiable {
    case hub(MediaHub)
    case collections([MediaItem])

    static let collectionsID = "library.collections"

    var id: String {
        switch self {
        case .hub(let hub): hub.id
        case .collections: Self.collectionsID
        }
    }

    /// A Continue Watching row, which is drawn with Continue Watching cards: a library's own
    /// ("<library>.continueWatching") and a network's ("<network>.continueWatching"), as the Apple TV
    /// reads a row's id (`ServerDataStore.row`).
    static func isContinueWatching(id: String) -> Bool { id.hasSuffix(".continueWatching") }
}
