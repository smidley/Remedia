// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  MediaItemDetail.swift
//  Remedia
//
//  Superset returned from provider.fullDetail(for:). The detail surface gates
//  its below-fold on detail arrival. Embeds the list-level MediaItem so
//  detail consumers don't need both types passed in.
//

import Foundation

nonisolated struct MediaItemDetail: Sendable {
    let item: MediaItem

    let tagline: String?
    let genres: [String]
    let studios: [String]
    let cast: [MediaPerson]
    let directors: [MediaPerson]
    let writers: [MediaPerson]
    let chapters: [MediaChapter]
    let mediaSources: [MediaSource]
    /// Jellyfin: the first YouTube link in `RemoteTrailers`.
    let trailerURL: URL?
    let contentRating: String?
    var regionOfOrigin: String? = nil   // e.g. "United Kingdom" (Jellyfin's first `ProductionLocations`), if present
    /// Review scores in display order (`MediaRating.ordered`). The ratings
    /// worker's Metacritic / Letterboxd scores are merged in after load.
    var ratings: [MediaRating] = []
    /// Critic excerpts. Jellyfin carries just a `CriticRating` score, so it fills none.
    var reviews: [CriticReview] = []

    // Wave 1 additions for the detail view
    let nextEpisode: MediaItem?      // shows only (Jellyfin `/Shows/NextUp`)
    let collections: [String]        // collection names this item is tagged with

    /// Trailers + extras (behind-the-scenes, featurettes, …). Provider-agnostic.
    /// Defaulted so existing constructors that don't supply it still compile.
    /// `playbackKey` is the provider's handle for playing the extra later.
    var extras: [Extra] = []

    /// Content advisory, when the provider has one (`MediaProvider.contentAdvisory`).
    /// Defaulted so existing constructors compile unchanged.
    var contentAdvisory: ContentAdvisory? = nil

    /// External ids keyed lowercase: "tmdb", "imdb", "tvdb".
    var externalIDs: [String: String] = [:]

    /// When a title the library lacks comes out, as the facts line says it in the year's place
    /// ("In theaters Jan 15, 2027 · Digital Feb 20, 2027"). Only a title from Seerr has one, and only
    /// while it is still to come.
    var comingOut: String? = nil

    /// The YouTube trailer the Trailers & Extras row offers, only when the title has no trailer of its own.
    var youTubeTrailerID: String? {
        guard !extras.contains(where: \.isTrailer) else { return nil }
        return trailerURL.flatMap(YouTubeTrailer.videoID(from:))
    }

    struct Extra: Sendable, Identifiable, Hashable {
        let id: String
        let title: String
        let thumbnailURL: URL?
        let duration: TimeInterval?   // seconds
        let playbackKey: String?      // provider-specific (Jellyfin: the extra's item id)
        let providerID: String        // the server the extra plays from
        var subtype: ExtraSubtype = .unknown

        var isTrailer: Bool { subtype.isTrailer }
    }
}
