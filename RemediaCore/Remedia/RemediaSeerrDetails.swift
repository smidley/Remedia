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

    struct Release: Sendable, Equatable {
        let country: String
        let type: Int
        let date: String
    }

    /// How long after a film's theatrical date the page still says it: a film still in its theatrical
    /// window. An older date with no digital date behind it says nothing, and the page keeps the year.
    static let theatricalWindowDays = 90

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
    /// A film's releases, one for each country and kind, as Seerr lists them. `type` is TMDB's: 2 a
    /// limited theatrical release, 3 a theatrical one, 4 a digital one. `date` is read as written,
    /// "2027-01-15T00:00:00.000Z" or less.
    let releases: [Release]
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
        releases = (page.releases?.results ?? []).flatMap { country in
            (country.release_dates ?? []).compactMap { release in
                guard let code = country.iso_3166_1, let type = release.type, let date = release.release_date else { return nil }
                return Release(country: code, type: type, date: date)
            }
        }
    }

    // MARK: - When it comes out

    /// What the facts line says in the year's place while the title is still to come: a film's
    /// theatrical and digital dates ("In theaters Jan 15, 2027 · Digital Feb 20, 2027"), or a series'
    /// first air date ("Premieres Jan 15, 2027"). A film's digital date is said only while it is
    /// still to come; its theatrical date is said while it is still to come, or, until a digital
    /// date has passed, as the date it came out if that was within `theatricalWindowDays`. nil: the film is out at home, or Seerr gave no full
    /// date, and the page keeps the year. A day counts as passed the day after it.
    func comingOut(isFilm: Bool, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String? {
        let today = calendar.startOfDay(for: now)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        let text = { (day: Date) in formatter.string(from: day) }
        guard isFilm else {
            return Self.day(released, in: calendar).flatMap { $0 >= today ? String(localized: "Premieres \(text($0))") : nil }
        }
        let dated = releases.compactMap { release in Self.day(release.date, in: calendar).map { (release, $0) } }
        // The United States' dates when it has any of this kind, else the first country that has.
        func chosen(_ types: [Int]) -> [(type: Int, day: Date)] {
            let ofKind = dated.filter { types.contains($0.0.type) }
            guard let country = ofKind.contains(where: { $0.0.country == "US" }) ? "US" : ofKind.first?.0.country else { return [] }
            return ofKind.filter { $0.0.country == country }.map { ($0.0.type, $0.1) }
        }
        // A wide release before a limited one; the earliest day still to come, or the latest one passed.
        let recent = calendar.date(byAdding: .day, value: -Self.theatricalWindowDays, to: today) ?? today
        func pick(_ list: [(type: Int, day: Date)], _ types: [Int], past: Bool) -> Date? {
            types.lazy.compactMap { type in
                let days = list.filter { $0.type == type }.map(\.day)
                return past ? days.filter { $0 < today && $0 >= recent }.max() : days.filter { $0 >= today }.min()
            }.first
        }
        let theatrical = chosen([3, 2]), digital = chosen([4])
        // Out at home: the film has nothing still to come, whatever its theatrical date.
        if digital.contains(where: { $0.day < today }) { return nil }
        let inTheaters = pick(theatrical, [3, 2], past: false) ?? pick(theatrical, [3, 2], past: true)
        let parts = [inTheaters.map { String(localized: "In theaters \(text($0))") },
                     pick(digital, [4], past: false).map { String(localized: "Digital \(text($0))") }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// A day written "2027-01-15" or "2027-01-15T00:00:00.000Z", as a day of the calendar. A year
    /// alone, or a year and a month, is no day.
    private static func day(_ raw: String?, in calendar: Calendar) -> Date? {
        guard let raw else { return nil }
        let parts = raw.prefix(10).split(separator: "-").map { Int($0) }
        guard parts.count == 3, let year = parts[0], let month = parts[1], let day = parts[2] else { return nil }
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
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
            struct Release: Decodable {
                let certification: String?
                let type: Int?
                // swiftlint:disable:next identifier_name
                let release_date: String?
            }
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
    func detail(of ref: MediaItemRef, isFilm: Bool, now: Date = Date(),
                picture: (_ path: String, _ size: String) -> URL?) -> MediaItemDetail {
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
            externalIDs: ids, comingOut: comingOut(isFilm: isFilm, now: now))
    }
}
