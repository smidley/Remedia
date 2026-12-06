// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  HomeFeed.swift
//  Remedia
//
//  Home for the iOS and Mac apps, built from the provider registry for every server: each
//  server's Continue Watching and Recently Added rows, and one libraries list. Continue Watching
//  merges across servers in `ContinueWatchingRow`. tvOS builds its own Home (`ServerDataStore`).
//

import Foundation

nonisolated enum HomeFeed {
    /// Rails stop here; the header's See All pages the rest.
    static let railLimit = 20
    static let continueWatchingLimit = 50
    /// The libraries Home and the Library tab list: iOS has no music or photo browser.
    static let videoKinds: Set<MediaLibrary.LibraryKind> = [.movies, .shows, .mixed]

    /// One server's answer.
    struct ServerRows: Sendable, Equatable {
        var libraries: [MediaLibrary] = []
        /// Its photo libraries, listed only; no rows are fetched for them.
        var photoLibraries: [MediaLibrary] = []
        /// Nil when its fetch failed, so the last answer stands.
        var continueWatching: [MediaItem]?
        /// Rows after Continue Watching, by library id. A library missing here failed.
        var rowsByLibrary: [String: [MediaHub]] = [:]

        /// This answer with the last good one standing wherever a fetch failed.
        func keeping(_ previous: ServerRows?) -> ServerRows {
            guard let previous else { return self }
            var merged = self
            if continueWatching == nil { merged.continueWatching = previous.continueWatching }
            for library in libraries where rowsByLibrary[library.id] == nil {
                merged.rowsByLibrary[library.id] = previous.rowsByLibrary[library.id]
            }
            return merged
        }
    }

    struct Assembled: Sendable, Equatable {
        var libraries: [MediaLibrary]
        var photoLibraries: [MediaLibrary] = []
        /// Each server's Continue Watching items, in server order, for the merge.
        var continueWatching: [[MediaItem]]
        var shelves: [MediaHub]
        /// Servers whose fetch failed, by provider id, with the error's message. A server that failed
        /// but has older rows still has them in the lists above.
        var failures: [String: String] = [:]
    }

    /// `hiddenLibraries` (`SidebarLibraryVisibility` keys) leave their rows off Home, as on tvOS.
    static func assemble(_ servers: [ServerRows], hiddenLibraries: Set<String> = []) -> Assembled {
        Assembled(
            libraries: servers.flatMap(\.libraries),
            photoLibraries: servers.flatMap(\.photoLibraries),
            continueWatching: servers.map { $0.continueWatching ?? [] },
            shelves: servers.flatMap { server in
                server.libraries
                    .filter { !hiddenLibraries.contains(SidebarLibraryVisibility.key(for: $0)) }
                    .flatMap { server.rowsByLibrary[$0.id] ?? [] }
            })
    }

    /// Fetches one server's Home: its Recently Added row per library, as tvOS shows them. Only the
    /// library list can fail the call; a failed Continue Watching or library row is recorded as
    /// missing (see `ServerRows`).
    static func fetch(_ provider: any MediaProvider) async throws -> ServerRows {
        async let continuing = try? await provider.continueWatching(limit: continueWatchingLimit)
        let all = try await provider.libraries()
        let libraries = all.filter { videoKinds.contains($0.kind) }
        var hubs: [String: [MediaHub]] = [:]
        let found = await BoundedFanOut.map(libraries) { library in
            (library.id, try? await provider.recentlyAddedHub(in: library).map { [$0] } ?? [])
        }
        for case let (id, rows?) in found { hubs[id] = rows }
        // Two servers can share a hub id, so a row's id names its server.
        let rows = hubs.mapValues { rows in
            rows.filter { !$0.items.isEmpty }.map {
                MediaHub(id: "\(provider.id)|\($0.id)", providerID: $0.providerID, title: $0.title, style: $0.style,
                         items: $0.items, pagingKey: $0.pagingKey, isPromoted: $0.isPromoted)
            }
        }
        return ServerRows(libraries: libraries, photoLibraries: all.filter { $0.kind == .photos },
                          continueWatching: await continuing, rowsByLibrary: rows)
    }

    /// A library's own page of rows (its Recommended), in the server's order, empty rows dropped.
    static func libraryRows(_ provider: any MediaProvider, _ library: MediaLibrary) async throws -> [MediaHub] {
        try await provider.hubs(in: library).filter { !$0.items.isEmpty }
    }

    /// The merged Continue Watching row: one card per title across servers.
    @MainActor
    static func continueWatchingCards(_ rows: [[MediaItem]], row: ContinueWatchingRow = .shared) -> [ContinueWatchingMerge.Card<MediaItem>] {
        row.cards(rows, identity: { $0.identity ?? [] }, showKey: { $0.showKey }, watched: { $0.userState.lastViewedAt })
    }
}

extension HomeFeed {
    /// One server's Home as a copy kept on the device writes it (`RemediaHomeKeeping`): its
    /// libraries and its rows. `MediaLibrary` and `MediaHub` are not `Codable`: their fields.
    nonisolated struct Kept: Codable, Sendable {
        private var libraries: [RemediaKeptLibrary]
        private var photoLibraries: [RemediaKeptLibrary]
        private var continueWatching: [MediaItem]?
        private var rowsByLibrary: [String: [Hub]]

        init(_ rows: ServerRows) {
            libraries = rows.libraries.map(RemediaKeptLibrary.init)
            photoLibraries = rows.photoLibraries.map(RemediaKeptLibrary.init)
            continueWatching = rows.continueWatching
            rowsByLibrary = rows.rowsByLibrary.mapValues { $0.map(Hub.init) }
        }

        var serverRows: ServerRows {
            ServerRows(libraries: libraries.map(\.library), photoLibraries: photoLibraries.map(\.library),
                       continueWatching: continueWatching, rowsByLibrary: rowsByLibrary.mapValues { $0.map(\.hub) })
        }

        /// How many of Home's rows the copy holds: Continue Watching and each library's rows.
        var rowCount: Int {
            (continueWatching?.isEmpty == false ? 1 : 0) + rowsByLibrary.values.reduce(0) { $0 + $1.count }
        }

        private nonisolated struct Hub: Codable, Sendable {
            let id: String
            let providerID: String
            let title: String
            let style: MediaHub.HubStyle
            let items: [MediaItem]
            let pagingKey: String?
            let isPromoted: Bool

            init(_ hub: MediaHub) {
                id = hub.id
                providerID = hub.providerID
                title = hub.title
                style = hub.style
                items = hub.items
                pagingKey = hub.pagingKey
                isPromoted = hub.isPromoted
            }

            var hub: MediaHub {
                MediaHub(id: id, providerID: providerID, title: title, style: style, items: items,
                         pagingKey: pagingKey, isPromoted: isPromoted)
            }
        }
    }
}

extension MediaHub {
    /// Continue Watching, On Deck and in-progress rows, matched on the identifier, never on the
    /// localized title.
    nonisolated var isContinueWatchingFamily: Bool {
        let id = id.lowercased()
        return id.contains("continue") || id.contains("inprogress") || id.contains("ondeck")
    }
}

/// Loads `HomeFeed` for the providers in play and keeps each server's last good answer. Servers
/// fill in as they answer. A server that fails is reported in `failures` and keeps its last rows;
/// `load` throws only when no server answered.
@MainActor
final class HomeFeedLoader {
    private(set) var servers: [String: HomeFeed.ServerRows] = [:]
    private(set) var failures: [String: String] = [:]
    private(set) var isLoadingSecondary = false
    /// Called with the latest home as each server answers.
    var onChange: ((HomeFeed.Assembled) -> Void)?
    /// Called once the servers have all answered.
    var onSecondaryFinished: (() -> Void)?
    /// Libraries left off Home; set it, then `publish()`.
    var hiddenLibraries: Set<String> = []
    /// Called with a server's answer after each good read of it, the last answer standing wherever
    /// a part of the read failed: what a copy kept on the device keeps (`RemediaHomeKeeping`). It
    /// is handed the provider that did the read: two users of one server share a provider id.
    var onServerRead: ((any MediaProvider, HomeFeed.ServerRows) -> Void)?
    /// Servers whose answer is a copy kept on the device, drawn while the server is read.
    private var drawn: Set<String> = []

    private var serverIDs: [String] = []
    private var generation = 0
    private var task: Task<Void, Never>?

    /// Forgets every answer: a different server or profile.
    func reset() {
        generation += 1
        task?.cancel()
        servers = [:]
        failures = [:]
        drawn = []
        isLoadingSecondary = false
    }

    /// Draws `rows`, a copy kept on the device, as `id`'s answer while the server being read has
    /// not answered. False when it has: the copy is not drawn over the server's rows.
    @discardableResult func draw(_ rows: HomeFeed.ServerRows, for id: String) -> Bool {
        guard servers[id] == nil, serverIDs.contains(id) else { return false }
        servers[id] = rows
        drawn.insert(id)
        publish()
        return true
    }

    /// Takes a drawn copy down again, while the server's read has not replaced it.
    func undraw(_ id: String) {
        guard drawn.remove(id) != nil else { return }
        servers[id] = nil
        publish()
    }

    /// Awaits the servers, for tests and callers that need them all.
    func finishSecondary() async {
        await task?.value
    }

    func load(_ providers: [any MediaProvider]) async throws {
        task?.cancel()
        generation += 1
        let current = generation
        serverIDs = providers.map(\.id)
        let present = Set(serverIDs)
        let gone = servers.keys.contains { !present.contains($0) } || failures.keys.contains { !present.contains($0) }
        servers = servers.filter { present.contains($0.key) }
        failures = failures.filter { present.contains($0.key) }
        drawn = drawn.filter { present.contains($0) }
        isLoadingSecondary = !providers.isEmpty
        if gone { publish() }

        let readers = Dictionary(providers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let task = Task { [weak self] in
            await withTaskGroup(of: (String, Result<HomeFeed.ServerRows, Error>).self) { group in
                for provider in providers {
                    group.addTask {
                        do { return (provider.id, .success(try await HomeFeed.fetch(provider))) } catch {
                            return (provider.id, .failure(error))
                        }
                    }
                }
                for await (id, result) in group {
                    guard let self, self.generation == current else { return group.cancelAll() }
                    if self.record(result, for: id), let reader = readers[id], let read = self.servers[id] {
                        self.onServerRead?(reader, read)
                    }
                    self.publish()
                }
            }
            guard let self, self.generation == current else { return }
            self.isLoadingSecondary = false
            self.onSecondaryFinished?()
        }
        self.task = task
        await task.value
        if servers.isEmpty, let message = failures.values.first { throw HomeFeedError(message: message) }
    }

    /// True when the read was good.
    @discardableResult
    private func record(_ result: Result<HomeFeed.ServerRows, Error>, for id: String) -> Bool {
        switch result {
        case .success(let rows):
            let read = rows.keeping(servers[id])
            servers[id] = read
            drawn.remove(id)
            failures[id] = nil
            return true
        case .failure(let error):
            failures[id] = error.localizedDescription
            return false
        }
    }

    /// Publishes everything known.
    func publish() {
        var home = HomeFeed.assemble(serverIDs.compactMap { servers[$0] }, hiddenLibraries: hiddenLibraries)
        home.failures = failures
        onChange?(home)
    }
}

/// A failure known only by its message, thrown when no server answered.
struct HomeFeedError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
