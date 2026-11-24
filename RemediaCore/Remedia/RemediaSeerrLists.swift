// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeerrLists.swift
//  Remedia
//
//  What Seerr lists for a network: what is popular on it, what is new, and what is rated
//  highest. Titles the library does not have come from the user's own Seerr server.
//  A network's page draws three rows from these. Seerr is asked once for a visit of the page,
//  the page waits two seconds for its rows and no longer, and what Seerr answers is kept for
//  fifteen minutes. A visit that began without Seerr's rows stays without them: a page does not
//  change under the user.
//
//  And a network's whole list: every title available on the network, also those that are not on
//  the server yet, in alphabetical order. Seerr sorts by a title's original name only, and 1,058 of
//  Netflix's 2,938 titles are shown under another name, so the page sorts the list itself and needs
//  all of it: the popular list, every page. It is read once and kept while the app runs. The read
//  shares Seerr's connections with every other request, so a wait that runs out while one is under
//  way begins no quiet time: the read may be what made the answer late.
//
//  And what Seerr lists for Discover: the five lists its own Discover page opens with. Discover
//  is where everything can be found, much like what Seerr shows by default. The sidebar keeps
//  Discover's page, so those are given at once when they are in hand, and renewed behind that.
//
//  And what Seerr lists of a genre or a mood, two of the Search page's other ways of finding
//  content, for the More to Request row of its page: its films and its series that are out and
//  liked. Kept and waited for as a network's lists are, under a key of its own.
//
//  And Seerr's matches for a search: a search also finds the titles in Seerr that are available
//  to request. Asked once for each query and kept by nobody. The search page does not wait for
//  them, so they have no patience: only a failure begins the quiet time.
//

import Foundation

/// One title of a Seerr list.
nonisolated struct RemediaSeerrTitle: Hashable, Sendable {
    /// TMDB's number for it. A film and a series can share one.
    let tmdb: Int
    let isFilm: Bool
    let title: String
    /// "2019-05-06", as Seerr gives it.
    let released: String?
    let overview: String?
    /// A file name of TMDB's, such as "/abc.jpg".
    let posterPath: String?
    let backdropPath: String?
    let popularity: Double
    /// TMDB's, 0 to 10.
    let rating: Double?
    /// Seerr's own word on the title: 2 requested, 3 being fetched, 4 partly on the server, 5 on it.
    let status: Int?
    let tvdb: Int?
    let imdb: String?
    /// How many voted for `rating`. nil when Seerr does not say.
    var votes: Int?

    var year: Int? { released.flatMap { Int($0.prefix(4)) } }
    /// "tv:1399", "movie:603": the id the app gives a TMDB title (`TMDBMediaMapper.encodeItemID`).
    var itemID: String { "\(isFilm ? "movie" : "tv"):\(tmdb)" }
}

nonisolated enum RemediaSeerrQuery {
    enum Row: String, CaseIterable, Sendable { case popular, new, topRated }

    /// A row of Top Rated counts a title from this many votes. Without a floor, one vote of ten leads it.
    static let votesForTopRated = 200

    /// Where Seerr lists `row` for `network`, as of `now`. A service's are series and a film
    /// studio's are films: Seerr lists no films by network and no series by studio.
    static func request(_ row: Row, of network: RemediaNetwork, now: Date, page: Int = 1) -> (path: String, query: [URLQueryItem]) {
        let films = network.group == .studio
        var query = [URLQueryItem(name: films ? "studio" : "network", value: String(network.tmdb)),
                     URLQueryItem(name: "page", value: String(page)),
                     URLQueryItem(name: "sortBy", value: row == .topRated ? "vote_average.desc" : "popularity.desc")]
        switch row {
        case .popular: break
        case .new:
            // The last twelve months, and nothing later than today: Seerr lists what is still to come too.
            let dated = films ? "primaryReleaseDate" : "firstAirDate"
            let aYearAgo = utc.date(byAdding: .month, value: -12, to: now) ?? now
            query += [URLQueryItem(name: dated + "Gte", value: day(aYearAgo)), URLQueryItem(name: dated + "Lte", value: day(now))]
        case .topRated:
            query.append(URLQueryItem(name: "voteCountGte", value: String(votesForTopRated)))
        }
        return (films ? "discover/movies" : "discover/tv", query + (range(films: films) ?? []))
    }

    /// What a list Seerr can filter by certification is asked with, for the user who is watching:
    /// nothing more with no rating limit, else the range inside the limit. nil: no certificate is
    /// inside it, and the list is not asked for. Measured on Seerr 3.5.2: `discover/movies` and
    /// `discover/tv` take these, alone or with a studio or a network. The filter is not exact
    /// (a series can carry several ratings, and any one matches), so each title is still judged.
    ///
    /// `ceiling` is a list's own highest certificate (a mood's recipe has one): the range is then
    /// the stricter of it and the user's limit. With nobody's limit it runs from the ladder's
    /// lowest to the ceiling: measured, `certificationLte` alone lets in a title nobody rated. A
    /// ceiling that is not on the kind's ladder is no ceiling.
    static func range(films: Bool, atMost ceiling: String? = nil, under limits: RemediaSeerrLimits = .shared) -> [URLQueryItem]? {
        let ladder = films ? RemediaProfileLimits.filmLadder : RemediaProfileLimits.seriesLadder
        var ask = limits.asks(films: films)
        if let top = ceiling.flatMap(ladder.firstIndex(of:)) {
            switch ask {
            case .everything: ask = .between(ladder[0], ladder[top])
            case .between(let lowest, let highest): ask = .between(lowest, ladder[min(top, ladder.firstIndex(of: highest) ?? top)])
            case .nothing: break
            }
        }
        switch ask {
        case .everything: return []
        case .between(let lowest, let highest):
            return [URLQueryItem(name: "certificationCountry", value: "US"), URLQueryItem(name: "certificationGte", value: lowest),
                    URLQueryItem(name: "certificationLte", value: highest)]
        case .nothing: return nil
        }
    }

    /// The lists Discover draws, in its rows' order: the ones Seerr's own Discover page opens with.
    enum Discover: String, CaseIterable, Sendable {
        case trending, popularMovies, popularSeries, upcomingMovies, upcomingSeries

        /// Where Seerr lists it. Measured on Seerr 3.5.2: each answers a plain user, twenty a page.
        var path: String {
            switch self {
            case .trending: "discover/trending"
            case .popularMovies: "discover/movies"
            case .popularSeries: "discover/tv"
            case .upcomingMovies: "discover/movies/upcoming"
            case .upcomingSeries: "discover/tv/upcoming"
            }
        }

        /// Whether the list holds films or series. nil: it mixes them, and each entry says which it is.
        var films: Bool? {
            switch self {
            case .trending: nil
            case .popularMovies, .upcomingMovies: true
            case .popularSeries, .upcomingSeries: false
            }
        }

        /// What the list is asked with, for the user who is watching. nil: it is not asked for.
        /// Seerr cannot hold Trending or either Upcoming list to a rating (measured: it answers
        /// 400 to the range), and most of what they list is unrated or over any limit. So a user
        /// whose titles are judged has the two Popular lists, asked for inside the limit.
        func query(under limits: RemediaSeerrLimits = .shared) -> [URLQueryItem]? {
            let page = [URLQueryItem(name: "page", value: "1")]
            guard limits.judges else { return page }
            guard let films, self == .popularMovies || self == .popularSeries else { return nil }
            return RemediaSeerrQuery.range(films: films, under: limits).map { page + $0 }
        }
    }

    /// More to Request, on a genre's page or a mood's: what Seerr lists of it that is out and liked,
    /// the most popular first.
    enum More {
        /// TMDB's score, 0 to 10, a title is listed from.
        static let score = 7.0
        /// And the votes behind that score. Measured on Seerr 3.5.2, 2026-11-13: with a thousand
        /// every family lists twenty-one films or more. Of series a thousand leave Documentary five
        /// and Western six, and three hundred 39 and 20.
        static let filmVotes = 1000
        static let seriesVotes = 300
        /// The pages asked of each kind, twenty titles a page. The row is twenty of the titles the
        /// library lacks. Measured: a page past a list's last is answered with no titles, and no error.
        static let pages = 2

        /// What one kind's list is asked with: a genre family's is its genres and nothing more, and
        /// a mood's is its recipe (`RemediaMoods`): genres, keywords, or both.
        struct Ask: Hashable, Sendable {
            /// TMDB's ids: any of them, or with `all` every one. None: the list is asked for by its keywords alone.
            var genres: [Int] = []
            var all = false
            /// TMDB's keyword ids, for what a title is about: any of them.
            var keywords: [Int] = []
            /// Genres a title of the list must not have. Seerr answers 400 to `withoutGenres`
            /// (measured on 3.5.2), so the app leaves these out itself, by the `genreIds` each
            /// result carries (`RemediaSeerrPage.without`).
            var never: [Int] = []
            /// The list's own highest certificate, a United States one. nil: any.
            var atMost: String?
            var score = More.score
        }

        /// Where Seerr lists the films, or the series, of a genre or a mood as of `now`, inside the
        /// limit of the user who is watching (`range`). nil where it has nothing to ask for of that
        /// kind (Seerr has no such genre for the family, or the mood has no recipe that reads right
        /// there), and where no certificate is inside that limit. Measured on Seerr 3.5.2,
        /// 2026-11-14: genres, keywords, the two floors and the range are taken together. And on
        /// 2026-11-16: keywords with no genre are answered too, which is how a mood whose rule names
        /// no genre is asked for.
        static func request(films: Bool, of way: RemediaWayIn, page: Int, now: Date) -> (path: String, query: [URLQueryItem])? {
            guard let ask = films ? way.films : way.series, !(ask.genres.isEmpty && ask.keywords.isEmpty),
                  let range = RemediaSeerrQuery.range(films: films, atMost: ask.atMost) else { return nil }
            func joined(_ ids: [Int], by mark: String) -> String { ids.map(String.init).joined(separator: mark) }
            // To Seerr a bar is "or" and a comma "and". The client encodes them, and Seerr refuses a bar bare.
            var query = ask.genres.isEmpty ? [] : [URLQueryItem(name: "genre", value: joined(ask.genres, by: ask.all ? "," : "|"))]
            query += [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "sortBy", value: "popularity.desc"),
                URLQueryItem(name: "voteAverageGte", value: String(format: "%g", ask.score)),
                URLQueryItem(name: "voteCountGte", value: String(films ? filmVotes : seriesVotes)),
                // Nothing later than today: Seerr lists what is still to come too.
                URLQueryItem(name: (films ? "primaryReleaseDate" : "firstAirDate") + "Lte", value: day(now)),
            ]
            if !ask.keywords.isEmpty { query.append(URLQueryItem(name: "keywords", value: joined(ask.keywords, by: "|"))) }
            return (films ? "discover/movies" : "discover/tv", query + range)
        }
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// "2026-11-12", in UTC.
    private static func day(_ date: Date) -> String {
        let parts = utc.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

@MainActor
final class RemediaSeerrLists {
    static let shared = RemediaSeerrLists()
    /// An answer is kept this long.
    static let lifetime: TimeInterval = 900
    /// After a wait that ran out, or a failure, no page waits on Seerr for this long.
    static let quiet: TimeInterval = 300
    /// How long a page's list of every title may take to be made, in seconds: what one request to Seerr is given.
    static let listWait: TimeInterval = 30

    nonisolated struct Lists: Sendable, Equatable {
        let popular, new, topRated: [RemediaSeerrTitle]
        /// How many titles Seerr lists for the network in all.
        let total: Int
        /// How the pictures of these titles come. Asked with the lists.
        var pictures: RemediaSeerrPictures.Way?
        /// How many pages the popular list has: `popular` is the first of them.
        var pages = 1
        /// A genre's films and its series, or a mood's, for More to Request. A network's lists have neither.
        var films: [RemediaSeerrTitle] = []
        var series: [RemediaSeerrTitle] = []
    }

    /// What asks Seerr for the lists kept under one key, as of a time.
    private typealias Fetch = @Sendable (RemediaSeerrClient, Date) async -> Lists?

    /// Seerr's lists for Discover, and how their pictures come.
    nonisolated struct Discovered: Sendable, Equatable {
        let lists: [RemediaSeerrQuery.Discover: [RemediaSeerrTitle]]
        var pictures: RemediaSeerrPictures.Way?

        /// Every list's titles, in the rows' order.
        var all: [RemediaSeerrTitle] { RemediaSeerrQuery.Discover.allCases.flatMap { lists[$0] ?? [] } }
    }

    /// Seerr's matches for one query: films and series, in Seerr's order.
    nonisolated struct Searched: Sendable, Equatable {
        let titles: [RemediaSeerrTitle]
        var pictures: RemediaSeerrPictures.Way?
    }

    private let client: () -> RemediaSeerrClient?
    private let now: () -> Date
    private let patience: @Sendable () async -> Void
    private let listPatience: @Sendable () async -> Void

    /// By network key, by a genre's key with "genre." before it, and by a mood's with "mood." (`RemediaWayIn.lists`).
    private var kept: [String: (lists: Lists, at: Date)] = [:]
    private var asking: [String: Task<Lists?, Never>] = [:]
    /// What each visit was given. A visit given nothing is here too.
    private var visits: [String: Lists?] = [:]
    /// A network's whole list by network key, with when it was read.
    // ponytail: kept in memory for as long as the app runs, one for each network he opened: about 2 MB of text
    // for the largest (2,938 titles). Drop the oldest, or keep them on disk, if either the memory or the first
    // visit's wait shows.
    private var wholes: [String: (titles: [RemediaSeerrTitle], at: Date)] = [:]
    private var reading: [String: Task<[RemediaSeerrTitle]?, Never>] = [:]
    /// The networks whose whole list could not be read, each with the time it is next asked for.
    private var leftAlone: [String: Date] = [:]
    /// The whole list each visit was given. A visit given none is here too.
    private var given: [String: [RemediaSeerrTitle]?] = [:]
    private var discovered: (lists: Discovered, at: Date)?
    /// How many searches were asked: the newest is the one the page waits on.
    private var searches = 0
    private var discovering: Task<Discovered?, Never>?
    private var quietUntil: Date?
    /// Goes up when the connection changes. An answer asked for under an earlier number is not this connection's.
    private var connection = 0
    private var hearing: NSObjectProtocol?

    init(client: (() -> RemediaSeerrClient?)? = nil, now: @escaping () -> Date = Date.init,
         patience: (@Sendable () async -> Void)? = nil, listPatience: (@Sendable () async -> Void)? = nil) {
        self.client = client ?? { RemediaSeerr.client }
        self.now = now
        self.patience = patience ?? { try? await Task.sleep(for: .seconds(2)) }
        self.listPatience = listPatience ?? { try? await Task.sleep(for: .seconds(Self.listWait)) }
        hearing = NotificationCenter.default.addObserver(forName: RemediaSeerr.changedNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.drop() }
        }
    }

    /// The network's lists for one visit of its page: the same answer every time during the visit.
    /// nil: this visit draws the library's rows.
    func lists(of network: RemediaNetwork, visit: String) async -> Lists? {
        await lists(under: network.key, visit: visit, asked: RemediaSeerrQuery.range(films: network.group == .studio) != nil) { client, now in
            await Self.fetch(network, from: client, now: now)
        }
    }

    /// What Seerr lists of a genre, or of a mood, for one visit of its page: its films and its
    /// series that are out and liked (`RemediaSeerrQuery.More`). Kept, shared, given once a visit
    /// and silenced by the quiet time exactly as a network's lists are. nil: this visit has no
    /// More to Request.
    func more(of way: RemediaWayIn, visit: String) async -> Lists? {
        // Nothing to ask for where no certificate is inside this user's limit, and of a mood with no recipe.
        let asked = [true, false].contains { RemediaSeerrQuery.More.request(films: $0, of: way, page: 1, now: now()) != nil }
        return await lists(under: way.lists, visit: visit, asked: asked) { client, now in
            await Self.fetchMore(way, from: client, now: now)
        }
    }

    /// The lists kept under `key` for one visit, which `fetch` asks Seerr for.
    private func lists(under key: String, visit: String, asked: Bool, fetch: @escaping Fetch) async -> Lists? {
        if let given = visits[visit] { return given }
        let connection = connection
        let lists = await answer(for: key, asked: asked, fetch: fetch)
        guard connection == self.connection else { return nil }
        if let given = visits[visit] { return given }
        visits.updateValue(lists, forKey: visit)
        return lists
    }

    /// The page is opened anew: its next visit is another one.
    func forget(visit: String) {
        visits.removeValue(forKey: visit)
        given.removeValue(forKey: visit)
    }

    /// The page's patience, begun now. It is what a page waits for Seerr's rows in all: for these
    /// lists, and for its server to say which of their titles it has.
    func waiting() -> Task<Void, Never> {
        let patience = patience
        return Task { await patience() }
    }

    /// The visit draws the library's rows after all: Seerr listed its titles, and the rows made of
    /// them were not ready in time. It stays that way, as a visit that Seerr was late for does.
    /// No quiet time follows: Seerr did answer.
    func leave(visit: String) {
        visits.updateValue(Lists?.none, forKey: visit)
    }

    /// A list's patience, begun now: what a page's list of every title may take to be made.
    func waitingForAList() -> Task<Void, Never> {
        let patience = listPatience
        return Task { await patience() }
    }

    /// The visit lists the library's titles after all: its list of every title could not be made,
    /// or was not made in time. It stays that way for the visit, so a list does not grow under
    /// him. A read that is still going is kept when it ends, and the next visit has it.
    func leaveList(visit: String) {
        given.updateValue([RemediaSeerrTitle]?.none, forKey: visit)
    }

    /// Whether the visit has been given no whole list: its read failed, or its list was left.
    func listsTheLibrarys(visit: String) -> Bool {
        if case .some(.none) = given[visit] { true } else { false }
    }

    /// What `work` gives when it is done before `patience` runs out, else nil. Neither is
    /// cancelled: work that ends late is there for the next visit.
    nonisolated static func first<Value: Sendable>(_ work: Task<Value, Never>, before patience: Task<Void, Never>) async -> Value? {
        let (arrivals, arrive) = AsyncStream<Value?>.makeStream()
        Task { arrive.yield(await work.value) }
        Task {
            await patience.value
            arrive.yield(nil)
        }
        for await first in arrivals { return first }
        return nil
    }

    // MARK: - Discover

    /// Seerr's lists for Discover. nil: the page draws the library's rows alone.
    ///
    /// The sidebar keeps Discover's page, and the page asks again each time it is back on screen.
    /// So lists in hand are given at once, whatever their age: the page does not wait on Seerr
    /// twice, and its rows are not swapped while he looks at them. Old ones are asked for again
    /// behind that, and the next time has the new ones. When that ask fails the lists in hand go,
    /// and the next time is without Seerr's rows. With none in hand the page waits its patience,
    /// as a network's page does, and a wait that runs out begins the quiet time.
    func discover() async -> Discovered? {
        guard let client = client() else { return nil }
        let quiet = quietUntil.map { now() < $0 } ?? false
        if let discovered {
            if now().timeIntervalSince(discovered.at) >= Self.lifetime, discovering == nil, !quiet { askDiscover(of: client) }
            return discovered.lists
        }
        if quiet { return nil }
        let connection = connection
        let came = await Self.first(discovering ?? askDiscover(of: client), before: waiting())
        // The connection changed while this waited: nothing of it is this connection's, the quiet time included.
        guard connection == self.connection else { return nil }
        if let lists = came ?? nil { return lists }
        // Late beside a whole list's read, or while its titles are judged: see `answer(for:)`.
        if case .none = came, !reading.isEmpty || RemediaSeerrLimits.shared.isJudging { return nil }
        quietUntil = now().addingTimeInterval(Self.quiet)
        return nil
    }

    @discardableResult
    private func askDiscover(of client: RemediaSeerrClient) -> Task<Discovered?, Never> {
        let connection = connection
        let task = Task { () -> Discovered? in
            let lists = await Self.fetchDiscover(from: client)
            guard connection == self.connection else { return nil }
            discovering = nil
            if let lists {
                discovered = (lists, now())
            } else {
                // Lists that cannot be renewed are not shown for ever.
                discovered = nil
                quietUntil = now().addingTimeInterval(Self.quiet)
            }
            return lists
        }
        discovering = task
        return task
    }

    /// The five lists and how their pictures come, asked for together. One that fails fails the lot.
    private nonisolated static func fetchDiscover(from client: RemediaSeerrClient) async -> Discovered? {
        async let pictures = RemediaSeerrPictures.way(of: client)
        let lists = await withTaskGroup(of: (RemediaSeerrQuery.Discover, [RemediaSeerrTitle]?).self) { group in
            for list in RemediaSeerrQuery.Discover.allCases {
                guard let query = list.query() else { continue }   // not asked for this user: no row
                group.addTask {
                    let page: RemediaSeerrPage? = try? await client.get(list.path, query)
                    if let page { await RemediaSeerrPage.judge([page], films: list.films, by: client) }
                    return (list, page?.titles(films: list.films))
                }
            }
            var found: [RemediaSeerrQuery.Discover: [RemediaSeerrTitle]]? = [:]
            for await (list, titles) in group {
                if let titles { found?[list] = titles } else { found = nil }
            }
            return found
        }
        guard let lists, let pictures = await pictures else { return nil }
        return Discovered(lists: lists, pictures: pictures)
    }

    // MARK: - A network's whole list

    /// The network's whole list for one visit of its page: every title Seerr lists for it, each
    /// once, in the popular list's order. The same answer every time during the visit.
    /// nil: the visit lists the library's titles.
    ///
    /// A list in hand is given at once whatever its age, so a page opened again does not wait on
    /// Seerr twice. An old one is read again behind that, and a later visit has the new one, as
    /// with Discover's lists. Nothing is read for a visit whose rows are the library's. A read that
    /// fails gives nil, and the network's list is then not asked for again for the quiet time.
    func everything(of network: RemediaNetwork, visit: String) async -> [RemediaSeerrTitle]? {
        // For a user whose titles are judged it is read too, not judged: the page judges a
        // batch at a time as it is scrolled (`RemediaJudgedList`).
        if let had = given[visit] { return had }
        // `lists` keeps for the visit that it was given none, so nothing is recorded here for that.
        guard let rows = await lists(of: network, visit: visit) else { return nil }
        if let had = given[visit] { return had }
        let connection = connection
        let titles = await whole(of: network, after: rows)
        // The connection changed while this waited: nothing of it is this connection's.
        guard connection == self.connection else { return nil }
        if let had = given[visit] { return had }
        given.updateValue(titles, forKey: visit)
        return titles
    }

    /// Has Seerr's titles among `items` judged against the limits of the user who is watching,
    /// those not judged yet: one request a title, six at once. The library's own are the
    /// server's to judge. Nothing is asked for a user whose titles are not judged.
    func judge(_ items: [MediaItem]) async {
        guard RemediaSeerrLimits.shared.judges, let client = client() else { return }
        let titles = items.compactMap { item -> RemediaSeerrTitle? in
            guard item.ref.providerID == RemediaSeerrRows.providerID else { return nil }
            let parts = item.ref.itemID.split(separator: ":")
            guard parts.count == 2, let tmdb = Int(parts[1]) else { return nil }
            return RemediaSeerrTitle(tmdb: tmdb, isFilm: parts[0] == "movie", title: item.title, released: nil, overview: nil,
                                     posterPath: nil, backdropPath: nil, popularity: 0, rating: nil, status: nil, tvdb: nil, imdb: nil)
        }
        guard !titles.isEmpty else { return }
        await RemediaSeerrLimits.shared.judge(titles) { title in
            let details: RemediaSeerrDetails? = try? await client.get("\(title.isFilm ? "movie" : "tv")/\(title.tmdb)")
            return details
        }
    }

    private func whole(of network: RemediaNetwork, after lists: Lists) async -> [RemediaSeerrTitle]? {
        guard let client = client() else { return nil }
        // Nothing is read in Seerr's quiet time, nor while this network's own list is left alone after a failed read.
        let until = [quietUntil, leftAlone[network.key]].compactMap { $0 }.max()
        let quiet = until.map { now() < $0 } ?? false
        if let kept = wholes[network.key] {
            if now().timeIntervalSince(kept.at) >= Self.lifetime, reading[network.key] == nil, !quiet { read(network, after: lists, from: client) }
            return kept.titles
        }
        if let underWay = reading[network.key] { return await underWay.value }
        // A list of one page is in hand with the rows, and needs nothing of Seerr.
        if quiet, lists.pages > 1 { return nil }
        return await read(network, after: lists, from: client).value
    }

    @discardableResult
    private func read(_ network: RemediaNetwork, after lists: Lists, from client: RemediaSeerrClient) -> Task<[RemediaSeerrTitle]?, Never> {
        let asked = now(), connection = connection
        let task = Task { () -> [RemediaSeerrTitle]? in
            let titles = await Self.fetchWhole(network, after: lists, from: client, now: asked)
            guard connection == self.connection else { return nil }
            reading[network.key] = nil
            if let titles {
                wholes[network.key] = (titles, now())
            } else {
                // A read is up to 146 requests, so one that fails says little about Seerr: the rows' lists came a
                // moment before. It begins no quiet time, which would take Seerr out of search and every other
                // page. This network's list alone is not asked for again for that long, and one in hand stays in
                // hand: which of its titles the server has is asked afresh on every visit.
                // ponytail: a page that fails is not asked a second time. Ask once more if reads fail often on a real Seerr.
                leftAlone[network.key] = now().addingTimeInterval(Self.quiet)
            }
            return titles
        }
        reading[network.key] = task
        return task
    }

    /// The most pages asked for at once: what one address is asked at once (URLSession's own
    /// limit for a host: 6, read off tvOS 27.2 in the simulator). More would queue behind those
    /// with their thirty seconds running, and ahead of another page's requests.
    nonisolated static let pagesAtOnce = 6

    /// The popular list whole: its first page, which the rows' lists hold, then every page after
    /// it, each title once. One page that fails fails the lot: a list with a hole in it is not
    /// every title. Measured on Seerr 3.5.2: HBO's 20 pages in 0.28 s, Netflix's 147 in 5.1 s.
    private nonisolated static func fetchWhole(_ network: RemediaNetwork, after lists: Lists, from client: RemediaSeerrClient,
                                               now: Date) async -> [RemediaSeerrTitle]? {
        let films = network.group == .studio, pages = lists.pages
        @Sendable func asked(forPage number: Int) async -> (Int, [RemediaSeerrTitle]?) {
            let request = RemediaSeerrQuery.request(.popular, of: network, now: now, page: number)
            let answer: RemediaSeerrPage? = try? await client.get(request.path, request.query)
            return (number, answer.map { RemediaSeerrLimits.shared.ofItsKinds($0.listed(films: films)) })
        }
        let later = await withTaskGroup(of: (Int, [RemediaSeerrTitle]?).self) { group -> [Int: [RemediaSeerrTitle]]? in
            var next = 2, came: [Int: [RemediaSeerrTitle]] = [:]
            while next <= pages, next < 2 + pagesAtOnce {
                let number = next
                group.addTask { await asked(forPage: number) }
                next += 1
            }
            for await (number, titles) in group {
                guard let titles else {
                    group.cancelAll()
                    return nil
                }
                came[number] = titles
                if next <= pages {
                    let number = next
                    group.addTask { await asked(forPage: number) }
                    next += 1
                }
            }
            return came
        }
        guard let later else { return nil }
        var seen = Set<String>()
        return (lists.popular + stride(from: 2, through: pages, by: 1).flatMap { later[$0] ?? [] }).filter { seen.insert($0.itemID).inserted }
    }

    // MARK: - Search

    /// Whether a search is asked of Seerr now: one is connected, and it is not in its quiet time.
    /// The search page reads it to know whether anything of Seerr's is on its way.
    var takesSearches: Bool { client() != nil && !(quietUntil.map { now() < $0 } ?? false) }

    /// Seerr's matches for `query`. nil: the search shows the server's results alone.
    ///
    /// Asked once for each query the search page sends, and nothing is kept. The page shows the
    /// server's results without waiting for these, since the user should not have to wait for
    /// Seerr. So Seerr has as long as its answer takes, and a slow answer begins no quiet
    /// time. A failure does: a Seerr that is down is not asked a letter. No match is an empty
    /// answer, and no failure.
    ///
    /// Typing sends a query a letter, and only the newest is of use. A query that a newer one
    /// has overtaken is given nothing, so its titles are not placed against the server.
    // ponytail: one search is of use at a time, the search page's. Count by caller if a second page ever searches.
    func search(_ query: String) async -> Searched? {
        guard takesSearches, let client = client() else { return nil }
        searches += 1
        let connection = connection, mine = searches
        // A task of its own: the caller being cancelled is no failure of Seerr's.
        let found = await Task { await Self.fetchSearch(query, from: client) }.value
        // The connection changed while this waited: nothing of it is this connection's, the quiet time included.
        guard connection == self.connection else { return nil }
        guard let found else {   // Seerr failed
            quietUntil = now().addingTimeInterval(Self.quiet)
            return nil
        }
        return mine == searches ? found : nil
    }

    /// The first page of Seerr's matches, and how their pictures come. Measured on 3.5.2: films,
    /// series and people mixed, twenty a page. People are left out.
    // ponytail: the first page only, and the pictures' way asked with every search. Read on while
    // a page holds few titles, and keep the way for the connection, if either shows.
    private nonisolated static func fetchSearch(_ query: String, from client: RemediaSeerrClient) async -> Searched? {
        async let pictures = RemediaSeerrPictures.way(of: client)
        let page: RemediaSeerrPage? = try? await client.get("search", [URLQueryItem(name: "query", value: query),
                                                                       URLQueryItem(name: "page", value: "1")])
        guard let page, let pictures = await pictures else { return nil }
        // ponytail: a user with limits has each query's matches judged, twenty requests at most, though a newer
        // query may have overtaken it. Judge only the newest query's if a search feels slow for such a user.
        await RemediaSeerrPage.judge([page], films: nil, by: client)
        return Searched(titles: page.titles(films: nil), pictures: pictures)
    }

    // MARK: - Asking

    /// `asked` is false where no certificate is inside the limit of the user who is watching:
    /// there is nothing of Seerr's to ask for, and no quiet time follows from that.
    private func answer(for key: String, asked: Bool, fetch: @escaping Fetch) async -> Lists? {
        guard asked, let client = client() else { return nil }
        let connection = connection
        if let kept = kept[key], now().timeIntervalSince(kept.at) < Self.lifetime { return kept.lists }
        if let quietUntil, now() < quietUntil { return nil }
        let task = asking[key] ?? ask(key, of: client, fetch: fetch)

        // Whichever comes first: the answer, or the end of the page's patience. An answer that
        // comes late is kept for the next visit.
        let came = await Self.first(task, before: waiting())
        // The connection changed while this waited: nothing of it is this connection's, the quiet time included.
        guard connection == self.connection else { return nil }
        if let lists = came ?? nil { return lists }
        // Late while a whole list is being read: the read's pages and these lists share Seerr's connections, so the
        // read may be what made them late. The visit goes without Seerr's rows, and no quiet time begins. A failure
        // still begins one. The same while a user's titles are judged, which is a request for each: Seerr did answer.
        if case .none = came, !reading.isEmpty || RemediaSeerrLimits.shared.isJudging { return nil }
        quietUntil = now().addingTimeInterval(Self.quiet)
        return nil
    }

    private func ask(_ key: String, of client: RemediaSeerrClient, fetch: @escaping Fetch) -> Task<Lists?, Never> {
        let asked = now(), connection = connection
        let task = Task { () -> Lists? in
            let lists = await fetch(client, asked)
            guard connection == self.connection else { return nil }
            asking[key] = nil
            if let lists { kept[key] = (lists, now()) }
            return lists
        }
        asking[key] = task
        return task
    }

    /// The three lists and how their pictures come, asked for together. One that fails fails the
    /// lot: a row of titles with no posters is no row to draw.
    private nonisolated static func fetch(_ network: RemediaNetwork, from client: RemediaSeerrClient, now: Date) async -> Lists? {
        @Sendable func page(_ row: RemediaSeerrQuery.Row) async throws -> RemediaSeerrPage {
            let request = RemediaSeerrQuery.request(row, of: network, now: now)
            return try await client.get(request.path, request.query)
        }
        async let popular = page(.popular), new = page(.new), topRated = page(.topRated)
        async let pictures = RemediaSeerrPictures.way(of: client)
        guard let (popular, new, topRated) = try? await (popular, new, topRated), let pictures = await pictures else { return nil }
        let films = network.group == .studio
        await RemediaSeerrPage.judge([popular, new, topRated], films: films, by: client)
        return Lists(popular: popular.titles(films: films), new: new.titles(films: films), topRated: topRated.titles(films: films),
                     total: popular.totalResults ?? popular.results.count, pictures: pictures, pages: popular.totalPages ?? 1)
    }

    /// A genre's films and its series, or a mood's: `More.pages` pages of each kind there is
    /// something to ask for, and how their pictures come, asked for together. One that fails fails
    /// the lot. Each list is in its pages' order, a title once.
    private nonisolated static func fetchMore(_ way: RemediaWayIn, from client: RemediaSeerrClient, now: Date) async -> Lists? {
        async let pictures = RemediaSeerrPictures.way(of: client)
        let asked = [true, false].flatMap { films in
            (1...RemediaSeerrQuery.More.pages).compactMap { number in
                RemediaSeerrQuery.More.request(films: films, of: way, page: number, now: now).map { (films: films, number: number, request: $0) }
            }
        }
        let came = await withTaskGroup(of: (films: Bool, number: Int, page: RemediaSeerrPage?).self) { group in
            for page in asked {
                // What the kind's list must not hold, left out before anything is judged or counted.
                let never = Set((page.films ? way.films : way.series)?.never ?? [])
                group.addTask {
                    let answer: RemediaSeerrPage? = try? await client.get(page.request.path, page.request.query)
                    return (page.films, page.number, answer?.without(genres: never))
                }
            }
            var came: [(films: Bool, number: Int, page: RemediaSeerrPage)]? = []
            for await answer in group {
                if let page = answer.page { came?.append((answer.films, answer.number, page)) } else { came = nil }
            }
            return came
        }
        guard let came, let pictures = await pictures else { return nil }
        func pages(films: Bool) -> [RemediaSeerrPage] {
            came.filter { $0.films == films }.sorted { $0.number < $1.number }.map(\.page)
        }
        // One kind after the other: each judges six titles at once, which is what one address is asked at once.
        for films in [true, false] { await RemediaSeerrPage.judge(pages(films: films), films: films, by: client) }
        func listed(films: Bool) -> [RemediaSeerrTitle] {
            var seen = Set<String>()
            return pages(films: films).flatMap { $0.titles(films: films) }.filter { seen.insert($0.itemID).inserted }
        }
        return Lists(popular: [], new: [], topRated: [], total: 0, pictures: pictures, films: listed(films: true), series: listed(films: false))
    }

    /// Another connection's lists are not this one's.
    private func drop() {
        kept = [:]
        asking = [:]
        visits = [:]
        wholes = [:]
        reading = [:]
        leftAlone = [:]
        given = [:]
        discovered = nil
        discovering = nil
        quietUntil = nil
        connection += 1
    }
}

// MARK: - What Seerr sends

/// A page of a list.
private nonisolated struct RemediaSeerrPage: Decodable, Sendable {
    /// A result that will not decode is dropped, and the rest kept.
    struct Entry: Decodable, Sendable {
        let listed: RemediaSeerrListed?
        init(from decoder: Decoder) throws { listed = try? RemediaSeerrListed(from: decoder) }
    }

    let totalResults: Int?
    let totalPages: Int?
    let results: [Entry]

    /// The page's titles that the user who is watching may be shown. For a user with limits
    /// those are the ones judged allowed, so a place that reads a list has `judge` called first,
    /// and one that does not shows such a user nothing of the list, never all of it.
    ///
    /// A list of series holds only series, and a list of films only films. A mixed list (`films`
    /// nil) holds both, and people: each entry says which it is, and one that is neither is left out.
    func titles(films: Bool?) -> [RemediaSeerrTitle] {
        RemediaSeerrLimits.shared.shown(every(films: films))
    }

    /// The page without the titles that have one of these genres, by the ids Seerr sends with each
    /// result. One Seerr sent no genres for stays: the never-list leaves out only what it can see.
    func without(genres never: Set<Int>) -> RemediaSeerrPage {
        guard !never.isEmpty else { return self }
        return RemediaSeerrPage(totalResults: totalResults, totalPages: totalPages,
                                results: results.filter { never.isDisjoint(with: $0.listed?.genreIds ?? []) })
    }

    /// Every title of the page, judged or not. A network's whole list is read this way, held to
    /// the kinds Seerr lets the user ask for (`RemediaSeerrLimits.ofItsKinds`): for a user whose
    /// titles are judged, its page judges them a batch at a time (`RemediaJudgedList`).
    func listed(films: Bool?) -> [RemediaSeerrTitle] { every(films: films) }

    /// Every title of the page, judged or not.
    private func every(films: Bool?) -> [RemediaSeerrTitle] {
        results.compactMap { entry in
            guard let listed = entry.listed, let isFilm = films ?? listed.isFilm else { return nil }
            return listed.title(isFilm: isFilm)
        }
    }

    /// Has the titles of these pages judged against the limits of the user who is watching, each
    /// by Seerr's details of it: one request a title, for a user whose titles are judged, and
    /// none for anybody else. A network's whole list is the one list read with no call of this:
    /// for such a user its page judges it a batch at a time as it is scrolled (`RemediaJudgedList`).
    static func judge(_ pages: [RemediaSeerrPage], films: Bool?, by client: RemediaSeerrClient) async {
        await RemediaSeerrLimits.shared.judge(pages.flatMap { $0.every(films: films) }) { title in
            let details: RemediaSeerrDetails? = try? await client.get("\(title.isFilm ? "movie" : "tv")/\(title.tmdb)")
            return details
        }
    }
}

/// A result as Seerr lists it. `mediaInfo` is there for a title Seerr knows.
private nonisolated struct RemediaSeerrListed: Decodable, Sendable {
    struct Info: Decodable, Sendable {
        let status: Int?
        let tvdbId: Int?
        let imdbId: String?
    }

    let id: Int
    /// "movie", "tv" or "person". A list of one kind does not need it.
    let mediaType: String?
    /// A series has a name and a first air date, a film a title and a release date.
    let name: String?
    let title: String?
    let firstAirDate: String?
    let releaseDate: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let popularity: Double?
    let voteAverage: Double?
    let voteCount: Int?
    /// TMDB's genre ids for the title. A recipe's never-list reads them (`RemediaSeerrPage.without`).
    let genreIds: [Int]?
    let mediaInfo: Info?

    /// What the entry says it is. nil for a person, and for an entry that does not say.
    var isFilm: Bool? { mediaType == "movie" ? true : mediaType == "tv" ? false : nil }

    func title(isFilm: Bool) -> RemediaSeerrTitle? {
        guard let shown = name ?? title, !shown.isEmpty else { return nil }
        let released = (isFilm ? releaseDate : firstAirDate).flatMap { $0.isEmpty ? nil : $0 }
        return RemediaSeerrTitle(tmdb: id, isFilm: isFilm, title: shown, released: released, overview: overview,
                                 posterPath: posterPath, backdropPath: backdropPath, popularity: popularity ?? 0,
                                 rating: voteAverage, status: mediaInfo?.status, tvdb: mediaInfo?.tvdbId, imdb: mediaInfo?.imdbId,
                                 votes: voteCount)
    }
}
