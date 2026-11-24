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
//  A server has no holiday. A holiday is a rule here: the days it is near, and its words. A film
//  or a series is the holiday's by a tag or by a word of its name, an episode by a word of its
//  name (an episode carries no tags).
//
//  Valentine's Day and St. Patrick's Day were added after Halloween, Thanksgiving and Christmas.
//

import Foundation

/// A holiday the Search page features titles of while it is near.
nonisolated struct RemediaHoliday: Hashable, Sendable {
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
    static let halloween = RemediaHoliday(name: String(localized: "Halloween"), tags: ["halloween"], words: ["halloween"], episodeWords: [])
    static let thanksgiving = RemediaHoliday(name: String(localized: "Thanksgiving"), tags: ["thanksgiving", "friendsgiving"],
                                             words: ["thanksgiving", "friendsgiving"], episodeWords: ["turkey"])
    static let christmas = RemediaHoliday(name: String(localized: "Christmas"), tags: ["christmas", "xmas", "grinch"],
                                          words: ["christmas", "xmas", "grinch"], episodeWords: ["santa"])
    /// A film or a series by TMDB's keyword for the day alone; an episode by its name, the day
    /// before's too ("Galentine's Day").
    static let valentinesDay = RemediaHoliday(name: String(localized: "Valentine's Day"), tags: ["valentine's day"],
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
    static let stPatricksDay = RemediaHoliday(name: String(localized: "St. Patrick's Day"),
                                              tags: ["st. patrick's day", "saint patrick's day", "leprechaun", "ireland", "irish", "irish folklore"],
                                              words: ["st patrick", "saint patrick", "st paddy", "saint paddy"],
                                              episodeWords: ["leprechaun", "shamrock"])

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

    /// The titles to feature, the large card's first and then the row's in its order, of what the
    /// server listed by tag (`tagged`: films and series) and by name (`named`: films, series and
    /// episodes, which are checked against the holiday's words here). `cards` at most. Films and
    /// series first, by rating, then episodes, by rating: the films and series have the large
    /// card and half the row while both have that many, the episodes the row's other half, and
    /// each the places the other leaves. So the large card is the best rated film or series, and
    /// with neither the best rated episode. One episode a show, its best rated, and none of a
    /// series that is itself the holiday's: two cards of one show are one picture twice. A title
    /// with no wide picture is not featured, since the card is its picture. A title that sits in
    /// two libraries (Films and 4K Films) is one card, as it is one title in Discover's rows.
    static func featured(tagged: [RemediaNetworkTitle], named: [RemediaNetworkTitle], of holiday: RemediaHoliday) -> [MediaItem] {
        func best(_ one: RemediaNetworkTitle, _ other: RemediaNetworkTitle) -> Bool {
            // The unrated last.
            (-(one.rating ?? -1), one.item.title, one.item.ref.itemID) < (-(other.rating ?? -1), other.item.title, other.item.ref.itemID)
        }
        func isWide(_ title: RemediaNetworkTitle) -> Bool { title.item.artwork.backdrop != nil }

        var listed = Set<MediaItemRef>()
        let copies = (tagged + named.filter { names($0.item.title, holiday, episode: false) })
            .filter { ($0.item.kind == .movie || $0.item.kind == .show) && isWide($0) && listed.insert($0.item.ref).inserted }
            .sorted(by: best)
        // Every copy of a series counts here, so its episodes in either library are left to it.
        let series = Set(copies.filter { $0.item.kind == .show }.map(\.item.ref))
        let films = RemediaNetworks.unique(copies)
        var shows = Set<MediaItemRef>()
        let episodes = RemediaNetworks.unique(named
            .filter { $0.item.kind == .episode && isWide($0) && names($0.item.title, holiday, episode: true) }
            .filter { !($0.item.grandparentRef.map(series.contains) ?? false) }
            .sorted(by: best))
            .filter { shows.insert($0.item.grandparentRef ?? $0.item.ref).inserted }

        let episodePlaces = min(episodes.count, cards - min(films.count, (cards + 1) / 2))
        let filmPlaces = min(films.count, cards - episodePlaces)
        return (films.prefix(filmPlaces) + episodes.prefix(episodePlaces)).map(\.item)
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
    /// How many titles a request by tag asks for: twice the cards, since a title with no wide
    /// picture is passed over.
    static let taggedAsked = 2 * RemediaSeasons.cards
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
    // ponytail: a library with more than 300 titles by one word is read from the server's first
    // 300 (counted on one real library: 138 episodes with "christmas" in their name, the most for one
    // word). Page the search with `startIndex` if the best of them are seen to be missing.
    @concurrent
    static func titles(of holiday: RemediaHoliday, in libraries: [MediaLibrary], of server: JellyfinProvider) async throws
        -> (tagged: [RemediaNetworkTitle], named: [RemediaNetworkTitle]) {
        let fields = await JellyfinProvider.listFields.value ?? ""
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
            RemediaNetworkTitle(item: item, studios: [], added: nil, rating: dto.communityRating)
        }
    }
}
