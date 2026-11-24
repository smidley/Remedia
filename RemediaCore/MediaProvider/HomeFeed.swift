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

    private var serverIDs: [String] = []
    private var generation = 0
    private var task: Task<Void, Never>?

    /// Forgets every answer: a different server or profile.
    func reset() {
        generation += 1
        task?.cancel()
        servers = [:]
        failures = [:]
        isLoadingSecondary = false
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
        isLoadingSecondary = !providers.isEmpty
        if gone { publish() }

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
                    self.record(result, for: id)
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

    private func record(_ result: Result<HomeFeed.ServerRows, Error>, for id: String) {
        switch result {
        case .success(let rows):
            servers[id] = rows.keeping(servers[id])
            failures[id] = nil
        case .failure(let error):
            failures[id] = error.localizedDescription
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
