// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  HomeHero.swift
//  Remedia
//
//  The Home hero's slides: the mix of its lists (all apps), the art filter and the cap of
//  ten, and the trending source that looks titles up on every server (iOS and Mac).
//

import Foundation

nonisolated enum HomeHero {
    static let cap = 10

    /// A slide needs a backdrop, the show's for an episode.
    static func hasBackdrop(_ item: MediaItem) -> Bool {
        (item.artwork.backdrop ?? item.grandparentArtwork?.backdrop) != nil
    }

    /// The hero's lists in turn, each title once, at most ten.
    static func mix(_ lists: [[MediaItem]]) -> [MediaItem] {
        var seen = Set<MediaItemRef>()
        return Array(deduplicated(roundRobin(lists).filter { seen.insert($0.ref).inserted }).prefix(cap))
    }

    /// iOS's slides: the lists `sources` and the hero playlists name, mixed. With nothing in them,
    /// trending, and with no trending match, Home's rows.
    static func items(sources: Set<HeroSources.Source>, continueWatching: [MediaItem], shelves: [MediaHub],
                      trending: [MediaItem], personal: [PersonalRow],
                      heroPins: [HomePlaylistPins.Pin]) -> [MediaItem] {
        var lists: [[MediaItem]] = []
        for source in HeroSources.Source.allCases where sources.contains(source) {
            switch source {
            case .trending: lists.append(trending)
            case .continueWatching: lists.append(continueWatching.prefix(HomeFeed.railLimit).filter(hasBackdrop))
            case .recentlyAdded: lists.append(recentlyAdded(shelves))
            case .favoriteMovies, .favoriteShows:
                let kind: MediaLibrary.LibraryKind = source == .favoriteShows ? .shows : .movies
                lists.append(roundRobin(PersonalRows.favoriteItems(personal, kind)).filter(hasBackdrop))
            }
        }
        lists += heroPins.map { PersonalRows.playlistItems(personal, $0).filter(hasBackdrop) }
        let mixed = mix(lists)
        if !mixed.isEmpty { return mixed }
        return trending.isEmpty ? rowItems(shelves) : trending
    }

    /// One item from each recently added row in turn, so no library's additions bury another's.
    static func recentlyAdded(_ shelves: [MediaHub]) -> [MediaItem] {
        let rows = shelves.filter { $0.id.lowercased().contains("recentlyadded") }
            .map { Array($0.items.prefix(HomeFeed.railLimit)) }
        return roundRobin(rows).filter(hasBackdrop)
    }

    /// Up to six featured items, two per row, one per show.
    static func rowItems(_ shelves: [MediaHub]) -> [MediaItem] {
        var seen = Set<MediaItemRef>()
        return Array(shelves
            .flatMap { $0.items.prefix(HomeFeed.railLimit).prefix(2) }
            .filter(hasBackdrop)
            .filter { seen.insert($0.grandparentRef ?? $0.ref).inserted }
            .prefix(6))
    }

    /// A library page's slides: its rows' leading titles, Continue Watching left out.
    static func libraryItems(_ rows: [MediaHub]) -> [MediaItem] {
        rowItems(rows.filter { !$0.isContinueWatchingFamily })
    }

    /// Each title once, the first copy standing.
    /// Two copies are one title when they share an external id (per kind: a movie and a show can share a
    /// TMDB number) or, failing that, a kind, a normalized title and a year.
    static func deduplicated(_ items: [MediaItem]) -> [MediaItem] {
        var seen = Set<String>()
        return items.filter { item in
            var keys = ["tmdb", "imdb", "tvdb"].compactMap { source in
                item.externalIDs?[source].map { "\(item.kind.rawValue):\(source):\($0)" }
            }
            if let year = item.year {
                let title = item.title.lowercased().filter { $0.isLetter || $0.isNumber }
                keys.append("\(item.kind.rawValue):\(title):\(year)")
            }
            guard !keys.contains(where: seen.contains) else { return false }
            seen.formUnion(keys)
            return true
        }
    }

    /// The lists' first elements, then their seconds, and so on.
    static func roundRobin<T>(_ lists: [[T]]) -> [T] {
        (0..<(lists.map(\.count).max() ?? 0)).flatMap { i in lists.compactMap { i < $0.count ? $0[i] : nil } }
    }
}

/// Looks the hero's titles up on every server and remembers the answer for an hour.
@MainActor
final class HomeHeroSources {
    private static let lifetime: TimeInterval = 3600
    /// TMDB's trending movies and shows, interleaved. Replaced in tests.
    var trendingTitles: () async -> [TitleMatch] = {
        async let movies = TMDBDiscoverService.shared.fetchSection(.movieTrending)
        async let shows = TMDBDiscoverService.shared.fetchSection(.tvTrending)
        return TrendingMatch.interleave(movies: await movies, shows: await shows).map(TitleMatch.init)
    }

    private var trendingCache: (servers: [String], items: [MediaItem], at: Date)?

    func reset() {
        trendingCache = nil
    }

    func trending(providers: [any MediaProvider]) async -> [MediaItem] {
        let servers = providers.map(\.id)
        if let cache = trendingCache, cache.servers == servers, Date.now.timeIntervalSince(cache.at) < Self.lifetime {
            return cache.items
        }
        let titles = await trendingTitles()
        guard !titles.isEmpty else { return [] }
        let items = await owned(titles, providers)
        if !items.isEmpty { trendingCache = (servers, items, .now) }
        return items
    }

    /// Each server's matches with a backdrop, one server after another in turn, at most ten.
    private func owned(_ titles: [TitleMatch], _ providers: [any MediaProvider]) async -> [MediaItem] {
        let lists = await withTaskGroup(of: (Int, [MediaItem]).self) { group in
            for (index, provider) in providers.enumerated() {
                group.addTask {
                    let found = (try? await provider.ownedItems(matching: titles, limit: titles.count)) ?? []
                    return (index, found.filter(HomeHero.hasBackdrop))
                }
            }
            var found: [Int: [MediaItem]] = [:]
            for await (index, items) in group { found[index] = items }
            return found
        }
        return Array(HomeHero.deduplicated(HomeHero.roundRobin(providers.indices.map { lists[$0] ?? [] })).prefix(HomeHero.cap))
    }
}
