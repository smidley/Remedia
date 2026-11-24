// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaYear.swift
//  Remedia
//
//  "Your 2026": what whoever is watching watched most that year. From 26 December to 15 January,
//  three weeks at the turn of the year, Home and the Search page have a section named for the
//  year: the kind watched most, and ways in to more of it.
//
//  These are the rules: the days the section shows, and what a year is. Nothing here asks a
//  server but `RemediaYearCatalog`, at the end of the file.
//

import Foundation

nonisolated enum RemediaYear {
    // MARK: - The days

    /// The year the section is of on `day`: from 26 December the year so far, and to 15 January,
    /// the 15th included, the year that has ended. nil on any other day. Read in the Gregorian
    /// calendar whatever the device's own, where the device is.
    static func showing(on day: Date, timeZone: TimeZone = .current) -> Int? {
        let date = calendar(timeZone).dateComponents([.year, .month, .day], from: day)
        guard let year = date.year, let month = date.month, let dayOfMonth = date.day else { return nil }
        if month == 12, dayOfMonth >= 26 { return year }
        if month == 1, dayOfMonth <= 15 { return year - 1 }
        return nil
    }

    /// The year the section is of now. A test run has none, as it has no season, unless its start
    /// names a day (`RemediaSeasons.today`): `REMEDIA_SEASON_DAY=2026-12-28`.
    static func showing(now: Date, environment: [String: String], timeZone: TimeZone = .current) -> Int? {
        RemediaSeasons.today(now: now, environment: environment).flatMap { showing(on: $0, timeZone: timeZone) }
    }

    /// From the year's first moment to the next year's, where the device is.
    static func interval(of year: Int, timeZone: TimeZone = .current) -> DateInterval? {
        let calendar = calendar(timeZone)
        guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let end = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) else { return nil }
        return DateInterval(start: start, end: end)
    }

    /// Whether `year` was over on `day`, where the device is.
    static func hasEnded(_ year: Int, by day: Date, timeZone: TimeZone = .current) -> Bool {
        interval(of: year, timeZone: timeZone).map { day >= $0.end } ?? false
    }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

/// A film or an episode as the server lists it by its last play.
nonisolated struct RemediaYearPlay: Hashable, Sendable {
    /// The server's id of the film or the episode.
    let id: String
    let isEpisode: Bool
    /// An episode's show, by the server's id of it.
    let series: String?
    /// When playback was last started, or the title last marked as watched.
    let lastPlayed: Date
    /// Whether it counts as played.
    let isPlayed: Bool
    /// Where it stands if it was left part way, in seconds. 0 otherwise.
    let position: TimeInterval
    /// Its running time in seconds. 0 where the server has none.
    let runtime: TimeInterval
    /// Its genres as the server sends them with it. An episode's are those of the episode's own
    /// record: its show's on some servers, none on others, and often none on one library.
    let genres: [String]
}

/// A year of watching, as its section draws it. Kept on disk.
nonisolated struct RemediaYearSummary: Codable, Hashable, Sendable {
    struct Kind: Codable, Hashable, Sendable {
        /// The genre family's key (`RemediaGenre.key`).
        let key: String
        /// Its share of the year's time, in whole percents.
        let share: Int
        /// Its card's picture in the row under the large card. nil for a kind with no card
        /// there, and with no picture left to show.
        var picture: URL?
    }

    struct Mood: Codable, Hashable, Sendable {
        /// The mood's key (`RemediaMood.key`).
        let key: String
        var picture: URL?
    }

    struct Show: Codable, Hashable, Sendable {
        /// The show itself, as the library lists it: its card opens it.
        let item: MediaItem
        /// Its episodes of the year that are played.
        let episodes: Int
    }

    let year: Int
    /// The films and the episodes of the year that are played.
    let movies: Int
    let episodes: Int
    /// All the time watched, to the whole hour.
    let hours: Int
    /// The kinds watched most, most first: `RemediaYear.bars` at most.
    let kinds: [Kind]
    /// The large card's picture.
    let picture: URL?
    let mood: Mood?
    let show: Show?
}

nonisolated extension RemediaYear {
    /// A title dated this soon after the one before it is a mark, not a watch: a season marked
    /// as watched in one go is stamped 20 ms apart (measured). The number the inherited Year in
    /// Review used.
    static let bulkGap: TimeInterval = 120
    /// No section under this many hours watched. The inherited Year in Review's floor.
    static let floorHours = 10.0
    /// The most kinds the large card has a bar for.
    static let bars = 5
    /// The most kinds with a card in the row under it.
    static let kindsInRow = 3

    // MARK: - What a year is

    /// How long a title was watched for. Left part way: the part watched. Otherwise, played: its
    /// running time. Otherwise it was started and got nowhere: none, and it is no title of the year.
    static func time(of play: RemediaYearPlay) -> TimeInterval? {
        if play.position > 0 { return play.position }
        return play.isPlayed ? max(0, play.runtime) : nil
    }

    /// The year's titles among `plays`, in order of time: those with a time whose last play is
    /// in the year, where the device is, without the marks. A title dated under `bulkGap` after
    /// the one before it is a mark, whether or not that one was itself left out. A start that
    /// got nowhere is set aside first: the wrong episode opened and left, or the next episode Up
    /// Next starts by itself, would otherwise take the title started after it out of the year.
    // ponytail: a watched episode opened again by mistake counts, and the right one started
    // within two minutes after it is left out with the marks. One title's time, on a year.
    static func titles(of year: Int, among plays: [RemediaYearPlay], timeZone: TimeZone = .current) -> [RemediaYearPlay] {
        guard let whole = interval(of: year, timeZone: timeZone) else { return [] }
        var before: Date?
        return plays
            .filter { time(of: $0) != nil && $0.lastPlayed >= whole.start && $0.lastPlayed < whole.end }
            .sorted { ($0.lastPlayed, $0.id) < ($1.lastPlayed, $1.id) }
            .filter { play in
                defer { before = play.lastPlayed }
                return before.map { play.lastPlayed.timeIntervalSince($0) >= bulkGap } ?? true
            }
    }

    /// All the time watched in `year`, in seconds.
    static func watched(in year: Int, among plays: [RemediaYearPlay], timeZone: TimeZone = .current) -> TimeInterval {
        titles(of: year, among: plays, timeZone: timeZone).reduce(0) { $0 + (time(of: $1) ?? 0) }
    }

    /// Everything the year's section draws, of the plays the server listed and the listing of
    /// the library the Genres row is made of. nil under `floorHours` watched, or with no kind.
    ///
    /// The hours, the counts, the kinds and which show is the top show come from the plays
    /// alone, so they are right however the libraries are laid out; but a play the server sent
    /// no genre with takes its kinds from the listing's record of its title. A mood's rule reads a
    /// title's tags and ratings, which a play does not carry: those, every picture, and the
    /// show's own item come from the listing, a film by its id and an episode by its show's.
    // ponytail: the listing holds a title once. Of a film or a show that sits in two libraries
    // it keeps one copy, so the other copy's plays fit no mood and lend no picture, and a top
    // show watched from it has no card. Ask the server for those few titles by id if that shows.
    static func summary(of plays: [RemediaYearPlay], among listed: [RemediaNetworkTitle], year: Int,
                        timeZone: TimeZone = .current) -> RemediaYearSummary? {
        let counted = titles(of: year, among: plays, timeZone: timeZone).map { (play: $0, time: time(of: $0) ?? 0) }
        let all = counted.reduce(0) { $0 + $1.time }
        guard all >= floorHours * 3600 else { return nil }

        let records = Dictionary(listed.map { ($0.item.ref.itemID, $0) }, uniquingKeysWith: { first, _ in first })
        // What he watched, a show as one title by all its episodes of the year.
        var watched: [String: TimeInterval] = [:]
        var families: [String: Set<String>] = [:]
        var kindTime: [String: TimeInterval] = [:]
        for (play, time) in counted {
            let title = play.series ?? play.id
            watched[title, default: 0] += time
            // A play the server sent no genre with takes its title's from the listing, an episode
            // its show's: on a real library a quarter of the episodes carried none of their own.
            let genres = play.genres.isEmpty ? records[title]?.item.genres : play.genres
            let keys = RemediaGenres.families(of: genres).map(\.key)
            families[title, default: []].formUnion(keys)
            for key in keys { kindTime[key, default: 0] += time }
        }
        // A kind is shown from 1% of all the time, most time first, two of one size in the list's order.
        var kinds = RemediaGenres.all.enumerated()
            .compactMap { place, family in kindTime[family.key].map { (place: place, key: family.key, time: $0) } }
            .filter { $0.time * 100 >= all }
            .sorted { ($1.time, $0.place) < ($0.time, $1.place) }
            .prefix(bars)
            .map { RemediaYearSummary.Kind(key: $0.key, share: Int(($0.time / all * 100).rounded()), picture: nil) }
        guard !kinds.isEmpty else { return nil }

        var moods: [String: Set<Int>] = [:]
        var moodTime = Array(repeating: 0.0, count: RemediaMoods.all.count)
        for (title, time) in watched {
            guard let record = records[title] else { continue }
            let fitting = RemediaMoods.all.indices.filter { RemediaMoods.all[$0].fits(record) }
            moods[title] = Set(fitting)
            for place in fitting { moodTime[place] += time }
        }
        let topMood = moodTime.indices.filter { moodTime[$0] > 0 }.min { (moodTime[$1], $0) < (moodTime[$0], $1) }

        var shows: [String: (time: TimeInterval, played: Int)] = [:]
        for (play, time) in counted where play.isEpisode {
            guard let series = play.series else { continue }
            shows[series, default: (0, 0)].time += time
            if play.isPlayed { shows[series, default: (0, 0)].played += 1 }
        }
        let topShow = shows.min { ($1.value.time, Double($1.value.played), $0.key) < ($0.value.time, Double($0.value.played), $1.key) }
        let show = topShow.flatMap { top in records[top.key].map { RemediaYearSummary.Show(item: $0.item, episodes: top.value.played) } }

        // No picture twice: the show's card has the show's own, and each card after it the wide
        // picture of the title he watched most of its kind that no earlier card shows.
        var shown = Set(show.map { [$0.item.ref.itemID] } ?? [])
        func picture(_ isOne: (String) -> Bool) -> URL? {
            let title = watched.keys
                .filter { !shown.contains($0) && records[$0]?.item.artwork.backdrop != nil && isOne($0) }
                .min { ((watched[$1] ?? 0), $0) < ((watched[$0] ?? 0), $1) }
            guard let title else { return nil }
            shown.insert(title)
            return records[title]?.item.artwork.backdrop
        }
        func isOf(_ kind: String) -> (String) -> Bool { { families[$0]?.contains(kind) == true } }
        let large = picture(isOf(kinds[0].key))
        for place in kinds.indices.prefix(kindsInRow) { kinds[place].picture = picture(isOf(kinds[place].key)) }
        let mood = topMood.map { top in
            RemediaYearSummary.Mood(key: RemediaMoods.all[top].key, picture: picture { moods[$0]?.contains(top) == true })
        }

        return RemediaYearSummary(
            year: year,
            movies: counted.count { !$0.play.isEpisode && $0.play.isPlayed },
            episodes: counted.count { $0.play.isEpisode && $0.play.isPlayed },
            hours: Int((all / 3600).rounded()),
            kinds: kinds, picture: large, mood: mood, show: show)
    }
}

/// What Jellyfin is asked for a year of a user's plays.
nonisolated enum RemediaYearCatalog {
    /// How many titles one request asks for.
    static let pageSize = 200
    /// The most requests of one library.
    static let pagesALibrary = 25

    struct Reading: Sendable {
        /// The titles read that were last played on or after the year's first moment: the
        /// next year's own among them in January, which the rules pass over.
        let plays: [RemediaYearPlay]
        /// A library's reading was stopped at `pagesALibrary` requests.
        let cut: Bool
    }

    /// The ids of the libraries a reading asks: the film and TV libraries among `libraries`.
    static func asked(of libraries: [MediaLibrary]) -> [String] {
        libraries.filter { RemediaNetworkCatalog.kinds.contains($0.kind) }.map(\.id)
    }

    /// The films and episodes of each film and TV library in `libraries` that whoever `server`
    /// is signed in as last played in `year` or since, the libraries read together. A request
    /// that fails fails the reading: half a year would say he watched less.
    ///
    /// Measured on Jellyfin 12.4.0: nothing can be asked for "played in 2026" (`Items` has no
    /// filter by the date played, and `minDateLastSavedForUser` is another date), so each
    /// library is read in order of last play, newest first, down to the year's first moment. A
    /// title never played has no date and sorts last. A title's running time, an episode's
    /// `SeriesId` and the user's record of it come unasked; `fields=Genres` adds its genres. An
    /// episode's were its show's on the made-up server this was measured on. On another, and
    /// for a quarter of a real library's episodes, an episode came with none: the summary reads
    /// its show's then. A date is written with up to seven digits after the second (five, six
    /// and seven were seen). 200 titles with no pictures and no fields asked for were 177 kB,
    /// answered in 0.05 s.
    @concurrent
    static func plays(of year: Int, in libraries: [MediaLibrary], of server: JellyfinProvider,
                      timeZone: TimeZone = .current) async throws -> Reading {
        guard let start = RemediaYear.interval(of: year, timeZone: timeZone)?.start else { return Reading(plays: [], cut: false) }
        return try await withThrowingTaskGroup(of: Reading.self) { group in
            for library in asked(of: libraries) {
                group.addTask { try await plays(since: start, in: library, of: server) }
            }
            var plays: [RemediaYearPlay] = [], cut = false
            for try await reading in group {
                plays += reading.plays
                cut = cut || reading.cut
            }
            return Reading(plays: plays, cut: cut)
        }
    }

    /// One library's titles in order of last play, down to the first dated before `start` or
    /// not dated at all, or to the library's end.
    // ponytail: 25 requests of a library at most (5,000 titles), whatever their dates, so a server
    // that ignores the order cannot have a whole library read. Someone who watched more than
    // 5,000 films and episodes of one library in a year has the year's later part alone, and
    // the log says the reading was cut. Raise `pagesALibrary` if that is ever seen. The same
    // 25 requests are what a server costs whose dates cannot be read at all: none of its titles
    // ends the reading, and its year is empty.
    private static func plays(since start: Date, in library: String, of server: JellyfinProvider) async throws -> Reading {
        var plays: [RemediaYearPlay] = []
        for page in 0..<pagesALibrary {
            let result: JFQueryResult = try await server.client.get("Items", [
                URLQueryItem(name: "parentId", value: library),
                URLQueryItem(name: "recursive", value: "true"),
                URLQueryItem(name: "includeItemTypes", value: "Movie,Episode"),
                URLQueryItem(name: "sortBy", value: "DatePlayed"),
                URLQueryItem(name: "sortOrder", value: "Descending"),
                URLQueryItem(name: "startIndex", value: String(page * pageSize)),
                URLQueryItem(name: "limit", value: String(pageSize)),
                URLQueryItem(name: "enableImages", value: "false"),
                URLQueryItem(name: "enableTotalRecordCount", value: "false"),
                URLQueryItem(name: "fields", value: "Genres"),
            ])
            let items = result.items ?? []
            for item in items {
                // A title never played has no date, and sorts last: nothing after it is the year's.
                guard let stamp = item.userData?.lastPlayedDate else { return Reading(plays: plays, cut: false) }
                // A date that is there and cannot be read says nothing of when: its title is passed
                // over, and the reading goes on. Ending it there would cut the year short.
                guard let last = JellyfinMediaMapper.parseDate(stamp) else { continue }
                guard last >= start else { return Reading(plays: plays, cut: false) }
                guard let id = item.id else { continue }
                plays.append(RemediaYearPlay(
                    id: id, isEpisode: item.type == "Episode", series: item.seriesId, lastPlayed: last,
                    isPlayed: item.userData?.played ?? false,
                    position: JellyfinTicks.seconds(item.userData?.playbackPositionTicks) ?? 0,
                    runtime: JellyfinTicks.seconds(item.runTimeTicks) ?? 0, genres: item.genres ?? []))
            }
            if items.count < pageSize { return Reading(plays: plays, cut: false) }
        }
        return Reading(plays: plays, cut: true)
    }
}
