//
//  RemediaJellyfinMappingTests.swift
//  RemediaTests
//
//  A Jellyfin list is mapped to the app's items off the main thread.
//

import os
import XCTest
@testable import Remedia

@MainActor
final class RemediaJellyfinMappingTests: XCTestCase {

    override func tearDown() {
        JellyfinProvider.remediaMapped.withLock { $0 = nil }
        super.tearDown()
    }

    func test_aListFromTheServer_isMappedOffTheMainThread_andMappedAsBefore() async throws {
        let provider = JellyfinProvider(serverID: "srv", displayName: "NAS", userID: "user-1",
                                        client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "tok",
                                                               transport: { _ in throw URLError(.notConnectedToInternet) }))
        let onMain = OSAllocatedUnfairLock<[Bool]>(initialState: [])
        JellyfinProvider.remediaMapped.withLock { $0 = { onMain.withLock { $0.append(Thread.isMainThread) } } }
        let dto = try JellyfinJSON.decoder().decode(JFItem.self, from: Data(#"{"Id":"e1","Name":"Pilot","Type":"Episode"}"#.utf8))

        XCTAssertTrue(Thread.isMainThread, "the test asks from the main thread, as the app's screens do")
        let items = await provider.map([dto])

        XCTAssertEqual(onMain.withLock { $0 }, [false], "the list is mapped off the main thread")
        XCTAssertEqual(items.map { $0.title }, ["Pilot"])
        XCTAssertEqual(items.first?.kind, MediaKind.episode)
        XCTAssertEqual(items.first?.ref, MediaItemRef(providerID: "jellyfin:srv", itemID: "e1"))
    }
}
