// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  TopShelfMapper.swift
//  Remedia
//
//  Pure mapping from a server's Continue Watching rows to Top Shelf items,
//  unit-testable without network or auth singletons.
//

import Foundation

enum TopShelfMapper {

    /// Map a server's Continue Watching row into Top Shelf items. The logo is known up front.
    static func items(from mediaItems: [MediaItem], limit: Int = 5) -> [TopShelfItem] {
        mediaItems.prefix(limit).map { m in
            let isEpisode = m.kind == .episode
            let show = isEpisode ? m.grandparentArtwork : nil
            let poster = show?.poster ?? m.artwork.poster
            let wide = m.artwork.backdrop ?? show?.backdrop ?? m.artwork.thumbnail
            return TopShelfItem(
                ratingKey: m.ref.itemID,
                title: m.title,
                subtitle: isEpisode ? m.seriesTitle : nil,
                imageURL: poster?.absoluteString ?? "",
                wideImageURL: wide?.absoluteString ?? "",
                logoImageURL: m.artwork.logo?.absoluteString ?? "",
                compositeFileName: nil,
                progress: m.watchProgress ?? 0,
                type: isEpisode ? "episode" : "movie",
                lastWatched: m.userState.lastViewedAt ?? .distantPast,
                serverIdentifier: m.ref.providerID
            )
        }
    }

    /// Every server's items in one list, most recently watched first. Ties
    /// (items never watched, like Up Next) keep their server's order.
    static func merge(_ lists: [TopShelfItem]..., limit: Int = 5) -> [TopShelfItem] {
        let all = lists.flatMap { $0 }.enumerated()
            .sorted { ($0.element.lastWatched, $1.offset) > ($1.element.lastWatched, $0.offset) }
        return all.prefix(limit).map(\.element)
    }
}
