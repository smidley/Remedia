// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// What a library's page shows, decided in one place so a test reads it without a view.
@MainActor
enum VisionLibraryModel {
    static func sortKey(_ library: MediaLibrary) -> String { "visionLibrarySort.\(library.settingKey)" }

    /// The sort the user chose for this library, if any.
    static func chosenSort(for library: MediaLibrary, defaults: UserDefaults = .standard) -> LibrarySortOption? {
        defaults.string(forKey: sortKey(library)).flatMap(LibrarySortOption.init(rawValue:))
    }

    /// A library opens from A to Z unless a sort was chosen for it.
    static func sort(for library: MediaLibrary, defaults: UserDefaults = .standard) -> LibrarySortOption {
        RemediaLibrarySort.opening(chosen: chosenSort(for: library, defaults: defaults))
    }

    /// The library's own rows as the page lists them. Its Continue Watching row is off unless the
    /// library's switch is on, and lists the fifteen watched last, a show once. Recently Added
    /// stays: this page has no top picture made of it.
    static func rows(_ hubs: [MediaHub], in library: MediaLibrary, defaults: UserDefaults = .standard) -> [MediaHub] {
        hubs.compactMap { hub in
            guard !hub.items.isEmpty else { return nil }
            if hub.isContinueWatchingFamily {
                guard RemediaLibraryRows.listsContinueWatching(in: library, defaults: defaults) else { return nil }
                let items = RemediaContinueWatching.listed(hub.items, limit: RemediaContinueWatching.libraryLimit)
                return items.isEmpty ? nil : MediaHub(id: hub.id, providerID: hub.providerID, title: hub.title, style: hub.style,
                                                      items: items, pagingKey: hub.pagingKey, isPromoted: hub.isPromoted)
            }
            if hub.id.lowercased().contains("recentlyadded"),
               !RemediaLibraryRows.listsRecentlyAdded(in: library, underAHero: false) { return nil }
            return hub
        }
    }

    /// Posters, or landscape cards for a show library's shows unless Poster View is on.
    static func tile(in library: MediaLibrary, collections: Bool = false, defaults: UserDefaults = .standard) -> RemediaLibraryList.Tile {
        RemediaLibraryList.tile(in: library.kind, collections: collections,
                                posters: RemediaLibrarySwitch.showsPosters.isOn(defaults: defaults))
    }

    /// A movie library's Collections row: its first twenty collections from A to Z; empty when the
    /// switch is off.
    static func collectionsRow(_ collections: [MediaItem], in library: MediaLibrary, defaults: UserDefaults = .standard) -> [MediaItem] {
        guard RemediaLibraryRows.listsCollectionsRow(in: library, defaults: defaults) else { return [] }
        return Array(RemediaLibraryCollections.listed(collections).prefix(HomeFeed.railLimit))
    }

    /// The grid slot a letter jumps to, by the library's letter counts, for a title-sorted list.
    static func offset(of letter: String, in counts: [LibraryFirstCharacter], descending: Bool = false) -> Int? {
        LibraryAlphabetIndex(characters: counts, descending: descending).entries.first { $0.title == letter }?.offset
    }
}

/// A network page's list: the library's titles from that network, from A to Z unless another sort is picked.
@MainActor
enum VisionNetworkModel {
    static func titles(of network: RemediaNetwork, among listing: [RemediaNetworkTitle],
                       sort: SortOption = .titleAsc) -> (items: [MediaItem], letters: [LibraryFirstCharacter]) {
        let own = RemediaNetworks.titles(of: network, among: RemediaNetworks.unique(listing))
        return (RemediaNetworkPage.listed(own, by: sort), RemediaNetworkPage.letters(of: own))
    }
}
