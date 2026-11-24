// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGenres.swift
//  Remedia
//
//  Genres, as a way of finding something: one of the Search page's other ways of finding
//  content, with moods and the season (`RemediaMoods`, `RemediaSeasons`). A Jellyfin
//  server files a film under "Science Fiction" and a series under "Sci-Fi & Fantasy". To a person
//  that is one genre, so the app has a short list of genre families, each with the spellings it
//  is filed under, as it has a list of networks. These are the rules: which family a title is in,
//  and which families get a tile on the Search page.
//
//  Nothing here asks a server. A family's titles are picked from a listing of the library
//  (`RemediaNetworkCatalog.listing`), so no request names a genre. Measured on Jellyfin 12.4.0:
//  asked for a genre by its own address (`Genres/<name>`), the server writes a record for a name it
//  does not have, and an app that reads must not make a server write.
//

import Foundation

/// One genre family.
nonisolated struct RemediaGenre: Hashable, Sendable {
    /// Never changes once shipped: a sort chosen on the family's page is remembered by it.
    let key: String
    let name: String
    /// The names a Jellyfin server files its titles under. Matched whatever their case.
    let spellings: [String]
    /// Seerr's ids for the family's film genres, and for its series genres. They are two lists:
    /// a film's Action (28) is a series' Action & Adventure (10759). None: Seerr has no such genre.
    let films: [Int]
    let series: [Int]
}

nonisolated enum RemediaGenres {
    /// A family has a tile from this many titles.
    static let titlesForATile = 8
    /// The row shows this many tiles at most: the families he has most titles of.
    static let tilesInARow = 12
    /// With fewer tiles there is no row.
    static let tilesForARow = 3
    /// A card has this many pictures at most, and shows one of them a day.
    static let picturesForATile = 4

    // ponytail: English spellings, TMDB's for films and for series, with IMDb's "Sci-Fi". A name
    // only another source uses (TheTVDB's Children, Anime, Suspense, Musical) belongs to no
    // family, and a server whose genres are in another language matches none and has no Genres
    // row. Add spellings when that server is somebody's.
    static let all: [RemediaGenre] = [
        .init(key: "comedy", name: String(localized: "Comedy"), spellings: ["Comedy"], films: [35], series: [35]),
        .init(key: "drama", name: String(localized: "Drama"), spellings: ["Drama"], films: [18], series: [18]),
        .init(key: "action-adventure", name: String(localized: "Action & Adventure"), spellings: ["Action", "Adventure", "Action & Adventure"],
              films: [28, 12], series: [10759]),
        .init(key: "scifi-fantasy", name: String(localized: "Sci-Fi & Fantasy"), spellings: ["Science Fiction", "Fantasy", "Sci-Fi & Fantasy", "Sci-Fi"],
              films: [878, 14], series: [10765]),
        .init(key: "thriller", name: String(localized: "Thriller"), spellings: ["Thriller"], films: [53], series: []),
        .init(key: "horror", name: String(localized: "Horror"), spellings: ["Horror"], films: [27], series: []),
        .init(key: "animation", name: String(localized: "Animation"), spellings: ["Animation"], films: [16], series: [16]),
        .init(key: "family", name: String(localized: "Family"), spellings: ["Family", "Kids"], films: [10751], series: [10751, 10762]),
        .init(key: "romance", name: String(localized: "Romance"), spellings: ["Romance"], films: [10749], series: []),
        .init(key: "crime-mystery", name: String(localized: "Crime & Mystery"), spellings: ["Crime", "Mystery"], films: [80, 9648], series: [80, 9648]),
        .init(key: "documentary", name: String(localized: "Documentary"), spellings: ["Documentary"], films: [99], series: [99]),
        .init(key: "war-history", name: String(localized: "War & History"), spellings: ["War", "History", "War & Politics"],
              films: [10752, 36], series: [10768]),
        .init(key: "western", name: String(localized: "Western"), spellings: ["Western"], films: [37], series: [37]),
        .init(key: "music", name: String(localized: "Music"), spellings: ["Music"], films: [10402], series: []),
    ]

    static func genre(key: String) -> RemediaGenre? {
        all.first { $0.key == key }
    }

    /// Each spelling in small letters, to its family's place in `all`.
    private static let places: [String: Int] = Dictionary(
        all.enumerated().flatMap { place, genre in genre.spellings.map { ($0.lowercased(), place) } },
        uniquingKeysWith: { first, _ in first })

    /// The families a title with these genres is in: every one that one of its genres belongs
    /// to, each once, in the list's order.
    static func families(of genres: [String]?) -> [RemediaGenre] {
        places(of: genres).map { all[$0] }
    }

    /// Where those families stand in `all`.
    private static func places(of genres: [String]?) -> [Int] {
        Set((genres ?? []).compactMap { places[$0.trimmingCharacters(in: .whitespaces).lowercased()] }).sorted()
    }

    /// The titles of one family among `titles`, in their order.
    static func titles(of genre: RemediaGenre, among titles: [RemediaNetworkTitle]) -> [RemediaNetworkTitle] {
        titles.filter { families(of: $0.item.genres).contains(genre) }
    }

    // MARK: - Tiles

    /// One family's tile on the Search page: how many titles he has of it, and the wide pictures
    /// its card shows, one a day. Kept on disk, so it names its family by key.
    struct Tile: Hashable, Sendable, Codable {
        let genre: String
        let count: Int
        /// The first of its pictures. nil: none of its titles has a wide picture another tile
        /// does not show. Its name on a plain tile.
        let picture: URL?
        /// The pictures after it. nil: none, and in what a build from before a card had more kept.
        var more: [URL]?

        var family: RemediaGenre? { RemediaGenres.genre(key: genre) }
        var pictures: [URL] { (picture.map { [$0] } ?? []) + (more ?? []) }
    }

    /// The families that have a tile, from a listing of the library: those he has `titlesForATile`
    /// titles of, most first (families of one size in the list's order), `tilesInARow` at most,
    /// each with its titles. None when that is fewer than `tilesForARow`: a row of two tiles is
    /// no row. The tiles themselves are made with the Moods row's (`RemediaWayIn.tiles`).
    static func held(from titles: [RemediaNetworkTitle]) -> [(key: String, titles: [RemediaNetworkTitle])] {
        var held: [[RemediaNetworkTitle]] = Array(repeating: [], count: all.count)
        for title in titles {
            for family in places(of: title.item.genres) { held[family].append(title) }
        }
        let families = held.indices.filter { held[$0].count >= titlesForATile }
            .sorted { held[$0].count != held[$1].count ? held[$0].count > held[$1].count : $0 < $1 }
            .prefix(tilesInARow)
        return families.count >= tilesForARow ? families.map { (all[$0].key, held[$0]) } : []
    }

    // MARK: - A card's pictures

    /// The pictures of the cards of a page, a list for each card, in the cards' order: the art
    /// of a mood's card and a genre's rotates, so each has several. Dealt in rounds: in each
    /// round each card takes the wide picture of its best rated title that no card has taken,
    /// `each` rounds at most. So a card's first picture is the one it had when it had one, and
    /// no picture is in two cards' lists. A card whose titles other cards took has fewer, or none.
    static func pictures(for cards: [[RemediaNetworkTitle]], each: Int = picturesForATile) -> [[URL]] {
        // Each card's titles that have a wide picture, the best rated first.
        var waiting: [ArraySlice<(title: MediaItemRef, picture: URL)>] = cards.map { card in
            RemediaNetworkPage.listed(card, by: .ratingDesc).compactMap { title in title.artwork.backdrop.map { (title.ref, $0) } }[...]
        }
        var taken = Set<MediaItemRef>(), dealt = [[URL]](repeating: [], count: cards.count)
        for _ in 0..<each {
            for card in cards.indices {
                while let next = waiting[card].popFirst() {
                    guard taken.insert(next.title).inserted else { continue }
                    dealt[card].append(next.picture)
                    break
                }
            }
        }
        return dealt
    }

    /// Which of a card's pictures a day shows: the next each day, round and round. With no
    /// day, its first.
    static func picture(of pictures: [URL], on day: Int?) -> URL? {
        guard let day, !pictures.isEmpty else { return pictures.first }
        return pictures[((day % pictures.count) + pictures.count) % pictures.count]
    }

    /// The day the cards go by: the number the page's top picture goes by
    /// (`RemediaDiscoverPage.day`), so both change at the same midnight. None in a test run,
    /// unless its start names a day (`RemediaSeasons.today`).
    static func day(now: Date, environment: [String: String]) -> Int? {
        RemediaSeasons.today(now: now, environment: environment).map { RemediaDiscoverPage.day($0) }
    }
}

/// A genre's page is the app's library page, handed a library that stands for the family, as a
/// network's page is handed one that stands for the network (`RemediaNetworkPage`).
nonisolated enum RemediaGenrePage {
    /// What the provider id of such a library ends in. The rest is its server's own id, so the
    /// library still reads as a Jellyfin one.
    static let providerSuffix = "#genres"

    /// Its `settingsKey`, "<server>#genres/<key>", is what a sort chosen for the genre is
    /// remembered under.
    static func library(for genre: RemediaGenre, onServer providerID: String) -> MediaLibrary {
        MediaLibrary(id: genre.key, providerID: providerID + providerSuffix, title: genre.name, kind: .mixed)
    }

    /// The family a library stands for. nil for any other library.
    static func genre(of library: MediaLibrary) -> RemediaGenre? {
        library.providerID.hasSuffix(providerSuffix) ? RemediaGenres.genre(key: library.id) : nil
    }

    /// The provider id of the server behind such a library's provider id. nil for any other id.
    static func server(ofProvider id: String) -> String? {
        id.hasSuffix(providerSuffix) ? String(id.dropLast(providerSuffix.count)) : nil
    }
}
