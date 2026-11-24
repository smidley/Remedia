// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeerrRows.swift
//  Remedia
//
//  A network's rows from Seerr's lists: Popular, New and Top Rated. A title the library has is
//  the server's own item, so it looks and plays as it does anywhere. A title it lacks is a TMDB
//  title, which opens a page about it. A title that sits only in a library the sidebar hides is
//  neither: it is left out.
//
//  Discover's rows from Seerr are made the same way (`rows(_:placed:picture:)`), and so is a
//  search's Available to Request (`searched(_:placed:beside:picture:)`). A genre's More to
//  Request holds only titles the library lacks (`moreToRequest`).
//

import Foundation

nonisolated enum RemediaSeerrRows {
    enum Placing: Equatable, Sendable {
        /// In the library: the server's own item.
        case his(MediaItem)
        /// On the server, and not his to see here. Left out of every row.
        case hidden
        case notHis
    }

    /// The provider id of a title no server has (`TMDBMediaMapper.providerID`).
    static let providerID = "tmdb"

    /// What Jellyfin is asked to find `title` by: every id Seerr has for it.
    static func match(_ title: RemediaSeerrTitle) -> TitleMatch {
        var ids = ["tmdb": String(title.tmdb)]
        if let imdb = title.imdb, !imdb.isEmpty { ids["imdb"] = imdb }
        if let tvdb = title.tvdb { ids["tvdb"] = String(tvdb) }
        return TitleMatch(kind: title.isFilm ? .movie : .show, externalIDs: ids)
    }

    /// Where each title stands, by `itemID`. `own` are the network's titles the page has, from the
    /// libraries the sidebar shows. `onServer` are the server's items for the rest. `visible` are
    /// the ids of those that sit in a shown library, or nil when no library is hidden.
    ///
    /// Seerr's own word (4 partly on the server, 5 on it) only ever hides a title: Seerr takes a
    /// request for a title it has, so one the app cannot find is not offered.
    static func placed(_ titles: [RemediaSeerrTitle], own: [MediaItem], onServer: [MediaItem],
                       visible: Set<String>?) -> [String: Placing] {
        var placed: [String: Placing] = [:]
        // ponytail: a scan of the network's titles for each of Seerr's, which for a list of everything is thousands by
        // hundreds, off the main actor. Index by id if a network's library runs to tens of thousands.
        for title in titles where placed[title.itemID] == nil {
            let match = match(title)
            let isIt = { (item: MediaItem) in match.matches(kind: item.kind, ids: item.externalIDs ?? [:]) }
            if let item = own.first(where: isIt) {
                placed[title.itemID] = .his(item)
            } else if let item = onServer.first(where: isIt) {
                placed[title.itemID] = visible?.contains(item.ref.itemID) == false ? .hidden : .his(item)
            } else {
                placed[title.itemID] = title.status == 4 || title.status == 5 ? .hidden : .notHis
            }
        }
        return placed
    }

    /// A title the library lacks, as the app's own item. `picture` gives a TMDB picture's address
    /// from its file name and a width.
    static func item(_ title: RemediaSeerrTitle, picture: (_ path: String, _ size: String) -> URL?) -> MediaItem {
        let poster = title.posterPath.flatMap { picture($0, "w500") }
        var item = MediaItem(
            ref: MediaItemRef(providerID: providerID, itemID: title.itemID), kind: title.isFilm ? .movie : .show,
            title: title.title, sortTitle: RemediaNetworkPage.sortName(of: title.title), overview: title.overview, year: title.year,
            releaseDate: title.released, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: poster, backdrop: title.backdropPath.flatMap { picture($0, "w1280") }, thumbnail: poster, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil, externalIDs: match(title).externalIDs)
        // Seerr's 2 is asked for and 3 is being fetched: its poster says so, in the plus's place.
        if let status = title.status, (2...3).contains(status) { item.isRequested = true }
        return item
    }

    /// Seerr's matches for a search, sorted. `alsoHis` are the server's own items that its own
    /// search did not list (`listed` are the ones it did): they join Movies & TV. `toRequest` are
    /// the titles the library lacks, twenty at most. A hidden title is in neither, and each title
    /// is there once, in Seerr's order.
    static func searched(_ titles: [RemediaSeerrTitle], placed: [String: Placing], beside listed: [MediaItem],
                         picture: (_ path: String, _ size: String) -> URL?) -> (alsoHis: [MediaItem], toRequest: [MediaItem]) {
        var seen: Set<String> = [], his = Set(listed.map(\.ref))
        var alsoHis: [MediaItem] = [], toRequest: [MediaItem] = []
        for title in titles where seen.insert(title.itemID).inserted {
            switch placed[title.itemID] {
            case .his(let item): if his.insert(item.ref).inserted { alsoHis.append(item) }
            case .hidden: break
            case .notHis, nil: toRequest.append(item(title, picture: picture))
            }
        }
        return (alsoHis, Array(toRequest.prefix(RemediaNetworkPage.rowLength)))
    }

    /// More to Request is a row from this many titles.
    static let titlesForMoreToRequest = 3

    /// A genre's More to Request: the titles of Seerr's two lists that the library lacks, a film
    /// and a series by turns in each list's order, each once, twenty at most. nil with fewer
    /// than `titlesForMoreToRequest`.
    ///
    /// Only a title placed as not his is offered. One that is his is on the page already, in its
    /// list. A hidden one is left out, and so is one with no placing: a title is never offered
    /// for a request on a guess.
    static func moreToRequest(id: String, films: [RemediaSeerrTitle], series: [RemediaSeerrTitle], placed: [String: Placing],
                              picture: (_ path: String, _ size: String) -> URL?) -> RemediaNetworkPage.Row? {
        var seen = Set<String>()
        func lacking(_ titles: [RemediaSeerrTitle]) -> [RemediaSeerrTitle] {
            titles.filter { placed[$0.itemID] == .notHis && seen.insert($0.itemID).inserted }
        }
        let films = lacking(films), series = lacking(series)
        var turns: [RemediaSeerrTitle] = []
        for place in 0..<max(films.count, series.count) {
            if place < films.count { turns.append(films[place]) }
            if place < series.count { turns.append(series[place]) }
        }
        guard turns.count >= titlesForMoreToRequest else { return nil }
        return RemediaNetworkPage.Row(id: id, title: String(localized: "More to Request"),
                                      items: turns.prefix(RemediaNetworkPage.rowLength).map { item($0, picture: picture) })
    }

    /// "Popular on HBO", "New on HBO", "Top Rated on HBO" ("from" for a studio).
    static func rows(of network: RemediaNetwork, lists: RemediaSeerrLists.Lists, placed: [String: Placing],
                     picture: (_ path: String, _ size: String) -> URL?) -> [RemediaNetworkPage.Row] {
        let name = network.name, key = network.key, from = network.group == .studio
        return rows([
            ("\(key).popular", from ? String(localized: "Popular from \(name)") : String(localized: "Popular on \(name)"), lists.popular),
            ("\(key).new", from ? String(localized: "New from \(name)") : String(localized: "New on \(name)"), lists.new),
            ("\(key).topRated", from ? String(localized: "Top Rated from \(name)") : String(localized: "Top Rated on \(name)"), lists.topRated),
        ], placed: placed, picture: picture)
    }

    /// Rows of Seerr's titles: `named` in order, each in Seerr's order, at most twenty titles a
    /// row, a hidden one left out, and a row with none left is no row.
    static func rows(_ named: [(id: String, title: String, titles: [RemediaSeerrTitle])], placed: [String: Placing],
                     picture: (_ path: String, _ size: String) -> URL?) -> [RemediaNetworkPage.Row] {
        named.compactMap { row in
            let items = row.titles.compactMap { title -> MediaItem? in
                switch placed[title.itemID] {
                case .his(let item): item
                case .hidden: nil
                case .notHis, nil: item(title, picture: picture)
                }
            }
            guard !items.isEmpty else { return nil }
            return RemediaNetworkPage.Row(id: row.id, title: row.title, items: Array(items.prefix(RemediaNetworkPage.rowLength)))
        }
    }
}
