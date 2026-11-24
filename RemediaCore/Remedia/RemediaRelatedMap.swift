// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaRelatedMap.swift
//  Remedia
//
//  The related map: one film or show in the middle and up to six related titles around it, each with
//  the reason it is there. These are its rules: which six, why, and what the server is asked. The page
//  is `RemediaRelatedMapViewController`.
//

import Foundation

nonisolated enum RemediaRelatedMap {
    /// How many titles stand round the middle.
    static let places = 6
    /// How many of a title's collections are asked for their films, as Up Next's lookup asks.
    static let collectionsAsked = 4

    /// Why a title is on the map.
    enum Why: Hashable, Sendable {
        /// A film of a collection the middle title is in, by the collection's name.
        case collection(String)
        /// A fact both titles share, as under a poster of the Related row.
        case shared(RemediaRelatedReason)
        /// The server calls it similar, and the app has no fact to show for it.
        case similar

        /// The word on the line between the two posters.
        var word: String {
            switch self {
            case .collection: String(localized: "Collection")
            case .shared(.director): String(localized: "Director")
            case .shared(.cast): String(localized: "Cast")
            case .shared(.studio): String(localized: "Studio")
            case .shared(.genre): String(localized: "Genre")
            case .similar: String(localized: "Similar")
            }
        }

        /// The whole reason, over the title's name.
        var sentence: String {
            switch self {
            case .collection(let name): String(localized: "Same collection: \(name)")
            case .shared(let reason): reason.text
            case .similar: String(localized: "Similar")
            }
        }

        /// Its place in a round of turns: the reasons vary before one comes twice.
        fileprivate var turn: Int {
            switch self {
            case .collection: 0
            case .shared(.director): 0
            case .shared(.cast): 1
            case .shared(.studio): 2
            case .shared(.genre): 3
            case .similar: 4
            }
        }
    }

    struct Neighbour: Sendable {
        let item: MediaItem
        let why: Why
    }

    /// What the page draws for a title in the middle.
    struct Loaded: Sendable {
        let detail: MediaItemDetail
        let neighbours: [Neighbour]
    }

    typealias Held = (collection: MediaItem, members: [MediaItem])

    /// A film of a collection the title is in: the next film of the smallest collection that holds the
    /// title and another film, or the film before it when the title is that collection's last. Films
    /// only, as a collection's own Play passes a series over.
    static func collectionNeighbour(of title: MediaItem, in collections: [Held]) -> Neighbour? {
        guard title.kind == .movie else { return nil }
        return collections.compactMap { held -> (neighbour: Neighbour, films: Int)? in
            let films = RemediaCollection.films(held.members)
            guard films.count > 1, let place = films.firstIndex(where: { $0.ref == title.ref }) else { return nil }
            let other = place < films.count - 1 ? films[place + 1] : films[place - 1]
            return (Neighbour(item: other, why: .collection(held.collection.title)), films.count)
        }.min { $0.films < $1.films }?.neighbour
    }

    /// The titles round the middle, six at most: the collection's film first, then the server's similar
    /// films and shows by turns of reason (director, cast, studio, genre, none), each kind in the
    /// server's order. Never the middle title, and no title twice.
    static func neighbours(of detail: MediaItemDetail, related: RelatedContent, collections: [Held]) -> [Neighbour] {
        var placed: [Neighbour] = []
        var taken: Set<MediaItemRef> = [detail.item.ref]
        if let first = collectionNeighbour(of: detail.item, in: collections) {
            placed.append(first)
            taken.insert(first.item.ref)
        }
        let reasons = RemediaRelatedReason.reasons(in: related, relativeTo: detail)
        var waiting = [[Neighbour]](repeating: [], count: 5)
        for item in related.items where (item.kind == .movie || item.kind == .show)
            && item.ref.providerID == detail.item.ref.providerID && taken.insert(item.ref).inserted {
            let why = reasons[item.ref].map(Why.shared) ?? .similar
            waiting[why.turn].append(Neighbour(item: item, why: why))
        }
        var next = [Int](repeating: 0, count: waiting.count)
        var moved = true
        while placed.count < places, moved {
            moved = false
            for turn in waiting.indices where placed.count < places && next[turn] < waiting[turn].count {
                placed.append(waiting[turn][next[turn]])
                next[turn] += 1
                moved = true
            }
        }
        return placed
    }

    /// The line under a title's name: its year, first genre, age rating and running time, as far as it has them.
    static func facts(of item: MediaItem) -> String {
        [item.year.map(String.init), item.genres?.first, item.contentRating, item.durationFormatted]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// What the server says of a title for its map, asked together and as whoever is watching: its
    /// details, its similar titles, and the films of the collections that hold it.
    static func load(around item: MediaItem, from provider: any MediaProvider) async throws -> Loaded {
        async let detail = provider.fullDetail(for: item.ref)
        async let related = provider.related(for: item.ref, kind: item.kind)
        async let held = collections(holding: item, from: provider)
        let found = try await detail
        return Loaded(detail: found, neighbours: neighbours(of: found, related: try await related, collections: await held))
    }

    private static func collections(holding item: MediaItem, from provider: any MediaProvider) async -> [Held] {
        guard item.kind == .movie, let lookup = provider as? any RemediaCollectionLookup else { return [] }
        let sets = Array(await lookup.remediaCollections(holding: item.ref).prefix(collectionsAsked))
        let members = await withTaskGroup(of: (Int, [MediaItem]?).self) { group -> [[MediaItem]?] in
            for (place, set) in sets.enumerated() {
                group.addTask { (place, await lookup.remediaMembers(of: set.ref)) }
            }
            var members = [[MediaItem]?](repeating: nil, count: sets.count)
            for await (place, found) in group { members[place] = found }
            return members
        }
        return zip(sets, members).compactMap { set, members in members.map { (collection: set, members: $0) } }
    }
}
