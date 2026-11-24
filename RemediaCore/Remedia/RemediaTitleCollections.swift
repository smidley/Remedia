// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaTitleCollections.swift
//  Remedia
//
//  The collections a title is part of. On its page, a title's Related row starts with the
//  collections it is part of, with a divider between them and the other related titles. And in
//  the player, a film that is part of a collection is followed by the collection's next film:
//  Up Next appears when the film's credits start and asks whether to play it.
//
//  A Jellyfin server says which box sets hold a title in one request (measured on 12.4:
//  `Items/<id>/Collections`). These are that request and the rules made of its answer.
//

import Foundation

/// A server that can say which collections hold a title.
protocol RemediaCollectionLookup: Sendable {
    func remediaCollections(holding ref: MediaItemRef) async -> [MediaItem]
    /// A collection's titles in its own order: the first `limit` of them, or all of them with no
    /// limit. nil when the server cannot say.
    func remediaMembers(of collection: MediaItemRef, limit: Int?) async -> [MediaItem]?
}

extension RemediaCollectionLookup {
    /// All of a collection's titles, in its own order.
    func remediaMembers(of collection: MediaItemRef) async -> [MediaItem]? {
        await remediaMembers(of: collection, limit: nil)
    }
}

extension JellyfinProvider: RemediaCollectionLookup {
    /// The box sets that hold a title, as the server lists them, a collection it holds twice
    /// once (`RemediaCollectionTwins`). None when it cannot say: a server with no such request
    /// answers 404, and a title is then in no collection here.
    func remediaCollections(holding ref: MediaItemRef) async -> [MediaItem] {
        let result: JFQueryResult? = try? await client.get("Items/\(ref.itemID)/Collections", [Self.listFields])
        return await map(RemediaCollectionTwins.single(result?.items ?? []))
    }

    /// A box set's titles in its own order, in one request: the one `children(of:)` ends with.
    /// That call asks first what kind of thing the id names, and a collection's id needs no asking.
    /// With a limit the server is asked for that many and no more (a tile's stack of covers shows
    /// three films of a collection of any length).
    func remediaMembers(of collection: MediaItemRef, limit: Int?) async -> [MediaItem]? {
        var query = [URLQueryItem(name: "parentId", value: collection.itemID), Self.listFields]
        if let limit { query.append(URLQueryItem(name: "limit", value: String(limit))) }
        let result: JFQueryResult? = try? await client.get("Items", query)
        guard let result else { return nil }
        return await map(result.items)
    }
}

nonisolated enum RemediaTitleCollections {
    /// What the Related row of a title's page is made of: what its server calls related, with
    /// the collections the title is part of before that. A film or a series is asked for its
    /// collections; anything else gets its server's own answer.
    static func related(of item: MediaItem, from provider: any MediaProvider) async throws -> RelatedContent {
        guard item.kind == .movie || item.kind == .show, let lookup = provider as? any RemediaCollectionLookup else {
            return try await provider.related(for: item.ref, kind: item.kind)
        }
        // Asked beside the related titles, not after them.
        async let holding = lookup.remediaCollections(holding: item.ref)
        let related = try await provider.related(for: item.ref, kind: item.kind)
        return RelatedContent(items: tiles(collections: await holding, related: related.items), collection: related.collection,
                              remediaMetadata: related.remediaMetadata)
    }

    /// The Related row's tiles: the title's collections, then the titles related to it. A
    /// collection among the related titles is left out: the row's collections are the title's own.
    static func tiles(collections: [MediaItem], related: [MediaItem]) -> [MediaItem] {
        collections + related.filter { $0.kind != .collection }
    }

    /// How many tiles stand before the row's divider: the collections it starts with, when
    /// titles follow them. nil for a row with no divider.
    static func dividerPlace(in tiles: [MediaItem]) -> Int? {
        let collections = tiles.prefix { $0.kind == .collection }.count
        return collections > 0 && collections < tiles.count ? collections : nil
    }

    /// What plays from `film` on: the films of a collection that holds it, in that collection's
    /// order, and the film's place among them. nil when nothing follows it.
    ///
    /// A series in the collection is passed over, as the collection's own Play passes it. A film
    /// in several collections takes the smallest that has a film after it: a series of films is
    /// smaller than a list someone made of many, and the first listed wins a tie.
    static func queue(after film: MediaItem, in collections: [(collection: MediaItem, members: [MediaItem])])
        -> (films: [MediaItem], place: Int)? {
        collections.compactMap { entry -> (films: [MediaItem], place: Int)? in
            let films = RemediaCollection.films(entry.members)
            guard let place = films.firstIndex(where: { $0.ref == film.ref }), place < films.count - 1 else { return nil }
            return (films, place)
        }.min { $0.films.count < $1.films.count }
    }
}
