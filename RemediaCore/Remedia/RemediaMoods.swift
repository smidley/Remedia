// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaMoods.swift
//  Remedia
//
//  Moods, as a way of finding something, beside genres and the season (`RemediaGenres`,
//  `RemediaSeasons`). A server has no mood. A mood is a rule in the app, in a list like the list of
//  networks: which genres and tags put a title in it, which keep it out, and for three of them an
//  age rating or a running time. These are the rules, and which moods get a tile on the Search page.
//  Six since build 17, and six more after them.
//
//  Nothing here asks a server. A mood's titles are picked from a listing of the library
//  (`RemediaNetworkCatalog.listing`), which carries each title's genres and tags, so no request
//  names a genre, a tag or a mood.
//
//  The rules were settled on a test library of 130 well-known titles, where the titles can be
//  read: once with their tags and once with the tags ignored, which is what a library with no
//  tags gives. A rule never rests on tags alone where a genre can do the work. No genre says a
//  title bends the mind, is funny in the way the word is, inspires or makes one think, so four of
//  the twelve (Mind-Bending, Laugh Out Loud, Inspiring, Thought-Provoking) have no title on such a
//  library, and the other eight have.
//
//  The six after Short & Sweet were read a second time on TMDB's own popular titles, through a
//  test Seerr, one word at a time (2026-11-16). A library's tags are TMDB's
//  keywords, and TMDB has two kinds. Words for what a title is about ("mafia", "underdog",
//  "moral dilemma") read right. Words for its tone ("complex", "thoughtful", "admiring", "grim")
//  are filed on anything popular: "complex" alone lists a talking-animal cartoon and a wizard
//  among its twenty most popular films. So a tone word counts only beside a genre that such a
//  title is of, or is left out.
//

import Foundation

/// One mood: the rule a title fits or does not.
nonisolated struct RemediaMood: Hashable, Sendable {
    /// Some genres and some tags, in small letters. A title is in the group when it has any one of them.
    struct Group: Hashable, Sendable {
        var genres: Set<String> = []
        var tags: Set<String> = []
    }

    /// Never changes once shipped: a sort chosen on the mood's page is remembered by it, and its
    /// tile is kept on disk by it.
    let key: String
    let name: String
    /// A title that fits is in every one of these.
    var groups: [Group] = []
    /// And in none of this.
    var never = Group()
    /// Its age rating is one of these, in capitals, when the rule names any.
    // ponytail: United States ratings. A server that rates by another country's has no title of
    // such a mood. Add that country's ratings when that server is somebody's.
    var ages: Set<String> = []
    /// It is a film no longer than this many minutes, when the rule names it.
    var minutes: Int?
    /// Or a film of this many minutes or more.
    var fromMinutes: Int?
    /// And its community rating, 0 to 10, is this or better. Over 0 for every mood, so a title
    /// nobody has scored fits none.
    let floor: Double
    /// The mood's recipe for Seerr: what its films, and its series, are asked for with, for More to
    /// Request on its page. nil: no recipe reads right there, and nothing is asked for.
    var films: RemediaSeerrQuery.More.Ask?
    var series: RemediaSeerrQuery.More.Ask?

    func fits(_ title: RemediaNetworkTitle) -> Bool {
        fits(title, genres: Self.genres(of: title), tags: Self.words(title.tags))
    }

    /// `genres` and `tags` are the title's own as `words` gives them: made once for a title that
    /// is tried against every mood.
    fileprivate func fits(_ title: RemediaNetworkTitle, genres: Set<String>, tags: Set<String>) -> Bool {
        guard (title.rating ?? 0) >= floor else { return false }
        if minutes != nil || fromMinutes != nil {
            // A running time nobody knows, or one of nothing, is neither a short one nor a long one.
            guard title.item.kind == .movie, let runtime = title.item.runtime, runtime > 0 else { return false }
            if let minutes, runtime > Double(minutes) * 60 { return false }
            if let fromMinutes, runtime < Double(fromMinutes) * 60 { return false }
        }
        if !ages.isEmpty {
            guard let age = title.item.contentRating?.trimmingCharacters(in: .whitespaces).uppercased(), ages.contains(age) else { return false }
        }
        func has(_ group: Group) -> Bool { !genres.isDisjoint(with: group.genres) || !tags.isDisjoint(with: group.tags) }
        return !has(never) && groups.allSatisfy(has)
    }

    /// Names as a rule's words are written: trimmed, in small letters.
    fileprivate static func words(_ names: [String]) -> Set<String> {
        Set(names.map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
    }

    /// TheTVDB's genre names that say what one of TMDB's says. A server that takes its series from
    /// TheTVDB files them under these (counted on one real server, 2026-11-14: Children on 75 series,
    /// Suspense, Anime and Musical on a few), and the rules are written in TMDB's.
    private static let twins = ["children": "kids", "anime": "animation", "suspense": "thriller", "musical": "music"]

    /// A title's genres as a rule's words are written, each of TheTVDB's four under its TMDB
    /// twin's name, so it stands wherever the twin stands in a rule. Its tags are left as they are:
    /// a title tagged "children" is about children, not for them.
    fileprivate static func genres(of title: RemediaNetworkTitle) -> Set<String> {
        Set(words(title.item.genres ?? []).map { twins[$0] ?? $0 })
    }
}

nonisolated enum RemediaMoods {
    // ponytail: English words, TMDB's genres and its keywords as a Jellyfin server files them. A
    // server whose genres are in another language matches none and has no Moods row, as it has no
    // Genres row. A mood is a line in this list: add a word where a title plainly belongs and is
    // left out, and try it first on a test library whose titles can be read.
    // TheTVDB's four genre names are not in the lists: a title's are read as their TMDB twins
    // (`RemediaMood.genres(of:)`). The order is the row's, and a mood's place in it is where its
    // card stands: the first six keep the places builds 17 to 20 gave them.
    static let all: [RemediaMood] = [
        .init(key: "feel-good", name: String(localized: "Feel-Good"),
              groups: [.init(genres: ["comedy", "family", "kids", "music", "romance"],
                             tags: ["feel good", "feel-good", "feelgood", "heartwarming", "uplifting", "lighthearted", "cheerful",
                                    "joyous", "joyful", "charming", "comforting"])],
              never: .init(genres: ["horror", "thriller", "crime", "war", "war & politics", "mystery"],
                           tags: ["dark comedy", "black comedy", "murder", "serial killer", "suicide", "tragedy", "tragic", "grief", "gore",
                                  "drug dealer", "dysfunctional family", "dreary", "depressing", "melancholy", "tearjerker", "heartbreak"]),
              floor: 6.5,
              // Comedy, Family, Music, and nothing over PG-13: Seerr has no tags to tell a dark comedy by.
              films: .init(genres: [35, 10751, 10402], never: [27, 53, 80, 10752, 9648], atMost: "PG-13"),
              // Comedy, without children's shows: those are Family Night's.
              series: .init(genres: [35], never: [80, 9648, 10768, 10762], atMost: "TV-14")),
        .init(key: "edge-of-your-seat", name: String(localized: "Edge of Your Seat"),
              groups: [.init(genres: ["thriller", "mystery"],
                             tags: ["suspenseful", "suspense", "tense", "intense", "thriller", "psychological thriller", "heist", "hostage",
                                    "manhunt", "cat and mouse", "survival", "serial killer", "conspiracy"])],
              never: .init(genres: ["comedy", "family", "animation", "kids", "documentary"]),
              floor: 6.5,
              // By genre alone Seerr lists procedurals for series: the keywords say what a title is about.
              films: .init(genres: [53, 9648, 80], keywords: suspense, never: [35, 10751, 16, 99]),
              series: .init(genres: [80, 9648, 18], keywords: suspense, never: [35, 16, 10751, 10762, 99])),
        // A genre and a tag: with no tags it has no title.
        .init(key: "mind-bending", name: String(localized: "Mind-Bending"),
              groups: [.init(genres: ["science fiction", "sci-fi & fantasy", "sci-fi", "mystery", "thriller", "fantasy"]),
                       .init(tags: ["mind-bending", "time travel", "time loop", "time-manipulation", "alternate reality", "alternative reality",
                                    "parallel universe", "parallel world", "multiverse", "simulation", "simulated reality", "virtual reality",
                                    "artificial intelligence", "artificial intelligence (a.i.)", "amnesia", "memory", "memory loss",
                                    "twist ending", "existentialism", "philosophical"])],
              never: .init(genres: ["family", "kids", "animation"]),
              floor: 6.5,
              films: .init(genres: [878, 9648, 53], keywords: mind, never: [10751, 16]),
              series: .init(genres: [10765, 9648], keywords: mind, never: [10751, 10762, 16])),
        .init(key: "a-good-cry", name: String(localized: "A Good Cry"),
              groups: [.init(genres: ["drama"]),
                       .init(genres: ["romance"],
                             tags: ["tearjerker", "grief", "loss", "loss of loved one", "terminal illness", "bittersweet", "tragedy", "tragic",
                                    "heartbreak", "heartbreaking", "sadness", "melancholy", "dying and death"])],
              never: .init(genres: ["horror", "crime", "thriller", "action", "action & adventure", "war", "war & politics", "comedy", "animation"]),
              floor: 7.0,
              // Drama and Romance, both. From 7.5: at 7 the list holds films that are no cry at all.
              // No series: TMDB has no Romance for them.
              films: .init(genres: [18, 10749], all: true, never: [27, 80, 53, 28, 10752, 35, 16], score: 7.5)),
        .init(key: "family-night", name: String(localized: "Family Night"),
              groups: [.init(genres: ["family", "kids", "animation"])],
              never: .init(genres: ["horror"]),
              ages: ["G", "PG", "TV-G", "TV-Y", "TV-Y7", "TV-Y7-FV", "TV-PG"],
              floor: 6.0,
              films: .init(genres: [10751], never: [27], atMost: "PG"),
              series: .init(genres: [10751, 10762], atMost: "TV-PG")),
        // Any film that is short and liked. Not a horror film: that is not sweet.
        // No recipe for Seerr. Measured on 3.5.2: of the first twenty films `withRuntimeLte=95`
        // lists, nine run longer (one 137 minutes), and a list says no running time to check by.
        .init(key: "short-and-sweet", name: String(localized: "Short & Sweet"),
              never: .init(genres: ["horror"]),
              minutes: 95,
              floor: 7.0),
        // Its twin: any film that is long and liked. No genre is kept out. No recipe either:
        // of the first forty films `withRuntimeGte=150` lists, eleven run shorter (one 117 minutes).
        .init(key: "settle-in", name: String(localized: "Settle In"),
              fromMinutes: 150,
              floor: 7.0),
        // A comedy that carries a word for funny. TMDB's words for a title's tone are filed
        // loosely: by the word alone the card led with crime dramas ("dark comedy", "amused"),
        // and a comedy alone is the Comedy card again. With no tags it has no title.
        .init(key: "laugh-out-loud", name: String(localized: "Laugh Out Loud"),
              groups: [.init(genres: ["comedy"]),
                       .init(tags: ["hilarious", "amused", "absurd", "witty", "satire", "parody", "spoof", "slapstick comedy", "slapstick",
                                    "farce", "screwball comedy", "sitcom", "mockumentary"])],
              never: .init(genres: ["horror"]),
              floor: 6.5,
              // A comedy that is about being funny. No family film: the most popular of those
              // lead Feel-Good's list and Family Night's already.
              films: .init(genres: [35], keywords: funny, never: [27, 10751]),
              series: .init(genres: [35], keywords: funny, never: [10751, 10762])),
        // A crime drama, or a title that carries a dark word. The words stand in the first two
        // groups, which is how groups say "both of these genres, or any one of these tags". The
        // third says where a dark word counts: on a crime story, a drama, a thriller, a mystery,
        // a western or a war film. TMDB files "corruption" on a wizard film and "vigilante" and
        // "grim" on a superhero film. Not "revenge": it is filed on space operas. Not a horror
        // film: that is the Horror card's.
        .init(key: "dark-and-gritty", name: String(localized: "Dark & Gritty"),
              groups: [.init(genres: ["crime"], tags: dark), .init(genres: ["drama"], tags: dark),
                       .init(genres: ["crime", "drama", "thriller", "mystery", "western", "war", "war & politics"])],
              never: .init(genres: ["family", "kids", "animation", "comedy", "horror"]),
              floor: 7.0,
              // Crime and Drama, both: for films that reads right with no word. By genre alone
              // its series are procedurals, so those are asked for with the words too.
              films: .init(genres: [80, 18], all: true, never: [10751, 16, 35, 27]),
              series: .init(genres: [80, 18], all: true, keywords: gritty, never: [10751, 10762, 16, 35])),
        // History, or a word that says it happened. Not a documentary: that is true by kind, and
        // has a genre card of its own.
        .init(key: "true-stories", name: String(localized: "True Stories"),
              groups: [.init(genres: ["history"],
                             tags: ["based on true story", "based on a true story", "biography", "based on memoir or autobiography",
                                    "historical figure", "true crime", "docudrama"])],
              never: .init(genres: ["documentary"]),
              floor: 7.0,
              // The words, on History or Drama: by History alone Seerr lists invented history
              // too. TMDB has no History for series.
              films: .init(genres: [36, 18], keywords: real, never: [99]),
              series: .init(genres: [18], keywords: real, never: [99])),
        // One of the words: no genre says it. And one of the genres: the words are for a
        // title's tone, and TMDB files "inspirational" and "admiring" on fantasy epics and
        // superhero films too. Not a cartoon or a children's title, which Feel-Good and Family
        // Night open on already, and not "powerful", which is filed on anything strong.
        .init(key: "inspiring", name: String(localized: "Inspiring"),
              groups: [.init(tags: ["inspirational", "inspiring", "hopeful", "admiring", "underdog", "determination", "overcoming obstacles",
                                    "inspiring story"]),
                       .init(genres: ["drama", "comedy", "family", "music", "history", "romance", "documentary"])],
              never: .init(genres: ["horror", "thriller", "crime", "mystery", "animation", "kids"]),
              floor: 7.0,
              // The words for what a title is about, without "hopeful" and "admiring": the most
              // popular under those are cartoons. No series: the list did not read as inspiring.
              films: .init(genres: [18, 35, 10751, 10402, 36, 10749, 99], keywords: uplift, never: [27, 53, 80, 9648, 16])),
        // Tags alone, and words for what a title asks. Not TMDB's words for a title's tone:
        // "complex", "thoughtful" and "cautionary" are filed on anything popular. Not
        // "surrealism": that is a look, not a thought. Not a family or children's title.
        .init(key: "thought-provoking", name: String(localized: "Thought-Provoking"),
              groups: [.init(tags: ["philosophical", "philosophy", "thought provoking", "thought-provoking", "existentialism", "morality",
                                    "moral dilemma", "moral ambiguity", "ethics", "social commentary", "nihilism", "existential crisis",
                                    "existential", "meaning of life"])],
              never: .init(genres: ["horror", "family", "kids"]),
              floor: 7.0,
              // Its words alone, as the rule names no genre. For series without "philosophical",
              // which TMDB files on series of any kind.
              films: .init(keywords: [212737] + deep, never: [27, 10751]),   // 212737: philosophical
              series: .init(keywords: deep, never: [10751, 10762])),
    ]

    /// Dark & Gritty's words, which stand in both of its groups.
    private static let dark: Set<String> = [
        "neo-noir", "film noir", "gangster", "mafia", "organized crime", "hitman", "drug cartel", "drug trafficking", "corruption",
        "psychopath", "serial killer", "vigilante", "grim", "gritty",
    ]

    /// TMDB's keyword ids for what a title is about, which two recipes for Seerr name. Read on
    /// Seerr 3.5.2, 2026-11-14: by genre alone Edge of Your
    /// Seat lists procedurals and Mind-Bending anime, and with these both read right. Not TMDB's
    /// words for a title's tone ("feel good"), which find films nobody knows.
    private static let suspense = [
        288394,   // suspense
        314730,   // suspenseful
        316362,   // thriller
        12565,    // psychological thriller
        316832,   // tense
        10410,    // conspiracy
        10714,    // serial killer
        10051,    // heist
        226499,   // manhunt
        1562,     // hostage
        15076,    // cat and mouse
    ]
    private static let mind = [
        4379,     // time travel
        10854,    // time loop
        243230,   // parallel universe
        336874,   // multiverse
        3972,     // simulated reality
        2423,     // simulation
        310,      // artificial intelligence (a.i.)
        362567,   // mind-bending
        175629,   // alternative reality
        11469,    // memory loss
        4563,     // virtual reality
        326438,   // twist ending
    ]

    /// And the ids the six after Short & Sweet name, read on Seerr 3.5.2 on 2026-11-16:
    /// each word's most popular titles were read by name first.
    private static let funny = [
        320420,   // hilarious
        325765,   // amused
        309974,   // absurd
        319397,   // witty
        8201,     // satire
        9755,     // parody
        11931,    // spoof
        9253,     // slapstick comedy
        283953,   // farce
        155457,   // screwball comedy
        193171,   // sitcom
        11800,    // mockumentary
        // "slapstick" (386752) is a word of the rule too. Asked for alone it lists no film and no
        // series at the votes a list wants (measured), so it is not asked for.
    ]
    private static let gritty = [
        207268,   // neo-noir
        9807,     // film noir
        3149,     // gangster
        10391,    // mafia
        10291,    // organized crime
        2708,     // hitman
        10175,    // drug cartel
        2149,     // drug trafficking
        417,      // corruption
        6259,     // psychopath
        10714,    // serial killer
        7002,     // vigilante
        210162,   // grim
        286125,   // gritty
    ]
    private static let real = [
        9672,     // based on true story
        5565,     // biography
        14641,    // based on memoir or autobiography
        6165,     // historical figure
        33722,    // true crime
        15061,    // docudrama
    ]
    private static let uplift = [
        281585,   // inspirational
        191446,   // inspiring
        240,      // underdog
        155170,   // inspiring story
        207999,   // determination
        340731,   // overcoming obstacles
    ]
    private static let deep = [
        490,      // philosophy
        242691,   // thought provoking
        181324,   // existentialism
        11011,    // morality
        198423,   // moral dilemma
        11426,    // moral ambiguity
        211062,   // ethics
        11479,    // social commentary
        1541,     // nihilism
        312677,   // existential crisis
        295182,   // existential
        177146,   // meaning of life
    ]

    static func mood(key: String) -> RemediaMood? {
        all.first { $0.key == key }
    }

    /// The titles that fit one mood among `titles`, in their order.
    static func titles(of mood: RemediaMood, among titles: [RemediaNetworkTitle]) -> [RemediaNetworkTitle] {
        titles.filter(mood.fits)
    }

    // MARK: - Tiles

    /// One mood's tile on the Search page: how many titles he has of it, and the wide pictures
    /// its card shows, one a day. Kept on disk, so it names its mood by key.
    struct Tile: Hashable, Sendable, Codable {
        let mood: String
        let count: Int
        /// The first of its pictures. nil: none of its titles has a wide picture another tile
        /// does not show. Its name on a plain tile.
        let picture: URL?
        /// The pictures after it. nil: none, and in what a build from before a card had more kept.
        var more: [URL]?

        var rule: RemediaMood? { RemediaMoods.mood(key: mood) }
        var pictures: [URL] { (picture.map { [$0] } ?? []) + (more ?? []) }
    }

    /// The moods that have a tile, from a listing of the library: those he has a tile's worth of
    /// titles of (`RemediaGenres.titlesForATile`), in the list's order, each with its titles. None
    /// when that is fewer than a row's worth (`RemediaGenres.tilesForARow`): a row of two tiles
    /// is no row. The tiles themselves are made with the Genres row's (`RemediaWayIn.tiles`).
    static func held(from titles: [RemediaNetworkTitle]) -> [(key: String, titles: [RemediaNetworkTitle])] {
        var held: [[RemediaNetworkTitle]] = Array(repeating: [], count: all.count)
        for title in titles {
            let genres = RemediaMood.genres(of: title), tags = RemediaMood.words(title.tags)
            for place in all.indices where all[place].fits(title, genres: genres, tags: tags) { held[place].append(title) }
        }
        let places = held.indices.filter { held[$0].count >= RemediaGenres.titlesForATile }
        return places.count >= RemediaGenres.tilesForARow ? places.map { (all[$0].key, held[$0]) } : []
    }
}

/// A mood's page is the app's library page, handed a library that stands for the mood, as a
/// genre's page is handed one that stands for the family (`RemediaGenrePage`).
nonisolated enum RemediaMoodPage {
    /// What the provider id of such a library ends in. The rest is its server's own id, so the
    /// library still reads as a Jellyfin one.
    static let providerSuffix = "#moods"

    /// Its `settingsKey`, "<server>#moods/<key>", is what a sort chosen for the mood is remembered under.
    static func library(for mood: RemediaMood, onServer providerID: String) -> MediaLibrary {
        MediaLibrary(id: mood.key, providerID: providerID + providerSuffix, title: mood.name, kind: .mixed)
    }

    /// The mood a library stands for. nil for any other library.
    static func mood(of library: MediaLibrary) -> RemediaMood? {
        library.providerID.hasSuffix(providerSuffix) ? RemediaMoods.mood(key: library.id) : nil
    }

    /// The provider id of the server behind such a library's provider id. nil for any other id.
    static func server(ofProvider id: String) -> String? {
        id.hasSuffix(providerSuffix) ? String(id.dropLast(providerSuffix.count)) : nil
    }
}

/// What a page opened from a tile of the Search page is of: a genre family, or a mood. The two
/// pages are one page with another rule for its titles and another question for Seerr.
nonisolated enum RemediaWayIn: Hashable, Sendable {
    case genre(RemediaGenre)
    case mood(RemediaMood)

    /// Leads the ids of its page's rows.
    var key: String {
        switch self {
        case .genre(let genre): genre.key
        case .mood(let mood): mood.key
        }
    }

    var name: String {
        switch self {
        case .genre(let genre): genre.name
        case .mood(let mood): mood.name
        }
    }

    /// What Seerr's lists of it are kept under, beside a network's, which are kept by its key.
    var lists: String {
        switch self {
        case .genre(let genre): "genre." + genre.key
        case .mood(let mood): "mood." + mood.key
        }
    }

    /// What Seerr is asked for its films with. nil: nothing to ask for.
    var films: RemediaSeerrQuery.More.Ask? {
        switch self {
        case .genre(let genre): genre.films.isEmpty ? nil : .init(genres: genre.films)
        case .mood(let mood): mood.films
        }
    }

    /// And for its series. A genre family Seerr has no series genre for has none.
    var series: RemediaSeerrQuery.More.Ask? {
        switch self {
        case .genre(let genre): genre.series.isEmpty ? nil : .init(genres: genre.series)
        case .mood(let mood): mood.series
        }
    }

    /// Its titles among `titles`, in their order.
    func titles(among titles: [RemediaNetworkTitle]) -> [RemediaNetworkTitle] {
        switch self {
        case .genre(let genre): RemediaGenres.titles(of: genre, among: titles)
        case .mood(let mood): RemediaMoods.titles(of: mood, among: titles)
        }
    }

    /// The library that stands for it on a server.
    func library(onServer providerID: String) -> MediaLibrary {
        switch self {
        case .genre(let genre): RemediaGenrePage.library(for: genre, onServer: providerID)
        case .mood(let mood): RemediaMoodPage.library(for: mood, onServer: providerID)
        }
    }

    /// What a library stands for. nil for a library that stands for neither.
    static func of(_ library: MediaLibrary) -> RemediaWayIn? {
        RemediaGenrePage.genre(of: library).map(RemediaWayIn.genre) ?? RemediaMoodPage.mood(of: library).map(RemediaWayIn.mood)
    }

    /// The provider id of the server behind such a library's provider id. nil for any other id.
    static func server(ofProvider id: String) -> String? {
        RemediaGenrePage.server(ofProvider: id) ?? RemediaMoodPage.server(ofProvider: id)
    }

    /// The tiles of the Search page's two rows of cards, from a listing of the library. Their
    /// pictures are dealt in one deal over both rows (`RemediaGenres.pictures`), the Moods row's
    /// cards first in each round since that row stands over the Genres row on the page. So no
    /// picture is on two cards of the page, on any day.
    static func tiles(from titles: [RemediaNetworkTitle]) -> (moods: [RemediaMoods.Tile], genres: [RemediaGenres.Tile]) {
        let moods = RemediaMoods.held(from: titles), genres = RemediaGenres.held(from: titles)
        let pictures = RemediaGenres.pictures(for: (moods + genres).map { $0.titles })
        // nil for a card with one picture or none: such a tile is the tile a build kept before a card had more.
        func more(_ card: Int) -> [URL]? { pictures[card].count > 1 ? Array(pictures[card].dropFirst()) : nil }
        return (moods.indices.map { RemediaMoods.Tile(mood: moods[$0].key, count: moods[$0].titles.count, picture: pictures[$0].first, more: more($0)) },
                genres.indices.map { place in
                    let card = moods.count + place
                    return RemediaGenres.Tile(genre: genres[place].key, count: genres[place].titles.count,
                                              picture: pictures[card].first, more: more(card))
                })
    }
}
