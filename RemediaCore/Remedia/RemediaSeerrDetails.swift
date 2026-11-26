// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeerrDetails.swift
//  Remedia
//
//  What Seerr says of one title the library does not have, and the app's own detail made of
//  it. The page it fills is the app's own for a title from TMDB: backdrop, name, kind
//  and genres, age rating, score, synopsis. Under the name it says "Not in your library".
//

import Foundation

/// A title as Seerr describes it at `tv/<id>` or `movie/<id>`.
nonisolated struct RemediaSeerrDetails: Sendable, Equatable, Decodable {
    struct Person: Sendable, Equatable {
        let id: Int
        let name: String
        /// The part played, or the job.
        let role: String?
        /// A file name of TMDB's.
        let picturePath: String?
    }

    /// The most people read from Seerr's list: a long-running series lists hundreds.
    static let mostPeople = 20

    let title: String
    let overview: String?
    let tagline: String?
    /// "2019-05-06".
    let released: String?
    /// A film's.
    let runtimeMinutes: Int?
    /// A series': the seasons that have an episode, without the specials. Those are the seasons
    /// Seerr asks for (read in its source, and seen), so the page and the question say one number.
    let seasons: Int?
    /// A series' regular seasons, each with whether Seerr takes a request for it. nil: Seerr
    /// listed no seasons, and the series is asked for whole.
    var regularSeasons: [RemediaSeerrSeason]?
    /// TMDB's, 0 to 10.
    let rating: Double?
    let genres: [String]
    /// The United States' rating: "TV-MA", "PG-13". nil when it has none.
    let ageRating: String?
    /// Every United States rating the title has: a film's, one for each release that has one.
    let certifications: [String]
    /// TMDB's keywords for the title, which is what a Jellyfin server's tags are. nil: Seerr did not say.
    let keywords: [String]?
    let posterPath: String?
    let backdropPath: String?
    /// In Seerr's order.
    let cast: [Person]
    /// A film's.
    let directors: [Person]
    let imdb: String?
    /// Seerr's own word: 2 requested, 3 being fetched, 4 partly there, 5 there. nil: not known to it.
    var status: Int?

    /// Asked for already, by anybody, or on the server by now.
    var isRequested: Bool { status.map { (2...5).contains($0) } ?? false }

    var year: Int? { released.flatMap { Int($0.prefix(4)) } }

    /// What the page says under the name, after the year: "3 seasons · Not in your library". A
    /// series that is only announced has no season with an episode yet, and says so: Seerr takes no
    /// request for it (its server from 3.5.0, its own request window before that too).
    var line: String {
        let missing = String(localized: "Not in your library")
        guard let seasons, seasons >= 0 else { return missing }
        let count = switch seasons {
        case 0: String(localized: "No seasons yet")
        case 1: String(localized: "1 season")
        default: String(localized: "\(seasons) seasons")
        }
        return "\(count) · \(missing)"
    }

    // MARK: - Reading Seerr's answer

    init(from decoder: Decoder) throws {
        let page = try Page(from: decoder)
        guard let name = page.name ?? page.title, !name.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "a title with no name"))
        }
        title = name
        overview = page.overview.flatMap { $0.isEmpty ? nil : $0 }
        tagline = page.tagline.flatMap { $0.isEmpty ? nil : $0 }
        released = (page.firstAirDate ?? page.releaseDate).flatMap { $0.isEmpty ? nil : $0 }
        runtimeMinutes = page.runtime.flatMap { $0 > 0 ? $0 : nil }
        regularSeasons = page.seasons.map { listed in
            let requests = (page.mediaInfo?.requests ?? []).filter {
                $0.is4k != true && !RemediaSeerrSeason.Seerr.lets.contains($0.status ?? 0)
            }
            let known = (page.mediaInfo?.seasons ?? []).compactMap { season in
                season.seasonNumber.flatMap { number in season.status.map { (number, $0) } }
            }
            return RemediaSeerrSeason.regular(
                listed.map { ($0.seasonNumber ?? 0, $0.episodeCount ?? 0) },
                known: Dictionary(known, uniquingKeysWith: { first, _ in first }),
                asked: Set(requests.flatMap { ($0.seasons ?? []).compactMap(\.seasonNumber) }))
        }
        seasons = regularSeasons?.count ?? page.numberOfSeasons
        rating = page.voteAverage
        genres = (page.genres ?? []).compactMap(\.name)
        // A series can carry several United States ratings, and a film one for each release.
        let rated = ((page.contentRatings ?? page.releases)?.results ?? []).filter { $0.iso_3166_1 == "US" }
        certifications = rated.flatMap { [$0.rating] + ($0.release_dates ?? []).map(\.certification) }.compactMap { $0 }.filter { !$0.isEmpty }
        ageRating = certifications.first
        keywords = page.keywords.map { $0.compactMap(\.name) }
        posterPath = page.posterPath
        backdropPath = page.backdropPath
        let people = { (credits: [Page.Credit], role: (Page.Credit) -> String?) in
            credits.prefix(Self.mostPeople).compactMap { credit -> Person? in
                guard let id = credit.id, let name = credit.name, !name.isEmpty else { return nil }
                return Person(id: id, name: name, role: role(credit).flatMap { $0.isEmpty ? nil : $0 }, picturePath: credit.profilePath)
            }
        }
        cast = people(page.credits?.cast ?? []) { $0.character }
        directors = people((page.credits?.crew ?? []).filter { $0.job == "Director" }) { $0.job }
        imdb = (page.imdbId ?? page.externalIds?.imdbId).flatMap { $0.isEmpty ? nil : $0 }
        status = page.mediaInfo?.status
    }

    /// Seerr's own shape, of which the page reads a part.
    private struct Page: Decodable {
        struct Named: Decodable { let name: String? }
        struct Credit: Decodable {
            let id: Int?
            let name: String?
            let character: String?
            let job: String?
            let profilePath: String?
        }
        struct Credits: Decodable {
            let cast: [Credit]?
            let crew: [Credit]?
        }
        /// A country's rating of a series, or its releases of a film with their certificates.
        struct Rated: Decodable {
            struct Release: Decodable { let certification: String? }
            // swiftlint:disable:next identifier_name
            let iso_3166_1: String?
            let rating: String?
            // swiftlint:disable:next identifier_name
            let release_dates: [Release]?
        }
        struct Ratings: Decodable { let results: [Rated]? }
        /// A season as Seerr knows it, or as a request names it.
        struct Known: Decodable {
            let seasonNumber: Int?
            let status: Int?
        }
        struct Asked: Decodable {
            let status: Int?
            let is4k: Bool?
            let seasons: [Known]?
        }
        struct Info: Decodable {
            let status: Int?
            let seasons: [Known]?
            let requests: [Asked]?
        }
        struct Season: Decodable {
            let seasonNumber: Int?
            let episodeCount: Int?
        }
        struct External: Decodable { let imdbId: String? }

        let name: String?
        let title: String?
        let overview: String?
        let tagline: String?
        let firstAirDate: String?
        let releaseDate: String?
        let runtime: Int?
        let numberOfSeasons: Int?
        let seasons: [Season]?
        let voteAverage: Double?
        let genres: [Named]?
        let keywords: [Named]?
        let contentRatings: Ratings?
        let releases: Ratings?
        let posterPath: String?
        let backdropPath: String?
        let credits: Credits?
        let imdbId: String?
        let externalIds: External?
        let mediaInfo: Info?
    }
}

extension RemediaSeerrDetails {
    /// The people of a list as the app's own, each with a picture 185 px wide.
    @MainActor
    static func people(_ list: [Person], picture: (_ path: String, _ size: String) -> URL?) -> [MediaPerson] {
        list.map { person in
            MediaPerson(id: String(person.id), name: person.name, role: person.role,
                        imageURL: person.picturePath.flatMap { picture($0, "w185") })
        }
    }

    /// The page's detail. `picture` gives a TMDB picture's address from its file name and a width.
    @MainActor
    func detail(of ref: MediaItemRef, isFilm: Bool, picture: (_ path: String, _ size: String) -> URL?) -> MediaItemDetail {
        let poster = posterPath.flatMap { picture($0, "w500") }
        var ids = imdb.map { ["imdb": $0] } ?? [:]
        if let tmdb = TMDBMediaMapper.decodeItemID(ref.itemID)?.tmdbId { ids["tmdb"] = String(tmdb) }
        // The line under the name rides in the edition's place: the page draws it after the year
        // and the runtime, and reads it nowhere else.
        let item = MediaItem(
            ref: ref, kind: isFilm ? .movie : .show, title: title, sortTitle: nil, overview: overview, year: year,
            releaseDate: released, contentRating: ageRating, runtime: runtimeMinutes.map { TimeInterval($0 * 60) },
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: poster, backdrop: backdropPath.flatMap { picture($0, "w1280") }, thumbnail: poster, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil, editionTitle: line, genres: genres, externalIDs: ids)
        return MediaItemDetail(
            item: item, tagline: tagline, genres: genres, studios: [],
            cast: Self.people(cast, picture: picture), directors: Self.people(directors, picture: picture), writers: [],
            chapters: [], mediaSources: [], trailerURL: nil, contentRating: ageRating,
            ratings: MediaRating.ordered([MediaRating(rating, source: .tmdb)]), nextEpisode: nil, collections: [],
            externalIDs: ids)
    }
}
