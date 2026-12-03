// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNetworkStore.swift
//  Remedia
//
//  The tiles of the Networks row and of the Studios row, kept. The app asks the Jellyfin server
//  for the titles of the listed studios once the servers have loaded, so after Home has its
//  rows, and keeps the tiles it makes of them. The next launch draws them at once and asks again
//  behind them.
//
//  What is kept is small: a tile for each listed name the library has three titles of, 44 at
//  most, each a name, a count and three poster addresses. The server's answer is not kept.
//

import Combine
import Foundation

@MainActor
final class RemediaNetworkStore {
    static let shared: RemediaNetworkStore = {
        let store = RemediaNetworkStore()
        store.alongside = { server, libraries in
            // Together: the Genres row lists the whole library, and Home's holiday and the year are
            // a handful of small requests each. The year shares the Genres row's listing.
            let season = Task { await RemediaSeasonStore.shared.bringUpToDate(of: server, in: libraries) }
            let year = Task { await RemediaYearStore.shared.bringUpToDate(of: server, in: libraries) }
            await RemediaGenreStore.shared.bringUpToDate(of: server, in: libraries)
            await season.value
            await year.value
        }
        store.followServers()
        return store
    }()

    /// The Jellyfin server that is signed in.
    static var signedIn: JellyfinProvider? {
        MediaProviderRegistry.shared.secondaryProviders.lazy.compactMap { $0 as? JellyfinProvider }.first
    }

    static let key = "remediaNetworkTiles"
    /// Where the row is kept: each saved user's under a key of its own, the first user's under
    /// the key the app has always used. Both are users of one server, so its id does not tell them apart.
    static var keptKey: String { RemediaProfiles.scoped(key) }
    /// The servers reload after every watch-state change and every return to the app. The row
    /// is asked for this often at most, unless the libraries change.
    static let lifetime: TimeInterval = 600

    private(set) var tiles: [RemediaNetworks.Tile] = []
    /// The provider id of the server the tiles are of.
    private(set) var serverID: String?
    /// What is asked for alongside the row, on the row's clock and by its rules: the Genres row's
    /// tiles (`RemediaGenreStore`) and the holiday's titles for Home (`RemediaSeasonStore`). Called with the server and the film and TV libraries each time
    /// the row asks the server anew, with no server where the row goes for a sign-out, and with
    /// no library where it goes because none with films or series is shown.
    var alongside: ((_ server: JellyfinProvider?, _ libraries: [MediaLibrary]) async -> Void)?

    private let defaults: RemediaKeptRecords   // files under Caches for the app (RemediaKeptFiles), a test's suite for a test
    private let server: () -> JellyfinProvider?
    private let libraries: () -> [MediaLibrary]
    private let everyLibrary: () -> [MediaLibrary]
    private let changed: () -> Void
    private let now: () -> Date
    private let logos: RemediaNetworkLogos
    private var asked: (server: String, libraries: [String], at: Date)?
    private var following: AnyCancellable?
    private var followingSeerr: NSObjectProtocol?

    private struct Kept: Codable {
        let server: String
        let tiles: [RemediaNetworks.Tile]
    }

    /// `server` is the signed-in Jellyfin server, `libraries` the libraries the sidebar shows,
    /// `everyLibrary` those and the hidden ones, and `changed` tells Home its rows changed. The
    /// app's own, unless a test passes others.
    init(defaults: UserDefaults = .standard,
         server: (() -> JellyfinProvider?)? = nil,
         libraries: (() -> [MediaLibrary])? = nil,
         everyLibrary: (() -> [MediaLibrary])? = nil,
         changed: (() -> Void)? = nil,
         now: @escaping () -> Date = Date.init,
         logos: RemediaNetworkLogos? = nil) {
        // The app's own are made here and not as default arguments: a closure written as a default
        // argument is not on the main actor, and these read stores that are.
        let server = server ?? { Self.signedIn }
        self.defaults = RemediaKeptFiles.records(for: defaults)
        self.server = server
        self.libraries = libraries ?? { ServerDataStore.shared.visibleLibraries }
        self.everyLibrary = everyLibrary ?? { ServerDataStore.shared.libraries }
        // Home draws its rows again on this one, with no line of ours in its list of things to hear.
        self.changed = changed ?? { NotificationCenter.default.post(name: HomeRowSettings.changedNotification, object: nil) }
        self.now = now
        self.logos = logos ?? .shared
        // At launch the row can be read before the server is registered: the stored sign-in names it.
        let signedIn = server()?.id ?? JellyfinSession.account?.providerID
        if let data = self.defaults.data(forKey: Self.keptKey), let kept = try? JSONDecoder().decode(Kept.self, from: data),
           kept.server == signedIn {
            tiles = kept.tiles
            serverID = kept.server
        }
    }

    /// Asks again each time the servers have finished loading, when a server comes or goes, and
    /// when a library is hidden from the sidebar or shown again.
    private func followServers() {
        let servers = ServerDataStore.shared
        following = servers.$isLoading.combineLatest(servers.$sources, LibrarySettingsManager.shared.$hiddenLibraryKeys)
            .filter { loading, _, _ in !loading }
            .sink { [weak self] _ in
                // A published value is sent before it is set. The task runs after, when it can be read.
                Task { await self?.refresh() }
            }
        followSeerr()
    }

    /// Hears Seerr being connected and signed out.
    func followSeerr() {
        // Posted on the main actor, and heard there.
        followingSeerr = NotificationCenter.default.addObserver(forName: RemediaSeerr.changedNotification, object: nil,
                                                                queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.seerrChanged() }
        }
    }

    /// Seerr was connected or signed out. The tiles look again at once, and the row's logos are
    /// asked for: without this they would wait for Home to load again.
    func seerrChanged() {
        logos.connectionChanged()
        Task { await logos.refresh(for: tiles.map(\.network)) }
        listWhatTheServerHas()
    }

    /// Brings the row up to date, then asks Seerr for the logos of its tiles. The logos have a
    /// clock of their own (`RemediaNetworkLogos`), so they are looked at while the row is fresh too.
    func refresh(force: Bool = false) async {
        await bringUpToDate(force: force)
        await logos.refresh(for: tiles.map(\.network))
        listWhatTheServerHas()
    }

    /// With Seerr connected, a network's page asks the server which of Seerr's titles it has. The
    /// server answers from a listing of every film's and series' ids, which the app keeps ten
    /// minutes (`JellyfinProvider.ownedItems`). Measured on a test server with 5,000 stub films:
    /// 1.8 MB, a fifth of a second idle, and over a second for a third of them while it scanned.
    /// The page waits two seconds for its rows and no longer, so the listing is asked for here,
    /// when the row is made, and is in hand before a tile is chosen.
    // ponytail: asked for when the servers reload. A page opened after ten quiet minutes has the
    // server list again, and on a slow one draws the library's rows that once. Ask when the row
    // takes focus too, if that shows on a real server.
    private func listWhatTheServerHas() {
        guard !tiles.isEmpty, RemediaSeerr.client != nil, let server = server() else { return }
        Task.detached { _ = try? await server.ownedItems(matching: [], limit: 0) }
    }

    /// Makes the row again from what the server lists now: each film and TV library the sidebar
    /// shows is asked for its studios, then for the titles of the listed ones. A library that
    /// fails keeps the row as it was.
    private func bringUpToDate(force: Bool) async {
        guard let server = server() else {
            // At launch the row is read before its server is registered. The stored sign-in still
            // names that server: this is not "signed out", and the kept row stays.
            if let serverID, JellyfinSession.account?.providerID == serverID { return }
            asked = nil
            set([], of: nil)
            await alongside?(nil, [])
            return
        }
        let asking = RemediaNetworkCatalog.libraries(libraries(), of: server)
        guard !asking.isEmpty else {
            // The server's libraries have loaded and none with films or series is shown: no row.
            // Before they have loaded there is nothing to tell yet, and the row is kept.
            if everyLibrary().contains(where: { $0.providerID == server.id }) {
                asked = nil
                set([], of: server.id)
                await alongside?(server, [])
            }
            return
        }
        let ids = asking.map(\.id)
        if !force, let asked, asked.server == server.id, asked.libraries == ids,
           now().timeIntervalSince(asked.at) < Self.lifetime {
            return
        }
        asked = (server.id, ids, now())
        do {
            let found = try await Self.tiles(of: server, in: asking)
            // Signed out, signed in elsewhere, or another user's profile entered meanwhile. Two
            // users of one server have one id, so the sign-in itself is compared.
            guard self.server() === server else { return }
            set(found, of: server.id)
        } catch {
            asked = nil   // the next reload asks again
            // The user before's request, failing after a switch of profile: nothing is asked
            // alongside as a user who has left.
            guard self.server() === server else { return }
        }
        await alongside?(server, asking)
    }

    /// Off the main actor: the answers can run to thousands of titles.
    @concurrent
    private static func tiles(of server: JellyfinProvider, in libraries: [MediaLibrary]) async throws -> [RemediaNetworks.Tile] {
        RemediaNetworks.tiles(from: try await RemediaNetworkCatalog.titles(in: libraries, of: server,
                                                                          from: RemediaNetworks.studioNames, lean: true))
    }

    /// A switch of profile: the row was the user's before. Nothing is asked here: the next
    /// reload of the servers asks as whoever is watching then, though ten minutes have not passed.
    func forget() {
        asked = nil
        guard !tiles.isEmpty || serverID != nil else { return }
        tiles = []
        serverID = nil
        changed()
    }

    private func set(_ found: [RemediaNetworks.Tile], of server: String?) {
        guard found != tiles || server != serverID else { return }
        tiles = found
        serverID = server
        if let server, !found.isEmpty, let data = try? JSONEncoder().encode(Kept(server: server, tiles: found)) {
            defaults.set(data, forKey: Self.keptKey)
        } else {
            defaults.removeObject(forKey: Self.keptKey)
        }
        changed()
    }
}
