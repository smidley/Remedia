// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaContinueWatching.swift
//  Remedia
//
//  Continue Watching as Remedia lists it: the ten titles watched last, and
//  a series once, by its episode watched last. Before, every episode in progress was listed, so
//  a household that starts many episodes of one show filled the row with it.
//

import Foundation

nonisolated enum RemediaContinueWatching {
    /// How many cards the row shows.
    static let limit = 10
    /// How many cards a library's own row shows: the fifteen watched last, on a movie library's page
    /// and a show library's alike, a show once, by its most recently watched episode.
    static let libraryLimit = 15
    /// How many titles to ask a server for, so ten are left once a series is listed once.
    static let fetchLimit = 40
    /// How many cards fit across the Apple TV's screen: four, where it was five. At five across,
    /// a card was smaller than the posters in the rows under it.
    static let across = 4

    /// A server's row as the app lists it: `limit` cards, ten on Home. A title with no watch date
    /// comes after the dated ones, in the order the server gave.
    static func listed(_ items: [MediaItem], limit: Int = RemediaContinueWatching.limit) -> [MediaItem] {
        var seen = Set<MediaItemRef>()
        return Array(latestFirst(items).filter { seen.insert($0.grandparentRef ?? $0.ref).inserted }.prefix(limit))
    }

    /// The title watched last first. Titles watched at the same moment keep the order given, and
    /// a title with no watch date comes after the dated ones.
    static func latestFirst(_ items: [MediaItem]) -> [MediaItem] {
        items.enumerated().sorted { a, b in
            let (x, y) = (a.element.userState.lastViewedAt ?? .distantPast, b.element.userState.lastViewedAt ?? .distantPast)
            return x == y ? a.offset < b.offset : x > y
        }.map(\.element)
    }

    // MARK: - The next episode of a show he is in the middle of

    /// A server's titles in progress and its next episodes as one list: Continue Watching also
    /// shows the next episode of a show the viewer is in the middle of.
    ///
    /// `items` is the titles in progress and then the next episodes, each next episode dated by
    /// its show's last watch. They are put in order of last watch and then cut at `limit`.
    /// Before, the list was cut first, with the titles in progress ahead: an account with `limit`
    /// of those (forty for Home, twenty-four for a library's page) had no next episode in any row.
    /// A show can be in both of the server's lists: an episode left part-watched, and the
    /// episode after a later one that was watched to its end. The row (`listed`) keeps what was
    /// watched last, and the episode in progress when both were watched at the same moment,
    /// since the titles in progress come first in `items`.
    ///
    /// `lists` is how many cards the row shows, for the log's line: ten on Home, and fifteen
    /// on a library's page, whose line says it is a library's.
    @MainActor
    static func joined(_ items: [MediaItem], limit: Int, lists: Int = RemediaContinueWatching.limit) -> [MediaItem] {
        let kept = Array(latestFirst(items).prefix(limit))
        note(line(sent: items, asked: limit, row: listed(kept, limit: lists), ofALibrary: lists != RemediaContinueWatching.limit))
        return kept
    }

    /// What the log says of a row, so a log sent from an Apple TV shows what its server answered:
    /// how many titles in progress and next episodes the server sent, and how many the row lists.
    /// Counts, and no title. A next episode is a title with no resume point: the server keeps an
    /// episode in progress out of its next episodes.
    static func line(sent: [MediaItem], asked: Int, row: [MediaItem], ofALibrary: Bool = false) -> String {
        func isNext(_ item: MediaItem) -> Bool { item.userState.viewOffset <= 0 }
        let next = sent.filter(isNext), inProgress = sent.count - next.count
        return "Continue Watching\(ofALibrary ? " of a library" : ""): the server sent \(inProgress) in progress\(inProgress >= asked ? " (all it was asked for)" : "")"
            + " and \(next.count) next episodes (\(next.filter { $0.userState.lastViewedAt == nil }.count) with no last watch);"
            + " the row lists \(row.count), \(row.filter(isNext).count) of them next episodes"
    }

    /// The server's next episodes as `ask` reads them, or nil with a line in the log that says
    /// why they could not be read: the row's own line cannot tell a server that failed from one
    /// that has none. Why is the error's domain and code (`DiagLog.describe`), which holds no
    /// address, so a log tells a server's error from a request that ran out of time or was
    /// cancelled.
    @MainActor
    static func nextEpisodes<Answer>(_ ask: () async throws -> Answer) async -> Answer? {
        do { return try await ask() } catch {
            note("Continue Watching: the server's next episodes could not be read: \(DiagLog.describe(error))")
            return nil
        }
    }

    /// Where the row's lines go: the app's log, unless a test listens.
    @MainActor static var note: (String) -> Void = { DiagLog.notice(.home, $0) }
}

extension JellyfinProvider {
    /// `known`, and the last watch of each show it does not date among the next episodes of `dtos`.
    ///
    /// A next episode stands in the row where its show's last watch puts it, and the provider
    /// reads that from the fifty episodes played last (`known`). Sixty episodes of one show
    /// played in two days and a half left a show watched three days ago with no date (measured
    /// on 12.4.0): its next episode came after every dated title, and an account with forty of
    /// those lost it. So a show the fifty do not date is asked about by itself: its episode
    /// played last, about a kilobyte. Nothing is asked when the fifty date every next episode.
    // ponytail: the first fifteen next episodes only. The server lists them by last watch and no
    // row shows more than fifteen cards, so a show past them keeps no date. Ask about more if a
    // row ever lists more.
    func remediaShowDates(for dtos: [JFItem], known: [String: Date]) async -> [String: Date] {
        let next = dtos.filter { $0.userData?.lastPlayedDate == nil }.compactMap(\.seriesId)
        let shows = Set(next.prefix(RemediaContinueWatching.libraryLimit)).filter { known[$0] == nil }
        guard !shows.isEmpty else { return known }
        let found = await BoundedFanOut.map(Array(shows)) { show in (show, await self.remediaLastWatch(ofShow: show)) }
        return found.reduce(into: known) { dates, answer in dates[answer.0] = answer.1 }
    }

    /// When an episode of the show was last watched to its end, as the server says it.
    private func remediaLastWatch(ofShow id: String) async -> Date? {
        let result: JFQueryResult? = try? await client.get("Items", [
            URLQueryItem(name: "parentId", value: id),
            URLQueryItem(name: "recursive", value: "true"),
            URLQueryItem(name: "includeItemTypes", value: "Episode"),
            URLQueryItem(name: "filters", value: "IsPlayed"),
            URLQueryItem(name: "sortBy", value: "DatePlayed"),
            URLQueryItem(name: "sortOrder", value: "Descending"),
            URLQueryItem(name: "limit", value: "1"),
            URLQueryItem(name: "enableImages", value: "false")
        ])
        return result?.items?.first?.userData?.lastPlayedDate.flatMap(JellyfinMediaMapper.parseDate)
    }
}
