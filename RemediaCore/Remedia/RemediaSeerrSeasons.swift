// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeerrSeasons.swift
//  Remedia
//
//  What Seerr says of each season of a series, so that a request can be for some of them.
//  Seerr describes a series at `tv/<id>` with every season TMDB lists, with its own word of
//  the seasons its media server has, and with the requests made for it. A season can be asked
//  for when none of that holds it.
//
//  The rule is Seerr's own, read in 3.5.2's source and measured on one: a request's seasons
//  are those numbered above 0 that have an episode, without the seasons of any request that is
//  neither declined nor over, and without the seasons Seerr has any of. A request for none of
//  what is left is answered 202, "No seasons available to request". The 4K copy has requests and
//  a status of its own, which the app does not ask for and does not count.
//

import Foundation

/// One regular season of a series: not its specials, and not a season without an episode.
nonisolated struct RemediaSeerrSeason: Sendable, Equatable {
    nonisolated enum State: Sendable, Equatable {
        /// Seerr takes a request for it.
        case open
        /// A request holds it, or Seerr is fetching it.
        case requested
        /// Some of its episodes are on the media server.
        case partly
        /// On the media server.
        case there
    }

    let number: Int
    let episodes: Int
    var state: State

    /// Seerr's word of a season it knows (`mediaInfo.seasons`), or of a request (`mediaInfo.requests`).
    enum Seerr {
        /// A media status of 1 is unknown and 7 is deleted: both leave a season open.
        static let leavesOpen: Set<Int> = [1, 7]
        static let partly = 4, there = 5
        /// A request that was declined (3) or is over (5) holds no season.
        static let lets: Set<Int> = [3, 5]
    }

    /// The regular seasons of `listed`, each with where it stands. `known` is Seerr's status of
    /// the seasons it knows, by number, and `asked` the seasons of its live requests.
    static func regular(_ listed: [(number: Int, episodes: Int)], known: [Int: Int], asked: Set<Int>) -> [RemediaSeerrSeason] {
        var seen = Set<Int>()
        return listed.filter { $0.number > 0 && $0.episodes > 0 && seen.insert($0.number).inserted }
            .sorted { $0.number < $1.number }
            .map { season in
                let status = known[season.number]
                let state: State = switch status {
                case Seerr.there?: .there
                case Seerr.partly?: .partly
                case let status? where !Seerr.leavesOpen.contains(status): .requested
                default: asked.contains(season.number) ? .requested : .open
                }
                return RemediaSeerrSeason(number: season.number, episodes: season.episodes, state: state)
            }
    }
}

extension Array where Element == RemediaSeerrSeason {
    /// The numbers of the seasons Seerr takes a request for, in order.
    nonisolated var open: [Int] { filter { $0.state == .open }.map(\.number) }
}

extension RemediaSeerrDetails {
    /// A request the app made went through: for `numbers`, or for every open season with nil.
    /// What is kept of the series then says so, as Seerr's own answer will.
    mutating func asked(_ numbers: [Int]?) {
        if let seasons = regularSeasons {
            regularSeasons = seasons.map { season in
                var season = season
                if season.state == .open, numbers?.contains(season.number) ?? true { season.state = .requested }
                return season
            }
        }
        if !isRequested { status = 2 }
    }
}
