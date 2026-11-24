// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  InsightsShowIDResolutionTests.swift
//  RemediaTests
//
//  Client-side show TMDB id resolution for TV episodes, whose grandparent guid
//  can be tvdb:// rather than tmdb://.
//

import XCTest
@testable import Remedia

final class InsightsShowIDResolutionTests: XCTestCase {

    // MARK: - External-id extraction

    func testExtractTvdbId() {
        XCTAssertEqual(TitleMetadata.extractTvdbId(from: "tvdb://409104"), 409104)
        XCTAssertEqual(TitleMetadata.extractTvdbId(from: "tvdb://371980?lang=en"), 371980)
        XCTAssertNil(TitleMetadata.extractTvdbId(from: "tmdb://12345"))
        XCTAssertNil(TitleMetadata.extractTvdbId(from: "local://show/abc"))
    }

    func testExtractImdbId() {
        XCTAssertEqual(TitleMetadata.extractImdbId(from: "imdb://tt31510819"), "tt31510819")
        XCTAssertEqual(TitleMetadata.extractImdbId(from: "imdb://tt11198330/"), "tt11198330")
        XCTAssertNil(TitleMetadata.extractImdbId(from: "tvdb://409104"))
        XCTAssertNil(TitleMetadata.extractImdbId(from: "imdb://notanid"))
    }

    // MARK: - showExternalIDs on an episode

    func testShowExternalIDsIgnoresEpisodeOwnGuidArray() {
        // Regression: on an episode, the Guid[] array holds the EPISODE's own
        // ids (tmdb://<episodeId>). Using them as a show id sends a wrong,
        // non-existent id to Insights (the real 2026 Little House bug: episode
        // tmdb 7145391 sent instead of show tmdb 283304). showExternalIDs must
        // read only the grandparent/parent guid strings, never this array.
        var m = TitleMetadata()
        m.type = "episode"
        m.grandparentGuid = "local://show/686c3376"
        m.Guid = [
            TitleGuid(id: "tmdb://7145391"),   // episode's own id — must be ignored
            TitleGuid(id: "tvdb://11654472"),
        ]
        let ids = m.showExternalIDs
        XCTAssertNil(ids.tmdb, "episode's own tmdb id must not be used as the show id")
        XCTAssertNil(ids.tvdb)
        XCTAssertNil(ids.imdb)
    }

    func testShowExternalIDsFromLegacyTvdbGrandparentGuid() {
        // Legacy thetvdb agent: show id is inline in the grandparent guid.
        var m = TitleMetadata()
        m.type = "episode"
        m.grandparentGuid = "com.plexapp.agents.thetvdb://77921/1/3?lang=en"
        let ids = m.showExternalIDs
        XCTAssertEqual(ids.tvdb, 77921)
        XCTAssertNil(ids.tmdb)
    }

    func testShowExternalIDsPrefersDirectTmdbGuid() {
        var m = TitleMetadata()
        m.type = "episode"
        m.grandparentGuid = "tmdb://240411"
        let ids = m.showExternalIDs
        XCTAssertEqual(ids.tmdb, 240411)
    }

    func testShowExternalIDsEmptyWhenNoGuids() {
        var m = TitleMetadata()
        m.type = "episode"
        let ids = m.showExternalIDs
        XCTAssertNil(ids.tmdb)
        XCTAssertNil(ids.tvdb)
        XCTAssertNil(ids.imdb)
    }

    // MARK: - Resolver: direct tmdb id short-circuits (no network)

    func testResolverReturnsDirectTmdbWithoutNetwork() async {
        // A stub session that fails any request — proves the tmdb short-circuit
        // never touches the network.
        let resolver = InsightsShowIDResolver(
            baseURL: URL(string: "https://example.invalid")!,
            session: Self.failingSession()
        )
        let id = await resolver.resolve(ShowExternalIDs(tmdb: 999, tvdb: 111, imdb: "tt1"))
        XCTAssertEqual(id, 999)
    }

    private static func failingSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [FailingProtocol.self]
        return URLSession(configuration: cfg)
    }

    private final class FailingProtocol: URLProtocol {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        }
        override func stopLoading() {}
    }
}
