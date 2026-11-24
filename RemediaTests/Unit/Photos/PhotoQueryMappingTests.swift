// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

/// Jellyfin's photo request for a query, with no network.
@MainActor
final class PhotoQueryMappingTests: XCTestCase {
    private let page = Page(offset: 0, limit: 200)
    private let album = MediaItemRef(providerID: "p", itemID: "album")

    private func dict(_ items: [URLQueryItem]) -> [String: String] {
        Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    private func jellyfin(_ query: PhotoQuery, folder: MediaItemRef? = nil) -> [String: String] {
        dict(JellyfinProvider.photoQueryItems(query, folder: folder, page: page))
    }

    private var autumn: ClosedRange<Date> {
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(year: 2025, month: 10, day: 1))!
        let end = calendar.date(from: DateComponents(year: 2025, month: 11, day: 30, hour: 12))!
        return start...end
    }

    // MARK: - Default is the original order

    func test_default_jellyfin() {
        let root = jellyfin(.default)
        XCTAssertEqual(root["sortBy"], "DateCreated,SortName")
        XCTAssertEqual(root["sortOrder"], "Descending")
        XCTAssertEqual(root["includeItemTypes"], "Photo,Video")
        XCTAssertEqual(root["recursive"], "true")
        XCTAssertNil(root["filters"])
        XCTAssertNil(jellyfin(.default, folder: album)["recursive"], "a folder lists its own photos")
    }

    // MARK: - Each part of a query

    func test_nameAscending() {
        let query = PhotoQuery(sort: .name, ascending: true)
        XCTAssertEqual([jellyfin(query)["sortBy"], jellyfin(query)["sortOrder"]], ["SortName", "Ascending"])
    }

    func test_showVideos() {
        let query = PhotoQuery(show: .videos)
        XCTAssertEqual(jellyfin(query)["includeItemTypes"], "Video")
    }

    func test_favoritesOnly() {
        let query = PhotoQuery(favoritesOnly: true)
        XCTAssertEqual([jellyfin(query)["filters"], jellyfin(query)["recursive"]], ["IsFavorite", "true"])
        XCTAssertFalse(query.listsAlbums)
    }

    func test_takenBetween() {
        let query = PhotoQuery(takenBetween: autumn)
        XCTAssertEqual(jellyfin(query)["minPremiereDate"], "2025-10-01T00:00:00Z")
        XCTAssertEqual(jellyfin(query)["maxPremiereDate"], "2025-11-30T23:59:59Z")
        XCTAssertFalse(query.listsAlbums)
    }

    func test_shuffled() {
        let query = PhotoQuery(shuffled: true)
        XCTAssertEqual(jellyfin(query)["sortBy"], "DateCreated,SortName", "the listing shuffles; the server keeps the sort")
        XCTAssertFalse(query.listsAlbums)
        XCTAssertTrue(PhotoQuery.default.listsAlbums)
    }

    func test_queryRoundTripsThroughCodable() throws {
        let query = PhotoQuery(sort: .name, ascending: true, show: .photos, favoritesOnly: true, takenBetween: autumn)
        let copy = try JSONDecoder().decode(PhotoQuery.self, from: JSONEncoder().encode(query))
        XCTAssertEqual(copy, query)
    }
}
