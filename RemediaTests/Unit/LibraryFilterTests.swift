// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  LibraryFilterTests.swift
//  RemediaTests
//
//  Library filters: the query each server is sent for Genre, Decade and
//  Unwatched, and how each server's genre and year lists become options.
//

import XCTest
@testable import Remedia

@MainActor
final class LibraryFilterTests: XCTestCase {

    private let filter = LibraryFilter(genre: LibraryGenre(id: "g1", name: "Action"), decade: 1990, unwatchedOnly: true)

    private func library(_ kind: MediaLibrary.LibraryKind, id: String, providerID: String) -> MediaLibrary {
        MediaLibrary(id: id, providerID: providerID, title: "L", kind: kind)
    }

    private func queryDict(_ url: URL?) -> [String: String] {
        let pairs = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        return Dictionary(pairs.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    private func dict(_ items: [URLQueryItem]) -> [String: String] {
        Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: - Value

    func test_filterIsActiveOnlyWithAChoice() {
        XCTAssertFalse(LibraryFilter.none.isActive)
        XCTAssertTrue(LibraryFilter(unwatchedOnly: true).isActive)
        XCTAssertTrue(LibraryFilter(decade: 2000).isActive)
    }

    func test_decadeYearsSpanTenYears() {
        XCTAssertEqual(LibraryFilter(decade: 1990).decadeYears, Array(1990...1999))
        XCTAssertEqual(LibraryFilter.none.decadeYears, [])
    }

    func test_decadesFromYearsAreNewestFirstAndUnique() {
        XCTAssertEqual(LibraryFilterOptions.decades(fromYears: [1991, 1997, 2005, 2025, 0]), [2020, 2000, 1990])
    }

    // MARK: - Jellyfin

    private let jellyfinServer = FakeJellyfinServer()

    private func jellyfin() -> JellyfinProvider {
        JellyfinProvider(serverID: "srv", displayName: "NAS", userID: "user-1",
                         client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "tok",
                                                transport: jellyfinServer.transport))
    }

    func test_jellyfin_filterQuery() {
        XCTAssertEqual(dict(JellyfinProvider.filterQuery(filter)),
                       ["filters": "IsUnplayed", "genreIds": "g1",
                        "years": "1990,1991,1992,1993,1994,1995,1996,1997,1998,1999"])
        XCTAssertEqual(JellyfinProvider.filterQuery(.none), [])
    }

    func test_jellyfin_itemsSendsTheFilter() async throws {
        jellyfinServer.respond("/Items", body: #"{"Items":[],"TotalRecordCount":0}"#)
        _ = try await jellyfin().items(in: library(.movies, id: "lib-m", providerID: "jellyfin:srv"), sort: .titleAsc,
                                       filter: filter, page: Page(offset: 0, limit: 90))
        let q = queryDict(jellyfinServer.requests.first?.url)
        XCTAssertEqual(q["parentId"], "lib-m")
        XCTAssertEqual(q["genreIds"], "g1")
        XCTAssertEqual(q["years"]?.hasPrefix("1990,"), true)
        XCTAssertEqual(q["filters"], "IsUnplayed")
    }

    func test_jellyfin_optionsReadGenresAndYears() async throws {
        jellyfinServer.respond("/Genres", body: #"{"Items":[{"Id":"g1","Name":"Action"},{"Id":"g2","Name":"Comedy"}],"TotalRecordCount":2}"#)
        jellyfinServer.respond("/Items/Filters", body: #"{"Genres":["Action"],"Years":[1991,1997,2005,2025]}"#)
        let options = try await jellyfin().filterOptions(in: library(.movies, id: "lib-m", providerID: "jellyfin:srv"))
        XCTAssertEqual(options.genres, [LibraryGenre(id: "g1", name: "Action"), LibraryGenre(id: "g2", name: "Comedy")])
        XCTAssertEqual(options.decades, [2020, 2000, 1990])
        for request in jellyfinServer.requests {
            let q = queryDict(request.url)
            XCTAssertEqual(q["parentId"], "lib-m")
            XCTAssertEqual(q["includeItemTypes"], "Movie")
        }
    }

    // MARK: - Default

    func test_providerWithoutFilterSupportRefusesAFilterButNotNone() async throws {
        let stub = StubMediaProvider()
        let lib = library(.movies, id: "1", providerID: "stub")
        _ = try await stub.items(in: lib, sort: .titleAsc, filter: .none, page: Page(offset: 0, limit: 10))
        do {
            _ = try await stub.items(in: lib, sort: .titleAsc, filter: filter, page: Page(offset: 0, limit: 10))
            XCTFail("a provider that cannot filter must not pretend to")
        } catch {}
        let options = try await stub.filterOptions(in: lib)
        XCTAssertEqual(options, LibraryFilterOptions())
    }
}
