// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  LibraryShuffleTests.swift
//  RemediaTests
//
//  Shuffle: which libraries offer it, what each server is asked for,
//  and the queue a show or library shuffle plays.
//

import XCTest
@testable import Remedia

@MainActor
final class LibraryShuffleTests: XCTestCase {

    private func library(_ kind: MediaLibrary.LibraryKind, id: String = "7", providerID: String = "jellyfin:srv") -> MediaLibrary {
        MediaLibrary(id: id, providerID: providerID, title: "L", kind: kind)
    }

    private func queryDict(_ url: URL?) -> [String: String] {
        let pairs = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        return Dictionary(pairs.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: - Which libraries

    func test_onlyVideoLibrariesShuffle() {
        XCTAssertTrue(library(.movies).canShuffle)
        XCTAssertTrue(library(.shows).canShuffle)
        XCTAssertTrue(library(.mixed).canShuffle)
        XCTAssertFalse(library(.music).canShuffle)
        XCTAssertFalse(library(.photos).canShuffle)
        XCTAssertFalse(library(.liveTV).canShuffle)
    }

    // MARK: - Folder page

    private struct NoFolders: FolderProvider {
        func folderPage(in library: MediaLibrary, folder: MediaItemRef?, page: Page) async throws -> FolderPage {
            FolderPage(entries: [], nextPage: nil)
        }
    }

    func test_folderPage_shufflesItsWholeVideoLibrary() {
        let misc = library(.mixed, id: "misc")
        XCTAssertEqual(FolderLibraryViewController.shuffleLibrary(from: { (NoFolders(), misc) }), misc)
        XCTAssertNil(FolderLibraryViewController.shuffleLibrary(from: { (NoFolders(), self.library(.photos)) }))
        XCTAssertNil(FolderLibraryViewController.shuffleLibrary(from: { nil }), "no provider registered yet")
    }

    // MARK: - Jellyfin

    private let jellyfinServer = FakeJellyfinServer()

    private func jellyfin() -> JellyfinProvider {
        JellyfinProvider(serverID: "srv", displayName: "NAS", userID: "user-1",
                         client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "tok",
                                                transport: jellyfinServer.transport))
    }

    func test_jellyfin_tvLibraryAsksForRandomEpisodesRecursively() async throws {
        jellyfinServer.respond("/Items", body: #"{"Items":[{"Id":"e1","Name":"Pilot","Type":"Episode"}],"TotalRecordCount":98}"#)
        let items = try await jellyfin().shuffledItems(in: library(.shows, id: "lib-tv", providerID: "jellyfin:srv"),
                                                       unwatchedOnly: false, limit: 200)
        XCTAssertEqual(items.map(\.ref.itemID), ["e1"])
        let request = try XCTUnwrap(jellyfinServer.requests.first)
        let q = queryDict(request.url)
        XCTAssertEqual(request.url?.path, "/Items")
        XCTAssertEqual(q["parentId"], "lib-tv")
        XCTAssertEqual(q["recursive"], "true")
        XCTAssertEqual(q["includeItemTypes"], "Episode")
        XCTAssertEqual(q["sortBy"], "Random")
        XCTAssertEqual(q["limit"], "200")
        XCTAssertEqual(q["isMissing"], "false", "no unaired placeholder episodes")
        XCTAssertNil(q["filters"])
    }

    func test_jellyfin_unwatchedSendsIsUnplayed() async throws {
        jellyfinServer.respond("/Items", body: #"{"Items":[],"TotalRecordCount":0}"#)
        _ = try await jellyfin().shuffledItems(in: library(.movies, id: "lib-m", providerID: "jellyfin:srv"),
                                               unwatchedOnly: true, limit: 200)
        let q = queryDict(jellyfinServer.requests.first?.url)
        XCTAssertEqual(q["includeItemTypes"], "Movie")
        XCTAssertEqual(q["filters"], "IsUnplayed")
    }

    func test_jellyfin_typesPerLibraryKind() {
        XCTAssertEqual(JellyfinProvider.shuffleItemTypes(for: .movies), "Movie")
        XCTAssertEqual(JellyfinProvider.shuffleItemTypes(for: .shows), "Episode")
        XCTAssertEqual(JellyfinProvider.shuffleItemTypes(for: .mixed), "Movie,Video,MusicVideo,Episode")
    }

    // MARK: - Queues

    private func episode(_ id: String) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: "stub", itemID: id),
            kind: .episode, title: id, sortTitle: nil, overview: nil,
            year: nil, runtime: nil, parentRef: nil, grandparentRef: nil,
            episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil
        )
    }

    func test_showQueue_holdsEveryEpisodeOnceFromTheTop() async throws {
        let stub = StubMediaProvider()
        stub.episodesByShow["show"] = (1...20).map { episode("e\($0)") }
        let queue = try await stub.shuffleQueue(forShow: MediaItemRef(providerID: "stub", itemID: "show"))
        let entries = try XCTUnwrap(queue).entries
        XCTAssertEqual(queue?.index, 0)
        XCTAssertEqual(Set(entries.map(\.ref.itemID)), Set((1...20).map { "e\($0)" }))
        XCTAssertEqual(entries.count, 20)
    }

    func test_showQueue_isNilForAShowWithNoEpisodes() async throws {
        let queue = try await StubMediaProvider().shuffleQueue(forShow: MediaItemRef(providerID: "stub", itemID: "none"))
        XCTAssertNil(queue)
    }

    func test_libraryQueue_asksForTheCapAndPlaysWhatCameBack() async throws {
        jellyfinServer.respond("/Items", body: """
            {"Items":[{"Id":"a","Name":"A","Type":"Movie"},{"Id":"b","Name":"B","Type":"Movie"}],"TotalRecordCount":2}
            """)
        let queue = try await jellyfin().shuffleQueue(for: library(.movies, id: "lib-m", providerID: "jellyfin:srv"))
        XCTAssertEqual(Set(try XCTUnwrap(queue).entries.map(\.ref.itemID)), ["a", "b"])
        XCTAssertEqual(queryDict(jellyfinServer.requests.first?.url)["limit"], String(MediaLibrary.shuffleLimit))
        XCTAssertEqual(MediaLibrary.shuffleLimit, 200)
    }

    func test_libraryQueue_isNilForAnEmptyLibrary() async throws {
        jellyfinServer.respond("/Items", body: #"{"Items":[],"TotalRecordCount":0}"#)
        let queue = try await jellyfin().shuffleQueue(for: library(.movies, id: "lib-m", providerID: "jellyfin:srv"),
                                                      unwatchedOnly: true)
        XCTAssertNil(queue)
        XCTAssertEqual(queryDict(jellyfinServer.requests.first?.url)["filters"], "IsUnplayed")
    }

    func test_defaultProviderRefusesALibraryShuffle() async {
        do {
            _ = try await StubMediaProvider().shuffledItems(in: library(.movies), unwatchedOnly: false, limit: 200)
            XCTFail("a provider must not pretend to shuffle")
        } catch {}
    }
}
