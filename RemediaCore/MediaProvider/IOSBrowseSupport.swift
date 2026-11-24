// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  IOSBrowseSupport.swift
//  Remedia
//
//  Small rules the iOS and Mac browse screens share: which items play, show and season stubs,
//  and order.
//

import Foundation

/// Which items the iOS and Mac players can play: a server's own titles. A Play control shows only
/// where this says yes; it is the one gate.
nonisolated enum IOSPlaybackGate {
    static func canPlay(_ ref: MediaItemRef) -> Bool {
        MediaProviderKind(providerID: ref.providerID) != nil
    }
}

/// Which items the iOS app can download: a server's own titles.
nonisolated enum IOSDownloadGate {
    static func canDownload(_ ref: MediaItemRef) -> Bool {
        MediaProviderKind(providerID: ref.providerID) != nil
    }
}

extension MediaKind {
    /// A movie, show, season or episode: what the iOS and Mac menus act on.
    nonisolated var isTitle: Bool {
        switch self {
        case .movie, .show, .season, .episode: true
        default: false
        }
    }
}

extension MediaItem {
    /// The show an episode or season belongs to, enough for its detail page to load the rest.
    nonisolated var showStub: MediaItem? {
        let source: (ref: MediaItemRef?, art: MediaArtwork?)
        switch kind {
        case .episode: source = (grandparentRef, grandparentArtwork)
        case .season: source = (parentRef, parentArtwork)
        default: return nil
        }
        guard let ref = source.ref else { return nil }
        return stub(ref: ref, kind: .show, title: seriesTitle ?? title, art: source.art)
    }

    /// An episode's season.
    nonisolated var seasonStub: MediaItem? {
        guard kind == .episode, let ref = parentRef else { return nil }
        return MediaItem(
            ref: ref, kind: .season, title: seasonNumber.map { String(localized: "Season \($0)") } ?? title, sortTitle: nil,
            overview: nil, year: nil, runtime: nil, parentRef: grandparentRef, grandparentRef: nil, seriesTitle: seriesTitle,
            episodeNumber: nil, seasonNumber: seasonNumber, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: parentArtwork ?? MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: grandparentArtwork, grandparentArtwork: nil)
    }

    private nonisolated func stub(ref: MediaItemRef, kind: MediaKind, title: String, art: MediaArtwork?) -> MediaItem {
        MediaItem(
            ref: ref, kind: kind, title: title, sortTitle: nil, overview: nil, year: nil, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: art ?? MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    /// Watched with no rewatch under way. A resume point outranks the watched flag, so a
    /// title being watched again is not watched yet: the menu offers Mark as Watched, not Unwatched.
    nonisolated var countsAsWatched: Bool { userState.isPlayed && watchProgress == nil }

    /// The movie or show whose clear logo the item wears: an episode's or season's show.
    nonisolated var logoOwner: MediaItemRef {
        switch kind {
        case .episode: grandparentRef ?? ref
        case .season: parentRef ?? ref
        default: ref
        }
    }

    /// Resume point first, then the first unwatched, then the first.
    nonisolated static func nextUp(in episodes: [MediaItem]) -> MediaItem? {
        episodes.first(where: \.isInProgress) ?? episodes.first(where: { !$0.countsAsWatched }) ?? episodes.first
    }
}

extension Array where Element == MediaItem {
    /// By episode or season number; items without one keep the server's order.
    nonisolated func sortedByNumber() -> [MediaItem] {
        func number(_ item: MediaItem) -> Int { item.episodeNumber ?? item.seasonNumber ?? 0 }
        return enumerated().sorted { (number($0.element), $0.offset) < (number($1.element), $1.offset) }.map(\.element)
    }
}

extension LibrarySortOption {
    /// The sort the provider seam takes. Resolution is not offered for provider libraries.
    nonisolated var seamSort: SortOption {
        switch self {
        case .addedAtDesc: .addedAtDesc
        case .addedAtAsc: .addedAtAsc
        case .titleAsc: .titleAsc
        case .titleDesc: .titleDesc
        case .releaseDateDesc: .releaseDateDesc
        case .releaseDateAsc: .releaseDateAsc
        case .ratingDesc: .ratingDesc
        case .lastEpisodeAddedDesc: .lastContentAddedDesc
        case .resolutionDesc, .resolutionAsc: .addedAtDesc
        }
    }
}

extension Array {
    nonisolated var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}

/// A track's language as a person reads it: Jellyfin gives a code ("eng"), and a name passes through.
nonisolated enum LanguageLabel {
    static func display(_ raw: String, locale: Locale = .current) -> String {
        guard raw.count <= 3, raw.allSatisfy({ $0.isLetter && $0.isLowercase }) else { return raw }
        return locale.localizedString(forLanguageCode: raw) ?? raw
    }
}

extension Array where Element == MediaLibrary {
    /// The iPad sidebar's order: servers as given, movies before shows, then by title.
    nonisolated func sidebarOrder(servers: [String]) -> [MediaLibrary] {
        func rank(_ library: MediaLibrary) -> Int { servers.firstIndex(of: library.providerID) ?? servers.count }
        return sorted { lhs, rhs in
            if rank(lhs) != rank(rhs) { return rank(lhs) < rank(rhs) }
            if lhs.kind != rhs.kind { return lhs.kind == .movies }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }
}

/// The sorts the iOS library page offers, in its order.
nonisolated enum IOSLibrarySorts {
    static let all: [LibrarySortOption] = [.titleAsc, .addedAtDesc, .releaseDateDesc, .ratingDesc]

    /// The server offers what it can apply.
    static func menu(offered: [LibrarySortOption]) -> [LibrarySortOption] {
        all.filter { offered.contains($0) }
    }
}

extension MediaItemDetail {
    /// This detail with more extras (a season's) after its own, deduped by id.
    nonisolated func adding(extras more: [Extra]) -> MediaItemDetail {
        var copy = self
        let have = Set(extras.map(\.id))
        copy.extras += more.filter { !have.contains($0.id) }
        return copy
    }

    /// Trailers first, then the other extras by kind, each kind in the server's order.
    nonisolated var orderedExtras: [Extra] {
        extras.enumerated().sorted { ($0.element.subtype, $0.offset) < ($1.element.subtype, $1.offset) }.map(\.element)
    }
}

extension PlayQueue where Entry == MediaItem {
    /// The same queue as the player takes it. Rows are named by position, so a title twice is two entries.
    nonisolated var playlistQueue: PlayQueue<PlaylistEntry> {
        let entries = entries.enumerated().map { PlaylistEntry(entryID: String($0.offset), item: $0.element) }
        return PlayQueue<PlaylistEntry>(entries: entries, startingAt: index)!
    }
}
