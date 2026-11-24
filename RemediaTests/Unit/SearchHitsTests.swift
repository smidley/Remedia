// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2026 Bain Gurley

import XCTest
@testable import Remedia

final class SearchRankTests: XCTestCase {
    func test_rank_order() {
        XCTAssertEqual(SearchRank.of("Christmas", query: "christmas"), .exact)
        XCTAssertEqual(SearchRank.of("The Christmas", query: "christmas"), .exact)
        XCTAssertEqual(SearchRank.of("Christmas Vacation", query: "christmas"), .prefix)
        XCTAssertEqual(SearchRank.of("A Christmas Story", query: "christmas"), .prefix)
        XCTAssertEqual(SearchRank.of("Four Christmases", query: "christmas"), .wordPrefix)
        XCTAssertEqual(SearchRank.of("Eloise at Christmastime", query: "christmas"), .wordPrefix)
        XCTAssertEqual(SearchRank.of("Nochristmas", query: "christmas"), .contains)
        XCTAssertEqual(SearchRank.of("Elf", query: "christmas"), .none)
    }

    func test_normalized_foldsCaseAccentsAndPunctuation() {
        XCTAssertEqual(SearchRank.normalized("Ocean's  Eleven"), "oceans eleven")
        XCTAssertEqual(SearchRank.normalized("Amélie"), "amelie")
        XCTAssertEqual(SearchRank.of("Spider-Man: No Way Home", query: "spider man"), .prefix)
    }

    func test_ranked_bestFirst_keepsServerOrderWithinRank_dropsUnnamedEpisodes() {
        func item(_ title: String, _ kind: MediaKind) -> MediaItem {
            JellyfinFixtures.mediaItem(title, kind: kind, providerID: "jellyfin:a")  // title is the id
        }
        let titles = [item("Mickey's Christmas Carol", .movie), item("Christmas Vacation", .movie),
                      item("Blitz", .episode), item("Christmas Day", .episode), item("Red One", .movie)]
        XCTAssertEqual(SearchRank.ranked(titles, query: "christmas").map(\.title),
                       ["Christmas Vacation", "Christmas Day", "Mickey's Christmas Carol", "Red One"])
    }

    func test_matching_minimumAndLimit() {
        let names = ["Horror Movies", "Christmas", "Christmas Classics", "Nochristmas"]
        XCTAssertEqual(SearchRank.matching(names, query: "christmas", limit: 5) { $0 }, ["Christmas", "Christmas Classics"])
        XCTAssertEqual(SearchRank.matching(names, query: "christmas", limit: 1) { $0 }, ["Christmas"])
    }

    func test_interleaved() {
        XCTAssertEqual(SearchHits.interleaved([[1, 2, 3], [10], [20, 21]]), [1, 10, 20, 2, 21, 3])
    }
}
