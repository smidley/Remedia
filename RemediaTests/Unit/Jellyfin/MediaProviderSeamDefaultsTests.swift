// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  MediaProviderSeamDefaultsTests.swift
//  RemediaTests
//
//  The seam members a provider can leave at their defaults (remove from Continue Watching,
//  refresh gate), pinned for Jellyfin, so it does not change.
//

import XCTest
@testable import Remedia

@MainActor
final class MediaProviderSeamDefaultsTests: XCTestCase {
    private func jellyfin(_ server: FakeJellyfinServer) -> JellyfinProvider {
        JellyfinProvider(serverID: "srv", displayName: "NAS", userID: "user-1",
                         client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "tok", transport: server.transport))
    }

    private func item(_ id: String, _ kind: MediaKind, provider: String) -> MediaItem {
        JellyfinFixtures.mediaItem(id, kind: kind, providerID: provider)
    }

    func test_jellyfin_removeFromContinueWatching_clearsAMoviesPosition() async throws {
        let server = FakeJellyfinServer()
        server.respond("/UserItems/m1/UserData", status: 204)
        try await jellyfin(server).removeFromContinueWatching(item("m1", .movie, provider: "jellyfin:srv"))
        XCTAssertEqual(server.requests.count, 1)
        XCTAssertEqual(server.requests[0].url?.path, "/UserItems/m1/UserData")
        XCTAssertEqual(server.jsonBody(0)["PlaybackPositionTicks"] as? Int, 0)
    }

    func test_jellyfin_removeFromContinueWatching_leavesAnEpisodeAlone() async throws {
        let server = FakeJellyfinServer()
        let provider = jellyfin(server)
        let episode = item("e1", .episode, provider: "jellyfin:srv")
        try await provider.removeFromContinueWatching(episode)
        XCTAssertTrue(server.requests.isEmpty, "clearing an episode's position only moves it to Next Up")
        XCTAssertFalse(provider.canRemoveFromContinueWatching(episode))
        XCTAssertTrue(provider.canRemoveFromContinueWatching(item("m1", .movie, provider: "jellyfin:srv")))
    }

    func test_jellyfin_canRefreshMetadata_isStillOffered() async {
        let canRefresh = await jellyfin(FakeJellyfinServer()).canRefreshMetadata()
        XCTAssertTrue(canRefresh)
    }
}
