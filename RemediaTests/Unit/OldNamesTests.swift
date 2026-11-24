// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  OldNamesTests.swift
//  Remedia
//
//  The names builds before the rename saved data under, and the Keychain's move to the new name.
//  A test that moves items between services uses throwaway service names; one that goes through
//  the app's own helper uses throwaway keys, and takes them out again.
//

import Security
import XCTest
@testable import Remedia

@MainActor
final class OldNamesTests: XCTestCase {

    private var services: [String] = []
    private var keys: [String] = []

    override func tearDown() async throws {
        for service in services {
            for account in Self.accounts(in: service) { KeychainHelper.remove(account, from: service) }
        }
        for key in keys { KeychainHelper.delete(key) }
        services = []
        keys = []
        try await super.tearDown()
    }

    /// A throwaway Keychain service, emptied when the test ends.
    private func service() -> String {
        let name = "test.oldnames.\(UUID().uuidString)"
        services.append(name)
        return name
    }

    /// A throwaway key of the app's own helper, taken out under both names when the test ends.
    private func key(_ prefix: String) -> String {
        let name = "\(prefix)test-\(UUID().uuidString)"
        keys.append(name)
        return name
    }

    private static func accounts(in service: String) -> [String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let items = result as? [[String: Any]] else { return [] }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }

    // MARK: - The names

    /// What older builds wrote, word for word. Changing one loses what was saved under it.
    func test_theOldNames_areWhatOlderBuildsWrote() {
        XCTAssertEqual(OldNames.keychainService, "com.rivulet.plex")
        XCTAssertEqual(OldNames.homeRowPrefix, "rivulet.")
        XCTAssertEqual(OldNames.cacheFolders, ["PlexImageCache", "PlexCache"])
        XCTAssertEqual(OldNames.deviceIDKey, "plexClientIdentifier")
        XCTAssertEqual(OldNames.subtitleDelayPrefix, "plex:")
        XCTAssertEqual(KeychainHelper.service, "com.smidley.remedia")
    }

    // MARK: - The Keychain's move

    func test_everyItemUnderTheOldName_movesToTheNewOne_andASecondMoveChangesNothing() {
        let old = service(), new = service()
        KeychainHelper.add(Data("token".utf8), account: "server.token.jellyfin:a", in: old)
        KeychainHelper.add(Data("1234".utf8), account: "remedia.profile.pin.u1", in: old)

        let first = KeychainHelper.move(from: old, to: new)
        XCTAssertEqual(first.moved, 2)
        XCTAssertEqual(first.failed, 0)
        XCTAssertEqual(KeychainHelper.read("server.token.jellyfin:a", in: new), "token")
        XCTAssertEqual(KeychainHelper.read("remedia.profile.pin.u1", in: new), "1234")
        XCTAssertEqual(Self.accounts(in: old), [], "nothing stays under the old name")

        let second = KeychainHelper.move(from: old, to: new)
        XCTAssertEqual(second.moved, 0)
        XCTAssertEqual(second.failed, 0)
        XCTAssertEqual(KeychainHelper.read("server.token.jellyfin:a", in: new), "token")
        XCTAssertEqual(KeychainHelper.read("remedia.profile.pin.u1", in: new), "1234")
    }

    /// The new name can hold an account the old one holds too only after an older build ran again
    /// and wrote it there since the last move: its copy is the newer one.
    func test_anOldItem_replacesANewOneOfTheSameAccount() {
        let old = service(), new = service()
        KeychainHelper.add(Data("before the older build ran again".utf8), account: "a", in: new)
        KeychainHelper.add(Data("written by the older build since".utf8), account: "a", in: old)

        let result = KeychainHelper.move(from: old, to: new)
        XCTAssertEqual(result.moved, 1)
        XCTAssertEqual(KeychainHelper.read("a", in: new), "written by the older build since")
        XCTAssertNil(KeychainHelper.read("a", in: old))
    }

    /// The helper moved what was under the old name at its first use, so an item there now is one
    /// that did not move. A profile's PIN is never lost to a move that failed.
    func test_anItemThatDidNotMove_isStillRead_aPINAmongThem() {
        _ = KeychainHelper.get(key("first-use."))
        let pin = key("remedia.profile.pin.")
        let userID = String(pin.dropFirst("remedia.profile.pin.".count))
        KeychainHelper.add(Data("4321".utf8), account: pin, in: OldNames.keychainService)

        XCTAssertEqual(KeychainHelper.get(pin), "4321")
        XCTAssertTrue(RemediaProfilePIN.has(userID))
        XCTAssertTrue(RemediaProfilePIN.check("4321", for: userID))
    }

    /// A sign-out takes the token out under both names, so an item the move left behind cannot
    /// sign the user back in.
    func test_aDelete_removesTheItemUnderBothNames() {
        let token = key("server.token.jellyfin:")
        KeychainHelper.set("new", forKey: token)
        KeychainHelper.add(Data("left behind".utf8), account: token, in: OldNames.keychainService)

        XCTAssertTrue(KeychainHelper.delete(token))
        XCTAssertNil(KeychainHelper.get(token))
        XCTAssertNil(KeychainHelper.read(token, in: KeychainHelper.service))
        XCTAssertNil(KeychainHelper.read(token, in: OldNames.keychainService))
    }

    func test_aSet_writesUnderTheNewName_andLeavesNothingUnderTheOldOne() {
        let token = key("server.token.jellyfin:")
        KeychainHelper.add(Data("old".utf8), account: token, in: OldNames.keychainService)

        XCTAssertTrue(KeychainHelper.set("new", forKey: token))
        XCTAssertEqual(KeychainHelper.get(token), "new")
        XCTAssertEqual(KeychainHelper.read(token, in: KeychainHelper.service), "new")
        XCTAssertNil(KeychainHelper.read(token, in: OldNames.keychainService))
    }

    /// Home's own rows in an order saved by a build before the rename keep their places, and a row
    /// saved under both spellings counts once, where it was first.
    func test_anOldRowIDInASavedOrder_placesItsRow() {
        let key = HomeRowOrder.storageKey
        let before = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(before, forKey: key) }
        let favorites = PersonalRows.favoritesIdentifier(.movies)
        UserDefaults.standard.set([OldNames.homeRowPrefix + "favorites.movies", "lib.1",
                                   OldNames.homeRowPrefix + "continueWatching", favorites], forKey: key)

        XCTAssertEqual(HomeRowOrder.savedKeys, [favorites, "lib.1", HomeRowOrder.continueWatchingKey])
        XCTAssertEqual(HomeRowOrder.arrange([HomeRowOrder.continueWatchingKey, "lib.1", favorites], key: { $0 }),
                       [favorites, "lib.1", HomeRowOrder.continueWatchingKey])
    }

    /// The two things an older build left in the Keychain that the iCloud card goes by: a server's
    /// token, and the mark that Remedia was signed in on this Apple TV. Both are read after the move.
    func test_aServersToken_andTheMarkThatRemediaWasSignedInHere_areReadAfterTheMove() {
        let providerID = "jellyfin:test-\(UUID().uuidString)"
        let token = CredentialScope.server(providerID: providerID).keychainKey
        let mark = key("remediaSignedInHere.")
        keys.append(token)
        KeychainHelper.add(Data("older build's token".utf8), account: token, in: OldNames.keychainService)
        KeychainHelper.add(Data("1".utf8), account: mark, in: OldNames.keychainService)

        KeychainHelper.move(from: OldNames.keychainService, to: KeychainHelper.service)

        XCTAssertEqual(CredentialRegistry.shared.token(for: .server(providerID: providerID)), "older build's token")
        XCTAssertTrue(RemediaKeychainMark(key: mark).isSet)
        XCTAssertNil(KeychainHelper.read(token, in: OldNames.keychainService))
    }

    // MARK: - The mark, under both names

    /// Builds before the rename read the mark under the old name alone, and the Keychain outlives a
    /// deleted app. So the move copies the mark and leaves it where it was: an older build installed
    /// after a deletion still sees it, and offers no iCloud card round a PIN or a child's limits.
    func test_theMarkThatRemediaWasSignedInHere_isCopied_andStaysUnderTheOldName() {
        let old = service(), new = service()
        KeychainHelper.add(Data("1".utf8), account: RemediaKeychainMark.key, in: old)
        KeychainHelper.add(Data("token".utf8), account: "server.token.jellyfin:a", in: old)

        let first = KeychainHelper.move(from: old, to: new)
        XCTAssertEqual(first.moved, 2)
        XCTAssertEqual(first.failed, 0)
        XCTAssertEqual(KeychainHelper.read(RemediaKeychainMark.key, in: new), "1")
        XCTAssertEqual(KeychainHelper.read(RemediaKeychainMark.key, in: old), "1", "an older build still sees the mark")
        XCTAssertNil(KeychainHelper.read("server.token.jellyfin:a", in: old), "a token still moves")

        let second = KeychainHelper.move(from: old, to: new)
        XCTAssertEqual(second.moved, 0, "a mark copied already is not copied again")
        XCTAssertEqual(second.failed, 0)
        XCTAssertEqual(KeychainHelper.read(RemediaKeychainMark.key, in: old), "1")
    }

    /// A mark this build sets first is kept under both names too, for the same older builds.
    func test_aMarkThisBuildSets_isKeptUnderBothNames() {
        let mark = key("remediaSignedInHere.")
        let keychainMark = RemediaKeychainMark(key: mark)
        XCTAssertFalse(keychainMark.isSet)

        keychainMark.set()

        XCTAssertTrue(keychainMark.isSet)
        XCTAssertEqual(KeychainHelper.read(mark, in: KeychainHelper.service), "1")
        XCTAssertEqual(KeychainHelper.read(mark, in: OldNames.keychainService), "1", "an older build still sees the mark")
    }
}
