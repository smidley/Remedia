// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaYearStore.swift
//  Remedia
//
//  The year of whoever is watching, kept for "Your 2026", the section at the turn of the year
//  that says what the user watched most. It is
//  read whenever the Networks row is asked for (`RemediaNetworkStore.alongside`): once the
//  servers have loaded, and then at most every ten minutes, as the servers load again. At no
//  other time: a watch mark does not make it ask. Out of its three weeks it asks nothing.
//
//  A Jellyfin server keeps each title's last play and no list of plays, so a title played again
//  in January has left the year that ended. Two things follow. The year that has ended is read
//  once: a reading made on or after 1 January is the year's answer until the 15th. And before it
//  asks, the store looks at what is kept for whoever is watching now, so a switch of profile and
//  back does not read the year again, and shrink it. One thing does read the ended year again:
//  a library hidden from the sidebar, or shown again. A hidden library's titles are not to stay
//  in the year until the 15th.
//
//  What a year is, is `RemediaYear`'s rule, and what the server is asked `RemediaYearCatalog`'s.
//

import Foundation

@MainActor
final class RemediaYearStore {
    static let shared = RemediaYearStore()

    static let key = "remediaYear"
    /// Where the year is kept: each saved user's under a key of its own, as the Networks row is.
    static var keptKey: String { RemediaProfiles.scoped(key) }

    /// The year in hand. nil with none: out of its three weeks, not read yet, or read and with
    /// no section (under the floor, or of no kind).
    private(set) var summary: RemediaYearSummary?
    /// The provider id of the server what is in hand, or kept, is of.
    private(set) var serverID: String?

    /// The sign-in of whoever is watching. Two users of one server have one id, so the sign-in
    /// itself says whose year this would be. The app's own unless a test sets another.
    var watching: () -> JellyfinProvider? = { RemediaNetworkStore.signedIn }
    /// Where the log's line of a reading goes. The app's log unless a test passes another.
    var note: (String) -> Void = { DiagLog.notice(.home, $0) }

    private let defaults: RemediaKeptRecords   // files under Caches for the app (RemediaKeptFiles), a test's suite for a test
    private let listing: RemediaLibraryListing
    private let changed: () -> Void
    /// How many times the year was asked for: an ask that a later one overtook sets nothing.
    private var asks = 0

    /// A few kilobytes: numbers, kinds' keys, pictures' addresses and the top show's item. Kept
    /// in a file under Caches (RemediaKeptFiles), which no sent log reads.
    private struct Kept: Codable {
        let server: String
        /// The first user's key is the app's plain one, which whoever signs in after a sign-out
        /// reads too: the record itself says whose year it is.
        let user: String
        let year: Int
        /// The day it was read on. A reading made once the year has ended is the year's answer.
        let read: Date
        /// The libraries it was read from, in order of their ids. A library hidden from the
        /// sidebar since, or shown again, makes it another year's answer.
        let libraries: [String]
        /// nil: read, and there is no section.
        let summary: RemediaYearSummary?
    }

    /// `signedIn` is the Jellyfin server signed in and its user: the registered one's, or at
    /// launch, before it is registered, the stored sign-in's. `changed` tells Home its rows
    /// changed. The app's own unless a test passes others.
    init(defaults: UserDefaults = .standard, listing: RemediaLibraryListing? = nil,
         signedIn: (() -> (server: String, user: String)?)? = nil, changed: (() -> Void)? = nil) {
        self.defaults = RemediaKeptFiles.records(for: defaults)
        self.listing = listing ?? .shared
        // Home draws its rows again on this one, as it does for the Networks row.
        self.changed = changed ?? { NotificationCenter.default.post(name: HomeRowSettings.changedNotification, object: nil) }
        let who: (server: String, user: String)?
        if let signedIn {
            who = signedIn()
        } else if let server = RemediaNetworkStore.signedIn {
            who = (server.id, server.userID)
        } else {
            who = JellyfinSession.account.map { ($0.providerID, $0.userID) }
        }
        // Home draws the section with its first frame. A reading with no section is taken too:
        // it says whose the kept answer is, so launch does not throw it away (`bringUpToDate`).
        if let who, let kept = kept(), kept.server == who.server, kept.user == who.user, kept.year == RemediaYearRow.year() {
            summary = kept.summary
            serverID = kept.server
        }
    }

    /// Reads the year again, of `libraries`, the film and TV libraries of `server` the sidebar
    /// shows. No server (signed out), no such library, or a day out of the three weeks: no year,
    /// and none kept. A reading that fails keeps the year as it was.
    func bringUpToDate(of server: JellyfinProvider?, in libraries: [MediaLibrary]) async {
        // At launch the Networks row is read before its server is registered. The stored sign-in
        // still names this year's server: that is not "signed out", and what is kept stays.
        if server == nil, let serverID, JellyfinSession.account?.providerID == serverID { return }
        // Asked as a user who has left (a request of that user's that came back after a switch of
        // profile): nothing is read as that user, and this ask does not overtake the next user's own.
        if let server, server !== watching() { return }
        asks += 1
        let mine = asks
        guard let server, !libraries.isEmpty, let day = RemediaYearRow.day(), let year = RemediaYear.showing(on: day) else {
            defaults.removeObject(forKey: Self.keptKey)
            return show(nil, of: server?.id)
        }
        // What is kept for whoever is watching now, read each time: after a switch of profile and
        // back nothing is in hand, and the year that has ended is not to be read again. Unless
        // it was read from other libraries than the sidebar shows now: a library hidden since is
        // not to stay in the year until the 15th, and the Networks row asks at once when one is
        // hidden or shown.
        let asked = RemediaYearCatalog.asked(of: libraries).sorted()
        if let kept = kept(), kept.server == server.id, kept.user == server.userID, kept.year == year, kept.libraries == asked,
           RemediaYear.hasEnded(year, by: kept.read) {
            return show(kept.summary, of: server.id)
        }

        // What a reading costs on an Apple TV is not known, so the log is told: counts and a
        // time. No title and no kind: what he watched is his own.
        let began = Date()
        func took() -> String { String(format: "%.1f s", Date().timeIntervalSince(began)) }
        // Together. The listing is not asked for afresh: the Genres row asks at this same moment,
        // and the two share one request.
        async let plays = RemediaYearCatalog.plays(of: year, in: libraries, of: server)
        async let listed = listing.titles(of: server, in: libraries)
        guard let reading = try? await plays, let titles = try? await listed else {
            return note("Your year: not read after \(took())")
        }
        let made = await Self.made(of: reading.plays, among: titles, year: year)
        guard mine == asks, server === watching() else { return }
        let count = libraries.count == 1 ? "1 library" : "\(libraries.count) libraries"
        let outcome = made.summary != nil ? "shown" : made.underTheFloor ? "under the floor" : "of no kind the app knows"
        note("Your year: \(reading.plays.count) titles of \(count) read in \(took()), \(outcome)")
        if reading.cut {
            note("Your year: a library's reading stopped at \(RemediaYearCatalog.pagesALibrary * RemediaYearCatalog.pageSize) titles")
        }
        // Kept with its day, also when there is no section: in January that is the year's answer.
        if let data = try? JSONEncoder().encode(Kept(server: server.id, user: server.userID, year: year, read: day, libraries: asked,
                                                     summary: made.summary)) {
            defaults.set(data, forKey: Self.keptKey)
        }
        show(made.summary, of: server.id)
    }

    /// A switch of profile: the year was the user's before, and so is a reading on its way. What
    /// is kept for that user's next start stays. Nothing is asked here: the Networks row asks
    /// again at the next reload of the servers, and the year with it.
    func forget() {
        asks += 1
        summary = nil
        serverID = nil
    }

    /// Off the main actor: a year can be thousands of plays, set against a listing of thousands.
    @concurrent
    private static func made(of plays: [RemediaYearPlay], among titles: [RemediaNetworkTitle], year: Int) async
        -> (summary: RemediaYearSummary?, underTheFloor: Bool) {
        let summary = RemediaYear.summary(of: plays, among: titles, year: year)
        return (summary, summary == nil && RemediaYear.watched(in: year, among: plays) < RemediaYear.floorHours * 3600)
    }

    /// What is kept for whoever is watching now.
    private func kept() -> Kept? {
        defaults.data(forKey: Self.keptKey).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }
    }

    private func show(_ made: RemediaYearSummary?, of server: String?) {
        let same = made == summary
        summary = made
        serverID = server
        // Home is told only when what it draws changed.
        if !same { changed() }
    }
}
