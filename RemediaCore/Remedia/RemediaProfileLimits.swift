// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfileLimits.swift
//  Remedia
//
//  What a Jellyfin server lets one of its users see, as the app has to know it. The server holds
//  its own titles to these limits by itself. The app reads them for the two things the server
//  cannot do: holding Seerr's titles to the same limits, and deciding who gets Settings.
//
//  Measured on a Jellyfin 12.4.0 (2026-11-13). The rating limit is a score of the server's own
//  table (G 0, PG 10, PG-13 13, TV-14 14, R 17), so the app has no scale of its own.
//

import Foundation

/// The limits on one user, from the `Policy` of `Users/Me`: the dashboard's Parental Control tab.
nonisolated struct RemediaProfileLimits: Codable, Equatable, Sendable {
    /// The highest rating the user may see, as a score of the server's table. Nil: no rating limit.
    var maxScore: Int?
    /// The sub rating that goes with it (TV-PG-D is one above TV-PG). Nil: only the score counts.
    var maxSubScore: Int?
    /// The kinds of title the user may not see without a rating ("Movie", "Series", ...).
    var blockUnrated: [String] = []
    var blockedTags: [String] = []
    var allowedTags: [String] = []
    var allLibraries = true
    var hasSchedule = false
    var isAdministrator = false
    /// Whether the server has said what the user's limits are. It tells a user the server said
    /// has none from one nothing is known of.
    var isRead = false

    /// Nothing known of the user: the server has not said what its limits are. Such a user is
    /// held to limits until it does.
    static let unknown = RemediaProfileLimits()

    /// What the server said of a user with no limits.
    static let none = RemediaProfileLimits(isRead: true)

    /// Whether nothing is known of the user: nothing was read and nothing is kept. Limits kept by
    /// a build that wrote no `isRead` were read, so only a user with nothing kept is this.
    var isUnknown: Bool { self == .unknown }

    /// A rating limit, unrated titles blocked, a tag rule, or hours of its own. Being kept out of
    /// some libraries is not one: such a user is most often an adult.
    private var hasRules: Bool {
        maxScore != nil || !blockUnrated.isEmpty || !blockedTags.isEmpty || !allowedTags.isEmpty || hasSchedule
    }

    /// How free the user is known to be, least free first.
    nonisolated enum Standing: Comparable, Sendable { case limited, unknown, free }

    var standing: Standing { hasRules ? .limited : isUnknown ? .unknown : .free }

    /// A user with limits: one the server gave rules, or one nothing is known of.
    var hasLimits: Bool { standing != .free }

    /// Whether a title from outside the server (Seerr's) has to be judged before this user sees it.
    var judgesTitles: Bool {
        isUnknown || maxScore != nil || blocksUnrated(series: false) || blocksUnrated(series: true)
            || !blockedTags.isEmpty || !allowedTags.isEmpty
    }

    private func blocksUnrated(series: Bool) -> Bool { blockUnrated.contains(series ? "Series" : "Movie") }

    /// The server's own rule: with no sub rating in the limit only the score counts; with one,
    /// both must be within it.
    private func within(_ rating: RemediaRatingTable.Score) -> Bool {
        guard let maxScore else { return true }
        if let maxSubScore { return rating.score <= maxScore && rating.sub <= maxSubScore }
        return rating.score <= maxScore
    }

    /// Whether this user may be shown a title the server does not have.
    ///
    /// `certifications` are its United States ratings, one for each release, and `keywords` its
    /// TMDB keywords, which is what a Jellyfin server's tags are. Where a rating is needed, the
    /// strictest one the table knows counts, and a title with none it knows is left out: stricter
    /// than the server, which shows an unrated title unless told to block it. A user with tag
    /// rules alone is asked for no rating. A user nothing is known of is shown none.
    func allows(certifications: [String], keywords: [String], isSeries: Bool, table: RemediaRatingTable?) -> Bool {
        guard !isUnknown else { return false }
        let words = Set(keywords.map { $0.lowercased() })
        if blockedTags.contains(where: { words.contains($0.lowercased()) }) { return false }
        if !allowedTags.isEmpty, !allowedTags.contains(where: { words.contains($0.lowercased()) }) { return false }
        guard maxScore != nil || blocksUnrated(series: isSeries) else { return true }
        // A release with nothing written, or an unrated cut ("NR"), has no score and is passed
        // over when another release has one.
        guard let table else { return false }
        let ratings = certifications.compactMap(table.score(of:))
        return !ratings.isEmpty && ratings.allSatisfy(within)
    }

    /// What Seerr is asked for where it can filter a list by certification.
    enum SeerrAsk: Equatable, Sendable {
        case everything
        /// The lowest and the highest certification, with `certificationCountry=US`.
        case between(String, String)
        case nothing
    }

    /// The certifications Seerr can be asked for, in the order TMDB ranks them.
    static let filmLadder = ["G", "PG", "PG-13", "R", "NC-17"]
    static let seriesLadder = ["TV-Y", "TV-Y7", "TV-G", "TV-PG", "TV-14", "TV-MA"]

    /// The range inside this user's limit. Seerr's filter is not exact (measured: a series can
    /// carry several ratings and any one matches), and a rung between two allowed ones can be
    /// over the limit (TV-Y7 between TV-Y and TV-G), so each title is still judged by `allows`.
    func seerrAsk(films: Bool, table: RemediaRatingTable?) -> SeerrAsk {
        guard !isUnknown else { return .nothing }
        let ladder = films ? Self.filmLadder : Self.seriesLadder
        guard maxScore != nil else {
            return blocksUnrated(series: !films) ? .between(ladder[0], ladder[ladder.count - 1]) : .everything
        }
        guard let table, let highest = ladder.last(where: { table.score(of: $0).map(within) ?? false }) else {
            return .nothing
        }
        return .between(ladder[0], highest)
    }
}

nonisolated extension RemediaProfileLimits {
    /// As saved with a profile. A field another build did not write reads as its default, so
    /// the limits a build does know are never lost with it.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        maxScore = try values.decodeIfPresent(Int.self, forKey: .maxScore)
        maxSubScore = try values.decodeIfPresent(Int.self, forKey: .maxSubScore)
        blockUnrated = try values.decodeIfPresent([String].self, forKey: .blockUnrated) ?? []
        blockedTags = try values.decodeIfPresent([String].self, forKey: .blockedTags) ?? []
        allowedTags = try values.decodeIfPresent([String].self, forKey: .allowedTags) ?? []
        allLibraries = try values.decodeIfPresent(Bool.self, forKey: .allLibraries) ?? true
        hasSchedule = try values.decodeIfPresent(Bool.self, forKey: .hasSchedule) ?? false
        isAdministrator = try values.decodeIfPresent(Bool.self, forKey: .isAdministrator) ?? false
        isRead = try values.decodeIfPresent(Bool.self, forKey: .isRead) ?? false
    }
}

/// The server's rating table (`Localization/ParentalRatings`, which any user may read): what
/// score each rating's name has.
nonisolated struct RemediaRatingTable: Equatable, Sendable {
    nonisolated struct Score: Equatable, Sendable {
        let score: Int
        let sub: Int
    }

    private let scores: [String: Score]

    init(parentalRatings data: Data) throws {
        var scores: [String: Score] = [:]
        for entry in try JellyfinJSON.decoder().decode([RatingEntry].self, from: data) {
            guard let name = entry.name, let score = entry.ratingScore?.score ?? entry.value else { continue }
            scores[name.lowercased()] = Score(score: score, sub: entry.ratingScore?.subScore ?? 0)
        }
        self.scores = scores
    }

    /// Nil for a name the table does not have, which "NR" and an empty name are.
    func score(of name: String) -> Score? {
        scores[name.trimmingCharacters(in: .whitespaces).lowercased()]
    }
}

private nonisolated struct RatingEntry: Decodable {
    let name: String?
    let value: Int?
    let ratingScore: Rating?
    nonisolated struct Rating: Decodable {
        let score: Int?
        let subScore: Int?
    }
}

/// A user of a Jellyfin server, as `Users/Me` or a sign-in's answer describes one.
nonisolated struct RemediaJellyfinUser: Decodable, Equatable, Sendable {
    let id: String
    let name: String
    /// The tag of the user's picture on the server. Nil: the user has none.
    let pictureTag: String?
    let limits: RemediaProfileLimits
    /// Whether the server lets the user change its own picture (`EnableUserPreferenceAccess`,
    /// measured: 403 without it). An answer that does not say is taken for yes: the server refuses for itself.
    let maySetPicture: Bool

    private enum Keys: String, CodingKey { case id, name, primaryImageTag, policy }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        pictureTag = try values.decodeIfPresent(String.self, forKey: .primaryImageTag)
        let policy = try values.decodeIfPresent(UserPolicy.self, forKey: .policy)
        // An answer with no policy says nothing of the user's limits.
        limits = policy?.limits ?? .unknown
        maySetPicture = policy?.enableUserPreferenceAccess ?? true
    }
}

private nonisolated struct UserPolicy: Decodable {
    let isAdministrator: Bool?
    let maxParentalRating: Int?
    let maxParentalSubRating: Int?
    let blockUnratedItems: [String]?
    let blockedTags: [String]?
    let allowedTags: [String]?
    let enableAllFolders: Bool?
    let accessSchedules: [Schedule]?
    let enableUserPreferenceAccess: Bool?
    /// Only whether there is one is read.
    nonisolated struct Schedule: Decodable {}

    var limits: RemediaProfileLimits {
        RemediaProfileLimits(
            maxScore: maxParentalRating,
            maxSubScore: maxParentalSubRating,
            blockUnrated: blockUnratedItems ?? [],
            blockedTags: blockedTags ?? [],
            allowedTags: allowedTags ?? [],
            allLibraries: enableAllFolders ?? true,
            hasSchedule: !(accessSchedules ?? []).isEmpty,
            isAdministrator: isAdministrator ?? false,
            isRead: true
        )
    }
}
