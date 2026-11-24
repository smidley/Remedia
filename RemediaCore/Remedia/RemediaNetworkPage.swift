// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNetworkPage.swift
//  Remedia
//
//  A network's page is the app's library page, handed a library that stands for the network
//  so that the screen reflects the network's content, as it would in a streaming service's
//  own app such as Disney+ or Netflix. These are the page's rules: which
//  rows it has, how its list is ordered, how its letters are counted. The page asks its server
//  once for the network's titles, and everything here is worked out from that answer.
//

import Foundation

nonisolated enum RemediaNetworkPage {
    /// The most titles in a row.
    static let rowLength = 20
    /// Top Rated shows from this many titles with a rating. With fewer it repeats the row above it.
    static let titlesForTopRated = 6
    static let titlesForAGenreRow = 6
    static let genreRows = 2

    // MARK: - The library that stands for a network

    /// What the provider id of such a library ends in. The rest is its server's own id, so the
    /// library still reads as a Jellyfin one.
    static let providerSuffix = "#networks"

    /// Its `settingsKey`, "<server>#networks/<key>", is what a sort chosen for the network is
    /// remembered under.
    static func library(for network: RemediaNetwork, onServer providerID: String) -> MediaLibrary {
        MediaLibrary(id: network.key, providerID: providerID + providerSuffix, title: network.name, kind: .mixed)
    }

    /// The network a library stands for. nil for a server's own library.
    static func network(of library: MediaLibrary) -> RemediaNetwork? {
        library.providerID.hasSuffix(providerSuffix) ? RemediaNetworks.network(key: library.id) : nil
    }

    static func isNetwork(_ library: MediaLibrary?) -> Bool {
        library.flatMap(network(of:)) != nil
    }

    /// The provider id of the server behind such a library's provider id. nil for any other id.
    static func server(ofProvider id: String) -> String? {
        id.hasSuffix(providerSuffix) ? String(id.dropLast(providerSuffix.count)) : nil
    }

    /// Answers a library page's questions for a library that stands for a network.
    /// `MediaProviderRegistry` asks it for an id it does not hold. The Apple TV app sets it,
    /// since the answer needs the libraries the sidebar shows.
    @MainActor static var provider: ((String) -> (any MediaProvider)?)?

    // MARK: - Rows

    struct Row: Hashable, Sendable {
        let id: String
        let title: String
        let items: [MediaItem]
    }

    /// The page's rows. `watching` is Home's Continue Watching.
    ///
    /// Continue Watching, when something of the network's is in progress. Recently Added,
    /// always. Top Rated, from six titles with a rating. Then the two genres with the most
    /// titles, each with six or more.
    static func rows(of network: RemediaNetwork, titles: [RemediaNetworkTitle], watching: [MediaItem]) -> [Row] {
        var rows = [continueWatching(of: network, titles: titles, watching: watching)].compactMap { $0 }
        let newest = ordered(titles, by: \.added)
        if !newest.isEmpty {
            rows.append(Row(id: "\(network.key).recentlyAdded", title: String(localized: "Recently Added"),
                            items: newest.prefix(rowLength).map(\.item)))
        }
        // A title with no rating is not "top rated", wherever a sort would put it.
        let rated = titles.filter { $0.rating != nil }
        if rated.count >= titlesForTopRated {
            rows.append(Row(id: "\(network.key).topRated", title: String(localized: "Top Rated"),
                            items: ordered(rated, by: \.rating).prefix(rowLength).map(\.item)))
        }
        var byGenre: [String: [RemediaNetworkTitle]] = [:]
        for title in newest {
            for genre in Set(title.item.genres ?? []) { byGenre[genre, default: []].append(title) }
        }
        let largest = byGenre.filter { $0.value.count >= titlesForAGenreRow }
            .sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
            .prefix(genreRows)
        for (genre, list) in largest {
            rows.append(Row(id: "\(network.key).genre.\(genre)", title: genre, items: list.prefix(rowLength).map(\.item)))
        }
        return rows
    }

    /// "Continue Watching on HBO": what of the network's is in progress, out of Home's row. nil
    /// when nothing is.
    static func continueWatching(of network: RemediaNetwork, titles: [RemediaNetworkTitle], watching: [MediaItem]) -> Row? {
        let own = Set(titles.map(\.item.ref))
        let continuing = watching.filter { own.contains($0.ref) || $0.grandparentRef.map(own.contains) == true }
        guard !continuing.isEmpty else { return nil }
        let title = network.group == .studio
            ? String(localized: "Continue Watching from \(network.name)")
            : String(localized: "Continue Watching on \(network.name)")
        return Row(id: "\(network.key).continueWatching", title: title, items: continuing)
    }

    // MARK: - The list

    /// Every title of a network, for its list, which holds all the titles available on that
    /// network, also those that are not on the server yet: the library's own,
    /// every one, then Seerr's in Seerr's order. A title of Seerr's that the library lacks is the
    /// TMDB item, which carries the plus. One that is on the server, though the server does not
    /// file it under the network, is the server's item. A hidden title is left out, and so is one
    /// with no placing: a title is never offered for a request on a guess. Each title is there once.
    ///
    /// A title of Seerr's sorts by TMDB's rating only from the votes the Top Rated row asks for.
    /// Measured 2026-11-13: without that floor, HBO's list by rating opened on five titles rated
    /// 10 by one vote each.
    static func everything(own: [RemediaNetworkTitle], listed: [RemediaSeerrTitle], placed: [String: RemediaSeerrRows.Placing],
                           picture: (_ path: String, _ size: String) -> URL?) -> [RemediaNetworkTitle] {
        var all = own
        var held = Set(own.map(\.item.ref)), seen = Set<String>()
        for title in listed where seen.insert(title.itemID).inserted {
            let rating = (title.votes ?? 0) >= RemediaSeerrQuery.votesForTopRated ? title.rating : nil
            switch placed[title.itemID] {
            case .his(let item):
                // The library's, with no date added here. The empty date sorts under every real one, so Recently Added
                // lists it after the library's dated titles and ahead of the titles the library lacks.
                // ponytail: an empty date, not the server's. Ask the server for it if "oldest first" is ever offered here.
                if held.insert(item.ref).inserted { all.append(RemediaNetworkTitle(item: item, studios: [], added: "", rating: rating)) }
            case .notHis:
                all.append(RemediaNetworkTitle(item: RemediaSeerrRows.item(title, picture: picture), studios: [], added: nil, rating: rating))
            case .hidden, nil:
                break
            }
        }
        return all
    }

    /// The name a title the library lacks sorts by: the rule a Jellyfin server uses for its own
    /// sort names, so the two kinds stand in one alphabet: the page's All Titles list is just
    /// all titles, alphabetically. Measured on 12.4.0: "The Last of Us"
    /// has the sort name "last of us".
    // ponytail: small letters and a leading English article, no more. A server set to drop other words, or the signs
    // Jellyfin drops (' & ,), sorts a title a place or two apart. Copy more of its rule if that shows.
    static func sortName(of title: String) -> String {
        let small = title.lowercased()
        for article in ["the ", "a ", "an "] where small.hasPrefix(article) { return String(small.dropFirst(article.count)) }
        return small
    }

    /// The sorts the page offers: the ones `listed` can apply to what the page holds.
    static let sorts: [LibrarySortOption] = [.titleAsc, .titleDesc, .addedAtDesc, .releaseDateDesc, .ratingDesc]

    /// The name a title sorts by.
    private static func name(_ title: RemediaNetworkTitle) -> String {
        title.item.sortTitle ?? title.item.title
    }

    private static func byName(_ first: RemediaNetworkTitle, _ second: RemediaNetworkTitle) -> Bool {
        name(first).localizedStandardCompare(name(second)) == .orderedAscending
    }

    /// The highest value first (the lowest when `ascending`), a title with no value last, and
    /// titles of one value by name.
    private static func ordered<Value: Comparable>(_ titles: [RemediaNetworkTitle], by value: (RemediaNetworkTitle) -> Value?,
                                                   ascending: Bool = false) -> [RemediaNetworkTitle] {
        titles.sorted { first, second in
            switch (value(first), value(second)) {
            case let (one?, other?) where one != other: ascending ? one < other : one > other
            case (_?, nil): true
            case (nil, _?): false
            default: byName(first, second)
            }
        }
    }

    /// The network's titles in a sort's order.
    static func listed(_ titles: [RemediaNetworkTitle], by sort: SortOption) -> [MediaItem] {
        let list: [RemediaNetworkTitle] = switch sort {
        case .titleDesc: titles.sorted { byName($1, $0) }
        case .addedAtDesc: ordered(titles, by: \.added)
        case .addedAtAsc: ordered(titles, by: \.added, ascending: true)
        case .releaseDateDesc: ordered(titles, by: \.item.year)
        case .releaseDateAsc: ordered(titles, by: \.item.year, ascending: true)
        case .ratingDesc: ordered(titles, by: \.rating)
        default: titles.sorted(by: byName)
        }
        return list.map(\.item)
    }

    /// How many titles fall under each letter of the page's letter strip: "#" first, then A to Z,
    /// and no letter that has none.
    ///
    /// A title counts under the last letter that sorts at or before its name, and under "#" when
    /// none does. That is where the title falls in the list by name, so each letter's stop is the
    /// first title under it whichever way the list runs. A title past Z (Greek, Japanese) counts
    /// under Z for the same reason.
    static func letters(of titles: [RemediaNetworkTitle]) -> [LibraryFirstCharacter] {
        let alphabet = "abcdefghijklmnopqrstuvwxyz".map(String.init)
        var counts: [String: Int] = [:]
        for title in titles {
            // In small letters: to the system "x" sorts before "X", and Jellyfin's sort names are small.
            let name = name(title).lowercased()
            let letter = alphabet.last { $0.localizedStandardCompare(name) != .orderedDescending }?.uppercased() ?? "#"
            counts[letter, default: 0] += 1
        }
        return (["#"] + alphabet.map { $0.uppercased() }).compactMap { letter in
            counts[letter].map { LibraryFirstCharacter(title: letter, size: $0) }
        }
    }
}
