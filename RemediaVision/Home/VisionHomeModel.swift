// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// One block of Home, top to bottom.
enum VisionHomeSection: Hashable {
    case continueWatching(MediaHub)
    case holiday
    case year
    case findSomethingToWatch
    case shelf(MediaHub)
    case networks
}

/// What Home lists and in which order, as the Apple TV does: Continue Watching, then the
/// holiday's section (or "Your year" at the turn of the year) right under it, then the other
/// rows, and the Networks row last.
enum VisionHomeModel {
    /// Continue Watching as the Apple TV lists it: the ten titles watched last, a show once. The
    /// merged row already carries the next episode of a show in progress, dated by its last watch.
    static func continueWatching(_ items: [MediaItem]) -> [MediaItem] {
        RemediaContinueWatching.listed(items)
    }

    static func sections(rows: [MediaHub], showsHolidayOrYear: Bool, offersFunnel: Bool, showsNetworks: Bool) -> [VisionHomeSection] {
        // Under Continue Watching: the holiday's section or the year, then Find Something to Watch.
        var under: [VisionHomeSection] = showsHolidayOrYear ? [.holiday, .year] : []
        if offersFunnel { under.append(.findSomethingToWatch) }
        var sections: [VisionHomeSection] = []
        var placed = false
        for hub in rows {
            let isContinue = hub.id == BrowseStore.continueWatchingID || hub.isContinueWatchingFamily
            sections.append(isContinue ? .continueWatching(hub) : .shelf(hub))
            if isContinue, !placed {
                sections += under
                placed = true
            }
        }
        // With no Continue Watching row they stand first, under the hero.
        if !placed { sections.insert(contentsOf: under, at: 0) }
        if showsNetworks { sections.append(.networks) }
        return sections
    }
}

/// The titles of Home's holiday section, "Your year" and the Networks row. Read through the same
/// core catalogs the Apple TV reads, off the main thread, for the server and libraries Home shows.
@MainActor
final class VisionHomeExtras: ObservableObject {
    struct Holiday {
        let holiday: RemediaHoliday
        /// The large card: a film. nil when the holiday has none.
        let large: MediaItem?
        let row: [MediaItem]
    }

    /// The Settings switch for the holiday's section and the year's, on unless switched off.
    static let seasonalKey = "remediaSeasonOnHome"
    static var seasonalIsOn: Bool { UserDefaults.standard.object(forKey: seasonalKey) as? Bool ?? true }

    @Published private(set) var holiday: Holiday?
    @Published private(set) var year: RemediaYearSummary?
    @Published private(set) var networks: [RemediaNetworks.Tile] = [] {
        didSet { Self.homeHasNetworks = !networks.isEmpty }
    }

    /// Whether Home has a Networks row to show or hide, as last read: Settings lists the Networks
    /// switch only then, as the Apple TV does (`RemediaNetworkRow.homeHasNetworks`).
    private(set) static var homeHasNetworks = false

    static var server: JellyfinProvider? {
        MediaProviderRegistry.shared.secondaryProviders.lazy.compactMap { $0 as? JellyfinProvider }.first
    }

    func clear() {
        holiday = nil
        year = nil
        networks = []
    }

    /// What one read finds.
    struct Read {
        var holiday: Holiday?
        var year: RemediaYearSummary?
        var networks: [RemediaNetworks.Tile] = []
    }

    /// The read: the holiday's titles and the whole library's listing, side by side. A test hands in its own.
    static var read: @MainActor (_ server: JellyfinProvider, _ libraries: [MediaLibrary], _ ignoringTheSwitch: Bool,
                                 _ readsYear: Bool) async -> Read = { server, libraries, ignoringTheSwitch, readsYear in
        let env = ProcessInfo.processInfo.environment
        let region = Locale.current.region?.identifier
        let now = Date.now
        async let season = readHoliday(libraries: libraries, server: server, now: now, env: env, region: region, ignoringTheSwitch: ignoringTheSwitch)
        async let listing = readListing(libraries: libraries, server: server, now: now, env: env, ignoringTheSwitch: ignoringTheSwitch,
                                        readsYear: readsYear)
        let (found, read) = await (season, listing)
        return Read(holiday: found, year: read.year, networks: read.networks)
    }

    /// The window's session the sections were read for.
    private var session: Int?

    /// A switch of profile: what was read is the user before's, and goes at once, before the next
    /// user's read lands (the Apple TV forgets its season and year stores at a switch). A read of the
    /// user before that lands later is dropped.
    func follow(session generation: Int) {
        guard generation != session else { return }
        session = generation
        clear()
    }

    /// `ignoringTheSwitch`: the Search page keeps the holiday's section and the year's when Home's switch is off.
    /// `readsYear`: false at a watch mark, which leaves the year as read: its reading is the whole
    /// library, and the Apple TV's year is not read again at one either.
    func load(server: JellyfinProvider?, libraries: [MediaLibrary], ignoringTheSwitch: Bool = false,
              readsYear: Bool = true) async {
        let libraries = server.map { RemediaNetworkCatalog.libraries(libraries, of: $0) } ?? []
        guard let server, !libraries.isEmpty else { return clear() }
        let asked = session
        let found = await Self.read(server, libraries, ignoringTheSwitch, readsYear)
        guard !Task.isCancelled, asked == session else { return }
        holiday = found.holiday
        if readsYear { year = found.year }
        networks = found.networks
    }

    private static func readHoliday(libraries: [MediaLibrary], server: JellyfinProvider, now: Date,
                                    env: [String: String], region: String?, ignoringTheSwitch: Bool) async -> Holiday? {
        guard seasonalIsOn || ignoringTheSwitch, let day = RemediaSeasons.today(now: now, environment: env),
              let holiday = RemediaSeasons.holiday(on: day, region: region),
              let found = try? await RemediaSeasonCatalog.titles(of: holiday, in: libraries, of: server) else { return nil }
        let began = RemediaSeasons.began(holiday, on: day, region: region)
        return Self.holiday(holiday, featuring: await RemediaSeasons.featured(of: found, holiday, since: began))
    }

    /// The section of `featured` (`RemediaSeasons.featured`): the large card is a film, and a holiday
    /// with none has its row alone. The row ends in the More card when the holiday has more titles
    /// than the section shows. nil with no title.
    static func holiday(_ holiday: RemediaHoliday, featuring featured: [MediaItem]) -> Holiday? {
        guard featured.contains(where: { !RemediaSeasons.isMore($0) }) else { return nil }
        guard let first = featured.first, first.kind == .movie else { return Holiday(holiday: holiday, large: nil, row: featured) }
        return Holiday(holiday: holiday, large: first, row: Array(featured.dropFirst()))
    }

    /// Where a card of the holiday's row goes when it is the More card: the holiday's page. nil for a
    /// title, and with no server to read the page from.
    static func route(ofMore item: MediaItem, providerID: String) -> VisionRoute? {
        guard !providerID.isEmpty else { return nil }
        return RemediaSeasons.holiday(ofMore: item).map { .season($0, providerID: providerID) }
    }

    /// The Networks and Studios rows' tiles, read as the Apple TV reads them (`RemediaNetworkStore`):
    /// the titles of each known studio, which name their studios. A plain listing names none.
    static func networkTiles(of server: JellyfinProvider, in libraries: [MediaLibrary]) async -> [RemediaNetworks.Tile] {
        RemediaNetworks.tiles(from: (try? await RemediaNetworkCatalog.titles(in: libraries, of: server,
                                                                             from: RemediaNetworks.studioNames, lean: true)) ?? [])
    }

    private static func readListing(libraries: [MediaLibrary], server: JellyfinProvider, now: Date,
                                    env: [String: String], ignoringTheSwitch: Bool,
                                    readsYear: Bool) async -> (year: RemediaYearSummary?, networks: [RemediaNetworks.Tile]) {
        guard let listing = try? await RemediaNetworkCatalog.listing(in: libraries, of: server) else { return (nil, []) }
        let tiles = await networkTiles(of: server, in: libraries).filter { $0.network.group == .service }
        var summary: RemediaYearSummary?
        if readsYear, seasonalIsOn || ignoringTheSwitch, let year = RemediaYear.showing(now: now, environment: env),
           let reading = try? await RemediaYearCatalog.plays(of: year, in: libraries, of: server) {
            summary = RemediaYear.summary(of: reading.plays, among: listing, year: year)
        }
        return (summary, tiles.count >= RemediaNetworks.networksForHomesRow ? tiles : [])
    }
}
