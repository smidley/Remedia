// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeasonStore.swift
//  Remedia
//
//  The holiday's titles for Home, which has the holiday's section too,
//  under its Continue Watching row. Home draws what is in hand and does not
//  read Discover's answer, so the titles the Search page asks for with its own rows are kept here
//  for Home: asked for whenever the Networks row is (`RemediaNetworkStore.alongside`), so once the
//  servers have loaded and then at most every ten minutes, and again when a watch mark changes.
//  They are kept on disk for the next launch, as that row is: Home draws the section with its
//  first frame, and nothing lands late under Continue Watching.
//
//  The section can be switched off in Settings (`isOn`), and the year's with it, which stands in
//  its place on Home at the turn of the year. Off, this store holds and asks nothing, and keeps
//  nothing for whoever is watching. What another saved user had kept stays on disk, not drawn.
//
//  Which titles is `RemediaSeasons`' rule and what the server is asked is `RemediaSeasonCatalog`'s,
//  for Home and for the Search page alike, so both feature the same ones. The large card is a film
//  not watched in the holiday's days: the read a watch mark brings moves it on to the next film,
//  and what is kept for the next launch is that read's.
//

import UIKit

@MainActor
final class RemediaSeasonStore {
    static let shared: RemediaSeasonStore = {
        let store = RemediaSeasonStore()
        store.followWatchState()
        return store
    }()

    static let key = "remediaSeasonTitles"
    /// Where the titles are kept: each saved user's under a key of its own, as the Networks row's are.
    static var keptKey: String { RemediaProfiles.scoped(key) }

    /// Settings, Appearance, Rows, Seasonal: whether Home has the holiday's section, and the year's, which stands in
    /// its place at the turn of the year (`RemediaSeasonRow.onHome`). On until it is switched off. The Apple
    /// TV's, not a user's: it holds for a profile that has no Settings too, and iCloud does not carry it.
    static let switchKey = "remediaSeasonOnHome"
    /// Off, nothing is held or asked for Home, what was kept for whoever is watching is removed, and Home
    /// is told at the press. The Search page's sections are its own and stay. On again, the titles are
    /// read at the press, of the server last asked: with none asked yet, at the next read of the servers.
    var isOn: Bool {
        get { defaults.object(forKey: Self.switchKey) as? Bool ?? true }
        set {
            guard newValue != isOn else { return }
            defaults.set(newValue, forKey: Self.switchKey)
            if newValue {
                _ = Task { await again() }
            } else {
                asks += 1   // titles on their way are for a section Home no longer has
                holiday = nil
                titles = []
                kept.removeObject(forKey: Self.keptKey)
            }
            // At the press, whatever was held: the year's section follows the switch with no titles of this store.
            changed()
        }
    }

    /// The holiday the titles are of. nil with none in hand.
    private(set) var holiday: RemediaHoliday?
    /// Its featured titles, the large card's first.
    private(set) var titles: [MediaItem] = []
    /// The provider id of the server they are of.
    private(set) var serverID: String?

    /// The sign-in of whoever is watching. Two users of one server have one id, so the sign-in
    /// itself says whose titles these would be. The app's own unless a test sets another.
    var watching: () -> JellyfinProvider? = { RemediaNetworkStore.signedIn }
    /// Where the log's line of a read goes. The app's log unless a test passes another.
    var note: (String) -> Void = { DiagLog.notice(.home, $0) }

    private let defaults: UserDefaults
    private let kept: RemediaKeptRecords   // the titles: files under Caches for the app (RemediaKeptFiles), a test's suite for a test
    private let changed: () -> Void
    /// How many times the titles were asked for: an ask that a later one overtook sets nothing.
    private var asks = 0
    /// The server and the libraries the titles were last asked of, for the ask a watch mark brings.
    private var last: (server: JellyfinProvider, libraries: [MediaLibrary])?
    private var hearing: NSObjectProtocol?
    private var turning: NSObjectProtocol?

    // The titles are kept whole, as the Networks row's tiles are, in a file of their own under Caches
    // (RemediaKeptFiles). Measured: 30 kB for 18 titles, so about 35 kB for the 21 a holiday can feature.
    private struct Kept: Codable {
        let server: String
        /// The holiday's name: a kept Thanksgiving is not drawn at Christmas.
        let holiday: String
        let titles: [MediaItem]
    }

    /// `signedIn` is the provider id of the Jellyfin server signed in: the registered one, or at
    /// launch, before it is registered, the stored sign-in's. `changed` tells Home its rows
    /// changed. The app's own unless a test passes others.
    init(defaults: UserDefaults = .standard, signedIn: (() -> String?)? = nil, changed: (() -> Void)? = nil) {
        self.defaults = defaults
        self.kept = RemediaKeptFiles.records(for: defaults)
        // Home draws its rows again on this one, as it does for the Networks row.
        self.changed = changed ?? { NotificationCenter.default.post(name: HomeRowSettings.changedNotification, object: nil) }
        let signedIn = signedIn?() ?? RemediaNetworkStore.signedIn?.id ?? JellyfinSession.account?.providerID
        if isOn, let data = kept.data(forKey: Self.keptKey), let kept = try? JSONDecoder().decode(Kept.self, from: data),
           kept.server == signedIn, let today = RemediaSeasonRow.holiday(), today.name == kept.holiday {
            holiday = today
            titles = kept.titles
            serverID = kept.server
        }
    }

    /// The holiday's featured titles as `server` lists them now, the large card's first, for Home
    /// and for the Search page alike. nil when the server could not be read: half a holiday would
    /// feature its lesser titles as its best. What a read costs on an Apple TV is not known, so
    /// the log is told under `name`, which says whose read it was: counts and a time, and no title.
    static func read(of holiday: RemediaHoliday, in libraries: [MediaLibrary], of server: JellyfinProvider,
                     saying name: String, note: (String) -> Void) async -> [MediaItem]? {
        let began = Date()
        func took() -> String { String(format: "%.1f s", Date().timeIntervalSince(began)) }
        guard let found = try? await RemediaSeasonCatalog.titles(of: holiday, in: libraries, of: server) else {
            note("\(name): not read after \(took())")
            return nil
        }
        // A film watched since the holiday's days began gives the large card up (`RemediaSeasonRow.began`).
        // Sorted off the main thread: a library's Christmas is tens of milliseconds of it.
        let featured = await RemediaSeasons.featured(of: found, holiday, since: RemediaSeasonRow.began())
        // The More card, which ends a row that does not show every title, is no title.
        let titles = featured.filter { !RemediaSeasons.isMore($0) }
        let episodes = titles.count { $0.kind == .episode }
        note("\(name): \(titles.count - episodes) films and series and \(episodes) episodes featured, "
             + "of \(found.tagged.count + found.named.count) found in \(took())")
        return featured
    }

    /// Reads the holiday's titles again, of `libraries`, the film and TV libraries of `server` the
    /// sidebar shows. No server (signed out), no such library, or no holiday near: no titles. A
    /// read that fails keeps the titles as they were.
    func bringUpToDate(of server: JellyfinProvider?, in libraries: [MediaLibrary]) async {
        // At launch the Networks row is read before its server is registered. The stored sign-in
        // still names these titles' server: that is not "signed out", and the kept titles stay.
        if server == nil, let serverID, JellyfinSession.account?.providerID == serverID { return }
        // Asked as a user who has left (a request of that user's that came back after a switch of
        // profile): nothing is read as that user, and this ask does not overtake the next user's own.
        if let server, server !== watching() { return }
        asks += 1
        let mine = asks
        last = server.map { ($0, libraries) }
        // Switched off in Settings: the server is asked nothing, and whom to ask is kept for the press that switches it on.
        guard isOn, let server, !libraries.isEmpty, let holiday = RemediaSeasonRow.holiday() else { return set(nil, [], of: server?.id) }
        guard let found = await Self.read(of: holiday, in: libraries, of: server, saying: "Season on Home", note: note),
              mine == asks, server === watching() else { return }
        set(holiday, found, of: server.id)
    }

    /// A watch mark changed. A card's menu reads its title's (Mark as Watched, Resume), and the
    /// Networks row's clock asks every ten minutes at most: so the titles are read again now, of
    /// the server and the libraries they were last read of, as the Search page's rows are.
    func again() async {
        guard let last, RemediaSeasonRow.holiday() != nil else { return }
        await bringUpToDate(of: last.server, in: last.libraries)
    }

    /// Hears a watch mark change, and the day change: the large card takes the day's film where Home draws it
    /// (`RemediaSeasons.turned`), so a Home left on screen past midnight is told to draw again. The app's own
    /// store does, and a test's when it says so.
    func followWatchState() {
        turning = NotificationCenter.default.addObserver(forName: UIApplication.significantTimeChangeNotification, object: nil,
                                                         queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.changed() }
        }
        hearing = NotificationCenter.default.addObserver(forName: .watchStateChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = Task { await self?.again() } }
        }
    }

    /// A switch of profile: the titles were the user's before, and so are titles on their way.
    /// What is kept for that user's next start stays. Nothing is asked here: the Networks row asks
    /// again at the next reload of the servers, and the holiday with it.
    func forget() {
        asks += 1
        holiday = nil
        titles = []
        serverID = nil
        last = nil
    }

    private func set(_ found: RemediaHoliday?, _ featured: [MediaItem], of server: String?) {
        let found = featured.isEmpty ? nil : found
        let same = found == holiday && featured == titles
        holiday = found
        titles = featured
        serverID = server
        if let server, let found, let data = try? JSONEncoder().encode(Kept(server: server, holiday: found.name, titles: featured)) {
            kept.set(data, forKey: Self.keptKey)
        } else {
            kept.removeObject(forKey: Self.keptKey)
        }
        // Home is told only when what it draws changed.
        if !same { changed() }
    }
}
