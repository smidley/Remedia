// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  LiveFavoritesTests.swift
//  RemediaTests
//

import XCTest
@testable import Remedia

@MainActor
final class LiveFavoritesTests: XCTestCase {

    /// One list across sources in the viewer's order, then the server's own
    /// favourites in the server's order. Channel number decides neither.
    func test_viewersOrderThenSourceOrder() {
        let channels = [
            UnifiedChannel(id: "serverB", sourceType: .jellyfin, sourceId: "j", channelNumber: 1, name: "B",
                           isFavourite: true, favouriteRank: 1),
            UnifiedChannel(id: "iptv", sourceType: .dispatcharr, sourceId: "d", channelNumber: 2, name: "I"),
            UnifiedChannel(id: "serverA", sourceType: .jellyfin, sourceId: "j", channelNumber: 3, name: "A",
                           isFavourite: true, favouriteRank: 0),
            UnifiedChannel(id: "m3u", sourceType: .genericM3U, sourceId: "m", channelNumber: 4, name: "M"),
            UnifiedChannel(id: "other", sourceType: .genericM3U, sourceId: "m", channelNumber: 5, name: "O"),
        ]

        let ordered = LiveTVDataStore.favorites(in: channels, order: ["m3u", "iptv", "serverB", "gone"])

        XCTAssertEqual(ordered.map(\.id), ["m3u", "iptv", "serverB", "serverA"])
    }

    /// A server favourite removed in the app leaves the list; one the viewer
    /// favourited again in the app stays.
    func test_unfavoritedSourceFavoriteIsHidden() {
        let channels = [
            UnifiedChannel(id: "serverA", sourceType: .jellyfin, sourceId: "j", channelNumber: 1, name: "A",
                           isFavourite: true, favouriteRank: 0),
            UnifiedChannel(id: "serverB", sourceType: .jellyfin, sourceId: "j", channelNumber: 2, name: "B",
                           isFavourite: true, favouriteRank: 1),
        ]

        let ordered = LiveTVDataStore.favorites(in: channels, order: ["serverB"], unfavorited: ["serverA", "serverB"])

        XCTAssertEqual(ordered.map(\.id), ["serverB"])
    }
}
