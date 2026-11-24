// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

/// An edition is named on its poster so two editions sharing artwork tell apart.
@MainActor
final class PosterCellEditionBadgeTests: XCTestCase {
    private func movie(edition: String?) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: "jellyfin:srv", itemID: "m"), kind: .movie, title: "The Return of the King",
            sortTitle: nil, overview: nil, year: nil, runtime: nil, parentRef: nil, grandparentRef: nil,
            episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil, editionTitle: edition)
    }

    /// TVPosterView keeps geometry derived from a same-aspect stand-in, so it must be tile-sized.
    func test_blankArtwork_isTileSized() {
        XCTAssertEqual(PosterCell.blankArtwork.size, MediaRowMetrics.poster.art)
        XCTAssertEqual(PosterCell.blank(for: MediaRowMetrics.music).size, MediaRowMetrics.music.art)
    }

    func test_edition_showsAndClearsOnReuse() {
        let cell = PosterCell(frame: CGRect(x: 0, y: 0, width: 220, height: 400))
        cell.configure(item: movie(edition: "Extended Edition"))
        XCTAssertEqual(cell.editionBadgeText, "Extended")
        cell.prepareForReuse()
        XCTAssertNil(cell.editionBadgeText)
        cell.configure(item: movie(edition: nil))
        XCTAssertNil(cell.editionBadgeText)
        cell.configure(item: movie(edition: ""))
        XCTAssertNil(cell.editionBadgeText, "an empty edition is no edition")
    }
}
