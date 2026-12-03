// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGenreStore.swift
//  Remedia
//
//  What the genres and the moods are worked out from, kept: one listing of each film and TV
//  library the sidebar shows (`RemediaLibraryListing`), and the tiles of the Genres row and of
//  the Moods row made of it (`RemediaGenreStore`, which holds both rows' since the moods).
//
//  The design chose one listing over a question for each genre or mood: every tile and every
//  such page is then worked out in the app, with an exact count and no further request. Measured
//  on a Jellyfin 12.4.0 with 5,000 stub films and 1,000 series: the film library's listing is
//  8.5 MB with each title's tags (7.5 without) and half a second, the series library's 1.4 MB
//  and a tenth of a second.
//

import Foundation

/// Every film and series of the libraries the sidebar shows, each once, as a library page
/// lists them. Kept ten minutes, and dropped when a watch mark changes, as a network's titles
/// are: a page opened after he has watched something asks again and shows the marks as they are.
@MainActor
final class RemediaLibraryListing {
    static let shared = RemediaLibraryListing()
    static let lifetime: TimeInterval = 600

    /// One listing, shared by those who ask at once, and dropped on a watch-state change.
    private let kept = RemediaNetworkTitles()
    private var listed: (key: String, at: Date)?
    private let now: () -> Date
    /// Where the log's line of a listing goes. The app's log unless a test passes another.
    var note: @Sendable (String) -> Void = { DiagLog.notice(.home, $0) }

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    /// A switch of profile: the listing was the user's before, and so is one still on its way.
    func forget() {
        kept.forgetAll()
        listed = nil
    }

    /// Each title once. Off the main actor: a listing is the whole library, thousands of titles.
    @concurrent
    static func once(_ titles: [RemediaNetworkTitle]) async -> [RemediaNetworkTitle] {
        RemediaNetworks.unique(titles)
    }

    /// The titles of `libraries`. `fresh` asks the server even when a listing is in hand.
    func titles(of server: JellyfinProvider, in libraries: [MediaLibrary], fresh: Bool = false) async throws -> [RemediaNetworkTitle] {
        // Kept for the user it was asked for as: two users of one server have one provider id,
        // and a listing holds one user's watch marks and only what that user may see.
        let key = ([server.id, server.userID] + libraries.map(\.id)).joined(separator: "|")
        let old = fresh || listed.map { $0.key != key || now().timeIntervalSince($0.at) >= Self.lifetime } ?? true
        let note = note, asked = libraries.count == 1 ? "1 library" : "\(libraries.count) libraries"
        let titles = try await kept.answer(of: key, fresh: old) {
            // What a listing costs on an Apple TV is not known, so the log is told: a count and a
            // time, and no title.
            let began = Date()
            func took() -> String { String(format: "%.1f s", Date().timeIntervalSince(began)) }
            do {
                let titles = await Self.once(try await RemediaNetworkCatalog.listing(in: libraries, of: server))
                note("Library listing: \(titles.count) titles of \(asked) in \(took())")
                return .init(titles: titles)
            } catch {
                note("Library listing: not read after \(took())")
                throw error
            }
        }.titles
        if old { listed = (key, now()) }
        return titles
    }
}

/// The tiles of the Search page's Moods row and of its Genres row, kept. They are made from a
/// listing of the library whenever the Networks row is asked for (`RemediaNetworkStore.alongside`),
/// so once the servers have loaded and then at most every ten minutes, and the next launch draws
/// them at once. Both rows are made in one pass and kept in one record, so every rule of this
/// store (whose tiles they are, a switch of profile, an ask that a later one overtook) holds for both.
///
/// What is kept is small: a tile for each mood and each family, twenty-four at most, each a key, a
/// count and the addresses of up to four pictures.
@MainActor
final class RemediaGenreStore {
    static let shared = RemediaGenreStore()
    static let key = "remediaGenreTiles"
    /// Where the tiles are kept: each saved user's under a key of its own, as the Networks row's are.
    static var keptKey: String { RemediaProfiles.scoped(key) }
    /// Posted when the cards of either row have changed: made for the first time, made differently, or gone. The
    /// Search page at rest draws its rows again on it (`RemediaDiscover.cardsChanged`): the cards are made of a
    /// listing of the whole library, which after a first launch and after a switch of profile can end once that
    /// page is drawn.
    /// Not Home's own notice (`HomeRowSettings.changedNotification`), which the Networks row's store posts: Home
    /// draws neither row, and on that one Home's rows are projected and Top Shelf's read again.
    static let changedNotification = Notification.Name("remediaGenreTilesChanged")

    /// The Genres row's tiles.
    private(set) var tiles: [RemediaGenres.Tile] = []
    /// The Moods row's.
    private(set) var moods: [RemediaMoods.Tile] = []
    /// The Journeys row's, which the page shows while the journeys are not in the sidebar (`RemediaJourneyPlace`).
    private(set) var journeys: [RemediaJourneys.Tile] = []
    /// The provider id of the server the tiles are of.
    private(set) var serverID: String?

    /// The sign-in of whoever is watching. Two users of one server have one id, so the sign-in
    /// itself says whose tiles these would be. The app's own unless a test sets another.
    var watching: () -> JellyfinProvider? = { RemediaNetworkStore.signedIn }

    private let defaults: RemediaKeptRecords   // files under Caches for the app (RemediaKeptFiles), a test's suite for a test
    private let listing: RemediaLibraryListing
    private let changed: () -> Void
    /// How many times the tiles were asked for: an ask that a later one overtook sets nothing.
    private var asks = 0

    private struct Kept: Codable {
        let server: String
        let tiles: [RemediaGenres.Tile]
        /// Optional: what a build from before the moods kept has none, and its genre tiles are still drawn at once.
        let moods: [RemediaMoods.Tile]?
        /// Optional too: what a build from before the journeys kept has none.
        let journeys: [RemediaJourneys.Tile]?
    }

    /// `signedIn` is the provider id of the Jellyfin server signed in: the registered one, or at
    /// launch, before it is registered, the stored sign-in's. `changed` tells whoever draws the rows
    /// that their cards changed. The app's own unless a test passes others.
    init(defaults: UserDefaults = .standard, listing: RemediaLibraryListing? = nil, signedIn: (() -> String?)? = nil,
         changed: (() -> Void)? = nil) {
        self.defaults = RemediaKeptFiles.records(for: defaults)
        self.listing = listing ?? .shared
        self.changed = changed ?? { NotificationCenter.default.post(name: Self.changedNotification, object: nil) }
        let signedIn = signedIn.map { $0() } ?? RemediaNetworkStore.signedIn?.id ?? JellyfinSession.account?.providerID
        if let data = self.defaults.data(forKey: Self.keptKey), let kept = try? JSONDecoder().decode(Kept.self, from: data),
           kept.server == signedIn {
            tiles = kept.tiles
            moods = kept.moods ?? []
            journeys = kept.journeys ?? []
            serverID = kept.server
        }
    }

    /// Makes the tiles again from a fresh listing of `libraries`, the film and TV libraries of
    /// `server` the sidebar shows. No server (signed out) or no such library: no tiles. A
    /// listing that fails keeps the tiles as they were.
    func bringUpToDate(of server: JellyfinProvider?, in libraries: [MediaLibrary]) async {
        // At launch the Networks row is read before its server is registered, and a library with
        // no tile there keeps no Networks row to say whose it is. The stored sign-in still names
        // these tiles' server: that is not "signed out", and the kept tiles stay.
        if server == nil, let serverID, JellyfinSession.account?.providerID == serverID { return }
        // Asked as a user who has left (a request of that user's that came back after a switch of
        // profile): nothing is listed as that user, and this ask does not overtake the next user's own.
        if let server, server !== watching() { return }
        asks += 1
        let mine = asks
        guard let server, !libraries.isEmpty else { return set([], moods: [], journeys: [], of: server?.id) }
        // Fresh: the Networks row's clock has decided it is time to ask.
        guard let titles = try? await listing.titles(of: server, in: libraries, fresh: true) else { return }
        let found = await Self.tiles(from: titles), paths = await Self.journeys(from: titles)
        guard mine == asks, server === watching() else { return }
        set(found.genres, moods: found.moods, journeys: paths, of: server.id)
    }

    /// A switch of profile: both rows were the user's before, and so are tiles on their way. What
    /// is kept for that user's next start stays. Nothing is asked here: the Networks row asks
    /// again at the next reload of the servers, and these with it.
    func forget() {
        asks += 1
        let had = !tiles.isEmpty || !moods.isEmpty || !journeys.isEmpty
        tiles = []
        moods = []
        journeys = []
        serverID = nil
        // A page that still draws the rows drops them now, and not when it is next drawn for another reason.
        if had { changed() }
    }

    /// Off the main actor: a listing can run to thousands of titles.
    @concurrent
    static func tiles(from titles: [RemediaNetworkTitle]) async -> (moods: [RemediaMoods.Tile], genres: [RemediaGenres.Tile]) {
        RemediaWayIn.tiles(from: titles)
    }

    /// The Journeys row's tiles, from the same listing. Off the main actor, as the other two rows' are made.
    @concurrent
    static func journeys(from titles: [RemediaNetworkTitle]) async -> [RemediaJourneys.Tile] {
        RemediaJourneys.tiles(from: titles)
    }

    private func set(_ found: [RemediaGenres.Tile], moods made: [RemediaMoods.Tile], journeys paths: [RemediaJourneys.Tile],
                     of server: String?) {
        let same = found == tiles && made == moods && paths == journeys
        tiles = found
        moods = made
        journeys = paths
        serverID = server
        if let server, !(found.isEmpty && made.isEmpty && paths.isEmpty),
           let data = try? JSONEncoder().encode(Kept(server: server, tiles: found, moods: made, journeys: paths)) {
            defaults.set(data, forKey: Self.keptKey)
        } else {
            defaults.removeObject(forKey: Self.keptKey)
        }
        // Told only when what is drawn changed: the libraries are listed again every ten minutes, and the same
        // cards made again are nothing to draw again.
        if !same { changed() }
    }
}
