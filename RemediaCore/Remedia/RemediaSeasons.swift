// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeasons.swift
//  Remedia
//
//  The season, as a way of finding something, beside moods and genres (`RemediaMoods`,
//  `RemediaGenres`): a holiday's titles, featured as one large card with a row under it. While a
//  holiday is near, the Search page at rest features the library's own films, series and episodes
//  of it, under the holiday's name. One holiday at a time, and none most of the year.
//
//  The large card is a film: each day another of the best few not watched in the holiday's days
//  (`turned`), and a watched one gives it up. The row under it starts with the holiday's best films. A holiday with more titles than
//  the section shows ends the row with a More card, which opens a page of all of them
//  (`RemediaSeasonPage`).
//
//  A server has no holiday. A holiday is a rule here: the days it is near, and its words. A film
//  or a series is the holiday's by a tag or by a word of its name, an episode by a word of its
//  name (an episode carries no tags).
//
//  Valentine's Day and St. Patrick's Day were added after Halloween, Thanksgiving and Christmas.
//

import Foundation
import os

/// A holiday the Search page features titles of while it is near.
nonisolated struct RemediaHoliday: Hashable, Sendable {
    /// Names the library that stands for its page, and the More card that opens it. It never
    /// changes once shipped: a sort chosen on the page is remembered by it.
    let key: String
    /// Shown over its section.
    let name: String
    /// The tags of a film or a series that make it the holiday's: TMDB's keywords, each as TMDB
    /// spells it and a Jellyfin server files it ("st. patrick's day"). Measured on Jellyfin
    /// 12.4.0: the server finds a whole tag, never a part of one, whatever its capitals, and reads
    /// a mark in it as a space. So "valentines day", with the apostrophe left out, finds nothing.
    /// None means the holiday is not asked for by tag: an empty `tags=` lists every title.
    let tags: [String]
    /// What names a film, a series or an episode as the holiday's: a word of its name, or words
    /// side by side ("st patrick": "patrick" alone is not the saint).
    let words: [String]
    /// What names an episode alone. As a tag, or in a film's name, these mean something else too
    /// often: "turkey" is TMDB's keyword for the country, "santa" begins the names of places, and
    /// a film named for a valentine can be a slasher.
    let episodeWords: [String]

    init(key: String = "", name: String, tags: [String], words: [String], episodeWords: [String]) {
        self.key = key
        self.name = name
        self.tags = tags
        self.words = words
        self.episodeWords = episodeWords
    }

    /// The words the server is searched for, of a library that can hold episodes or of one that
    /// cannot: a search takes one word (two in one term find nothing, measured), so a name of
    /// several words is searched by its last, once however many names end in it. `names` then
    /// checks the whole of it.
    func searched(episodes: Bool) -> [String] {
        var seen = Set<String>()
        return (words + (episodes ? episodeWords : []))
            .compactMap { $0.split(separator: " ").last.map(String.init) }
            .filter { seen.insert($0).inserted }
    }
}

nonisolated enum RemediaSeasons {
    // ponytail: the words are English, and TMDB's keywords as a Jellyfin server files them. A
    // server whose titles and tags are in another language has no season: give a holiday its
    // words in that language when one is asked for.
    static let halloween = RemediaHoliday(key: "halloween", name: String(localized: "Halloween"), tags: ["halloween"], words: ["halloween"], episodeWords: [])
    static let thanksgiving = RemediaHoliday(key: "thanksgiving", name: String(localized: "Thanksgiving"),
                                             tags: ["thanksgiving", "friendsgiving"], words: ["thanksgiving", "friendsgiving"], episodeWords: ["turkey"])
    static let christmas = RemediaHoliday(key: "christmas", name: String(localized: "Christmas"), tags: ["christmas", "xmas", "grinch"],
                                          words: ["christmas", "xmas", "grinch"], episodeWords: ["santa"])
    /// A film or a series by TMDB's keyword for the day alone; an episode by its name, the day
    /// before's too ("Galentine's Day").
    static let valentinesDay = RemediaHoliday(key: "valentines-day", name: String(localized: "Valentine's Day"), tags: ["valentine's day"],
                                              words: [], episodeWords: ["valentine", "galentine", "cupid"])
    /// The day's own tags are TMDB's two keywords for it and its leprechauns. On one real library
    /// that is two films (counted 2026-11-16), so the films and series set in Ireland count too. Not
    /// every tag about the Irish: "irish-american", "irish mob" and the like would lead the
    /// section with crime dramas rated R.
    // ponytail: every tag is one request and one order, by rating. The day's own titles are not
    // put ahead of those set in Ireland: on a library with more of these than the section has
    // places, the day's own are cut where their rating puts them (the one counted has seven films
    // in all). Ask for the day's own in a request of their own and place them first if that shows.
    // ponytail: "St. Patty's" is not counted: one more search of each library for a spelling the
    // library counted has no title under. Add "st patty" and "saint patty" to the words when one shows.
    static let stPatricksDay = RemediaHoliday(key: "st-patricks-day", name: String(localized: "St. Patrick's Day"),
                                              tags: ["st. patrick's day", "saint patrick's day", "leprechaun", "ireland", "irish", "irish folklore"],
                                              words: ["st patrick", "saint patrick", "st paddy", "saint paddy"],
                                              episodeWords: ["leprechaun", "shamrock"])

    /// Every holiday, in the year's order.
    static let all = [valentinesDay, stPatricksDay, halloween, thanksgiving, christmas]

    static func holiday(key: String) -> RemediaHoliday? {
        all.first { $0.key == key }
    }

    /// The id of the page's row of them, among Discover's rows.
    static let rowID = "discover.season"
    /// The most titles in the row under the large card: as many as a row of Discover's holds.
    static let inRow = 20
    /// The most titles featured: the large card's, and the row's.
    static let cards = 1 + inRow

    // MARK: - Which holiday

    /// The day the season is read for: today. A test run has none, so that no test's page depends
    /// on the day it runs: in February, in March and from October to Christmas each would
    /// otherwise gain a section and its requests. The start can name a day, for a walk or a
    /// picture of another holiday: `REMEDIA_SEASON_DAY=2026-12-10`. Anything there that is no
    /// day is no season.
    static func today(now: Date, environment: [String: String]) -> Date? {
        guard let named = environment["REMEDIA_SEASON_DAY"] else {
            return environment["XCTestConfigurationFilePath"] == nil ? now : nil
        }
        let parts = named.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 3, let year = parts[0], let month = parts[1], let day = parts[2] else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let noon = DateComponents(year: year, month: month, day: day, hour: 12)
        return noon.isValidDate(in: calendar) ? calendar.date(from: noon) : nil
    }

    /// The holiday near on `day`. Valentine's Day from 1 to 14 February and St. Patrick's Day from
    /// 1 to 17 March, on a device of any region. Halloween through October. Thanksgiving from
    /// 1 November to Thanksgiving Day, on a device whose region is the United States. Christmas
    /// from the day after (1 December elsewhere) to the 25th. Read in the Gregorian calendar
    /// whatever the device's own, where the device is.
    static func holiday(on day: Date, region: String?, timeZone: TimeZone = .current) -> RemediaHoliday? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let date = calendar.dateComponents([.year, .month, .day], from: day)
        guard let year = date.year, let month = date.month, let dayOfMonth = date.day else { return nil }
        switch month {
        case 2: return dayOfMonth <= 14 ? valentinesDay : nil
        case 3: return dayOfMonth <= 17 ? stPatricksDay : nil
        case 10: return halloween
        case 11 where region == "US": return dayOfMonth <= thanksgivingDay(in: year) ? thanksgiving : christmas
        case 12: return dayOfMonth <= 25 ? christmas : nil
        default: return nil
        }
    }

    /// The day of November that is Thanksgiving Day in `year`: its fourth Thursday.
    static func thanksgivingDay(in year: Int) -> Int {
        let calendar = Calendar(identifier: .gregorian)
        let first = calendar.date(from: DateComponents(year: year, month: 11, day: 1)) ?? .distantPast
        let thursday = 5   // Sunday is 1
        return 1 + (thursday - calendar.component(.weekday, from: first) + 7) % 7 + 21
    }

    /// The first of the days `holiday` is near in, of the run of them that `day` is in: its
    /// midnight, where the device is. nil when the holiday is not near on `day`.
    static func began(_ holiday: RemediaHoliday, on day: Date, region: String?, timeZone: TimeZone = .current) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard Self.holiday(on: day, region: region, timeZone: timeZone) == holiday else { return nil }
        var first = calendar.startOfDay(for: day)
        // No holiday is near for longer than October is: 62 days back is past the start of any.
        for _ in 0..<62 {
            guard let before = calendar.date(byAdding: .day, value: -1, to: first),
                  Self.holiday(on: before, region: region, timeZone: timeZone) == holiday else { break }
            first = before
        }
        return first
    }

    // MARK: - Which titles

    /// Whether `title` names the holiday: one of its words is a whole word of the name, as it is
    /// or with an s ("Thanksgivings", "Turkeys"), and words side by side stand side by side in
    /// it ("St. Patrick's Day"), the last of them as it is or with an s. The server's own search
    /// finds a part of a word (measured on Jellyfin 12.4.0), so "santa" comes back with
    /// "Santana". `episode` adds the words that count for an episode alone.
    // ponytail: by the word alone. An episode called "Turkey" in a travel show counts as
    // Thanksgiving's; read a title's overview or its show's genres if that shows.
    static func names(_ title: String, _ holiday: RemediaHoliday, episode: Bool) -> Bool {
        let name = " " + title.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
        return (holiday.words + (episode ? holiday.episodeWords : [])).contains { name.contains(" \($0) ") || name.contains(" \($0)s ") }
    }

    /// The best rated first, the unrated last.
    private static func best(_ one: RemediaNetworkTitle, _ other: RemediaNetworkTitle) -> Bool {
        (-(one.rating ?? -1), one.item.title, one.item.ref.itemID) < (-(other.rating ?? -1), other.item.title, other.item.ref.itemID)
    }

    /// The holiday's titles of what the server listed by tag (`tagged`: films and series) and by
    /// name (`named`: films, series and episodes, which are checked against the holiday's words
    /// here), each kind the best rated first. A title that sits in two libraries (Films and 4K
    /// Films) is one title, as it is in Discover's rows. No episode of a series that is itself the
    /// holiday's: its page has them. With `wide`, only titles with a wide picture, which a card is
    /// made of.
    private static func sorted(tagged: [RemediaNetworkTitle], named: [RemediaNetworkTitle], of holiday: RemediaHoliday, wide: Bool)
        -> (films: [RemediaNetworkTitle], series: [RemediaNetworkTitle], episodes: [RemediaNetworkTitle]) {
        whenSorted.withLock { $0 }?()
        func isShown(_ title: RemediaNetworkTitle) -> Bool { !wide || title.item.artwork.backdrop != nil }
        var listed = Set<MediaItemRef>()
        let copies = (tagged + named.filter { names($0.item.title, holiday, episode: false) })
            .filter { ($0.item.kind == .movie || $0.item.kind == .show) && isShown($0) && listed.insert($0.item.ref).inserted }
            .sorted(by: best)
        // Every copy of a series counts here, so its episodes in either library are left to it.
        let holidays = Set(copies.filter { $0.item.kind == .show }.map(\.item.ref))
        let titles = RemediaNetworks.unique(copies)
        let episodes = RemediaNetworks.unique(named
            .filter { $0.item.kind == .episode && isShown($0) && names($0.item.title, holiday, episode: true) }
            .filter { !($0.item.grandparentRef.map(holidays.contains) ?? false) && listed.insert($0.item.ref).inserted }
            .sorted(by: best))
        return (titles.filter { $0.item.kind == .movie }, titles.filter { $0.item.kind == .show }, episodes)
    }

    /// The titles to feature: the large card's film first, then the row's in its order, and last
    /// the More card (`more(of:)`) when the holiday has more titles than these. Of what the server
    /// listed by tag and by name (`sorted`).
    ///
    /// The large card is a film: the best rated one not watched since `began`, the first of the
    /// holiday's days this year. So the card moves on once its film is watched, and a film watched
    /// in an earlier year can be the card again. With every film watched in these days it is the
    /// one watched longest ago. With no day (`began` nil) no film counts as watched. A film in two
    /// libraries is watched when either copy is. A holiday with no film has no large card: what is
    /// featured is its row alone (`RemediaSeasonRow.split`). This is the card with no day: a page
    /// draws the day's film on it (`turned`).
    ///
    /// The row is `inRow` at most: the other films, the best rated first, then the series, then
    /// the episodes, one episode a show, its best rated: two cards of one show are one picture
    /// twice. A title with no wide picture is not featured, since the card is its picture. It is
    /// on the holiday's page, and counts for the More card.
    static func featured(tagged: [RemediaNetworkTitle], named: [RemediaNetworkTitle], of holiday: RemediaHoliday,
                         since began: Date? = nil) -> [MediaItem] {
        let shown = sorted(tagged: tagged, named: named, of: holiday, wide: true)
        func own(_ film: RemediaNetworkTitle) -> Date? { Self.watched(film.item, since: began) }
        // A film that sits in two libraries (Films and 4K Films) is listed once, and the server
        // keeps a watch for each copy: the film was watched when any copy was, at the latest of them.
        var copies: [String: Date] = [:]
        for film in tagged + named where film.item.kind == .movie {
            guard let last = own(film) else { continue }
            for mark in RemediaNetworks.marks(of: film) { copies[mark] = max(copies[mark] ?? last, last) }
        }
        func watched(_ film: RemediaNetworkTitle) -> Date? {
            ([own(film)] + RemediaNetworks.marks(of: film).map { copies[$0] }).compactMap { $0 }.max()
        }
        let card = shown.films.first { watched($0) == nil }
            ?? shown.films.min { (watched($0) ?? .distantPast) < (watched($1) ?? .distantPast) }
        var shows = Set<MediaItemRef>()
        let episodes = shown.episodes.filter { shows.insert($0.item.grandparentRef ?? $0.item.ref).inserted }
        let row = (shown.films.filter { $0.item.ref != card?.item.ref } + shown.series + episodes).prefix(inRow)
        // A film watched in these days as its other copy is drawn as watched then, so the day's turn
        // (`turned`), which reads a film's own watch, passes it over too.
        let titles = ((card.map { [$0] } ?? []) + row).map { title -> MediaItem in
            var item = title.item
            if item.kind == .movie, own(title) == nil, let last = watched(title) {
                let state = item.userState
                item.userState = MediaUserState(isPlayed: true, viewOffset: state.viewOffset, isFavorite: state.isFavorite, lastViewedAt: last)
            }
            return item
        }
        guard !titles.isEmpty else { return [] }
        let all = everything(tagged: tagged, named: named, of: holiday)
        return titles + (all.titles.count + all.episodes.count > titles.count ? [more(of: holiday)] : [])
    }

    /// How many of the holiday's best films not watched in its days take the large card in turn.
    static let cardsInTurn = 5

    /// When an item was watched in the holiday's days: played, and last played since `began`. nil
    /// when not, and always with no day the holiday began on.
    static func watched(_ item: MediaItem, since began: Date?) -> Date? {
        guard let began, item.userState.isPlayed, let last = item.userState.lastViewedAt, last >= began else { return nil }
        return last
    }

    /// `featured`'s titles as a page draws them on `day`: the large card goes round the best
    /// `cardsInTurn` films not watched in the holiday's days, the next each day, as a mood's card
    /// goes round its pictures (`RemediaGenres.picture(of:on:)`). The day is read where a page
    /// draws the section, so titles kept from an earlier day turn with no read of the server.
    /// With no day, or a card that was itself watched (every film was), as they came.
    ///
    /// The film that gives the card up takes the place in the row of the one that took it, and
    /// each film between moves along by one, so the films that take turns keep their order.
    // ponytail: a watched film rated between the best and the next film that takes turns stands
    // before the best on the days it gives the card up: a draw has no ratings. Carry the rating
    // on the item if that shows.
    static func turned(_ items: [MediaItem], on day: Int?, since began: Date?) -> [MediaItem] {
        guard let day, let card = items.first, card.kind == .movie, watched(card, since: began) == nil else { return items }
        let turns = ([0] + items.indices.dropFirst().filter { items[$0].kind == .movie && watched(items[$0], since: began) == nil })
            .prefix(cardsInTurn)
        let today = ((day % turns.count) + turns.count) % turns.count
        guard today > 0 else { return items }
        let places = Array(turns)
        var drawn = items
        for turn in stride(from: today, to: 0, by: -1) { drawn[places[turn]] = items[places[turn - 1]] }
        drawn[0] = items[places[today]]
        return drawn
    }

    /// `featured`, off its caller's actor. A library's Christmas can be two thousand titles and more,
    /// each name read and the lot sorted twice: tens of milliseconds (50 ms for 2,400 titles in a
    /// debug build), which a caller on the main actor would hold the remote for.
    @concurrent
    static func featured(of found: (tagged: [RemediaNetworkTitle], named: [RemediaNetworkTitle]), _ holiday: RemediaHoliday,
                         since began: Date?) async -> [MediaItem] {
        featured(tagged: found.tagged, named: found.named, of: holiday, since: began)
    }

    /// `everything`, off its caller's actor, as `featured(of:_:since:)` is.
    @concurrent
    static func everything(of found: (tagged: [RemediaNetworkTitle], named: [RemediaNetworkTitle]), _ holiday: RemediaHoliday) async
        -> (titles: [RemediaNetworkTitle], episodes: [RemediaNetworkTitle]) {
        everything(tagged: found.tagged, named: found.named, of: holiday)
    }

    /// Told on the thread that sorts, each time a holiday's titles are sorted (for tests).
    static let whenSorted = OSAllocatedUnfairLock<(@Sendable () -> Void)?>(initialState: nil)

    /// Every title of the holiday, for its page: its films, the best rated first, then its series,
    /// and its episodes, the best rated first. Also a title with no wide picture, and every episode
    /// of a show, where the section has one.
    static func everything(tagged: [RemediaNetworkTitle], named: [RemediaNetworkTitle],
                           of holiday: RemediaHoliday) -> (titles: [RemediaNetworkTitle], episodes: [RemediaNetworkTitle]) {
        let all = sorted(tagged: tagged, named: named, of: holiday, wide: false)
        return (all.films + all.series, all.episodes)
    }

    // MARK: - The More card

    /// What stands in a page's list for the More card.
    static let moreProviderID = "remedia-season"

    /// The More card, as an item of the row's: no title. Of a kind a page neither plays nor has a
    /// menu for, and leaves out of the titles a row's card pages through; and with no artwork, so
    /// no top picture takes it for a title. Its id names the holiday whose page it opens.
    static func more(of holiday: RemediaHoliday) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: moreProviderID, itemID: "more." + holiday.key),
            kind: .collection, title: String(localized: "season.more", defaultValue: "More"), sortTitle: nil, overview: nil,
            year: nil, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    static func isMore(_ item: MediaItem) -> Bool { item.ref.providerID == moreProviderID }

    /// The holiday whose page a More card opens. nil for any other item.
    static func holiday(ofMore item: MediaItem) -> RemediaHoliday? {
        isMore(item) ? holiday(key: String(item.ref.itemID.dropFirst("more.".count))) : nil
    }

    /// The page's row of them, under the holiday's name. nil with nothing to feature. The section
    /// is there from one title: the large card fills the screen's width. The page shows the row
    /// as that card with the rest in a row under it (`RemediaSeasonRow.split`).
    static func row(of holiday: RemediaHoliday, featuring items: [MediaItem]) -> RemediaNetworkPage.Row? {
        items.isEmpty ? nil : RemediaNetworkPage.Row(id: rowID, title: holiday.name, items: items)
    }
}

/// What Jellyfin is asked for a holiday's titles.
nonisolated enum RemediaSeasonCatalog {
    /// How many titles a request by tag asks for: as many as a search by name, since the section
    /// says whether the holiday has more titles than it shows, and the holiday's page lists them all.
    static let taggedAsked = namedAsked
    /// How many a search by name asks for. A search lists as many as it is asked for, and a hundred
    /// when it is asked for none.
    static let namedAsked = 300

    /// The holiday's titles as the server lists them, of each film and TV library in `libraries`:
    /// its films and series tagged with any of the holiday's tags, the best rated first, and its
    /// films, series and episodes named with each word it is searched for. Sent together. A
    /// request that fails fails the answer: half a holiday would feature its lesser titles as
    /// its best.
    ///
    /// Measured on Jellyfin 12.4.0: `tags=a|b` matches any of the tags, each whole, and is sorted
    /// as asked; `searchTerm` takes one word (two in one term find nothing), matches a part of a word,
    /// never reaches an episode through its show's name, and is in the server's own order whatever
    /// `sortBy` says: the names most like the word first. It lists as many titles as `limit` asks
    /// for, a hundred with no `limit`. On a library of 6,000 titles a request by tag answered in
    /// 65 to 80 ms and a search asked for 300 in 75 to 147 ms (asked for 20 by tag, as it then
    /// was). A title is 2.4 KB with the fields a card draws.
    // ponytail: a library with more than 300 titles by one word, or by the holiday's tags, is read
    // from the server's first 300, and the holiday's page lists those (counted on one real library: 138 episodes with "christmas" in their name, the most for one
    // word). Page the search with `startIndex` if the best of them are seen to be missing.
    @concurrent
    static func titles(of holiday: RemediaHoliday, in libraries: [MediaLibrary], of server: JellyfinProvider) async throws
        -> (tagged: [RemediaNetworkTitle], named: [RemediaNetworkTitle]) {
        // The day a title was added, for the holiday's page: its list can be sorted by it.
        let fields = (await JellyfinProvider.listFields.value ?? "") + ",DateCreated"
        var asked: [(tagged: Bool, query: [URLQueryItem])] = []
        for library in libraries where library.kind == .movies || library.kind == .shows || library.kind == .mixed {
            let whole = [
                URLQueryItem(name: "parentId", value: library.id),
                URLQueryItem(name: "recursive", value: "true"),
                URLQueryItem(name: "enableTotalRecordCount", value: "false"),
                URLQueryItem(name: "fields", value: fields),
            ]
            // An empty `tags=` is no filter (measured): a holiday with no tag is not asked for by tag.
            if !holiday.tags.isEmpty {
                asked.append((true, whole + [
                    URLQueryItem(name: "includeItemTypes", value: "Movie,Series"),
                    URLQueryItem(name: "tags", value: holiday.tags.joined(separator: "|")),
                    URLQueryItem(name: "sortBy", value: "CommunityRating,SortName"),
                    URLQueryItem(name: "sortOrder", value: "Descending"),
                    URLQueryItem(name: "limit", value: String(taggedAsked)),
                ]))
            }
            // A film library holds no episode, so it is not asked for an episode's words.
            for word in holiday.searched(episodes: library.kind != .movies) {
                asked.append((false, whole + [
                    URLQueryItem(name: "includeItemTypes", value: "Movie,Series,Episode"),
                    URLQueryItem(name: "searchTerm", value: word),
                    URLQueryItem(name: "limit", value: String(namedAsked)),
                ]))
            }
        }
        let requests = asked
        return try await withThrowingTaskGroup(of: (Bool, [RemediaNetworkTitle]).self) { group in
            for request in requests {
                group.addTask { (request.tagged, try await listed(request.query, of: server)) }
            }
            var tagged: [RemediaNetworkTitle] = [], named: [RemediaNetworkTitle] = []
            for try await (isTagged, titles) in group {
                if isTagged { tagged += titles } else { named += titles }
            }
            return (tagged, named)
        }
    }

    private static func listed(_ query: [URLQueryItem], of server: JellyfinProvider) async throws -> [RemediaNetworkTitle] {
        let result: JFQueryResult = try await server.client.get("Items", query)
        let listed = result.items ?? []
        // The app's own items, as a library page lists them: they open and play as anywhere.
        let items = await server.map(listed)
        return zip(listed, items).map { dto, item in
            RemediaNetworkTitle(item: item, studios: [], added: dto.dateCreated, rating: dto.communityRating)
        }
    }
}

/// A holiday's page, which the section's More card opens: every title of the holiday. It is the
/// app's library page, handed a library that stands for the holiday, as a mood's page is handed
/// one that stands for the mood (`RemediaMoodPage`): its episodes in a row, and its films and
/// series in the list under it.
nonisolated enum RemediaSeasonPage {
    /// What the provider id of such a library ends in. The rest is its server's own id, so the
    /// library still reads as a Jellyfin one.
    static let providerSuffix = "#season"
    /// The id of the page's row of episodes, among its rows.
    static let episodesRowID = "season.episodes"

    /// Its `settingsKey`, "<server>#season/<key>", is what a sort chosen for the page is remembered under.
    static func library(for holiday: RemediaHoliday, onServer providerID: String) -> MediaLibrary {
        MediaLibrary(id: holiday.key, providerID: providerID + providerSuffix, title: holiday.name, kind: .mixed)
    }

    /// The holiday a library stands for. nil for any other library.
    static func holiday(of library: MediaLibrary) -> RemediaHoliday? {
        library.providerID.hasSuffix(providerSuffix) ? RemediaSeasons.holiday(key: library.id) : nil
    }

    /// The provider id of the server behind such a library's provider id. nil for any other id.
    static func server(ofProvider id: String) -> String? {
        id.hasSuffix(providerSuffix) ? String(id.dropLast(providerSuffix.count)) : nil
    }
}
