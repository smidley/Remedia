// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  WatchStateRoutingTests.swift
//  RemediaTests
//

import XCTest
@testable import Remedia

@MainActor
final class WatchStateRoutingTests: XCTestCase {
    private let first = StubMediaProvider(id: "jellyfin:a", kind: .jellyfin)
    private let jf = StubMediaProvider(id: "jellyfin:s", kind: .jellyfin)

    private func lookup(_ id: String) -> (any MediaProvider)? { [first, jf].first { $0.id == id } }

    func test_markPlayed_reachesEveryCopyOfAMergedCard() async throws {
        let card = JellyfinFixtures.mediaItem("a", providerID: "jellyfin:a")
        let copy = JellyfinFixtures.mediaItem("b", providerID: "jellyfin:s")

        try await WatchStateRouting.setPlayed(true, item: card, copies: [copy], provider: lookup)

        XCTAssertEqual(first.markedPlayed.map(\.itemID), ["a"])
        XCTAssertEqual(jf.markedPlayed.map(\.itemID), ["b"])
    }

    func test_markUnplayed_touchesOnlyTheCard() async throws {
        let card = JellyfinFixtures.mediaItem("a", providerID: "jellyfin:a")
        let copy = JellyfinFixtures.mediaItem("b", providerID: "jellyfin:s")

        try await WatchStateRouting.setPlayed(false, item: card, copies: [copy], provider: lookup)

        XCTAssertEqual(first.markedUnplayed.map(\.itemID), ["a"])
        XCTAssertTrue(jf.markedUnplayed.isEmpty)
    }

    func test_aCopyThatFailsDoesNotFailTheCard() async throws {
        jf.markPlayedError = MediaProviderError.unreachable
        let card = JellyfinFixtures.mediaItem("a", providerID: "jellyfin:a")
        let copy = JellyfinFixtures.mediaItem("b", providerID: "jellyfin:s")
        try await WatchStateRouting.setPlayed(true, item: card, copies: [copy], provider: lookup)
        XCTAssertEqual(first.markedPlayed.map(\.itemID), ["a"])
    }

    func test_theCardsOwnFailureThrows() async {
        first.markPlayedError = MediaProviderError.unreachable
        let card = JellyfinFixtures.mediaItem("a", providerID: "jellyfin:a")
        do {
            try await WatchStateRouting.setPlayed(true, item: card, copies: [], provider: lookup)
            XCTFail("expected a throw")
        } catch {}
    }

    func test_aProviderThatIsGoneThrows() async {
        let card = JellyfinFixtures.mediaItem("a", providerID: "jellyfin:gone2")
        do {
            try await WatchStateRouting.setPlayed(true, item: card, copies: [], provider: lookup)
            XCTFail("expected a throw")
        } catch {}
    }
}
