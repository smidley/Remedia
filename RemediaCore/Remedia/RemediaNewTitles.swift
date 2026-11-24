// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNewTitles.swift
//  Remedia
//
//  Whether a Jellyfin server holds a title it did not hold a moment ago, asked in one small
//  request. It is what a notice of new content rests on (`RemediaNewTitleCard`). Before anything
//  can say so, the app has to know, and it read its servers only at launch, on coming to the
//  front and after a watch-state change (`RemediaNewTitlesLook`, in the app, says when it asks).
//
//  The request is the server's newest film or episode, one title, with the count of all it
//  holds: `Items`, sorted by the date added, limit 1. What comes back is its stamp: the count,
//  and of the newest title its id, the date it was added, its name and its poster's tag. A new
//  title moves the stamp: the newest is another one, or, for a file that came with an older date
//  than the newest, the count is. So does a title taken away. The server answers as whoever is
//  signed in, so a user with limits is told only of titles that user may see.
//
//  The name and the poster are in the stamp because a server lists a title before it has read
//  its details. Measured on a Jellyfin 12.4.0: a film was listed a quarter of a second into its
//  scan, under its folder's name and with no picture, and had its own name and its poster a
//  third of a second later. A library that fetches its details from the internet has the same
//  steps seconds apart. Rows read in between hold the half-made title, and with the id and the
//  date alone nothing would read them again.
//
//  The stamp is kept in memory and compared: it is written nowhere, and no log holds it.
//
//  Measured on a Jellyfin 12.4.0 with 2,000 films and 28,000 episodes: about 650 bytes with no
//  picture's tag asked for, and about 160 more with the poster's, where one library's row of
//  twenty-four is 19 KB.
//
//  The cards in the corner (`RemediaNewTitleCards`, in the app) go by the stamp too. When it is
//  no longer what it was they ask what was added: each library's newest twenty films and
//  episodes, read on while every title read is new, and of the shows among the new ones whether
//  the user has played an episode. Those requests are below, with what tells a new title from
//  one that was there.
//

import Foundation

nonisolated enum RemediaNewTitles {
    /// How often the look is taken while the app is in front and nothing plays.
    static let every: Duration = .seconds(60)

    /// What the one request asks. The kinds are what plays: a show or a season is no newer than
    /// its newest episode.
    static let query = [
        URLQueryItem(name: "recursive", value: "true"),
        URLQueryItem(name: "includeItemTypes", value: "Movie,Episode,Video,MusicVideo"),
        URLQueryItem(name: "sortBy", value: "DateCreated"),
        URLQueryItem(name: "sortOrder", value: "Descending"),
        URLQueryItem(name: "limit", value: "1"),
        URLQueryItem(name: "fields", value: "DateCreated"),
        URLQueryItem(name: "enableUserData", value: "false"),
        URLQueryItem(name: "enableImageTypes", value: "Primary"),
    ]

    /// The count of all, and of the newest title its id, the date it was added, its name and
    /// its poster's tag. A server with nothing has a stamp too, so its first title is a change.
    static func stamp(of answer: JFQueryResult) -> String {
        let newest = answer.items?.first
        return "\(answer.totalRecordCount ?? 0)|\(newest?.id ?? "")|\(newest?.dateCreated ?? "")"
            + "|\(newest?.name ?? "")|\(newest?.imageTags?["Primary"] ?? "")"
    }
}

nonisolated extension RemediaNewTitles {
    /// How many of a library's newest titles one list holds.
    static let listed = 20
    /// How many lists of a library are read, at most, while every title read is new: a hundred
    /// titles. When more than that was added at once, no card gives a number.
    static let lists = 5

    /// One list of a library's newest films and episodes, the newest first, from place `start`
    /// on: with the pictures a card shows, the ids Seerr knows a title by, and whether the user
    /// has played or started each. Nothing else has a card, so nothing else is asked for.
    ///
    /// A library's own list, for two reasons. A card is for a title the app lists, so a library
    /// the sidebar does not show is not asked. And a season of episodes that lands after a film
    /// does not push the film out of what is read. An episode the server has a record of and no
    /// file for (Jellyfin's missing episodes) is left out: it is no new episode.
    ///
    /// Measured on a Jellyfin 12.4.0 with a made-up library: 22 KB for twenty films and 31 KB
    /// for twenty episodes, in 14 to 28 ms, and the same list with `isMissing=false` as without.
    static func listQuery(in library: String, from start: Int = 0) -> [URLQueryItem] {
        [
            URLQueryItem(name: "parentId", value: library),
            URLQueryItem(name: "recursive", value: "true"),
            URLQueryItem(name: "includeItemTypes", value: "Movie,Episode"),
            URLQueryItem(name: "isMissing", value: "false"),
            URLQueryItem(name: "sortBy", value: "DateCreated"),
            URLQueryItem(name: "sortOrder", value: "Descending"),
            URLQueryItem(name: "startIndex", value: String(start)),
            URLQueryItem(name: "limit", value: String(listed)),
            URLQueryItem(name: "fields", value: "DateCreated,ProviderIds"),
            URLQueryItem(name: "enableUserData", value: "true"),
            URLQueryItem(name: "enableTotalRecordCount", value: "false"),
        ]
    }

    /// A date as the server wrote it, in a form whose text sorts as the moments do. A Jellyfin
    /// server leaves the zeros off the end of a second's fraction (measured on 12.4.0: dates of
    /// 25 to 28 characters in one list), and as text "…36.4Z" sorts after "…36.40001Z". Here
    /// every fraction has seven digits, and the "Z" is left off.
    // ponytail: a server that wrote its dates with an offset other than Z would sort by its
    // local hours. Parse the dates if one is ever seen to.
    static func sortable(_ date: String) -> String {
        guard !date.isEmpty else { return "" }
        let parts = (date.hasSuffix("Z") ? String(date.dropLast()) : date).split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let fraction = parts.count > 1 ? String(parts[1].prefix(7)) : ""
        return parts[0] + "." + fraction.padding(toLength: 7, withPad: "0", startingAt: 0)
    }

    /// What the server says of shows: how many episodes of each the user has played, and the ids
    /// Seerr knows the show by. About 660 bytes a show.
    static func showsQuery(_ ids: [String]) -> [URLQueryItem] {
        [
            URLQueryItem(name: "ids", value: ids.joined(separator: ",")),
            URLQueryItem(name: "fields", value: "ProviderIds,RecursiveItemCount"),
            URLQueryItem(name: "enableUserData", value: "true"),
            URLQueryItem(name: "enableImages", value: "false"),
        ]
    }

    /// A title of the newest, and when the server says it was added, in the form that sorts
    /// (`sortable`).
    struct Entry: Sendable {
        let item: MediaItem
        let created: String
    }

    /// The titles among `entries` that are new, in the order given: the ones that are not among
    /// `seen`, the ids of the titles that were listed before.
    ///
    /// New is told by a title's id and not by its date, because a server dates a title by its
    /// file (measured on 12.4.0: a film whose file was a day old stood at place 39 of 78 by
    /// date). A title can come in dated before one that came earlier.
    ///
    /// A title dated at or before `floor` is not new either. `floor` is when the oldest title of
    /// a library's full first list was added: whatever is dated at or before it was there too,
    /// below the list, and comes into the list when a newer title is taken away. "" when the
    /// first list held every title the library had. Dates are compared in the form that sorts.
    // ponytail: a title that comes in dated at or before `floor`, or below the twenty newest
    // of its library that were there already, is not seen: its file is older than those twenty.
    // It is that far down the server's own list of what was added too. The look's stamp has the
    // count of all titles: go by that, and read further down, if a card is ever missed for such
    // a file.
    static func fresh(in entries: [Entry], besides seen: Set<String>, after floor: String) -> [Entry] {
        entries.filter { !seen.contains($0.item.ref.itemID) && $0.created > floor }
    }
}

extension JellyfinProvider {
    /// One list of a library's newest films and episodes, from place `start` on, as the app's
    /// own items, with their dates.
    func remediaNewestTitles(in library: String, from start: Int = 0) async throws -> [RemediaNewTitles.Entry] {
        let answer: JFQueryResult = try await client.get("Items", RemediaNewTitles.listQuery(in: library, from: start))
        return (answer.items ?? []).map {
            RemediaNewTitles.Entry(item: JellyfinMediaMapper.item($0, providerID: id, baseURL: baseURL),
                                   created: RemediaNewTitles.sortable($0.dateCreated ?? ""))
        }
    }

    /// What the server says of the shows `ids`: the ones it lists for this user.
    func remediaShows(_ ids: [String]) async throws -> [MediaItem] {
        let answer: JFQueryResult = try await client.get("Items", RemediaNewTitles.showsQuery(ids))
        return await map(answer.items)
    }

    /// The server's stamp, as whoever is signed in sees its titles. One request.
    func remediaNewestStamp() async throws -> String {
        let answer: JFQueryResult = try await client.get("Items", RemediaNewTitles.query)
        return RemediaNewTitles.stamp(of: answer)
    }
}
