// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

@MainActor
final class TopShelfMapperTests: XCTestCase {
    private func jellyfinEpisode(_ id: String, lastViewed: Date?, provider: String = "jellyfin:abc") -> MediaItem {
        let url = { (s: String) in URL(string: "http://jf.local/Items/\(s)") }
        return MediaItem(
            ref: MediaItemRef(providerID: provider, itemID: id),
            kind: .episode, title: "Ep \(id)", sortTitle: nil, overview: nil,
            year: nil, runtime: nil, parentRef: nil, grandparentRef: nil,
            seriesTitle: "Show", episodeNumber: 1, seasonNumber: 1, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: lastViewed),
            artwork: MediaArtwork(poster: url("ep"), backdrop: url("backdrop"), thumbnail: nil, logo: url("logo")),
            parentArtwork: nil,
            grandparentArtwork: MediaArtwork(poster: url("showposter"), backdrop: nil, thumbnail: nil, logo: nil)
        )
    }

    func testJellyfinItemCarriesProviderLogoAndShowPoster() {
        let item = TopShelfMapper.items(from: [jellyfinEpisode("j1", lastViewed: nil)]).first!
        XCTAssertEqual(item.serverIdentifier, "jellyfin:abc")
        XCTAssertEqual(item.subtitle, "Show")
        XCTAssertEqual(item.logoImageURL, "http://jf.local/Items/logo")
        XCTAssertEqual(item.imageURL, "http://jf.local/Items/showposter")
        XCTAssertEqual(item.wideImageURL, "http://jf.local/Items/backdrop")
        XCTAssertEqual(item.lastWatched, .distantPast)
    }

    func testMergeOrdersAcrossServersByLastWatched() {
        let first = TopShelfMapper.items(from: [
            jellyfinEpisode("a300", lastViewed: Date(timeIntervalSince1970: 300), provider: "jellyfin:other"),
            jellyfinEpisode("a100", lastViewed: Date(timeIntervalSince1970: 100), provider: "jellyfin:other"),
        ])
        let second = TopShelfMapper.items(from: [
            jellyfinEpisode("j200", lastViewed: Date(timeIntervalSince1970: 200)),
            jellyfinEpisode("jUpNext1", lastViewed: nil),
            jellyfinEpisode("jUpNext2", lastViewed: nil),
        ])
        let merged = TopShelfMapper.merge(first, second, limit: 4)
        // Never-watched items keep their server's order, after everything watched.
        XCTAssertEqual(merged.map(\.ratingKey), ["a300", "j200", "a100", "jUpNext1"])
    }
}
