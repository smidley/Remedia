// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNetworks.swift
//  Remedia
//
//  Browse by network.
//  A Jellyfin server has no "network". A series' studios are its networks followed by its
//  production companies, and a film's are all production companies, so only a list of names
//  can tell HBO from Warner Bros. Television. This is the list, and the rule for which names
//  get a tile, and in what order.
//
//  The list began as the names on Seerr's own Discover page (its notice is on the legal
//  screen). Left off on purpose: Warner Bros., Universal, Paramount, Sony and 20th Century.
//  Nearly every large film is theirs, so their pages would be most of a film library.
//

import Foundation

/// One name on the list: a service or TV network, or a film studio.
nonisolated struct RemediaNetwork: Hashable, Sendable, Codable {
    enum Group: String, Sendable, Codable {
        /// Streaming services and TV networks.
        case service
        /// Film studios.
        case studio
    }

    /// Never changes once shipped: a sort chosen for a network is remembered by it.
    let key: String
    /// As shown.
    let name: String
    let group: Group
    /// The id TMDB gives it, which is what Seerr knows it by: a network's for a service, a
    /// company's for a studio. The two are numbered apart, so 2 is ABC and Disney both.
    let tmdb: Int
    /// The other whole names a server files it under.
    var spellings: [String] = []

    /// Where Seerr answers for it, with its logo's file name.
    var seerrPath: String { "\(group == .service ? "network" : "studio")/\(tmdb)" }
}

/// One film or series from a listed studio, as a server gave it.
nonisolated struct RemediaNetworkTitle: Hashable, Sendable {
    let item: MediaItem
    let studios: [String]
    /// The server's own date for when it was added (ISO 8601). A later one sorts higher as text.
    let added: String?
    /// The community rating, 0 to 10.
    let rating: Double?
    /// TMDB's keywords, as the server files them. Only a listing of a library whole asks for them
    /// (`RemediaNetworkCatalog.listing`): a mood's rule reads them.
    var tags: [String] = []
}

nonisolated enum RemediaNetworks {
    /// A name gets a tile from this many titles.
    static let titlesForATile = 3
    /// Home shows its Networks row from this many networks.
    static let networksForHomesRow = 3

    static let all: [RemediaNetwork] = [
        service("netflix", 213, "Netflix"),
        service("disney-plus", 2739, "Disney+", "Disney Plus"),
        service("prime-video", 1024, "Prime Video", "Amazon Prime Video", "Amazon"),
        service("apple-tv", 2552, "Apple TV", "Apple TV+"),
        service("hulu", 453, "Hulu"),
        service("hbo", 49, "HBO"),
        service("hbo-max", 3186, "HBO Max", "Max"),
        service("paramount-plus", 4330, "Paramount+", "CBS All Access"),
        service("peacock", 3353, "Peacock"),
        service("discovery-plus", 4353, "Discovery+"),
        service("amc", 174, "AMC", "AMC+"),
        service("fx", 88, "FX"),
        service("showtime", 67, "Showtime", "Paramount+ with Showtime"),
        service("starz", 318, "Starz"),
        service("cinemax", 359, "Cinemax"),
        service("abc", 2, "ABC"),
        service("nbc", 6, "NBC"),
        service("cbs", 16, "CBS"),
        service("fox", 19, "FOX"),
        service("the-cw", 71, "The CW", "CW"),
        service("bbc-one", 4, "BBC One"),
        service("bbc-two", 332, "BBC Two"),
        service("itv", 9, "ITV", "ITV1"),
        service("channel-4", 26, "Channel 4"),
        service("syfy", 77, "Syfy"),
        service("comedy-central", 47, "Comedy Central"),
        service("usa-network", 30, "USA Network"),
        service("pbs", 14, "PBS"),
        service("national-geographic", 43, "National Geographic"),
        service("cartoon-network", 56, "Cartoon Network"),
        service("adult-swim", 80, "Adult Swim"),
        service("nickelodeon", 13, "Nickelodeon"),
        studio("disney", 2, "Disney", "Walt Disney Pictures", "Walt Disney Animation Studios"),
        studio("pixar", 3, "Pixar", "Pixar Animation Studios"),
        studio("dreamworks", 521, "DreamWorks", "DreamWorks Animation", "DreamWorks Pictures"),
        studio("marvel-studios", 420, "Marvel Studios"),
        studio("dc", 9993, "DC", "DC Films", "DC Studios", "DC Entertainment"),
        studio("a24", 41077, "A24"),
        studio("lucasfilm", 1, "Lucasfilm", "Lucasfilm Ltd."),
        studio("studio-ghibli", 10342, "Studio Ghibli"),
        studio("blumhouse", 3172, "Blumhouse", "Blumhouse Productions"),
        studio("searchlight", 127929, "Searchlight", "Searchlight Pictures", "Fox Searchlight Pictures"),
        studio("focus-features", 10146, "Focus Features"),
        studio("neon", 90733, "Neon"),
    ]

    private static func service(_ key: String, _ tmdb: Int, _ name: String, _ spellings: String...) -> RemediaNetwork {
        RemediaNetwork(key: key, name: name, group: .service, tmdb: tmdb, spellings: spellings)
    }

    private static func studio(_ key: String, _ tmdb: Int, _ name: String, _ spellings: String...) -> RemediaNetwork {
        RemediaNetwork(key: key, name: name, group: .studio, tmdb: tmdb, spellings: spellings)
    }

    /// Every name and spelling: what a library's studios are matched against.
    static let studioNames: [String] = all.flatMap { [$0.name] + $0.spellings }

    private static let byName: [String: RemediaNetwork] = Dictionary(
        all.flatMap { network in ([network.name] + network.spellings).map { ($0.lowercased(), network) } },
        uniquingKeysWith: { first, _ in first })

    /// The network a studio's name stands for: its whole name or a spelling, whatever the case.
    static func network(forStudio name: String) -> RemediaNetwork? {
        byName[name.trimmingCharacters(in: .whitespaces).lowercased()]
    }

    static func network(key: String) -> RemediaNetwork? {
        all.first { $0.key == key }
    }

    /// What a title is known by in every library it sits in: its kind with each TMDB, IMDb or TVDB
    /// id it has. Two titles that share one are copies of one title (`unique`).
    static func marks(of title: RemediaNetworkTitle) -> [String] {
        ["tmdb", "imdb", "tvdb"].compactMap { source in
            title.item.externalIDs?[source].map { "\(title.item.kind)|\(source)|\($0)" }
        }
    }

    /// One title that sits in two libraries (Films and 4K Films) is one title: the same kind and
    /// a shared TMDB, IMDb or TVDB id. The first copy is kept. A name alone proves nothing.
    static func unique(_ titles: [RemediaNetworkTitle]) -> [RemediaNetworkTitle] {
        var seen = Set<String>()
        return titles.filter { title in
            let marks = marks(of: title)
            guard !marks.isEmpty else { return true }
            guard seen.isDisjoint(with: marks) else { return false }
            seen.formUnion(marks)
            return true
        }
    }

    /// The titles of one network among `titles`. A title with two of its studios is there once.
    static func titles(of network: RemediaNetwork, among titles: [RemediaNetworkTitle]) -> [RemediaNetworkTitle] {
        titles.filter { title in title.studios.contains { Self.network(forStudio: $0) == network } }
    }

    /// One tile of the Networks row, or of the Studios row.
    struct Tile: Hashable, Sendable, Codable {
        let network: RemediaNetwork
        /// Its films and series in the library. A series is one.
        let count: Int
        /// The posters of its three newest titles, newest first. Fewer when titles have none.
        let posters: [URL]
    }

    /// A tile for every listed name the library has three titles of. Services and TV networks
    /// come first, most titles first, then film studios the same way: the two are rows of their
    /// own, studios apart from networks.
    ///
    /// None is left out. One row held both before, of twelve tiles with eight services at
    /// most, and a ninth service had no tile whatever the library held of it.
    static func tiles(from titles: [RemediaNetworkTitle]) -> [Tile] {
        let titles = unique(titles)
        let candidates = all.enumerated().compactMap { place, network -> (place: Int, tile: Tile)? in
            let own = Self.titles(of: network, among: titles)
            guard own.count >= titlesForATile else { return nil }
            let newest = own.sorted { ($0.added ?? "", $1.item.title) > ($1.added ?? "", $0.item.title) }
            return (place, Tile(network: network, count: own.count,
                                posters: Array(newest.compactMap(\.item.artwork.poster).prefix(3))))
        }
        func ordered(_ group: RemediaNetwork.Group) -> [Tile] {
            candidates.filter { $0.tile.network.group == group }
                .sorted { ($1.tile.count, $0.place) < ($0.tile.count, $1.place) }
                .map(\.tile)
        }
        return ordered(.service) + ordered(.studio)
    }
}
