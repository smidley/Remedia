// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLibraryCollections.swift
//  Remedia
//
//  A library's collections as a page of their own, reached from a row under a movie library's
//  row in the sidebar. The page is the app's library page, handed a library that stands for
//  the collections of a real one, as a network's page is handed one that stands for a network.
//  These are the page's rules and what answers it. The row is `RemediaCollectionsRow`, in the
//  Apple TV app.
//

import Foundation

nonisolated enum RemediaLibraryCollections {
    /// What the provider id of such a library ends in. The rest is its server's own id.
    static let providerSuffix = "#collections"

    /// The kinds of library that get the row: movie libraries.
    static let kinds: Set<MediaLibrary.LibraryKind> = [.movies]

    /// The library that stands for `library`'s collections. Its id is the real library's, so the
    /// page's key is "<server>#collections/<library>". Mixed: a collection can hold films and series.
    static func library(of library: MediaLibrary) -> MediaLibrary {
        MediaLibrary(id: library.id, providerID: library.providerID + providerSuffix,
                     title: String(localized: "Collections"), kind: .mixed)
    }

    static func isCollections(_ library: MediaLibrary?) -> Bool {
        library?.providerID.hasSuffix(providerSuffix) == true
    }

    /// What a library's list is kept under for a visit. The Apple TV app's `settingsKey` reads the same.
    static func key(of library: MediaLibrary) -> String { "\(library.providerID)/\(library.id)" }

    /// Answers the library page for a library that stands for a real one's collections.
    /// `MediaProviderRegistry` asks it for an id it does not hold. nil for any other id, and for
    /// a server that is not a Jellyfin one signed in.
    @MainActor static func provider(_ id: String) -> (any MediaProvider)? {
        guard id.hasSuffix(providerSuffix),
              let server = MediaProviderRegistry.shared.provider(for: String(id.dropLast(providerSuffix.count))) as? JellyfinProvider
        else { return nil }
        return RemediaCollectionsProvider(server: server)
    }

    // MARK: - The list

    /// By name, from A to Z: the page has no button to choose another order with.
    static let sorts: [LibrarySortOption] = [.titleAsc]

    // The order and the letters are a network's page's own rules, which go by a title's name.
    private static func titles(_ collections: [MediaItem]) -> [RemediaNetworkTitle] {
        collections.map { RemediaNetworkTitle(item: $0, studios: [], added: nil, rating: nil) }
    }

    static func listed(_ collections: [MediaItem]) -> [MediaItem] {
        RemediaNetworkPage.listed(titles(collections), by: .titleAsc)
    }

    static func letters(of collections: [MediaItem]) -> [LibraryFirstCharacter] {
        RemediaNetworkPage.letters(of: titles(collections))
    }
}

extension JellyfinProvider {
    /// Whether a library has a collection: a count, with no titles.
    func remediaHasCollections(in library: MediaLibrary) async throws -> Bool {
        let result: JFQueryResult = try await client.get("Items", [
            URLQueryItem(name: "parentId", value: library.id),
            URLQueryItem(name: "recursive", value: "true"),
            URLQueryItem(name: "includeItemTypes", value: "BoxSet"),
            URLQueryItem(name: "limit", value: "0")
        ])
        return (result.totalRecordCount ?? 0) > 0
    }
}

/// A library's collections as its server last listed them, kept for one visit of the page: the
/// page asks for its list a part at a time and for its letters, and all of it is one answer.
@MainActor
final class RemediaCollectionsLists {
    static let shared = RemediaCollectionsLists()

    private var kept: [String: [MediaItem]] = [:]
    private var asking: [String: Task<[MediaItem], Error>] = [:]

    /// A page opened, or back on screen, asks its server again.
    func forget(_ key: String) { kept[key] = nil }

    /// A switch of profile: every list kept was the user's before, and so is one on its way.
    func forgetAll() {
        kept = [:]
        asking = [:]
    }

    /// The list under `key`. Whoever asks while it is on its way waits for that one.
    func list(_ key: String, fetch: @escaping @Sendable () async throws -> [MediaItem]) async throws -> [MediaItem] {
        if let kept = kept[key] { return kept }
        if let asking = asking[key] { return try await asking.value }
        let task = Task { try await fetch() }
        asking[key] = task
        defer { if asking[key] == task { asking[key] = nil } }
        let list = try await task.value
        // A list nobody is waiting on any more was asked for before a switch of profile.
        if asking[key] == task { kept[key] = list }
        return list
    }
}

/// What answers the library page for a library that stands for a real library's collections: a
/// list of them, with letters, and no rows. A collection is the server's own item, so its page,
/// its titles and their play are asked of the server itself and never come through here.
struct RemediaCollectionsProvider: MediaProvider {
    let server: JellyfinProvider

    nonisolated var id: String { server.id + RemediaLibraryCollections.providerSuffix }
    nonisolated var kind: MediaProviderKind { server.kind }
    nonisolated var displayName: String { server.displayName }
    var connectionState: ConnectionState { server.connectionState }

    // MARK: - The collections' library

    /// The collections of the real library behind `library`, as the server lists them.
    private func collections(of library: MediaLibrary) async throws -> [MediaItem] {
        let server = server
        let real = MediaLibrary(id: library.id, providerID: server.id, title: library.title, kind: .movies)
        return try await RemediaCollectionsLists.shared.list(RemediaLibraryCollections.key(of: library)) { try await server.collections(in: real) }
    }

    /// No rows, and so no top picture. The page asks for its rows each time it reads its library,
    /// so this is where the list is let go. It asks for them last, after its list and letters:
    /// a reading other than the page's first is given the list the one before it fetched.
    // ponytail: one reading behind. Nothing on a collection's poster changes with what is watched;
    // let the list go when `.watchStateChanged` is posted, as a network's titles are, if that matters.
    func hubs(in library: MediaLibrary) async throws -> [MediaHub] {
        await RemediaCollectionsLists.shared.forget(RemediaLibraryCollections.key(of: library))
        return []
    }

    func items(in library: MediaLibrary, sort: SortOption, page: Page) async throws -> PagedResult<MediaItem> {
        let list = RemediaLibraryCollections.listed(try await collections(of: library))
        let items = Array(list.dropFirst(page.offset).prefix(page.limit))
        let next = page.offset + items.count
        return PagedResult(items: items, total: list.count,
                           nextPage: next < list.count ? Page(offset: next, limit: page.limit) : nil)
    }

    func letterCounts(in library: MediaLibrary) async throws -> [LibraryFirstCharacter] {
        RemediaLibraryCollections.letters(of: try await collections(of: library))
    }

    func sortOptions(for kind: MediaLibrary.LibraryKind) -> [LibrarySortOption] { RemediaLibraryCollections.sorts }

    // MARK: - The server's own

    // A collection carries the server's id, so nothing asks these of the collections' library.
    // They are here because a provider has to have them, and they say what the server says.

    func libraries() async throws -> [MediaLibrary] { try await server.libraries() }
    func children(of itemRef: MediaItemRef) async throws -> [MediaItem] { try await server.children(of: itemRef) }
    func search(_ query: String) async throws -> [MediaItem] { try await server.search(query) }
    func related(for ref: MediaItemRef, kind: MediaKind) async throws -> RelatedContent { try await server.related(for: ref, kind: kind) }
    func allEpisodes(of showRef: MediaItemRef) async throws -> [MediaItem] { try await server.allEpisodes(of: showRef) }
    func fullDetail(for itemRef: MediaItemRef) async throws -> MediaItemDetail { try await server.fullDetail(for: itemRef) }
    func continueWatching(limit: Int) async throws -> [MediaItem] { try await server.continueWatching(limit: limit) }
    func recentlyAdded(limit: Int) async throws -> [MediaItem] { try await server.recentlyAdded(limit: limit) }
    func resolveStream(for itemRef: MediaItemRef, sourceID: String?, maxBitrate: Int?) async throws -> StreamInfo {
        try await server.resolveStream(for: itemRef, sourceID: sourceID, maxBitrate: maxBitrate)
    }
    func progressReporter(for itemRef: MediaItemRef, sourceID: String?, playSessionID: String?) -> any ProgressReporter {
        server.progressReporter(for: itemRef, sourceID: sourceID, playSessionID: playSessionID)
    }
    func setSelectedAudioTrack(_ trackID: String, source sourceID: String, of itemRef: MediaItemRef) async throws {
        try await server.setSelectedAudioTrack(trackID, source: sourceID, of: itemRef)
    }
    func setSelectedSubtitleTrack(_ trackID: String?, source sourceID: String, of itemRef: MediaItemRef) async throws {
        try await server.setSelectedSubtitleTrack(trackID, source: sourceID, of: itemRef)
    }
    func markPlayed(_ itemRef: MediaItemRef) async throws { try await server.markPlayed(itemRef) }
    func markUnplayed(_ itemRef: MediaItemRef) async throws { try await server.markUnplayed(itemRef) }
    func updateProgress(_ itemRef: MediaItemRef, position: TimeInterval) async throws {
        try await server.updateProgress(itemRef, position: position)
    }
}
