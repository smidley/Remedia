// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  FavoritesTests.swift
//  RemediaTests
//
//  Marking a movie or show a favorite on each server, and the Favorites page's list.
//

import XCTest
@testable import Remedia

@MainActor
final class FavoritesTests: XCTestCase {

    private func item(_ id: String, _ title: String, sort: String? = nil, kind: MediaKind = .movie,
                      provider: String = "p") -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: provider, itemID: id), kind: kind, title: title, sortTitle: sort,
                  overview: nil, year: nil, runtime: nil, parentRef: nil, grandparentRef: nil,
                  episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: true, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil)
    }

    // MARK: - setFavorite per server

    func test_jellyfin_postsAndDeletesUserFavoriteItems() async throws {
        let server = FakeJellyfinServer()
        server.respond("/UserFavoriteItems/m1", body: "{}")
        let jellyfin = JellyfinProvider(serverID: "srv", displayName: "NAS", userID: "user-1",
                                        client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "tok",
                                                               transport: server.transport))
        let ref = MediaItemRef(providerID: "jellyfin:srv", itemID: "m1")
        try await jellyfin.setFavorite(true, for: ref)
        try await jellyfin.setFavorite(false, for: ref)
        XCTAssertEqual(server.requests.map(\.httpMethod), ["POST", "DELETE"])
        XCTAssertEqual(server.requests.map { $0.url!.path }, ["/UserFavoriteItems/m1", "/UserFavoriteItems/m1"])
    }

    func test_aServerWithoutFavorites_refusesTheWrite() async {
        do {
            try await StubMediaProvider().setFavorite(true, for: MediaItemRef(providerID: "stub", itemID: "1"))
            XCTFail("the default must throw")
        } catch {}
    }

    // MARK: - The page's list

    func test_order_isTitleOrder_acrossServers() {
        let ordered = FavoritesOrder.byTitle([item("1", "Zodiac"), item("2", "The Abyss", sort: "Abyss"),
                                              item("3", "Alien 10"), item("4", "Alien 2")])
        XCTAssertEqual(ordered.map(\.ref.itemID), ["2", "4", "3", "1"])
    }

    func test_load_composesEachServersMovieAndShowLibraries_andSkipsServersWithoutFavorites() async {
        let other = StubMediaProvider(id: "jellyfin:a", kind: .jellyfin)
        other.favoritesSupported = true
        other.libraryList = [MediaLibrary(id: "m", providerID: "jellyfin:a", title: "Movies", kind: .movies),
                             MediaLibrary(id: "s", providerID: "jellyfin:a", title: "TV", kind: .shows),
                             MediaLibrary(id: "mu", providerID: "jellyfin:a", title: "Music", kind: .music)]
        other.favoritesByLibrary = ["m": [item("1", "Heat", provider: "jellyfin:a")],
                                    "s": [item("2", "Andor", kind: .show, provider: "jellyfin:a")],
                                    "mu": [item("9", "Not video", provider: "jellyfin:a")]]
        let jellyfin = StubMediaProvider(id: "jellyfin:s", kind: .jellyfin)
        jellyfin.favoritesSupported = true
        jellyfin.libraryList = [MediaLibrary(id: "m", providerID: "jellyfin:s", title: "Films", kind: .movies)]
        jellyfin.favoritesByLibrary = ["m": [item("3", "Heat", provider: "jellyfin:s")]]
        let none = StubMediaProvider(id: "jellyfin:x", kind: .jellyfin)
        none.libraryList = [MediaLibrary(id: "m", providerID: "jellyfin:x", title: "Films", kind: .movies)]
        none.favoritesByLibrary = ["m": [item("4", "Hidden", provider: "jellyfin:x")]]

        let items = await FavoritesFeed.load(from: [other, jellyfin, none])
        XCTAssertEqual(items.map(\.title), ["Andor", "Heat", "Heat"], "the same title on two servers shows twice")
        XCTAssertEqual(Set(items.map(\.ref.providerID)), ["jellyfin:a", "jellyfin:s"])
        XCTAssertTrue(FavoritesFeed.isAvailable([other]))
        XCTAssertFalse(FavoritesFeed.isAvailable([none]))
    }
}
