// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  ServerDataStore.swift
//  Remedia
//
//  What the browse surfaces show from each signed-in server: its libraries (sidebar,
//  Settings) and its Home rows. Rows are never merged across servers; each server's sit
//  together, in `sources` order.
//

import Combine
import Foundation

@MainActor
final class ServerDataStore: ObservableObject {
    static let shared = ServerDataStore()

    /// One signed-in server.
    struct Source: Equatable {
        let providerID: String
        let name: String
    }

    /// The servers shown, in the order the provider registry lists them.
    @Published private(set) var sources: [Source] = []
    /// Every browsable library, server by server in server order. The sidebar
    /// and Home use `visibleLibraries`; Settings > Sidebar Libraries lists these.
    @Published private(set) var libraries: [MediaLibrary] = []
    /// Every row, hidden ones included: Settings > Home Rows lists them so a
    /// hidden row can be switched back on. Per server: Continue Watching first,
    /// then one Recently Added row per library in server order.
    @Published private(set) var homeRows: CachedHomeRail = []
    @Published private(set) var isLoading = false
    /// Each library's titles on TMDB's trending lists, in trending order, by
    /// `settingsKey`. Home's hero reads them through `visibleTrending`.
    @Published private(set) var trending: [String: [MediaItem]] = [:]

    /// Video, photo and music libraries.
    static let browsableKinds: Set<MediaLibrary.LibraryKind> = [.movies, .shows, .mixed, .photos, .music]

    /// Video libraries: trending titles for the hero. Photo tiles would open the video detail.
    static let homeRowKinds: Set<MediaLibrary.LibraryKind> = [.movies, .shows, .mixed]

    /// Libraries with a Recently Added row: music too, whose album tiles open
    /// the album page (`HomeViewController.withMusicItem`).
    static let recentlyAddedKinds = homeRowKinds.union([.music])

    private struct Slice {
        var libraries: [MediaLibrary] = []
        var rows: CachedHomeRail = []
        var trending: [String: [MediaItem]] = [:]
        var trendingAt: Date?
        var remediaDrawn = false   // Remedia: drawn from the copy kept on this Apple TV (`remediaDraw`), until the server's read replaces it
    }

    /// TMDB's own list cache lifetime; each server's matches are refetched no sooner.
    private static let trendingLifetime: TimeInterval = 3600

    private var slices: [String: Slice] = [:]
    let remediaKeep = RemediaHomeKeep()   // Remedia: a Jellyfin server's rows as the user last read them, drawn at the next start
    private var loadTask: Task<Void, Never>?
    private var loadsInFlight = 0
    private var refreshObserver: NSObjectProtocol?
    private var rowSettingsObserver: NSObjectProtocol?
    // Remedia: when the rows are read again, and what became of the last read (`RemediaServerReads`).
    let remediaReads = RemediaServerReads()

    init(observesRefresh: Bool = true) {
        guard observesRefresh else { return }
        // Before the first sidebar render, so a launch with only another
        // server never flashes the signed-out welcome.
        sources = OtherServerKind.all.compactMap { $0.account().map { Source(providerID: $0.providerID, name: $0.name) } }
        // Watch-state changes (detail page, tile menus, playback) post this.
        refreshObserver = NotificationCenter.default.addObserver(
            forName: .watchStateChanged, object: nil, queue: .main
        ) { [weak self] _ in
            // Remedia: behind a film a watch-state change waits for the player's last word, which reads once, instead of a `reload()` for each.
            MainActor.assumeIsolated { self?.remediaWatchStateChanged() }
        }
        // Remedia: the player says when a film starts and goes, and the app when it leaves the front.
        remediaReads.follow(self)
        // Top Shelf shows the rows Home shows, so a row hidden, shown or moved is read onto it at once.
        rowSettingsObserver = NotificationCenter.default.addObserver(
            forName: HomeRowSettings.changedNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshTopShelf() }
        }
    }

    var isSignedIn: Bool { !sources.isEmpty }

    /// The sidebar's server sections, in the user's order.
    var visibleLibraries: [MediaLibrary] {
        LibrarySettingsManager.shared.filterAndSort(RemediaScope.listed(libraries))
    }

    /// Per server: Continue Watching, then each visible library's row in
    /// sidebar order. Settings > Home Rows lists these, hidden rows included.
    var homeRowsInSidebarOrder: CachedHomeRail {
        let visible = visibleLibraries
        let providerIDs = sources.map(\.providerID)
            + Set(homeRows.map(\.providerID)).subtracting(sources.map(\.providerID)).sorted()
        return providerIDs.flatMap { providerID in
            homeRows.filter { $0.isContinueWatching && $0.providerID == providerID }
                + visible.filter { $0.providerID == providerID }.compactMap { library in
                    let id = Self.rowID(providerID, "\(library.id).recentlyAdded")
                    return homeRows.first { $0.id == id }
                }
        }
    }

    /// The rows Home draws: `homeRowsInSidebarOrder` minus rows hidden in
    /// Settings > Home Rows. Home's empty check reads this too, so a Home
    /// whose only rows are hidden takes the empty state rather than drawing
    /// nothing.
    var visibleHomeRows: CachedHomeRail {
        homeRowsInSidebarOrder.filter { !HomeRowSettings.isHidden($0.hubIdentifier) }
    }

    /// `trending` for the sidebar's visible libraries, in sidebar order.
    var visibleTrending: [[MediaItem]] {
        visibleLibraries.compactMap { trending[$0.settingsKey] }
    }

    /// More than one source is signed in, so rows and tiles name their server.
    var labelsServers: Bool {
        sources.count > 1
    }

    /// Re-reads the signed-in servers and refetches each. Called at launch,
    /// from each server session's `onChanged`, on `.watchStateChanged`, and
    /// on foreground.
    // ponytail: no timed poll; content added on a server shows on the next
    // foreground or watch-state change. Add one like PlexDataStore's 30s
    // poll if that proves too slow.
    // Remedia: a Jellyfin server is looked at once a minute (`RemediaNewTitlesLook`), which calls this when its newest title or its count has changed.
    // Remedia: a watch-state change and the app back in front no longer call this each time: they come through `remediaWatchStateChanged` and `remediaReloadOnReturn` (`RemediaServerReads`).
    func reload() {
        loadTask?.cancel()
        remediaReads.begins()   // Remedia: a return to the app within moments of this read asks for no other
        // The sidebar's Playlists rows follow every server reload.
        if self === Self.shared { Task { await PlaylistAvailability.shared.refresh() } }
        // A signed-out server is gone.
        let accountIDs = Dictionary(uniqueKeysWithValues: OtherServerKind.all.compactMap { other in
            other.account().map { (other.kind, $0.providerID) }
        })
        let providers = Self.shown(MediaProviderRegistry.shared.secondaryProviders, accountIDs: accountIDs)
        // Assigned only on change: this runs on every launch, foreground and
        // watch-state change, and each publish redraws Home.
        update(\.sources, providers.map { Source(providerID: $0.id, name: $0.displayName) })
        // Remedia: the saved users, Seerr and the look for new titles follow the servers just read, and a link that came first is delivered (`RemediaLinks`).
        RemediaLinks.serversChanged(signedIn: !providers.isEmpty)
        // The server's Live TV follows the account into and out of Live TV (shared with iOS).
        OtherServerKind.configureLiveTV()
        let gone = Set(slices.keys).subtracting(providers.map(\.id))
        gone.forEach { slices.removeValue(forKey: $0) }
        remediaKeep.drawKept(of: providers.map(\.id).filter { slices[$0] == nil }, into: self)   // Remedia: a server with nothing loaded is drawn at once from what this Apple TV kept of it
        if !gone.isEmpty || providers.isEmpty { publish() }
        guard !providers.isEmpty else {
            update(\.isLoading, false)
            return
        }
        // Synchronous, so the first render after sign-in shows loading, not empty.
        update(\.isLoading, true)
        loadTask = Task {
            await withTaskGroup(of: Void.self) { group in
                for provider in providers {
                    // Remedia: no Recently Added request for a library the app hides (music): its row was fetched and never shown.
                    group.addTask { await self.load(from: provider, recentlyAddedFor: RemediaScope.listed(Self.recentlyAddedKinds)) }
                }
            }
            // Shared store only: tests load providers without reaching TMDB.
            if self === Self.shared { await self.loadTrending(from: providers) }
        }
    }

    // Remedia: a switch of profile drops what the user before left. A load keeps what was there
    // when it fails, so the rows are dropped here and not reloaded (`RemediaProfileGate`).
    func remediaForget() {
        loadTask?.cancel()
        remediaReads.forget()
        slices = [:]
        publish()
    }

    static func shown(_ providers: [any MediaProvider], accountIDs: [MediaProviderKind: String]) -> [any MediaProvider] {
        OtherServerKind.shown(providers, accountIDs: accountIDs)
    }

    private func update<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<ServerDataStore, Value>, _ value: Value) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }

    /// One server's fetch. A failed fetch keeps what was there: a server that
    /// drops off for a moment must not empty the sidebar or Home under the user.
    // Remedia: the kinds asked for a Recently Added row are handed in, so `reload()` can leave out what the app hides.
    func load(from provider: any MediaProvider,
              recentlyAddedFor kinds: Set<MediaLibrary.LibraryKind> = ServerDataStore.recentlyAddedKinds) async {
        loadsInFlight += 1
        update(\.isLoading, true)
        defer {
            loadsInFlight -= 1
            if loadsInFlight == 0 { update(\.isLoading, false) }
        }
        var previous = slices[provider.id] ?? Slice()   // Remedia: `var`, read again below
        async let fetchedContinuing = provider.continueWatching(limit: RemediaContinueWatching.fetchLimit)
        let fetched: [MediaLibrary]
        do {
            fetched = try await provider.libraries()
        } catch {
            DiagLog.error(.servers, "\(provider.kind) libraries failed: \(DiagLog.describe(error))")
            remediaReads.failed(provider.id, error)   // Remedia: kept, so Home can say the server could not be reached where it said the library is empty
            _ = try? await fetchedContinuing
            return
        }
        let browsable = fetched.filter { Self.browsableKinds.contains($0.kind) }
        let recentLibraries = browsable.filter { kinds.contains($0.kind) }   // Remedia: `kinds`, handed in so `reload()` can leave out what the app hides
        // Four at a time; results arrive in completion order, so each carries its index.
        let fetchedRecent = await BoundedFanOut.map(Array(recentLibraries.enumerated())) { index, library in
            do {
                return (index, Result<MediaHub?, Error>.success(try await provider.recentlyAddedHub(in: library)))
            } catch {
                return (index, .failure(error))
            }
        }
        // Remedia: a part of the read that failed keeps what is there by now: the copy kept on this Apple TV (`RemediaHomeKeep`), drawn while the server was read.
        previous = slices[provider.id] ?? Slice()
        var recent: [CachedHomeHub] = []
        for (index, outcome) in fetchedRecent.sorted(by: { $0.0 < $1.0 }) {
            let library = recentLibraries[index]
            switch outcome {
            case .success(let hub):
                if let hub {
                    var row = Self.row(hub)
                    row.libraryKey = library.settingsKey
                    recent.append(row)
                }
            case .failure(let error):
                DiagLog.error(.servers, "\(provider.kind) recently added failed: \(DiagLog.describe(error))")
                // This library's fetch failed: keep its row.
                let id = Self.rowID(provider.id, "\(library.id).recentlyAdded")
                if let previous = previous.rows.first(where: { $0.id == id }) { recent.append(previous) }
            }
        }
        var continuingRow: [CachedHomeHub] = []
        var fetchedContinue: [MediaItem]?
        do {
            fetchedContinue = try await fetchedContinuing
        } catch {
            DiagLog.error(.servers, "\(provider.kind) continue watching failed: \(DiagLog.describe(error))")
        }
        if let continuing = fetchedContinue {
            if !continuing.isEmpty {
                let id = Self.rowID(provider.id, "continueWatching")
                continuingRow = [CachedHomeHub(
                    id: id, title: String(localized: "Continue Watching"), isContinueWatching: true, hubKey: nil,
                    hubIdentifier: id, totalSize: nil, items: continuing)]
            }
        } else {
            continuingRow = previous.rows.filter(\.isContinueWatching)
        }
        guard !Task.isCancelled else { return }
        DiagLog.notice(.servers, "\(provider.kind) loaded: \(browsable.count) libraries, continue watching \(continuingRow.first?.items.count ?? 0), recent rows \(recent.count)")
        slices[provider.id] = Slice(libraries: browsable, rows: continuingRow + recent,
                                    trending: previous.trending, trendingAt: previous.trendingAt)
        remediaReads.ended(provider.id, continuing: fetchedContinue, recent: fetchedRecent)   // Remedia: read well when every request was answered, which stands for a minute when the app comes back in front. A read whose rows failed in part stands for nothing
        publish()
        remediaKeep.keep(libraries: browsable, rows: continuingRow + recent, readBy: provider)   // Remedia: what a good read gave is kept for the next start
    }

    /// Each server's trending matches, at most once per `trendingLifetime`.
    /// A failed library keeps its previous matches.
    private func loadTrending(from providers: [any MediaProvider]) async {
        let due = providers.filter { provider in
            guard let slice = slices[provider.id] else { return false }
            return slice.trendingAt.map { Date().timeIntervalSince($0) > Self.trendingLifetime } ?? true
        }
        guard !due.isEmpty else { return }
        async let movies = TMDBDiscoverService.shared.fetchSection(.movieTrending)
        async let shows = TMDBDiscoverService.shared.fetchSection(.tvTrending)
        let titles = TrendingMatch.interleave(movies: await movies, shows: await shows)
        guard !titles.isEmpty else { return }
        for provider in due {
            guard var slice = slices[provider.id] else { continue }
            let libraries = slice.libraries.filter { Self.homeRowKinds.contains($0.kind) }.map { ($0.settingsKey, $0) }
            let found = await BoundedFanOut.map(libraries) { key, library in
                do {
                    return (key, Result<[MediaItem], Error>.success(try await provider.trending(in: library, from: titles, limit: 10)))
                } catch {
                    return (key, .failure(error))
                }
            }
            for (key, outcome) in found {
                switch outcome {
                case .success(let items): slice.trending[key] = items
                case .failure(let error):
                    DiagLog.error(.servers, "\(provider.kind) trending failed: \(DiagLog.describe(error))")
                }
            }
            guard !Task.isCancelled else { return }
            slices[provider.id]?.trending = slice.trending
            slices[provider.id]?.trendingAt = Date()
        }
        publish()
    }

    /// Flattens the slices in `sources` order; a slice whose source is not
    /// listed (tests load providers directly) follows.
    private func publish() {
        let order = sources.map(\.providerID) + slices.keys.sorted().filter { id in !sources.contains { $0.providerID == id } }
        let ordered = order.compactMap { slices[$0] }
        update(\.libraries, ordered.flatMap(\.libraries))
        update(\.trending, ordered.reduce(into: [:]) { $0.merge($1.trending) { a, _ in a } })
        let rows = ordered.flatMap(\.rows)
        guard !(rows.isEmpty && homeRows.isEmpty) else { return }
        update(\.homeRows, rows)   // Remedia: assigned only on change, so a read that changed nothing redraws no Home
        refreshTopShelf()
    }

    // Remedia: a server's libraries and rows as this Apple TV kept them (`RemediaHomeKeep`), drawn while the store has nothing of the server.
    @discardableResult func remediaDraw(_ kept: RemediaHomeKeep.Kept, of providerID: String) -> Bool {
        guard slices[providerID] == nil else { return false }
        slices[providerID] = Slice(libraries: kept.mediaLibraries, rows: kept.rows, remediaDrawn: true)
        publish()
        return true
    }

    // Remedia: takes a drawn copy down again, while the server's read has not replaced it (`RemediaHomeKeep.follow`).
    func remediaUndraw(_ providerID: String) {
        guard slices[providerID]?.remediaDrawn == true else { return }
        slices[providerID] = nil
        publish()
    }

    private func refreshTopShelf() {
        guard self === Self.shared else { return }
        Task { await TopShelfFeed.refresh() }
    }

    /// Provider-prefixed ids keep each server's rows distinct from every other
    /// server's in the Home snapshot and in `HomeRowSettings`.
    static func rowID(_ providerID: String, _ hubID: String) -> String { "\(providerID)|\(hubID)" }

    static func row(_ hub: MediaHub) -> CachedHomeHub {
        let id = rowID(hub.providerID, hub.id)
        return CachedHomeHub(id: id, title: hub.title, isContinueWatching: hub.id.hasSuffix(".continueWatching"),
                             hubKey: nil, hubIdentifier: id, totalSize: nil, items: hub.items)
    }
}

extension CachedHomeHub {
    /// The server a row came from: its id is "<providerID>|<hub id>".
    var providerID: String { String(id.prefix { $0 != "|" }) }
}
