// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

@MainActor
final class MediaServerSyncTests: XCTestCase {
    private var savedJellyfin: Data?

    override func setUp() async throws {
        try await super.setUp()
        savedJellyfin = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        guard savedJellyfin == nil else { throw XCTSkip("a Jellyfin sign-in exists on this simulator") }
    }

    override func tearDown() async throws {
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        await CredentialRegistry.shared.clearToken(for: .server(providerID: "jellyfin:srv"))
        try await super.tearDown()
    }

    func test_bothAppsSyncJellyfin() {
        XCTAssertEqual(CloudSync.accountKinds.map(\.kind), ["livetv", "jellyfin"])
    }

    func test_jellyfinExportsAccountAndToken() async throws {
        let account = JellyfinSession.Account(serverURL: URL(string: "http://nas:8096")!, serverID: "srv",
                                              serverName: "NAS", userID: "u1", userName: "bain")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        try await CredentialRegistry.shared.setToken("tok", for: .server(providerID: account.providerID))

        let exports = SyncedAccountKind.jellyfin.export()
        XCTAssertEqual(exports.map(\.id), ["jellyfin:srv"])
        let body = try XCTUnwrap(SyncBodies.decode(MediaServerSyncBody<JellyfinSession.Account>.self, exports.first?.body))
        XCTAssertEqual(body.account, account)
        XCTAssertEqual(body.token, "tok")
    }

}
