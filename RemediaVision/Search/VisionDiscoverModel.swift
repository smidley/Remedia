// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// What the Search page shows and in which order, and what it keeps, decided without a view.
@MainActor
enum VisionSearchModel {
    /// Each saved user's own, as the Apple TV keeps its recent searches (`RemediaProfiles.scoped`).
    static var recentsKey: String { RemediaProfiles.scoped("visionRecentSearchItems") }
    static let recentsLimit = 10

    /// The Search page is Discover until two letters are typed, spaces not counted.
    static func showsDiscover(_ query: String) -> Bool {
        query.filter { !$0.isWhitespace }.count < 2
    }

    /// `recents` with `item` first, each title once, ten at most.
    static func remembering(_ item: MediaItem, in recents: [MediaItem]) -> [MediaItem] {
        Array(([item] + recents.filter { $0.ref != item.ref }).prefix(recentsLimit))
    }

    /// `recents` without `item`: its card's menu takes it out of Recently Searched.
    static func removing(_ item: MediaItem, from recents: [MediaItem]) -> [MediaItem] {
        recents.filter { $0.ref != item.ref }
    }

    static func recents(defaults: UserDefaults = .standard) -> [MediaItem] {
        defaults.data(forKey: recentsKey).flatMap { try? JSONDecoder().decode([MediaItem].self, from: $0) } ?? []
    }

    static func save(_ recents: [MediaItem], defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(recents) { defaults.set(data, forKey: recentsKey) }
    }
}

/// One block of the Discover page, top to bottom.
enum VisionDiscoverSection: Hashable {
    case recents
    case holiday
    case year
    case moods
    case journeys
    /// Top Unwatched Movies or Top Unwatched Shows.
    case topRow(RemediaNetworkPage.Row)
    case genres
    /// One of Seerr's rows.
    case seerr(RemediaNetworkPage.Row)
    case networks
    case studios
}

enum VisionDiscoverModel {
    struct Input {
        var recents: [MediaItem] = []
        var hasHoliday = false
        var hasYear = false
        var moods: [RemediaMoods.Tile] = []
        var genres: [RemediaGenres.Tile] = []
        var journeys: [RemediaJourneys.Tile] = []
        /// True while the journeys are not in the sidebar: the page has their row then.
        var journeysOnPage = false
        var topRows: [RemediaNetworkPage.Row] = []
        var seerrRows: [RemediaNetworkPage.Row] = []
        var networks: [RemediaNetworks.Tile] = []
        var studios: [RemediaNetworks.Tile] = []
    }

    /// As the Apple TV lists them: Recently Searched, the holiday's section (or the year's), the
    /// Moods row, the Journeys row when they are not in the sidebar, Top Unwatched Movies, the
    /// Genres row, Top Unwatched Shows, Seerr's rows, then Networks and Studios. A row of cards
    /// is a row from three cards.
    static func sections(_ input: Input) -> [VisionDiscoverSection] {
        var sections: [VisionDiscoverSection] = []
        if !input.recents.isEmpty { sections.append(.recents) }
        if input.hasHoliday { sections.append(.holiday) }
        if input.hasYear { sections.append(.year) }
        if input.moods.count >= RemediaGenres.tilesForARow { sections.append(.moods) }
        if input.journeysOnPage, !input.journeys.isEmpty { sections.append(.journeys) }
        let movies = input.topRows.first { $0.id.hasSuffix("unwatchedMovies") }
        let shows = input.topRows.first { $0.id.hasSuffix("unwatchedShows") }
        if let movies { sections.append(.topRow(movies)) }
        if input.genres.count >= RemediaGenres.tilesForARow { sections.append(.genres) }
        if let shows { sections.append(.topRow(shows)) }
        sections += input.seerrRows.map(VisionDiscoverSection.seerr)
        if !input.networks.isEmpty { sections.append(.networks) }
        if !input.studios.isEmpty { sections.append(.studios) }
        return sections
    }

    /// The cards a mood or a genre row draws and the week's journeys, each with the picture of the day.
    static func moodCards(_ tiles: [RemediaMoods.Tile], day: Int?) -> [VisionWayCard] {
        tiles.compactMap { tile in
            tile.rule.map { VisionWayCard(id: "mood." + tile.mood, way: .mood($0), count: tile.count,
                                          picture: RemediaGenres.picture(of: tile.pictures, on: day)) }
        }
    }

    static func genreCards(_ tiles: [RemediaGenres.Tile], day: Int?) -> [VisionWayCard] {
        tiles.compactMap { tile in
            tile.family.map { VisionWayCard(id: "genre." + tile.genre, way: .genre($0), count: tile.count,
                                            picture: RemediaGenres.picture(of: tile.pictures, on: day)) }
        }
    }

    /// The journeys the week shows, in the list's order (a journey part way first).
    static func journeyCards(_ tiles: [RemediaJourneys.Tile], day: Int?, now: Date = Date()) -> [VisionJourneyCard] {
        let shown = RemediaJourneys.shown(tiles.map { (key: $0.journey, started: $0.started ?? false) }, week: RemediaJourneys.week(ofDay: day))
        return tiles.filter { shown.contains($0.journey) }.compactMap { tile in
            tile.rule.map {
                VisionJourneyCard(key: tile.journey, name: $0.name, line: String(localized: "\(tile.count) films"),
                                  picture: RemediaGenres.picture(of: tile.pictures, on: day))
            }
        }
    }
}

struct VisionWayCard: Identifiable, Hashable {
    let id: String
    let way: RemediaWayIn
    let count: Int
    let picture: URL?
}

struct VisionJourneyCard: Identifiable, Hashable {
    let key: String
    let name: String
    let line: String
    let picture: URL?
    var id: String { key }
}

/// Where Seerr's titles stand on the server, as the Apple TV works it out: what the page has, then
/// the server asked for the rest by id. nil when the server will not say: a title is never offered
/// as missing on a guess.
@MainActor
enum VisionSeerrPlacing {
    /// How many titles the server is asked about at once; the ids travel in one address.
    static let askedAtOnce = 150

    static func placed(_ listed: [RemediaSeerrTitle], own: [MediaItem], on server: JellyfinProvider) async -> [String: RemediaSeerrRows.Placing]? {
        let placed = RemediaSeerrRows.placed(listed, own: own, onServer: [], visible: nil)
        let rest = listed.filter { placed[$0.itemID] == .notHis || placed[$0.itemID] == .hidden }
        guard !rest.isEmpty else { return placed }
        var found: [MediaItem] = []
        for start in stride(from: 0, to: rest.count, by: askedAtOnce) {
            let run = rest[start..<min(start + askedAtOnce, rest.count)]
            guard let some = try? await server.ownedItems(matching: run.map(RemediaSeerrRows.match), limit: run.count) else { return nil }
            found += some
        }
        // ponytail: a library hidden from the sidebar is not told apart here (`visible` nil), so a title only
        // that library has is offered as his. Ask the shown libraries' ids as the Apple TV does if that shows.
        return RemediaSeerrRows.placed(listed, own: own, onServer: found, visible: nil)
    }
}

/// Reads the Discover page: the server's unwatched rows and the way-in cards, then Seerr's rows when
/// they come. Seerr never holds the rest up.
@MainActor
final class VisionDiscoverLoader: ObservableObject {
    @Published private(set) var topPicture: [MediaItem] = []
    @Published private(set) var topRows: [RemediaNetworkPage.Row] = []
    @Published private(set) var seerrRows: [RemediaNetworkPage.Row] = []
    @Published private(set) var networks: [RemediaNetworks.Tile] = []
    @Published private(set) var studios: [RemediaNetworks.Tile] = []
    @Published private(set) var isLoading = true
    @Published private(set) var error: String?
    /// The holiday's section and the year's, with the Search page's own switch rules.
    let extras = VisionHomeExtras()
    /// The server's unwatched titles. A test hands in its own.
    static var unplayed: @MainActor ([MediaLibrary], JellyfinProvider) async throws -> [RemediaNetworkTitle] = {
        try await RemediaDiscoverCatalog.unplayed(in: $0, of: $1)
    }
    /// The window's session the page was read for.
    private var session: Int?

    /// A switch of profile (`session` is the browse store's generation): the page as read is the user
    /// before's, and goes at once; a read of the user before that lands later is dropped.
    func load(libraries all: [MediaLibrary], session generation: Int,
              server: JellyfinProvider? = VisionHomeExtras.server) async {
        if generation != session {
            session = generation
            clear()
        }
        extras.follow(session: generation)
        guard let server else {
            isLoading = false
            return
        }
        let libraries = RemediaNetworkCatalog.libraries(all, of: server)
        async let extra: Void = extras.load(server: server, libraries: all, ignoringTheSwitch: true)
        await read(server: server, libraries: libraries, session: generation)
        _ = await extra
    }

    private func read(server: JellyfinProvider, libraries: [MediaLibrary], session generation: Int) async {
        let stale = { [weak self] in self?.session != generation }
        do {
            let found = try await Self.unplayed(libraries, server)
            guard !stale() else { return }
            let unwatched = RemediaDiscoverPage.unwatched(among: found)
            topRows = RemediaDiscoverPage.rows(of: unwatched)
            topPicture = RemediaDiscoverPage.topPicture(of: unwatched, day: RemediaDiscoverPage.day(Date()))
            error = nil
            let store = RemediaGenreStore.shared
            if store.serverID != server.id || (store.tiles.isEmpty && store.moods.isEmpty && store.journeys.isEmpty) {
                await store.bringUpToDate(of: server, in: libraries)
            }
            if let listing = try? await RemediaLibraryListing.shared.titles(of: server, in: libraries), !stale() {
                let tiles = RemediaNetworks.tiles(from: listing)
                networks = tiles.filter { $0.network.group == .service }
                studios = tiles.filter { $0.network.group == .studio }
            }
            guard !stale() else { return }
            isLoading = false
            let rows = await Self.seerr(server: server, own: unwatched.map(\.item))
            guard !stale() else { return }
            seerrRows = rows
        } catch where isCancellationError(error) {
        } catch {
            guard !stale() else { return }
            self.error = error.localizedDescription
            isLoading = false
        }
    }

    private func clear() {
        topPicture = []
        topRows = []
        seerrRows = []
        networks = []
        studios = []
        error = nil
        isLoading = true
    }

    private static func seerr(server: JellyfinProvider, own: [MediaItem]) async -> [RemediaNetworkPage.Row] {
        guard !own.isEmpty, RemediaSeerr.client != nil, let lists = await RemediaSeerrLists.shared.discover(),
              let placed = await VisionSeerrPlacing.placed(lists.all, own: own, on: server) else { return [] }
        return RemediaSeerrRows.rows(RemediaDiscoverPage.named(lists), placed: placed) { lists.pictures?.url($0, size: $1) }
    }
}
