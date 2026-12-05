// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
@testable import Remedia

/// The rules of a profile switch that every app shares: when the app asks who is watching, and
/// what a switch does besides the sign-in.
@MainActor
final class RemediaProfileRulesTests: XCTestCase {
    private var savedJellyfin: Data?

    override func setUp() async throws {
        try await super.setUp()
        savedJellyfin = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        RemediaProfiles.forgetAll()
    }

    override func tearDown() async throws {
        RemediaProfiles.forgetAll()
        if let savedJellyfin {
            UserDefaults.standard.set(savedJellyfin, forKey: JellyfinSession.accountKey)
        } else {
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        }
        try await super.tearDown()
    }

    func test_asksAtAStart_twoUsersOrOneWithAPIN() {
        let pins: Set<String> = ["b"]
        func asks(_ users: [String]) -> Bool { RemediaProfileRules.asksAtAStart(users: users, hasPIN: { pins.contains($0) }) }
        XCTAssertFalse(asks([]))
        XCTAssertFalse(asks(["a"]), "one user with no PIN opens straight in")
        XCTAssertTrue(asks(["b"]), "one user with a PIN is asked")
        XCTAssertTrue(asks(["a", "c"]))
        XCTAssertEqual(RemediaProfileRules.away, 30)
    }

    /// A user nobody has a sign-in for: the switch empties what the user before left, stops the
    /// copy of the user before's rows, and only then reads the servers again.
    func test_aSwitchCallsEveryForgetHook_beforeItReloads() async {
        var calls: [String] = []
        let hooks = RemediaProfileHooks(reload: { calls.append("reload") }, forget: { calls.append("forget") },
                                        stopKeep: { calls.append("stopKeep") })
        var closed = 0, told = 0
        var said: [String] = []
        let outcome = await RemediaProfileRules.enter("nobody", patience: 1, hooks: hooks, closesWhatIsOpen: { closed += 1 },
                                                      onEntered: { told += 1 }, note: { said.append($0) })
        XCTAssertEqual(outcome, .dead)
        XCTAssertEqual(calls, ["forget", "stopKeep", "reload"])
        XCTAssertEqual(closed, 1)
        XCTAssertEqual(told, 0)
        XCTAssertEqual(said.last, "Profile switch: not entered, no sign-in is kept for the user")
    }

    /// Whoever is watching already is let back in, and nothing is emptied.
    func test_theUserWhoIsWatching_isLetBackIn_withNothingForgotten() async throws {
        let account = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "rules-test",
                                              serverName: "Den", userID: "u1", userName: "name-u1")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        var calls = 0
        let hooks = RemediaProfileHooks(reload: { calls += 1 }, forget: { calls += 1 }, stopKeep: { calls += 1 })
        let outcome = await RemediaProfileRules.enter("u1", patience: 1, hooks: hooks, closesWhatIsOpen: { calls += 1 },
                                                      onEntered: { calls += 1 }, note: { _ in calls += 1 })
        XCTAssertEqual(outcome, .entered)
        XCTAssertEqual(calls, 0)
    }
}
