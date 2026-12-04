// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
import TVUIKit
import UIKit
import UIKit.UIGestureRecognizerSubclass
@testable import Remedia

/// Profiles: more than one Jellyfin user of one server on one Apple TV.
///
/// No test here reaches a network: a server is a stand-in handed to the code under test, and an
/// account's address is the loopback one, which answers at once where a made-up name would hold
/// the whole run.
@MainActor
final class RemediaProfilesTests: XCTestCase {
    private nonisolated static let serverID = "profiles-test"
    private nonisolated static let providerID = "jellyfin:profiles-test"
    private var savedJellyfin: Data?
    private var server = ProfileServer()

    override func setUp() async throws {
        try await super.setUp()
        savedJellyfin = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        RemediaProfiles.forgetAll()
        RemediaSeerrLimits.shared.set(nil)
        server = ProfileServer()
        RemediaProfiles.transport = server.transport
        forgetDrawings()
    }

    /// A drawing of an initial that an earlier test left would stand in for one a test expects
    /// to be made. They are files in the app's caches, which outlive a test.
    private func forgetDrawings() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        for left in (try? FileManager.default.contentsOfDirectory(atPath: caches.path)) ?? [] where left.hasPrefix("RemediaInitial-") {
            try? FileManager.default.removeItem(at: caches.appendingPathComponent(left))
        }
    }

    override func tearDown() async throws {
        // A picture still on its way to a stand-in server would ask the next test's. One that was only
        // just chosen has not set out yet: it does at the first pause.
        await Task.yield()
        await eventually("no picture is on its way to a server", within: 5) { RemediaProfiles.sendingPictures.isEmpty }
        forgetDrawings()
        RemediaProfiles.transport = nil
        RemediaProfiles.forgetAll()
        RemediaSeerrLimits.shared.set(nil)
        for provider in [Self.providerID, "jellyfin:profiles-other"] {
            KeychainHelper.delete(CredentialScope.server(providerID: provider).keychainKey)
        }
        if let savedJellyfin {
            UserDefaults.standard.set(savedJellyfin, forKey: JellyfinSession.accountKey)
        } else {
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        }
        // The app's own stores let go of the stand-in server.
        MediaProviderRegistry.shared.populateFromCurrentAuth()
        MusicProviderRegistry.shared.populateFromCurrentAuth()
        JellyfinSession.onChanged?()
        try await super.tearDown()
    }

    // MARK: - Stand-ins

    private func account(_ user: String, server: String = RemediaProfilesTests.serverID) -> JellyfinSession.Account {
        JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: server, serverName: "Den",
                                userID: user, userName: "name-\(user)")
    }

    /// The app signed in as `user`, as a real sign-in leaves it: the account, and its token in the
    /// Keychain. The saved users are told, as they are at every reload of the servers, and the
    /// server has said what the user's limits are: `limits`. nil: it has said nothing yet.
    private func signedIn(_ user: String = "u1", server: String = RemediaProfilesTests.serverID,
                          limits: RemediaProfileLimits? = RemediaProfileLimits.none) throws {
        let account = account(user, server: server)
        KeychainHelper.set("token-\(user)", forKey: CredentialScope.server(providerID: account.providerID).keychainKey)
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        RemediaProfiles.noteActive()
        guard let limits else { return }
        var profiles = RemediaProfiles.all
        let index = try XCTUnwrap(profiles.firstIndex { $0.id == user })
        profiles[index].limits = limits
        UserDefaults.standard.set(try JSONEncoder().encode(profiles), forKey: RemediaProfiles.key)
    }

    /// The saved users exactly as `written`, one JSON object of `limits` for each (nil: none
    /// written), with the user at `watching` signed in. For a list as another build left it.
    private func saved(limits written: [String?], watching: Int) throws {
        let users = try written.enumerated().map { index, limits -> String in
            let account = String(data: try JSONEncoder().encode(account("u\(index + 1)")), encoding: .utf8)!
            return #"{"account":\#(account)\#(limits.map { #","limits":\#($0)"# } ?? "")}"#
        }
        UserDefaults.standard.set(Data(("[" + users.joined(separator: ",") + "]").utf8), forKey: RemediaProfiles.key)
        try signedIn("u\(watching + 1)", limits: nil)
    }

    /// A user's own token as the Keychain has it, whether or not the user is still saved.
    private func keptToken(_ user: String, server: String = RemediaProfilesTests.serverID) -> String? {
        KeychainHelper.get(CredentialScope.serverUser(providerID: "jellyfin:\(server)", userID: user).keychainKey)
    }

    private var slotToken: String? {
        KeychainHelper.get(CredentialScope.server(providerID: Self.providerID).keychainKey)
    }

    /// What the server answers to a sign-in as `user`: its token, and the user with its policy,
    /// as a Jellyfin 12.4 sends it for a password and for a Quick Connect code alike. `policy`
    /// nil: an answer that says nothing of the user's limits.
    private nonisolated static func signedInAnswer(_ user: String, token: String? = nil, policy: String? = #""IsAdministrator":false"#,
                                                   picture: String? = nil) -> (Int, String) {
        let said = policy.map { #","Policy":{\#($0)}"# } ?? ""
        let tag = picture.map { #","PrimaryImageTag":"\#($0)""# } ?? ""
        return (200, #"{"AccessToken":"\#(token ?? "token-" + user)","ServerId":"profiles-test","User":{"Id":"\#(user)","Name":"name-\#(user)"\#(tag)\#(said)}}"#)
    }

    /// The child of the measured server: nothing over PG, nothing unrated.
    private nonisolated static let kidPolicy = #""IsAdministrator":false,"MaxParentalRating":10,"BlockUnratedItems":["Movie","Series"],"BlockedTags":[],"AllowedTags":[],"EnableAllFolders":true,"AccessSchedules":[]"#

    private nonisolated static func userJSON(_ id: String, policy: String = #""IsAdministrator":false"#, picture: String? = nil) -> String {
        let tag = picture.map { #","PrimaryImageTag":"\#($0)""# } ?? ""
        return #"{"Name":"name-\#(id)","ServerId":"profiles-test","Id":"\#(id)"\#(tag),"Policy":{\#(policy)}}"#
    }

    /// u1 is watching and u2, with `policy`, is saved beside it.
    private func twoUsers(policy: String = #""IsAdministrator":false"#) async throws {
        try signedIn("u1")
        server.answers { asked in asked.path.hasSuffix("Users/AuthenticateByName") ? Self.signedInAnswer("u2", policy: policy) : nil }
        try await RemediaProfiles.add(named: "name-u2", password: "pw")
        server.answers { _ in nil }
    }

    private func isUnauthorized(_ error: Error) -> Bool {
        if case MediaProviderError.unauthorized = error { return true }
        return false
    }

    private func eventually(_ what: String, within seconds: Double = 2, _ holds: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !holds(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(holds(), what)
    }

    // MARK: - The saved users

    func test_aSecondUser_isSaved_besideTheFirst_andEachKeepsItsOwnToken() async throws {
        try signedIn("u1")
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1"], "whoever set the app up is the first saved user")
        server.answers { asked in
            guard asked.path.hasSuffix("Users/AuthenticateByName") else { return nil }
            return asked.body["Pw"] == "pw" ? Self.signedInAnswer("u2", policy: Self.kidPolicy) : (401, "")
        }

        do {
            try await RemediaProfiles.add(named: "name-u2", password: "wrong")
            XCTFail("a wrong password saved a user")
        } catch {
            XCTAssertTrue(isUnauthorized(error), "\(error)")
        }
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1"])

        let told = expectation(forNotification: RemediaProfiles.changedNotification, object: nil)
        let saved = try await RemediaProfiles.add(named: "NAME-U2", password: "pw")
        await fulfillment(of: [told], timeout: 1)

        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2"])
        XCTAssertEqual(saved.account, account("u2"), "a user of the server the app is signed in to, under the name the server has for it")
        XCTAssertEqual(saved.limits.maxScore, 10, "its limits come with the sign-in")
        XCTAssertFalse(saved.limits.isUnknown, "so they are known at once")
        XCTAssertEqual(RemediaProfiles.first?.id, "u1")
        XCTAssertEqual(RemediaProfiles.active?.id, "u1", "whoever was watching still is")
        XCTAssertEqual(JellyfinSession.account?.userID, "u1")
        XCTAssertEqual(slotToken, "token-u1")
        XCTAssertEqual(RemediaProfiles.token(of: "u1"), "token-u1")
        XCTAssertEqual(RemediaProfiles.token(of: "u2"), "token-u2")

        let sent = try XCTUnwrap(server.asked("Users/AuthenticateByName").last)
        XCTAssertEqual(sent.body["Username"], "NAME-U2", "the name as it was typed")
        XCTAssertEqual(sent.body["Pw"], "pw")
        XCTAssertNil(sent.token, "a sign-in carries nobody's token")

        // A sign-in that says nothing of its user's limits saves a user nothing is known of.
        server.answers { asked in asked.path.hasSuffix("Users/AuthenticateByName") ? Self.signedInAnswer("u3", policy: nil) : nil }
        let unread = try await RemediaProfiles.add(named: "name-u3", password: "")
        XCTAssertTrue(unread.limits.isUnknown, "who is held to limits until the server says")

        // An answer with no token and no user saves nobody.
        server.answers { asked in asked.path.hasSuffix("Users/AuthenticateByName") ? (200, #"{"ServerId":"profiles-test"}"#) : nil }
        do {
            try await RemediaProfiles.add(named: "name-u4", password: "")
            XCTFail("a sign-in that names nobody was saved")
        } catch {
            XCTAssertTrue(isUnauthorized(error), "\(error)")
        }
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2", "u3"])
        XCTAssertNil(keptToken("u4"))
    }

    /// With one user saved, the user's row in Settings is the way to its picture and its PIN.
    /// Whoever holds the remote is that user, so a picture chosen there is also set on the
    /// Jellyfin server. With two or more, the picture is changed on Who's Watching.
    func test_aLoneUsersRow_offersChangePicture_whichSendsToJellyfin_andItsPIN() async throws {
        try signedIn("u1")
        let page = UIViewController()
        try await window(showing: page)
        let offered = RemediaProfileSettings.actions(for: "u1", on: page)
        XCTAssertEqual(offered.map(\.title), ["Change Picture", "Set PIN"])
        offered.first?.handler()
        await eventually("the selector opens", within: 15) { page.presentedViewController is RemediaProfilePictureViewController }
        let selector = try XCTUnwrap(page.presentedViewController as? RemediaProfilePictureViewController)
        XCTAssertEqual(selector.userID, "u1")
        XCTAssertTrue(selector.sends, "the lone user's own choice is set on Jellyfin too")
        selector.dismiss(animated: false)
        RemediaProfilePIN.set("2468", for: "u1")
        XCTAssertEqual(RemediaProfileSettings.actions(for: "u1", on: page).map(\.title), ["Change Picture", "Change PIN", "Remove PIN"],
                       "a lone user with a PIN changes it or takes it off there")

        try await twoUsers()
        XCTAssertFalse(RemediaProfileSettings.actions(for: "u1", on: page).map(\.title).contains("Change Picture"),
                       "with two users the picture is changed on Who's Watching, behind its PIN")
    }

    /// The server's users are not shown in a list of users to add: each additional user
    /// signs in. A user is added by a code that user enters in Jellyfin, signed
    /// in there as itself: whoever is watching approves nothing, an administrator neither.
    func test_aUserIsAdded_byACodeThatUserApproves_andNobodyElsesTokenIsSent() async throws {
        try signedIn("u1")
        let asks = Numbers()
        server.answers { asked in
            if asked.path.hasSuffix("QuickConnect/Initiate") { return (200, #"{"Authenticated":false,"Secret":"s3cret","Code":"123456"}"#) }
            if asked.path.hasSuffix("QuickConnect/Connect") {
                guard asked.query["secret"] == "s3cret" else { return (404, "") }
                asks.add(1)
                // The user enters the code on a phone before the third ask.
                return (200, #"{"Authenticated":\#(asks.all.count >= 3),"Secret":"s3cret","Code":"123456"}"#)
            }
            if asked.path.hasSuffix("Users/AuthenticateWithQuickConnect") {
                return asked.body["Secret"] == "s3cret" ? Self.signedInAnswer("u2", policy: Self.kidPolicy) : (401, "")
            }
            return nil
        }
        var shown: [String] = []

        let saved = try await RemediaProfiles.addByCode(every: .milliseconds(5)) { shown.append($0) }

        XCTAssertEqual(shown, ["123456"], "the code is shown, once")
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2"])
        XCTAssertEqual(saved.account, account("u2"))
        XCTAssertEqual(RemediaProfiles.token(of: "u2"), "token-u2")
        XCTAssertEqual(saved.limits.maxScore, 10, "its limits come with the sign-in")
        let signIn = server.asked.filter { $0.path.contains("QuickConnect") || $0.path.contains("Authenticate") }
        XCTAssertEqual(signIn.map { $0.path.components(separatedBy: "/").suffix(2).joined(separator: "/") },
                       ["QuickConnect/Initiate", "QuickConnect/Connect", "QuickConnect/Connect", "QuickConnect/Connect",
                        "Users/AuthenticateWithQuickConnect"])
        XCTAssertTrue(signIn.allSatisfy { $0.token == nil }, "no request carries a token: whoever is watching approves nothing")
        XCTAssertEqual(slotToken, "token-u1")
        XCTAssertEqual(JellyfinSession.account?.userID, "u1", "whoever was watching still is")

        // Quick Connect is off on the server: the caller is told before any code is shown.
        server.answers { asked in asked.path.hasSuffix("QuickConnect/Initiate") ? (401, "") : nil }
        do {
            try await RemediaProfiles.addByCode(every: .milliseconds(5)) { shown.append($0) }
            XCTFail("a user was added though Quick Connect is off")
        } catch {
            XCTAssertTrue(isUnauthorized(error), "\(error)")
        }
        XCTAssertEqual(shown, ["123456"])

        // A code nobody entered runs out on the server.
        server.answers { asked in
            if asked.path.hasSuffix("QuickConnect/Initiate") { return (200, #"{"Authenticated":false,"Secret":"old","Code":"654321"}"#) }
            return asked.path.hasSuffix("QuickConnect/Connect") ? (404, "") : nil
        }
        do {
            try await RemediaProfiles.addByCode(every: .milliseconds(5)) { shown.append($0) }
            XCTFail("a code that ran out added a user")
        } catch {
            guard case MediaProviderError.notFound = error else { return XCTFail("\(error)") }
        }

        // The card has gone: the server is asked no more, and nobody is signed in.
        server.answers { asked in
            if asked.path.hasSuffix("QuickConnect/Initiate") { return (200, #"{"Authenticated":false,"Secret":"s3cret","Code":"111111"}"#) }
            if asked.path.hasSuffix("QuickConnect/Connect") { return (200, #"{"Authenticated":true,"Secret":"s3cret","Code":"111111"}"#) }
            return asked.path.hasSuffix("Users/AuthenticateWithQuickConnect") ? Self.signedInAnswer("u5") : nil
        }
        let connects = server.asked("QuickConnect/Connect").count
        do {
            try await RemediaProfiles.addByCode(every: .milliseconds(5), showCode: { shown.append($0) }, wanted: { false })
            XCTFail("a code nobody waits for added a user")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        XCTAssertEqual(server.asked("QuickConnect/Connect").count, connects, "nothing more was asked")
        XCTAssertEqual(server.asked("Users/AuthenticateWithQuickConnect").count, 1, "and nobody was signed in")
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2"])
    }

    /// A sign-in as a user that is saved already adds nobody. Measured on a Jellyfin 12.4: the
    /// server ends a user's token when the user signs in again from the same device, by a
    /// password or by a code, so the new token has to be the one kept.
    func test_aSignInAsAUserSavedAlready_addsNobody_andItsNewTokenIsKept() async throws {
        try await twoUsers(policy: Self.kidPolicy)
        RemediaProfilePIN.set("2468", for: "u2")
        defer { RemediaProfilePIN.set(nil, for: "u2") }
        server.answers { asked in
            asked.path.hasSuffix("Users/AuthenticateByName")
                ? Self.signedInAnswer("u2", token: "token-u2-new", policy: #""IsAdministrator":false,"MaxParentalRating":13"#) : nil
        }

        let again = try await RemediaProfiles.add(named: "name-u2", password: "pw")

        XCTAssertEqual(again.id, "u2")
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2"], "nobody is added")
        XCTAssertEqual(keptToken("u2"), "token-u2-new", "the new token is kept: the server has ended the one before")
        XCTAssertEqual(RemediaProfiles.all.last?.limits.maxScore, 13, "with what the server now says of the user")
        XCTAssertTrue(RemediaProfilePIN.has("u2"), "and its PIN stays")
        XCTAssertEqual(slotToken, "token-u1", "whoever is watching is not touched")

        // Whoever is watching signs in again: the app's own sign-in is the new one too.
        server.answers { asked in asked.path.hasSuffix("Users/AuthenticateByName") ? Self.signedInAnswer("u1", token: "token-u1-new") : nil }
        try await RemediaProfiles.add(named: "name-u1", password: "pw")
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2"])
        XCTAssertEqual(keptToken("u1"), "token-u1-new")
        XCTAssertEqual(slotToken, "token-u1-new", "a token the server has ended would sign the app out")
        XCTAssertEqual(JellyfinSession.account?.userID, "u1")
    }

    func test_theRoster_followsTheSignIn() async throws {
        RemediaProfiles.noteActive()
        XCTAssertTrue(RemediaProfiles.all.isEmpty, "nobody is signed in")
        XCTAssertNil(RemediaProfiles.active)

        try await twoUsers()
        RemediaProfiles.noteActive()
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2"], "a reload of the servers changes nothing")

        // A user who is not saved can only be a new sign-in: the list starts again with it.
        try signedIn("u9")
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u9"])
        XCTAssertNil(keptToken("u2"), "nothing is kept of a user who is no longer saved")
        XCTAssertNil(keptToken("u1"))
        XCTAssertEqual(RemediaProfiles.token(of: "u9"), "token-u9")

        // The list is of one server.
        try signedIn("u1", server: "profiles-other")
        XCTAssertEqual(RemediaProfiles.all.map(\.account.providerID), ["jellyfin:profiles-other"])
        XCTAssertNil(keptToken("u9"))

        // Sign Out leaves nobody.
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        RemediaProfiles.noteActive()
        XCTAssertTrue(RemediaProfiles.all.isEmpty)
        XCTAssertNil(keptToken("u1", server: "profiles-other"))
    }

    func test_aDeadSignIn_isToldFromARefusal() async throws {
        try await twoUsers()
        RemediaProfiles.setPicture("07-red-panda-pilot", for: "u2")

        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (401, "") : nil }
        var answer = await RemediaProfiles.ask("u2")
        XCTAssertEqual(answer, .dead, "401: signed out elsewhere, disabled or deleted")
        XCTAssertTrue(server.asked("Users/Me").contains { $0.token == "token-u2" }, "the question carries that user's own token")

        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (403, "") : nil }
        answer = await RemediaProfiles.ask("u2")
        XCTAssertEqual(answer, .refused, "403: the server knows the user and refuses for now")

        server.answers { _ in nil }
        answer = await RemediaProfiles.ask("u2")
        XCTAssertEqual(answer, .unreachable)
        XCTAssertEqual(RemediaProfiles.all[1].limits, RemediaProfileLimits.none, "an answer that is no answer changes nothing")

        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (200, Self.userJSON("u2", policy: Self.kidPolicy, picture: "tag-2")) : nil }
        answer = await RemediaProfiles.ask("u2")
        guard case .fine(let user) = answer else { return XCTFail("the server's answer was not read") }
        XCTAssertEqual(user.id, "u2")
        let saved = RemediaProfiles.all[1]
        XCTAssertEqual(saved.limits.maxScore, 10, "the limits as last read are kept with the user")
        XCTAssertEqual(saved.pictureTag, "tag-2")
        XCTAssertNil(saved.picture, "a picture the server got since last read, not from this Apple TV, replaces the one chosen here")

        answer = await RemediaProfiles.ask("nobody")
        XCTAssertEqual(answer, .unreachable)
    }

    func test_theActiveUsersLimits_areReadAgain_whenTheServersReload() async throws {
        try signedIn("u1")
        XCTAssertFalse(RemediaProfiles.activeHasLimits)
        server.answers { asked in
            asked.path.hasSuffix("Users/Me") && asked.token == "token-u1" ? (200, Self.userJSON("u1", policy: Self.kidPolicy)) : nil
        }

        RemediaLinks.serversChanged(signedIn: true)

        await eventually("the limits were read") { RemediaProfiles.active?.limits.maxScore == 10 }
        XCTAssertTrue(RemediaProfiles.activeHasLimits)
    }

    func test_signingInAgain_keepsTheNewToken() async throws {
        try await twoUsers()
        server.answers { asked in
            guard asked.path.hasSuffix("Users/AuthenticateByName"), let name = asked.body["Username"] else { return nil }
            let user = String(name.dropFirst("name-".count))
            return Self.signedInAnswer(user, token: "new-\(user)")
        }

        // The server ends a user's first token when that user signs in again from this device.
        try await RemediaProfiles.signInAgain("u2", password: "pw")
        XCTAssertEqual(RemediaProfiles.token(of: "u2"), "new-u2")
        XCTAssertEqual(slotToken, "token-u1", "someone else is watching")

        // For the user who is watching, the app's own sign-in has the new token too.
        try await RemediaProfiles.signInAgain("u1", password: "pw")
        XCTAssertEqual(RemediaProfiles.token(of: "u1"), "new-u1")
        XCTAssertEqual(slotToken, "new-u1")
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2"])
    }

    func test_enteringASavedUser_makesItTheAppsSignIn() async throws {
        try await twoUsers()

        try await RemediaProfiles.enter("u2")

        XCTAssertEqual(JellyfinSession.account, account("u2"))
        XCTAssertEqual(slotToken, "token-u2")
        XCTAssertEqual(RemediaProfiles.active?.id, "u2")
        XCTAssertEqual(RemediaProfiles.first?.id, "u1", "the first user is still the one who set the app up")
        XCTAssertEqual(RemediaProfiles.token(of: "u1"), "token-u1", "and its token is still kept")

        do {
            try await RemediaProfiles.enter("nobody")
            XCTFail("a user who is not saved was entered")
        } catch {
            XCTAssertEqual(JellyfinSession.account?.userID, "u2")
        }
    }

    func test_aUserThatIsNotTheFirst_hasKeysOfItsOwn() async throws {
        XCTAssertEqual(RemediaProfiles.scoped("x"), "x")
        try await twoUsers()
        XCTAssertNil(RemediaProfiles.scope)
        XCTAssertEqual(RemediaProfiles.scoped("x"), "x", "the first user keeps the keys the app has always used")

        try await RemediaProfiles.enter("u2")
        XCTAssertEqual(RemediaProfiles.scope, "u2")
        XCTAssertEqual(RemediaProfiles.scoped("x"), "x_user_u2")

        try await RemediaProfiles.enter("u1")
        XCTAssertEqual(RemediaProfiles.scoped("x"), "x")
    }

    func test_whoHasLimits_decidesWhoGetsSettings() async throws {
        try await twoUsers(policy: Self.kidPolicy)
        XCTAssertFalse(RemediaProfiles.hidesSettings, "a user without limits is watching")

        try await RemediaProfiles.enter("u2")
        XCTAssertTrue(RemediaProfiles.activeHasLimits)
        XCTAssertTrue(RemediaProfiles.hidesSettings)

        // Where no saved user is without limits, nobody could add a user or sign out: Settings stays.
        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (200, Self.userJSON("u1", policy: Self.kidPolicy)) : nil }
        _ = await RemediaProfiles.ask("u1")
        XCTAssertFalse(RemediaProfiles.hidesSettings)
    }

    func test_iCloud_carriesTheFirstUser_whoeverIsWatching() async throws {
        try await twoUsers()

        func carried() throws -> MediaServerSyncBody<JellyfinSession.Account> {
            let exports = SyncedAccountKind.jellyfin.export()
            XCTAssertEqual(exports.map(\.id), [Self.providerID])
            return try XCTUnwrap(SyncBodies.decode(MediaServerSyncBody<JellyfinSession.Account>.self, try XCTUnwrap(exports.first).body))
        }
        XCTAssertEqual(try carried().account.userID, "u1")
        XCTAssertEqual(try carried().token, "token-u1")

        try await RemediaProfiles.enter("u2")

        XCTAssertEqual(try carried().account.userID, "u1", "iCloud keeps the sign-in of whoever set the app up")
        XCTAssertEqual(try carried().token, "token-u1")

        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        XCTAssertTrue(SyncedAccountKind.jellyfin.export().isEmpty)
    }

    func test_signOut_forgetsEveryUser() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u2")
        UserDefaults.standard.set("kept", forKey: "remediaProfilesTest_user_u2")
        try await RemediaProfiles.enter("u2")
        server.answers { asked in asked.path.hasSuffix("Sessions/Logout") ? (204, "") : nil }

        await JellyfinSession.signOut(transport: server.transport)
        RemediaProfiles.noteActive()

        XCTAssertNil(JellyfinSession.account)
        XCTAssertTrue(RemediaProfiles.all.isEmpty)
        XCTAssertNil(keptToken("u1"))
        XCTAssertNil(keptToken("u2"))
        XCTAssertNil(slotToken)
        XCTAssertFalse(RemediaProfilePIN.has("u2"))
        XCTAssertNil(RemediaProfiles.scope)
        XCTAssertNil(UserDefaults.standard.object(forKey: "remediaProfilesTest_user_u2"), "what was kept for a user goes with it")
        // The app's own sign-out acts on the user iCloud knows, and the other user is signed out too.
        await eventually("both users were signed out on the server") {
            Set(self.server.asked("Sessions/Logout").compactMap(\.token)) == ["token-u1", "token-u2"]
        }
    }

    func test_aRemovedUser_isSignedOutOnTheServer_andNothingOfItIsKept() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u2")
        UserDefaults.standard.set("kept", forKey: "remediaProfilesTest_user_u2")
        server.answers { asked in asked.path.hasSuffix("Sessions/Logout") ? (204, "") : nil }

        await RemediaProfiles.remove("u1")
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2"], "the first user goes only with Sign Out")

        try await RemediaProfiles.enter("u2")
        await RemediaProfiles.remove("u2")
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2"], "nor does whoever is watching")
        XCTAssertTrue(server.asked("Sessions/Logout").isEmpty)

        try await RemediaProfiles.enter("u1")
        await RemediaProfiles.remove("u2")

        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1"])
        XCTAssertNil(keptToken("u2"))
        XCTAssertEqual(keptToken("u1"), "token-u1")
        XCTAssertFalse(RemediaProfilePIN.has("u2"))
        XCTAssertNil(UserDefaults.standard.object(forKey: "remediaProfilesTest_user_u2"))
        XCTAssertEqual(server.asked("Sessions/Logout").map(\.token), ["token-u2"])
        XCTAssertEqual(slotToken, "token-u1")
    }

    func test_whatICloudCarriesForAUser_isNotDeletedWithIt() async throws {
        try await twoUsers()
        // Home's layout rides iCloud: deleting it here would take it from the owner's other devices.
        UserDefaults.standard.set(["continueWatching"], forKey: "homeRowOrder_user_u2")
        defer { UserDefaults.standard.removeObject(forKey: "homeRowOrder_user_u2") }
        server.answers { _ in (204, "") }

        await RemediaProfiles.remove("u2")

        XCTAssertNotNil(UserDefaults.standard.object(forKey: "homeRowOrder_user_u2"))
        XCTAssertFalse(SyncCatalog.isSynced(RemediaProfiles.key), "the saved users stay on this Apple TV")
        XCTAssertFalse(SyncCatalog.isSynced(RemediaProfiles.startKey))
        XCTAssertFalse(SyncCatalog.isSynced(RemediaProfiles.scoped("recentSearchItems")))
    }

    func test_aListWrittenByAnotherBuild_isStillRead() throws {
        // Only the account has to be there: a list that could not be read would make whoever
        // is watching the first user, with the first user's data.
        let u1 = String(data: try JSONEncoder().encode(account("u1")), encoding: .utf8)!
        let u2 = String(data: try JSONEncoder().encode(account("u2")), encoding: .utf8)!
        let written = #"[{"account":\#(u1),"somethingNew":1},{"account":\#(u2),"limits":{"maxScore":10,"somethingNew":true},"picture":"03-x"}]"#
        UserDefaults.standard.set(Data(written.utf8), forKey: RemediaProfiles.key)

        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2"])
        XCTAssertEqual(RemediaProfiles.all[0].limits, RemediaProfileLimits(), "no limits were written: nothing is known of the user")
        XCTAssertEqual(RemediaProfiles.all[1].limits.maxScore, 10, "limits with a field missing or a field too many are read")
        XCTAssertEqual(RemediaProfiles.all[1].picture, "03-x")
    }

    // MARK: - The switch

    /// What the user before left in the app's own stores: a library, and a film in Continue Watching.
    @discardableResult
    private func leftInTheStores() async -> (provider: StubMediaProvider, library: MediaLibrary, film: MediaItem) {
        let library = MediaLibrary(id: "movies", providerID: Self.providerID, title: "Movies", kind: .movies)
        let film = JellyfinFixtures.mediaItem("film", kind: .movie, providerID: Self.providerID)
        let before = StubMediaProvider(id: Self.providerID, kind: .jellyfin)
        before.libraryList = [library]
        before.continueWatchingItems = [film]
        await ServerDataStore.shared.load(from: before)
        XCTAssertEqual(ServerDataStore.shared.libraries.map(\.id), ["movies"], "premise: the stores hold the first user's library")
        return (before, library, film)
    }

    func test_enteringAProfile_makesItTheSignIn_andEveryPageAsksAsThatUser() async throws {
        try await twoUsers()
        server.answers { asked in
            asked.path.hasSuffix("Users/Me") && asked.token == "token-u2" ? (200, Self.userJSON("u2", policy: Self.kidPolicy)) : nil
        }
        let gate = RemediaProfileGate()
        var closed = 0, told = 0
        gate.closesWhatIsOpen = { closed += 1 }
        gate.onEntered = { told += 1 }

        var outcome = await gate.enter("u2")

        XCTAssertEqual(outcome, .entered)
        XCTAssertEqual(JellyfinSession.account, account("u2"))
        // Every page asks its server through the provider the app has registered for it.
        let provider = try XCTUnwrap(MediaProviderRegistry.shared.provider(for: Self.providerID) as? JellyfinProvider)
        XCTAssertEqual(provider.userID, "u2")
        XCTAssertEqual(provider.client.token, "token-u2")
        XCTAssertEqual(RemediaProfiles.active?.limits.maxScore, 10, "its limits were read on the way in")
        XCTAssertEqual(closed, 1, "what was open is closed")
        XCTAssertEqual(told, 1, "and the app starts again at Home")

        // Whoever is watching already is simply let back in.
        outcome = await gate.enter("u2")
        XCTAssertEqual(outcome, .entered)
        XCTAssertEqual(closed, 1)
        XCTAssertEqual(told, 1)
    }

    /// The anti-goal: a child's profile showing a parent's titles. A load keeps what was there
    /// when it fails, so what the user before left is dropped, not reloaded.
    func test_aSwitch_showsNothingOfTheUserBefore_thoughTheServerCannotBeReached() async throws {
        try await twoUsers()
        let left = await leftInTheStores()
        // Favourites on Home, for both users, and a playlist.
        let favourites = ["showHomeFavoriteMovies", "showHomeFavoriteMovies_user_u2"]
        let collections = RemediaCollectionsStore.shared.having
        addTeardownBlock { @MainActor in
            favourites.forEach { UserDefaults.standard.removeObject(forKey: $0) }
            RemediaCollectionsStore.shared.having = collections
        }
        favourites.forEach { UserDefaults.standard.set(true, forKey: $0) }
        left.provider.favoritesSupported = true
        left.provider.favoritesByLibrary["movies"] = [left.film]
        left.provider.supportsPlaylists = true
        left.provider.playlistList = [MediaPlaylist(item: left.film, isSmart: false)]
        MediaProviderRegistry.shared.register(left.provider)
        PersonalHomeRows.shared.reload()
        await eventually("premise: a favourites row") { !PersonalHomeRows.shared.rows.isEmpty }
        await PlaylistAvailability.shared.refresh(from: [left.provider])
        XCTAssertEqual(PlaylistAvailability.shared.providerIDs, [Self.providerID], "premise: a playlist")
        RemediaCollectionsStore.shared.having = [left.library.settingsKey]
        RemediaNetworkTitles.shared.show(onTop: [left.film], of: "a-network")
        RemediaDiscover.kept.show(onTop: [left.film], of: "discover")
        RemediaDiscover.outcome = .answered(rows: 2)

        server.answers { _ in nil }   // the server cannot be reached
        let outcome = await RemediaProfileGate().enter("u2")

        XCTAssertEqual(outcome, .entered, "no answer is not a refusal")
        XCTAssertEqual(JellyfinSession.account?.userID, "u2")
        // The new user's own loads have failed by now, and have kept nothing.
        await eventually("the new user's load ended") { !ServerDataStore.shared.isLoading }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(ServerDataStore.shared.libraries.isEmpty, "the libraries in the sidebar")
        XCTAssertTrue(ServerDataStore.shared.homeRows.isEmpty, "Continue Watching and Home's rows")
        XCTAssertTrue(PersonalHomeRows.shared.rows.isEmpty, "favourites rows")
        XCTAssertTrue(PlaylistAvailability.shared.providerIDs.isEmpty, "the sidebar's Playlists row")
        XCTAssertTrue(PlaylistAvailability.shared.playlistsByProvider.isEmpty)
        XCTAssertTrue(RemediaCollectionsStore.shared.having.isEmpty, "the sidebar's Collections rows")
        XCTAssertFalse(RemediaNetworkTitles.shared.hasDrawn("a-network"), "a network's page")
        XCTAssertFalse(RemediaDiscover.kept.hasDrawn("discover"), "Discover's page")
        XCTAssertNil(RemediaDiscover.outcome)
    }

    func test_aDeadSignIn_asksThePassword_andAUserOutsideItsHours_isOnlyTold_andTheAppStaysAsItWas() async throws {
        try await twoUsers()
        await leftInTheStores()
        let gate = RemediaProfileGate()
        var closed = 0
        gate.closesWhatIsOpen = { closed += 1 }

        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (401, "") : nil }
        var outcome = await gate.enter("u2")
        XCTAssertEqual(outcome, .dead, "its password signs it in again")

        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (403, "") : nil }
        outcome = await gate.enter("u2")
        XCTAssertEqual(outcome, .refused, "the server is not letting that user in right now")

        XCTAssertEqual(JellyfinSession.account?.userID, "u1", "the app is still whoever was watching")
        XCTAssertEqual(ServerDataStore.shared.libraries.map(\.id), ["movies"], "with everything it had")
        XCTAssertEqual(closed, 0)
    }

    /// A server that is off or asleep is no refusal, and nobody sits on a marked face for half a
    /// minute to learn that: the ask had only the request's own thirty seconds.
    /// The user is entered with its limits as last read, and the log says so.
    func test_aServerSlowToSayWhetherAUserMayComeIn_isNotWaitedFor_andTheUserIsEnteredAsLastKnown() async throws {
        try await twoUsers()
        // The server takes a second and a half to say anything about a user.
        let answer = server.transport
        RemediaProfiles.transport = { request in
            if request.url!.path.hasSuffix("Users/Me") { try await Task.sleep(for: .milliseconds(1500)) }
            return try await answer(request)
        }
        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (200, Self.userJSON("u2", policy: Self.kidPolicy)) : nil }
        let gate = RemediaProfileGate()
        gate.patience = 0.2
        var said: [String] = []
        gate.note = { said.append($0) }

        let began = Date()
        let outcome = await gate.enter("u2")
        let took = Date().timeIntervalSince(began)

        XCTAssertEqual(outcome, .entered, "no answer in time is not a refusal")
        XCTAssertLessThan(took, 1, "and the pick does not wait for one")
        XCTAssertEqual(JellyfinSession.account?.userID, "u2")
        XCTAssertNil(RemediaProfiles.active?.limits.maxScore, "premise: entered with its limits as last read")
        XCTAssertEqual(said.count, 1, "one line of the log for a switch: \(said)")
        XCTAssertTrue(said.first?.hasPrefix("Profile switch: entered in ") ?? false, "\(said)")
        XCTAssertTrue(said.first?.hasSuffix(", the server gave no answer in time") ?? false, "\(said)")
        XCTAssertFalse(said.contains { $0.contains("u2") }, "and it names no user")
        await eventually("its limits are read once the server does answer", within: 5) { RemediaProfiles.active?.limits.maxScore == 10 }

        // An answer in time is waited for, as before, and the log says how long the switch took.
        RemediaProfiles.transport = server.transport
        server.answers { asked in asked.path.hasSuffix("Users/Me") && asked.token == "token-u1" ? (200, Self.userJSON("u1")) : nil }
        said = []
        let back = await gate.enter("u1")
        XCTAssertEqual(back, .entered)
        XCTAssertEqual(said.count, 1)
        XCTAssertTrue(said.first?.hasPrefix("Profile switch: entered in ") ?? false, "\(said)")
        XCTAssertTrue(said.first?.hasSuffix(" s") ?? false, "\(said)")

        // A user who is not entered is a line too.
        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (401, "") : nil }
        said = []
        let dead = await gate.enter("u2")
        XCTAssertEqual(dead, .dead)
        XCTAssertEqual(said, ["Profile switch: not entered, the sign-in is dead"])
    }

    func test_aSwitch_replacesTheLiveTVSource_thatHeldTheOldUsersToken() async throws {
        try await twoUsers()
        let old = JellyfinProvider(serverID: Self.serverID, displayName: "Den", userID: "u1",
                                   client: JellyfinClient(baseURL: URL(string: "http://127.0.0.1:9")!, token: "token-u1",
                                                          transport: server.transport))
        LiveTVDataStore.shared.setServerSource(JellyfinLiveTVProvider(provider: old, canRecord: false), of: .jellyfin)
        addTeardownBlock { @MainActor in LiveTVDataStore.shared.setServerSource(nil, of: .jellyfin) }
        XCTAssertTrue(LiveTVDataStore.shared.hasSource(id: Self.providerID), "premise: the server's Live TV, as the first user")

        await RemediaProfileGate().enter("u2")

        // It is only added when none is there, so one left in place would go on asking as the user before.
        XCTAssertFalse(LiveTVDataStore.shared.hasSource(id: Self.providerID))
    }

    /// A sign-in as whoever is watching (a code entered in Jellyfin as that user, a name and
    /// password, Forgot PIN) gives the app a new token, and the server has ended the one before
    /// (measured on a Jellyfin 12.4). The server's Live TV holds its token from when it was
    /// added, and is only added when none is there: left in place it would be refused until a
    /// switch or a new start.
    func test_aSignInAgainAsWhoeverIsWatching_replacesTheLiveTVSource_thatHeldTheEndedToken() async throws {
        try await twoUsers()
        let old = JellyfinProvider(serverID: Self.serverID, displayName: "Den", userID: "u1",
                                   client: JellyfinClient(baseURL: URL(string: "http://127.0.0.1:9")!, token: "token-u1",
                                                          transport: server.transport))
        LiveTVDataStore.shared.setServerSource(JellyfinLiveTVProvider(provider: old, canRecord: false), of: .jellyfin)
        addTeardownBlock { @MainActor in LiveTVDataStore.shared.setServerSource(nil, of: .jellyfin) }
        XCTAssertTrue(LiveTVDataStore.shared.hasSource(id: Self.providerID), "premise: the server's Live TV, on the first token")
        server.answers { asked in asked.path.hasSuffix("Users/AuthenticateByName") ? Self.signedInAnswer("u1") : nil }

        try await RemediaProfiles.add(named: "name-u1", password: "pw")   // whoever is watching, signed in again
        XCTAssertEqual(JellyfinSession.account?.userID, "u1", "premise: the same user is watching, on a new token")

        XCTAssertFalse(LiveTVDataStore.shared.hasSource(id: Self.providerID), "the source that held the ended token is gone")
    }

    func test_homesLayout_isEachUsersOwn_andTheFirstUserKeepsWhatWasSet() async throws {
        let keys = ["hiddenHomeRowIdentifiers", "hiddenHomeRowIdentifiers_user_u2"]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        addTeardownBlock { for (key, value) in zip(keys, saved) { UserDefaults.standard.set(value, forKey: key) } }
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        HomeRowSettings.setHidden(true, for: "a-row")   // set before there was a second user

        try await twoUsers()
        XCTAssertTrue(HomeRowSettings.isHidden("a-row"), "the first user keeps what was set")

        try await RemediaProfiles.enter("u2")
        XCTAssertFalse(HomeRowSettings.isHidden("a-row"), "another user starts with a Home of its own")
        HomeRowSettings.setHidden(true, for: "another-row")

        try await RemediaProfiles.enter("u1")
        XCTAssertTrue(HomeRowSettings.isHidden("a-row"))
        XCTAssertFalse(HomeRowSettings.isHidden("another-row"))
    }

    func test_aUserWithLimits_hasNoneOfTheAppleTVsOwnLiveTVSources() async throws {
        try await twoUsers(policy: Self.kidPolicy)
        // A playlist of the Apple TV's own: its channels carry no ratings.
        let playlist = IPTVProvider(m3uURL: URL(string: "http://127.0.0.1:9/list.m3u")!, epgURL: nil,
                                    sourceId: "profiles-test-m3u", displayName: "Test")
        let store = LiveTVDataStore.shared
        store.setServerSource(playlist, of: .genericM3U)
        addTeardownBlock { @MainActor in
            RemediaProfiles.forgetAll()       // nobody with limits is watching any more,
            store.profileRestrictionsChanged()   // so the source is back in reach, and can be taken away
            store.setServerSource(nil, of: .genericM3U)
        }
        XCTAssertTrue(store.hasSource(id: "profiles-test-m3u"), "premise: a user without limits has it")
        let gate = RemediaProfileGate()

        await gate.enter("u2")
        XCTAssertFalse(store.hasSource(id: "profiles-test-m3u"), "a user with limits has none of the Apple TV's own sources")

        await gate.enter("u1")
        XCTAssertTrue(store.hasSource(id: "profiles-test-m3u"), "and they are back for a user without")
    }

    /// The limits are read again at every reload of the servers. A user the server has given
    /// limits since is held to them then, with no switch and no restart.
    func test_limitsTheServerGivesWhileTheAppRuns_holdSeerrAndTheAppleTVsOwnLiveTV() async throws {
        try signedIn("u1")
        let playlist = IPTVProvider(m3uURL: URL(string: "http://127.0.0.1:9/list.m3u")!, epgURL: nil,
                                    sourceId: "profiles-test-m3u", displayName: "Test")
        let store = LiveTVDataStore.shared
        store.setServerSource(playlist, of: .genericM3U)
        addTeardownBlock { @MainActor in
            // Whoever is watching has limits by now, and the source is withheld: a source that is
            // only withheld comes back, in a later test, when somebody without limits is watching.
            RemediaProfiles.forgetAll()
            store.profileRestrictionsChanged()
            store.setServerSource(nil, of: .genericM3U)
        }
        RemediaLinks.serversChanged(signedIn: true, links: DeepLinkHandler())
        XCTAssertTrue(store.hasSource(id: "profiles-test-m3u"), "premise: a user without limits has it")
        XCTAssertNil(RemediaSeerrLimits.shared.rule, "premise: and is held to nothing")

        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (200, Self.userJSON("u1", policy: Self.kidPolicy)) : nil }
        RemediaLinks.serversChanged(signedIn: true, links: DeepLinkHandler())

        await eventually("the Apple TV's own source goes once the limits are read") { !store.hasSource(id: "profiles-test-m3u") }
        XCTAssertEqual(RemediaSeerrLimits.shared.rule?.limits.maxScore, 10, "and Seerr's titles are held to them")
    }

    // MARK: - Limits the server has not said yet
    //
    // Until the server has said what a user's limits are, nothing is known of the
    // user, and the user is held to limits.

    private func reloaded(gate: RemediaProfileGate? = nil) {
        RemediaLinks.serversChanged(signedIn: true, links: DeepLinkHandler(), gate: gate)
    }

    func test_aUserTheServerHasSaidNothingOf_isHeldToLimits_untilItSaysTheUserHasNone() async throws {
        try signedIn("u1", limits: nil)
        XCTAssertTrue(RemediaProfiles.activeHasLimits, "nothing is known of the user yet")

        // The server cannot be reached: the user stays held, and Seerr's titles with it.
        reloaded()
        await eventually("the server was asked") { !server.asked("Users/Me").isEmpty }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(RemediaProfiles.activeHasLimits)
        XCTAssertNotNil(RemediaSeerrLimits.shared.rule, "Seerr's titles are held")
        XCTAssertEqual(RemediaSeerrLimits.shared.asks(films: true), .nothing, "and none of them is asked for")
        XCTAssertTrue(server.asked("Localization/ParentalRatings").isEmpty, "nor the rating table: no title could be judged by it")

        // The server says the user has no limits.
        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (200, Self.userJSON("u1")) : nil }
        reloaded()
        await eventually("the user is held to nothing") { !RemediaProfiles.activeHasLimits && RemediaSeerrLimits.shared.rule == nil }

        // That is kept with the user: the next start knows it with no server.
        server.answers { _ in nil }
        let asked = server.asked("Users/Me").count
        reloaded()
        await eventually("the server was asked again") { server.asked("Users/Me").count > asked }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(RemediaProfiles.activeHasLimits, "what the server said is kept")
        XCTAssertEqual(RemediaProfiles.all[0].limits, RemediaProfileLimits.none)
        XCTAssertNil(RemediaSeerrLimits.shared.rule)
    }

    func test_aUserHeldBecauseTheServerHasSaidNothing_isALineOfTheLog_thatNamesNoUser() async throws {
        try signedIn("u1", limits: nil)
        let gate = aGate()
        var said: [String] = []
        gate.note = { said.append($0) }

        reloaded(gate: gate)
        await eventually("the log says so") { !said.isEmpty }
        XCTAssertEqual(said, ["Profile limits: not known from the server, so the user is held to limits"])
        XCTAssertFalse(said.contains { $0.contains("u1") }, "and it names no user")

        // One line for a hold, however often the servers reload while it lasts.
        let asked = server.asked("Users/Me").count
        reloaded(gate: gate)
        await eventually("the server was asked again") { server.asked("Users/Me").count > asked }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(said.count, 1, "\(said)")

        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (200, Self.userJSON("u1")) : nil }
        said = []
        reloaded(gate: gate)
        await eventually("the limits were read") { !RemediaProfiles.activeHasLimits }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(said, [], "a user the server has spoken for is no line")
    }

    /// Settings is hidden from whoever is watching when a saved user is freer. So the freest
    /// saved user always has it, and somebody can add a user or sign out.
    func test_aUserNothingIsKnownOf_hasNoSettings_onlyWhenASavedUserIsKnownToHaveNoLimits() throws {
        let kid = #"{"maxScore":10}"#, free = #"{"isRead":true}"#

        try saved(limits: [nil], watching: 0)
        XCTAssertFalse(RemediaProfiles.hidesSettings, "the only user: nobody else could sign out")

        try saved(limits: [nil, kid], watching: 0)
        XCTAssertFalse(RemediaProfiles.hidesSettings, "nobody saved is known to be freer")
        try saved(limits: [nil, kid], watching: 1)
        XCTAssertTrue(RemediaProfiles.hidesSettings, "a user with limits, beside one who may have none")

        try saved(limits: [nil, free], watching: 0)
        XCTAssertTrue(RemediaProfiles.hidesSettings, "a saved user is known to have no limits, and has Settings")
        try saved(limits: [nil, free], watching: 1)
        XCTAssertFalse(RemediaProfiles.hidesSettings)

        try saved(limits: [nil, nil], watching: 1)
        XCTAssertFalse(RemediaProfiles.hidesSettings, "nothing is known of anybody: Settings stays")
    }

    func test_nothingKnownOfAUser_isTheStrictestLimit() throws {
        let unknown = RemediaProfileLimits(), table = try table()
        XCTAssertTrue(unknown.hasLimits)
        XCTAssertTrue(unknown.judgesTitles)
        XCTAssertFalse(unknown.allows(certifications: ["G"], keywords: [], isSeries: false, table: table), "no title from outside the server")
        XCTAssertFalse(unknown.allows(certifications: ["TV-Y"], keywords: [], isSeries: true, table: table))
        XCTAssertEqual(unknown.seerrAsk(films: true, table: table), .nothing)
        XCTAssertEqual(unknown.seerrAsk(films: false, table: table), .nothing)

        // What the server said of a user with no limits is not that.
        let free = try limits(#""IsAdministrator":false"#)
        XCTAssertEqual(free, RemediaProfileLimits.none)
        XCTAssertFalse(free.hasLimits)
        XCTAssertFalse(free.judgesTitles)
        XCTAssertTrue(free.allows(certifications: [], keywords: [], isSeries: false, table: nil))
        XCTAssertEqual(free.seerrAsk(films: true, table: table), .everything)
    }

    /// Build 16 kept a user's limits and no word on whether the server had said them.
    func test_limitsKeptByABuildWithoutTheMark_standAsKept_andAUserWithNothingKeptIsNotKnown() throws {
        let nothing = #"{"blockUnrated":[],"blockedTags":[],"allowedTags":[],"allLibraries":true,"hasSchedule":false,"isAdministrator":false}"#
        let administrator = #"{"blockUnrated":[],"blockedTags":[],"allowedTags":[],"allLibraries":true,"hasSchedule":false,"isAdministrator":true}"#
        let kid = #"{"maxScore":10,"blockUnrated":["Movie"],"blockedTags":[],"allowedTags":[],"allLibraries":true,"hasSchedule":false,"isAdministrator":false}"#
        let someLibraries = #"{"blockUnrated":[],"blockedTags":[],"allowedTags":[],"allLibraries":false,"hasSchedule":false,"isAdministrator":false}"#
        let hours = #"{"blockUnrated":[],"blockedTags":[],"allowedTags":[],"allLibraries":true,"hasSchedule":true,"isAdministrator":false}"#
        try saved(limits: [nothing, administrator, kid, #""not limits""#, #"{"isRead":true}"#, someLibraries, hours], watching: 0)
        let all = RemediaProfiles.all, table = try table()
        XCTAssertEqual(all.map(\.id), ["u1", "u2", "u3", "u4", "u5", "u6", "u7"])

        XCTAssertTrue(all[0].limits.hasLimits, "nothing kept, and no word that the server said so: not known")
        XCTAssertFalse(all[1].limits.hasLimits, "an administrator is something the server said")

        // Limits that were kept were read: the user is held to them, as before.
        XCTAssertEqual(all[2].limits.maxScore, 10)
        XCTAssertTrue(all[2].limits.allows(certifications: ["G"], keywords: [], isSeries: false, table: table))
        XCTAssertFalse(all[2].limits.allows(certifications: ["R"], keywords: [], isSeries: false, table: table))
        XCTAssertEqual(all[2].limits.seerrAsk(films: true, table: table), .between("G", "PG"))

        XCTAssertTrue(all[3].limits.hasLimits, "limits that cannot be read are not known")
        XCTAssertFalse(all[4].limits.hasLimits, "the server's word that a user has none is kept")
        XCTAssertFalse(all[5].limits.hasLimits, "a user kept out of some libraries is something the server said, and no limit")
        XCTAssertTrue(all[6].limits.hasLimits, "hours of its own are a limit")
        XCTAssertFalse(all[6].limits.judgesTitles, "that needs no title judged, as before")
    }

    func test_anAnswerWithNoPolicy_changesNothingOfTheLimitsAsLastRead() async throws {
        try await twoUsers(policy: Self.kidPolicy)
        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (200, #"{"Name":"name-u2","Id":"u2","PrimaryImageTag":"tag-9"}"#) : nil }

        let answer = await RemediaProfiles.ask("u2")

        guard case .fine = answer else { return XCTFail("the user may still come in") }
        XCTAssertEqual(RemediaProfiles.all[1].limits.maxScore, 10, "the limits as last read stand")
        XCTAssertEqual(RemediaProfiles.all[1].pictureTag, "tag-9", "what the answer does say is kept")
    }

    func test_aUserNothingIsKnownOf_isShownNothingOfSeerrs_andSeerrIsAskedNothingAboutItsTitles() async throws {
        let held = RemediaSeerrLimits()
        let titles = [seerrTitle(1), seerrTitle(2, film: false), seerrTitle(3, status: 5)]
        held.set(.init(user: "u1", limits: RemediaProfileLimits(), table: try table(), films: true, series: true))
        XCTAssertTrue(held.judges)
        XCTAssertEqual(held.shown(titles).map(\.tmdb), [3], "only what is on the server, which the server judges")

        let asked = Numbers()
        await held.judge(titles) { title in
            asked.add(title.tmdb)
            return Self.described(rated: ["G"])
        }
        XCTAssertEqual(asked.all, [], "no title could be allowed, so Seerr is asked about none")
        XCTAssertEqual(held.shown(titles).map(\.tmdb), [3])
        XCTAssertFalse(held.mayRequest("movie:1", isFilm: true))
        XCTAssertFalse(held.judged(try XCTUnwrap(Self.described(rated: ["G"])), of: "movie:1", isSeries: false), "a title's own page is closed too")
        XCTAssertEqual(held.asks(films: true), .nothing)
        XCTAssertEqual(held.asks(films: false), .nothing)
    }

    /// A playlist of the Apple TV's own, taken away again when the test is over.
    private func aSourceOfTheAppleTVsOwn() -> LiveTVDataStore {
        let playlist = IPTVProvider(m3uURL: URL(string: "http://127.0.0.1:9/list.m3u")!, epgURL: nil,
                                    sourceId: "profiles-test-m3u", displayName: "Test")
        let store = LiveTVDataStore.shared
        store.setServerSource(playlist, of: .genericM3U)
        addTeardownBlock { @MainActor in
            RemediaProfiles.forgetAll()       // nobody is held to limits any more,
            store.profileRestrictionsChanged()   // so the source is back in reach, and can be taken away
            store.setServerSource(nil, of: .genericM3U)
        }
        return store
    }

    func test_aUserNothingIsKnownOf_hasNoneOfTheAppleTVsOwnLiveTVSources_untilTheServerSaysTheUserHasNoLimits() async throws {
        try signedIn("u1", limits: nil)
        let store = aSourceOfTheAppleTVsOwn()
        store.profileRestrictionsChanged()   // as the sources are read when the app starts
        XCTAssertFalse(store.hasSource(id: "profiles-test-m3u"), "nothing is known of the user")

        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (200, Self.userJSON("u1")) : nil }
        reloaded()

        await eventually("the source is back once the server has said the user has no limits") { store.hasSource(id: "profiles-test-m3u") }
    }

    /// The first start after an update: the app is signed in and nobody is saved yet, so the
    /// sources were read for nobody.
    private func signedInWithNobodySaved() throws {
        let account = account("u1")
        KeychainHelper.set("token-u1", forKey: CredentialScope.server(providerID: account.providerID).keychainKey)
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        XCTAssertNil(RemediaProfiles.active, "premise: nobody is saved")
    }

    func test_sourcesReadBeforeTheUserWasSaved_go_whenTheServerSaysNothingOfTheUser() async throws {
        try signedInWithNobodySaved()
        let store = aSourceOfTheAppleTVsOwn()
        store.profileRestrictionsChanged()
        XCTAssertTrue(store.hasSource(id: "profiles-test-m3u"), "premise: read while nobody was saved")

        reloaded()   // the user is saved now, and the server has said nothing yet

        XCTAssertFalse(store.hasSource(id: "profiles-test-m3u"), "the Apple TV's own source goes at once: nothing is known of the user")
    }

    /// The server that keeps a user from being known is also the usual reason to sign out.
    func test_signingOutWhileHeld_bringsTheAppleTVsOwnLiveTVSourcesBack() async throws {
        try signedIn("u1", limits: nil)
        let store = aSourceOfTheAppleTVsOwn()
        store.profileRestrictionsChanged()
        XCTAssertFalse(store.hasSource(id: "profiles-test-m3u"), "premise: nothing is known of the user")

        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        RemediaLinks.serversChanged(signedIn: false, links: DeepLinkHandler())

        XCTAssertTrue(store.hasSource(id: "profiles-test-m3u"), "nobody is held any more")
    }

    /// The limits are also read as a face is picked. Whoever is already watching is not entered
    /// again, so no reload of the servers follows: the hold is lifted by the reading itself.
    func test_limitsReadAsAFaceIsPicked_liftTheHold_withNoReloadOfTheServers() async throws {
        try signedIn("u1", limits: nil)
        let store = aSourceOfTheAppleTVsOwn()
        store.profileRestrictionsChanged()
        RemediaSeerr.holdToLimits()
        XCTAssertFalse(store.hasSource(id: "profiles-test-m3u"), "premise: nothing is known of the user")
        XCTAssertNotNil(RemediaSeerrLimits.shared.rule, "premise: and Seerr's titles are held")
        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (200, Self.userJSON("u1")) : nil }

        let outcome = await aGate().enter("u1")

        XCTAssertEqual(outcome, .entered)
        XCTAssertTrue(store.hasSource(id: "profiles-test-m3u"), "the server said the user has no limits")
        XCTAssertNil(RemediaSeerrLimits.shared.rule, "and Seerr's titles are held to nothing")
    }

    func test_sourcesReadWhileNothingWasKnownOfANewUser_areBack_whenTheServerSaysTheUserHasNoLimits() async throws {
        try signedInWithNobodySaved()
        let store = aSourceOfTheAppleTVsOwn()
        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (200, Self.userJSON("u1")) : nil }

        reloaded()                        // the user is saved, and the server is being asked
        store.profileRestrictionsChanged()   // the sources are read meanwhile
        XCTAssertFalse(store.hasSource(id: "profiles-test-m3u"), "premise: nothing is known of the user yet")

        await eventually("the source is back once the server has answered") { store.hasSource(id: "profiles-test-m3u") }
    }

    /// A test run with no stand-in server asks nobody, so nothing could ever lift the limits of
    /// a user nothing is known of. There a user is saved as one the server said has none:
    /// Tests that are not about profiles, every test of a page among them, sign in with no stand-in
    /// for the saved users.
    func test_aTestRunWithNoStandInServer_savesAUserAsOneWithNoLimits() throws {
        RemediaProfiles.transport = nil

        try signedIn("u1", limits: nil)

        XCTAssertFalse(RemediaProfiles.activeHasLimits)
        XCTAssertEqual(RemediaProfiles.all[0].limits, RemediaProfileLimits.none)
    }

    // MARK: - When the App Opens, and the PIN

    func test_theStartUser_cannotHaveAPIN_andARemovedOneIsAskAgain() async throws {
        try await twoUsers()
        XCTAssertNil(RemediaProfiles.startUserID, "the app asks who is watching unless told otherwise")

        RemediaProfiles.startUserID = "u2"
        XCTAssertEqual(RemediaProfiles.startUserID, "u2")

        RemediaProfilePIN.set("2468", for: "u2")
        XCTAssertNil(RemediaProfiles.startUserID, "a profile with a PIN cannot be the one the app opens as")
        RemediaProfilePIN.set(nil, for: "u2")
        XCTAssertNil(RemediaProfiles.startUserID, "and taking the PIN off does not bring that choice back")

        RemediaProfilePIN.set("2468", for: "u1")
        RemediaProfiles.startUserID = "u1"
        XCTAssertNil(RemediaProfiles.startUserID)

        RemediaProfiles.startUserID = "u2"
        server.answers { _ in (204, "") }
        await RemediaProfiles.remove("u2")
        XCTAssertNil(RemediaProfiles.startUserID, "a start user who is removed leaves the app asking")

        RemediaProfiles.startUserID = "nobody"
        XCTAssertNil(RemediaProfiles.startUserID)
    }

    func test_aUserAddedAfresh_hasNoPINLeftFromBefore() async throws {
        // The Keychain outlives the app's own data, so a PIN can be older than the list of users.
        RemediaProfilePIN.set("2468", for: "u2")
        try await twoUsers()
        XCTAssertFalse(RemediaProfilePIN.has("u2"))
    }

    func test_fiveWrongPINs_makeThePadWait() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        func check(_ pin: String, after seconds: TimeInterval) -> Bool {
            RemediaProfilePIN.check(pin, for: "u2", now: start.addingTimeInterval(seconds))
        }
        func wait(after seconds: TimeInterval) -> TimeInterval? {
            RemediaProfilePIN.wait(for: "u2", now: start.addingTimeInterval(seconds))
        }
        defer { RemediaProfilePIN.set(nil, for: "u2") }
        XCTAssertFalse(RemediaProfilePIN.has("u2"))
        XCTAssertFalse(check("0000", after: 0), "a user with no PIN has none to get right")

        for refused in ["123", "12345", "12a4", ""] { RemediaProfilePIN.set(refused, for: "u2") }
        XCTAssertFalse(RemediaProfilePIN.has("u2"), "a PIN is four digits")
        RemediaProfilePIN.set("2468", for: "u2")
        XCTAssertTrue(RemediaProfilePIN.has("u2"))
        XCTAssertTrue(check("2468", after: 0))

        for _ in 1...4 {
            XCTAssertFalse(check("0000", after: 1))
            XCTAssertNil(wait(after: 1))
        }
        XCTAssertFalse(check("0000", after: 1), "the fifth wrong one")
        XCTAssertEqual(wait(after: 1), 30)
        XCTAssertFalse(check("2468", after: 11), "the pad takes nothing while it waits")
        XCTAssertEqual(wait(after: 11), 20)
        XCTAssertNil(wait(after: 31))

        XCTAssertFalse(check("0000", after: 32), "and each further wrong one makes it wait again")
        XCTAssertEqual(wait(after: 32), 30)
        XCTAssertNil(RemediaProfilePIN.wait(for: "u1", now: start.addingTimeInterval(32)), "the wait is that profile's own")

        XCTAssertTrue(check("2468", after: 63))
        for _ in 1...4 { XCTAssertFalse(check("0000", after: 64)) }
        XCTAssertNil(wait(after: 64), "the right PIN starts the count again")

        RemediaProfilePIN.set(nil, for: "u2")
        XCTAssertFalse(RemediaProfilePIN.has("u2"))
        XCTAssertFalse(check("2468", after: 100))
    }

    /// The wait outlives the app: the count and the wait's end are kept in the Keychain, so a
    /// start of the app gives no new tries. And the PIN is kept as a salted hash, never as typed.
    func test_thePINsWait_outlivesTheApp_andThePINIsKeptHashed() {
        let start = Date(timeIntervalSince1970: 2_000_000)
        defer { RemediaProfilePIN.set(nil, for: "u2") }
        RemediaProfilePIN.set("2468", for: "u2")
        let kept = KeychainHelper.get("remedia.profile.pin.u2")
        XCTAssertNotNil(kept)
        XCTAssertFalse(kept?.contains("2468") ?? true, "the PIN is not kept as typed")

        for _ in 1...5 { XCTAssertFalse(RemediaProfilePIN.check("0000", for: "u2", now: start)) }
        XCTAssertEqual(RemediaProfilePIN.wait(for: "u2", now: start), 30)
        XCTAssertNotNil(KeychainHelper.get("remedia.profile.pin.u2.tries"), "the count is kept where a new start of the app reads it")
        XCTAssertEqual(RemediaProfilePIN.wait(for: "u2", now: start.addingTimeInterval(10)), 20, "a new start of the app still waits")
        XCTAssertFalse(RemediaProfilePIN.check("2468", for: "u2", now: start.addingTimeInterval(10)))
        XCTAssertTrue(RemediaProfilePIN.check("2468", for: "u2", now: start.addingTimeInterval(31)))

        // A PIN an earlier build kept as typed is still taken, once, and kept hashed from then on.
        KeychainHelper.set("1357", forKey: "remedia.profile.pin.u2")
        XCTAssertFalse(RemediaProfilePIN.check("0000", for: "u2", now: start.addingTimeInterval(40)))
        XCTAssertNotEqual(KeychainHelper.get("remedia.profile.pin.u2"), "1357", "read once, and written again hashed")
        XCTAssertTrue(RemediaProfilePIN.check("1357", for: "u2", now: start.addingTimeInterval(41)))
        XCTAssertFalse(RemediaProfilePIN.check("2468", for: "u2", now: start.addingTimeInterval(42)))
    }

    /// Every item the app keeps stays on this Apple TV: no backup or transfer carries it, and an
    /// item an earlier build kept is rewritten so.
    func test_keychainItems_areKeptOnThisDeviceOnly_andOlderOnesAreRewritten() {
        func accessible(_ account: String) -> String? {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: KeychainHelper.service,
                                        kSecAttrAccount as String: account, kSecReturnAttributes as String: true]
            var found: AnyObject?
            guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess else { return nil }
            return (found as? [String: Any])?[kSecAttrAccessible as String] as? String
        }
        let thisDevice = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        defer { KeychainHelper.delete("remedia.test.device"); KeychainHelper.delete("remedia.test.older") }
        KeychainHelper.set("a", forKey: "remedia.test.device")
        XCTAssertEqual(accessible("remedia.test.device"), thisDevice)

        KeychainHelper.add(Data("b".utf8), account: "remedia.test.older", in: KeychainHelper.service, thisDeviceOnly: false)
        XCTAssertEqual(accessible("remedia.test.older"), kSecAttrAccessibleAfterFirstUnlock as String, "premise: as an earlier build kept it")
        KeychainHelper.keepOnThisDevice(in: KeychainHelper.service)
        XCTAssertEqual(accessible("remedia.test.older"), thisDevice)
        XCTAssertEqual(KeychainHelper.get("remedia.test.older"), "b", "the rewrite keeps the item")
    }

    // MARK: - Who's Watching
    //
    // A Who's Watching screen comes up after the app is opened. It is optional: a default user
    // can be used with no question asked.

    /// A gate of a test's own, with a link handler of its own, that does not wait for Home.
    private func aGate(links: DeepLinkHandler? = nil) -> RemediaProfileGate {
        let gate = RemediaProfileGate(links: links ?? DeepLinkHandler())
        gate.hold = 0.05
        return gate
    }

    private var scene: UIWindowScene {
        get throws { try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first) }
    }

    /// A window of a test's own, shown, with `page` in it, once UIKit has told the page it appeared.
    @discardableResult
    private func window(showing page: UIViewController) async throws -> UIWindow {
        let window = UIWindow(windowScene: try scene)
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
        }
        await eventually("the page is on screen", within: 5) { window.layer.presentation() != nil && page.viewIfLoaded?.window != nil }
        try await Task.sleep(for: .milliseconds(100))
        return window
    }

    /// Who's Watching for `gate`, on screen.
    private func whosWatching(_ gate: RemediaProfileGate) async throws -> RemediaWhoIsWatchingViewController {
        let screen = RemediaWhoIsWatchingViewController(gate: gate)
        try await window(showing: screen)
        return screen
    }

    private func labels(in view: UIView) -> [String] {
        ((view as? UILabel)?.text.map { [$0] } ?? []) + view.subviews.flatMap(labels(in:))
    }

    private func buttons(in view: UIView) -> [UIButton] {
        ((view as? UIButton).map { [$0] } ?? []) + view.subviews.flatMap(buttons(in:))
    }

    private func field(in view: UIView) -> UITextField? {
        (view as? UITextField) ?? view.subviews.lazy.compactMap(field(in:)).first
    }

    /// The text field tvOS's digit entry keeps. It is what tvOS's keyboard types into, on the TV
    /// and on an iPhone alike.
    private func entry(of pad: RemediaPINPadViewController) async throws -> UITextField {
        // The field is there a moment after the screen is shown.
        await eventually("tvOS's digit entry keeps a text field", within: 5) { field(in: pad.view) != nil }
        return try XCTUnwrap(field(in: pad.view))
    }

    /// Types on the PIN screen as tvOS's keyboard does, wherever it is: text into the field. Four
    /// digits at a time, each four once the screen has taken the four before and cleared them.
    private func type(_ digits: String, on pad: RemediaPINPadViewController) async throws {
        let field = try await entry(of: pad)
        await eventually("the PIN screen takes the keyboard", within: 5) { field.isFirstResponder }
        var left = Substring(digits)
        while !left.isEmpty {
            left.prefix(4).forEach { field.insertText(String($0)) }
            if left.count >= 4 { await eventually("the screen takes the four digits", within: 5) { field.text?.isEmpty == true } }
            left = left.dropFirst(4)
        }
    }

    /// Presses the button of the app's card that reads `title`, as Select on it does.
    private func press(_ title: String, on card: UIViewController) throws {
        func pill(in view: UIView) -> PopupPillButton? {
            if let pill = view as? PopupPillButton { return labels(in: pill) == [title] ? pill : nil }
            return view.subviews.lazy.compactMap(pill(in:)).first
        }
        try XCTUnwrap(pill(in: card.view), "no button of the card reads \(title)").perform(NSSelectorFromString("pressed"))
    }

    func test_withTwoUsers_theAppAsksWhosWatching_andShowsNothingUntilSomeoneIsPicked() async throws {
        try await twoUsers()
        let links = DeepLinkHandler()
        let gate = aGate(links: links)

        gate.arm(testRun: false)

        XCTAssertEqual(gate.screen, .asking(canClose: false))
        XCTAssertFalse(links.isShellReady, "a Top Shelf card or a link waits for a user")
        RemediaLinks.serversChanged(signedIn: true, links: links, gate: gate)
        XCTAssertFalse(links.isShellReady, "and a reload of the servers behind the screen does not let it through")
        gate.close()
        XCTAssertEqual(gate.screen, .asking(canClose: false), "at a start the screen cannot be closed: somebody is picked")

        let outcome = await gate.picked("u1")

        XCTAssertEqual(outcome, .entered)
        XCTAssertEqual(gate.screen, .none)
        XCTAssertTrue(links.isShellReady)
    }

    func test_withOneUser_orAStartUser_theAppAsksNothing() async throws {
        try signedIn("u1")
        let alone = aGate()
        alone.arm(testRun: false)
        XCTAssertEqual(alone.screen, .none, "one user with no PIN: the app opens straight in")
        XCTAssertTrue(alone.open(), "and the sidebar's top row opens Who's Watching")
        XCTAssertEqual(alone.screen, .asking(canClose: true))
        alone.close()

        RemediaProfilePIN.set("2468", for: "u1")
        let locked = aGate()
        locked.arm(testRun: false)
        XCTAssertEqual(locked.screen, .asking(canClose: false), "one user with a PIN: Who's Watching asks for it at a start")
        RemediaProfilePIN.set(nil, for: "u1")

        try await twoUsers()
        RemediaProfiles.startUserID = "u1"
        let asStartUser = aGate()
        asStartUser.arm(testRun: false)
        XCTAssertEqual(asStartUser.screen, .none, "the start user watched last: the app is that user already")

        RemediaProfiles.startUserID = "u2"
        let links = DeepLinkHandler()
        let switching = aGate(links: links)
        switching.loaded = { false }
        switching.hold = 0.3
        switching.arm(testRun: false)
        XCTAssertEqual(switching.screen, .entering("u2"), "someone else watched last: the screen is up for the moment the switch takes")
        XCTAssertFalse(links.isShellReady)
        await eventually("the app is its start user") { switching.screen == .none }
        XCTAssertEqual(JellyfinSession.account?.userID, "u2")
        XCTAssertTrue(links.isShellReady)
    }

    /// A start user the server no longer lets in leaves the app asking, as whoever watched last.
    func test_aStartUserWhoCannotBeEntered_leavesTheAppAsking() async throws {
        try await twoUsers()
        RemediaProfiles.startUserID = "u2"
        server.answers { asked in asked.path.hasSuffix("Users/Me") && asked.token == "token-u2" ? (401, "") : nil }
        let gate = aGate()

        gate.arm(testRun: false)

        await eventually("the app asks who is watching") { gate.screen == .asking(canClose: false) }
        XCTAssertEqual(JellyfinSession.account?.userID, "u1")
    }

    func test_aTestRun_neverShowsWhosWatching() async throws {
        try await twoUsers()
        let gate = aGate()

        gate.arm()

        XCTAssertEqual(gate.screen, .none, "a run that left two users saved would cover every later test's pages")
        XCTAssertFalse(RemediaProfileGate.shared.isUp)
    }

    func test_whosWatching_staysUp_untilTheNewUsersHomeHasLoaded_threeSecondsAtMost() async throws {
        try await twoUsers()
        XCTAssertEqual(RemediaProfileGate().hold, 3)
        let gate = aGate()
        var isLoaded = false
        gate.loaded = { isLoaded }
        gate.hold = 10
        gate.arm(testRun: false)
        let screen = try await whosWatching(gate)

        let picking = Task { await gate.picked("u2") }
        await eventually("the user is entered") { JellyfinSession.account?.userID == "u2" }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(gate.screen, .entering("u2"), "the screen stays, with the face marked, while that user's Home loads")
        XCTAssertEqual(screen.faces.map(\.isMarked), [false, true])
        XCTAssertEqual(screen.faces.map(\.isDimmed), [true, false])
        isLoaded = true
        let outcome = await picking.value
        XCTAssertEqual(outcome, .entered)
        XCTAssertEqual(gate.screen, .none)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(screen.faces.map(\.isMarked), [false, true], "the screen fades away as it was, with that face marked")
        XCTAssertEqual(screen.faces.map(\.isDimmed), [true, false])

        // A Home that never loads does not hold the screen for good.
        let stuck = aGate()
        stuck.loaded = { false }
        stuck.hold = 0.3
        stuck.arm(testRun: false)
        let began = Date()
        _ = await stuck.picked("u1")
        XCTAssertEqual(stuck.screen, .none)
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(began), 0.3)
        XCTAssertLessThan(Date().timeIntervalSince(began), 3)
    }

    func test_aUserWhoCannotBeEntered_leavesTheScreenAsking() async throws {
        try await twoUsers()
        let links = DeepLinkHandler()
        let gate = aGate(links: links)
        gate.arm(testRun: false)

        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (403, "") : nil }
        let outcome = await gate.picked("u2")

        XCTAssertEqual(outcome, .refused)
        XCTAssertEqual(gate.screen, .asking(canClose: false), "somebody else can be picked")
        XCTAssertFalse(links.isShellReady)
        XCTAssertEqual(JellyfinSession.account?.userID, "u1")
    }

    func test_leavingTheAppForHalfAMinute_bringsWhosWatchingBack_andClosesWhatWasOpen() async throws {
        try await twoUsers()
        let links = DeepLinkHandler()
        links.isShellReady = true
        let gate = aGate(links: links)
        var closed = 0
        gate.closesWhatIsOpen = { closed += 1 }
        let left = Date(timeIntervalSince1970: 1_000_000)

        gate.returned(now: left)
        XCTAssertEqual(gate.screen, .none, "a return with no leaving is the app's first start")

        gate.left(now: left)
        gate.returned(now: left.addingTimeInterval(29))
        XCTAssertEqual(gate.screen, .none, "a short absence is let through")
        XCTAssertEqual(closed, 0)

        gate.left(now: left)
        gate.returned(now: left.addingTimeInterval(RemediaProfileGate.away))
        XCTAssertEqual(RemediaProfileGate.away, 30)
        XCTAssertEqual(gate.screen, .asking(canClose: false))
        XCTAssertEqual(closed, 1, "nothing plays or shows behind it")
        XCTAssertFalse(links.isShellReady)

        // Away again while it is up: it is up already.
        gate.left(now: left)
        gate.returned(now: left.addingTimeInterval(300))
        XCTAssertEqual(gate.screen, .asking(canClose: false))
        XCTAssertEqual(closed, 1)
    }

    /// Opened from the sidebar it can be closed. After half a minute away it is the app's lock.
    func test_whosWatching_openedFromTheSidebar_closesWithMenu_untilTheAppWasLeft() async throws {
        try await twoUsers()
        let links = DeepLinkHandler()
        links.isShellReady = true
        let gate = aGate(links: links)
        var closed = 0, home = 0
        gate.closesWhatIsOpen = { closed += 1 }
        gate.onEntered = { home += 1 }

        XCTAssertTrue(gate.open())
        XCTAssertEqual(gate.screen, .asking(canClose: true))
        XCTAssertFalse(links.isShellReady)
        gate.close()
        XCTAssertEqual(gate.screen, .none)
        XCTAssertTrue(links.isShellReady)
        XCTAssertEqual(closed, 0, "closed again, nothing has changed")
        XCTAssertEqual(home, 0)

        XCTAssertTrue(gate.open())
        let left = Date(timeIntervalSince1970: 1_000_000)
        gate.left(now: left)
        gate.returned(now: left.addingTimeInterval(31))
        XCTAssertEqual(gate.screen, .asking(canClose: false))
        gate.close()
        XCTAssertEqual(gate.screen, .asking(canClose: false))
    }

    func test_theApp_returnsToItsStartUser_afterHalfAMinuteAway() async throws {
        try await twoUsers()
        RemediaProfiles.startUserID = "u1"
        let gate = aGate()
        var closed = 0
        gate.closesWhatIsOpen = { closed += 1 }
        let left = Date(timeIntervalSince1970: 1_000_000)

        gate.left(now: left)
        gate.returned(now: left.addingTimeInterval(60))
        XCTAssertEqual(gate.screen, .none, "the start user is watching: there is nothing to do")
        XCTAssertEqual(closed, 0)

        _ = await gate.enter("u2")
        closed = 0
        gate.left(now: left)
        gate.returned(now: left.addingTimeInterval(60))
        XCTAssertEqual(gate.screen, .entering("u1"), "someone else was watching: the app goes back to its start user")
        XCTAssertGreaterThanOrEqual(closed, 1, "and what that someone had open is closed")
        await eventually("the app is its start user again") { gate.screen == .none }
        XCTAssertEqual(JellyfinSession.account?.userID, "u1")
    }

    /// The sidebar's screen was open when the app was left. The app still goes
    /// back to its start user: left as it was, Menu closed that screen onto the profile of
    /// whoever had been watching, PIN or not.
    func test_theApp_returnsToItsStartUser_thoughTheSidebarsScreenWasOpenWhenItWasLeft() async throws {
        try await twoUsers()
        RemediaProfiles.startUserID = "u1"
        let gate = aGate()
        _ = await gate.enter("u2")
        var closed = 0
        gate.closesWhatIsOpen = { closed += 1 }
        XCTAssertTrue(gate.open(), "premise: the sidebar's top row opened Who's Watching")
        let left = Date(timeIntervalSince1970: 1_000_000)

        gate.left(now: left)
        gate.returned(now: left.addingTimeInterval(60))

        XCTAssertEqual(gate.screen, .entering("u1"), "the app goes back to its start user")
        XCTAssertGreaterThanOrEqual(closed, 1, "and what was open under the screen is closed")
        await eventually("the app is its start user again") { gate.screen == .none }
        XCTAssertEqual(JellyfinSession.account?.userID, "u1")
    }

    /// Send Log carries the app's settings, as `DiagnosticsReport.settingsSnapshot` takes them:
    /// every short value whose key does not say "user", "name", "token" and the like. The user the
    /// app opens as and whoever is watching are kept by their Jellyfin id, so their keys have to say
    /// "user": a sent log names no user, by name or by id.
    func test_aSentLogsSettings_holdNoSavedUsersID() async throws {
        try await twoUsers()
        RemediaProfiles.startUserID = "u1"
        _ = await aGate().enter("u2")
        XCTAssertEqual(UserDefaults.standard.string(forKey: RemediaProfiles.startKey), "u1", "premise: the start user is kept by id")
        XCTAssertEqual(RemediaProfiles.scope, "u2", "premise: and so is whoever is watching")

        let settings = DiagnosticsReport.settingsSnapshot()

        let naming = settings.filter { ["u1", "u2"].contains($0.value as? String ?? "") }.keys.sorted()
        XCTAssertEqual(naming, [], "these settings of a sent log hold a saved user's id")
        XCTAssertFalse(settings.keys.contains { $0.contains("u1") || $0.contains("u2") }, "nor does a key of it")
    }

    /// The PIN is asked wherever a profile is picked, but not of whoever is watching already
    /// when the screen was opened from the sidebar.
    func test_aPIN_isAskedWhereverAProfileIsPicked_butNotAgainOfWhoeverIsWatching() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u1")
        RemediaProfilePIN.set("1357", for: "u2")
        let gate = aGate()

        gate.arm(testRun: false)
        XCTAssertTrue(gate.needsPIN("u1"), "at a start the app is locked, for whoever watched last too")
        XCTAssertTrue(gate.needsPIN("u2"))
        _ = await gate.picked("u1")

        XCTAssertTrue(gate.open())
        XCTAssertFalse(gate.needsPIN("u1"), "whoever is watching opened the screen: it is not asked again")
        XCTAssertTrue(gate.needsPIN("u2"))

        RemediaProfilePIN.set(nil, for: "u2")
        XCTAssertFalse(gate.needsPIN("u2"), "a profile with no PIN is asked for none")
    }

    func test_whosWatching_isARowOfFaces_withFocusOnWhoWatchedLast() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u2")
        _ = await RemediaProfileGate().enter("u2")   // the second user watched last
        let gate = aGate()
        gate.arm(testRun: false)

        let screen = try await whosWatching(gate)

        XCTAssertTrue(labels(in: screen.view).contains("Who\u{2019}s Watching?"), "\(labels(in: screen.view))")
        XCTAssertEqual(screen.faces.map(\.userID), ["u1", "u2"], "a face for each saved user, in the order they were added")
        XCTAssertEqual(screen.faces.map(\.isLocked), [false, true], "a profile with a PIN has a lock")
        XCTAssertEqual(screen.faces.map { self.labels(in: $0).last }, ["name-u1", "name-u2"], "each with its name under it")
        await eventually("focus starts on whoever watched last") { screen.faces.last?.isFocused == true }
        for face in screen.faces {
            XCTAssertTrue(screen.view.bounds.contains(face.convert(face.bounds, to: screen.view)), "\(face.userID) is on the screen")
        }
        XCTAssertEqual(screen.faces.first?.bounds.width, RemediaProfileFace.size)
        let centres = screen.faces.map { $0.convert(CGPoint(x: $0.bounds.midX, y: 0), to: screen.view).x }
        XCTAssertEqual((centres[0] + centres[1]) / 2, screen.view.bounds.midX, accuracy: 1, "the row is centred")
        XCTAssertEqual(centres[1] - centres[0], 346, accuracy: 1)
    }

    /// More users than fit in a row: the row scrolls, and each face is still its full size.
    func test_whosWatching_withMoreFacesThanFit_scrollsToTheOneInFocus() async throws {
        try await twoUsers()
        for user in ["u3", "u4", "u5", "u6", "u7"] {
            server.answers { asked in asked.path.hasSuffix("Users/AuthenticateByName") ? Self.signedInAnswer(user) : nil }
            try await RemediaProfiles.add(named: "name-\(user)", password: "pw")
        }
        server.answers { _ in nil }
        _ = await RemediaProfileGate().enter("u7")
        let gate = aGate()
        gate.arm(testRun: false)

        let screen = try await whosWatching(gate)

        XCTAssertEqual(screen.faces.count, 7)
        await eventually("focus starts on whoever watched last") { screen.faces.last?.isFocused == true }
        let last = try XCTUnwrap(screen.faces.last)
        await eventually("and the row has scrolled to it") {
            screen.view.bounds.contains(last.convert(last.bounds, to: screen.view))
        }
        XCTAssertEqual(last.bounds.width, RemediaProfileFace.size)
    }

    func test_aProfileWithAPIN_opensOnlyWithIt_andForgotPINTakesTheJellyfinPassword() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u2")
        let gate = aGate()
        gate.arm(testRun: false)
        let screen = try await whosWatching(gate)
        let locked = try XCTUnwrap(screen.faces.last)

        locked.sendActions(for: .primaryActionTriggered)
        await eventually("the pad is shown") { screen.presentedViewController is RemediaPINPadViewController }
        var pad = try XCTUnwrap(screen.presentedViewController as? RemediaPINPadViewController)
        XCTAssertEqual(JellyfinSession.account?.userID, "u1", "nobody is entered before the PIN")
        XCTAssertTrue(labels(in: pad.view).contains("name-u2"), "\(labels(in: pad.view))")
        // tvOS shows a keyboard's field name and nothing else, so the name says whose password is asked.
        let keyboard = RemediaPINPadViewController.passwordEntry(for: "name-u2") { _ in }
        XCTAssertEqual(Mirror(reflecting: keyboard).children.first { $0.label == "fieldName" }?.value as? String,
                       "Jellyfin Password for name-u2")

        let digits = try await entry(of: pad)
        try await type("13", on: pad)
        XCTAssertEqual(digits.text, "13")
        digits.deleteBackward()
        XCTAssertEqual(digits.text, "1")
        try await type("357", on: pad)
        await eventually("a wrong PIN clears the digits") { digits.text == "" }
        XCTAssertEqual(pad.message, "Wrong PIN. Try again", "and the line under the name says so")
        XCTAssertTrue(labels(in: pad.view).contains("Wrong PIN. Try again"), "\(labels(in: pad.view))")
        XCTAssertEqual(JellyfinSession.account?.userID, "u1", "and the user is as it was")
        XCTAssertEqual(gate.screen, .asking(canClose: false))

        try await type("2468", on: pad)
        await eventually("the right PIN enters the profile") { JellyfinSession.account?.userID == "u2" && gate.screen == .none }

        // Forgot PIN: the user's Jellyfin password, which the server checks.
        _ = await RemediaProfileGate().enter("u1")
        let again = aGate()
        again.arm(testRun: false)
        let second = try await whosWatching(again)
        try XCTUnwrap(second.faces.last).sendActions(for: .primaryActionTriggered)
        await eventually("the pad is shown") { second.presentedViewController is RemediaPINPadViewController }
        pad = try XCTUnwrap(second.presentedViewController as? RemediaPINPadViewController)
        // Forgot PIN, under the digits: the keyboard for the user's Jellyfin password. tvOS brings no
        // keyboard up for another field while its digit entry is on screen (measured, tvOS 27.2:
        // the field takes the keyboard, and none is shown). So the digit entry leaves the PIN
        // screen for as long as the password's keyboard is up.
        func forgotPIN() async throws -> UITextField {
            let forgot = try XCTUnwrap(buttons(in: pad.view).first { $0.configuration?.title == "Forgot PIN" }, "no Forgot PIN")
            await eventually("the PIN screen is up") { [pad] in second.presentedViewController === pad && !pad.isBeingPresented }
            forgot.sendActions(for: .primaryActionTriggered)
            await eventually("tvOS's keyboard is up, over the keyboard's page") { [pad] in
                (pad.presentedViewController as? TextEntryViewController)?.presentedViewController != nil
            }
            return try XCTUnwrap(field(in: try XCTUnwrap(pad.presentedViewController).view))
        }
        /// As tvOS closes its keyboard: the keyboard goes, and the field's editing ends. With
        /// `done`, after Done was pressed on it.
        func closeKeyboard(of field: UITextField, done: Bool) async throws {
            let page = try XCTUnwrap(pad.presentedViewController as? TextEntryViewController)
            await withCheckedContinuation { gone in page.dismiss(animated: false) { gone.resume() } }   // the keyboard, which the page presents
            if done { field.sendActions(for: .editingDidEndOnExit) }
            field.resignFirstResponder()
        }
        try await type("13", on: pad)   // two digits typed, then Forgot PIN after all
        var password = try await forgotPIN()
        XCTAssertEqual(again.screen, .asking(canClose: false), "the app still asks who is watching")
        XCTAssertEqual(JellyfinSession.account?.userID, "u1")
        XCTAssertTrue(second.presentedViewController === pad, "the PIN screen is where it was, under the keyboard")
        XCTAssertFalse(labels(in: pad.view).contains("Enter your PIN"), "without tvOS's digit entry: \(labels(in: pad.view))")
        XCTAssertTrue(buttons(in: pad.view).allSatisfy(\.isHidden), "and without Forgot PIN: the face alone is left")

        try await closeKeyboard(of: password, done: false)   // Menu on the keyboard
        await eventually("the digit entry is back") { [pad] in pad.presentedViewController == nil && self.labels(in: pad.view).contains("Enter your PIN") }
        XCTAssertTrue(RemediaProfilePIN.has("u2"), "and nothing has changed")
        XCTAssertEqual(buttons(in: pad.view).filter { !$0.isHidden }.map { $0.configuration?.title ?? "" }, ["Forgot PIN"], "Forgot PIN is back too")
        let digitsAgain = try await entry(of: pad)
        await eventually("and takes the digits again") { digitsAgain.isFirstResponder }
        XCTAssertEqual(digitsAgain.text, "", "from the first: the two typed before Forgot PIN are not the start of a PIN")

        // The server takes a moment to say what it makes of a password.
        let answer = server.transport
        RemediaProfiles.transport = { request in
            if request.url!.path.hasSuffix("Users/AuthenticateByName") { try await Task.sleep(for: .milliseconds(400)) }
            return try await answer(request)
        }
        server.answers { asked in asked.path.hasSuffix("Users/AuthenticateByName") ? (401, "") : nil }
        password = try await forgotPIN()
        password.text = "wrong"
        try await closeKeyboard(of: password, done: true)
        await eventually("the PIN screen says the server is asked") { [pad] in pad.message == "Checking\u{2026}" }
        await eventually("and then that the password was not taken") { [pad] in pad.message == "That password was not accepted." }
        XCTAssertTrue(labels(in: pad.view).contains("That password was not accepted."), "\(labels(in: pad.view))")
        XCTAssertTrue(RemediaProfilePIN.has("u2"), "a password the server does not take changes nothing")
        XCTAssertEqual(JellyfinSession.account?.userID, "u1")

        server.answers { asked in asked.path.hasSuffix("Users/AuthenticateByName") ? Self.signedInAnswer("u2", token: "token-u2-new") : nil }
        password = try await forgotPIN()
        password.text = "pw"
        try await closeKeyboard(of: password, done: true)
        await eventually("and the profile opens") { JellyfinSession.account?.userID == "u2" && again.screen == .none }
        XCTAssertFalse(RemediaProfilePIN.has("u2"), "the PIN is removed")
        XCTAssertEqual(keptToken("u2"), "token-u2-new", "the new token replaces the saved one, which the server has just ended")
        XCTAssertEqual(slotToken, "token-u2-new")
    }

    /// Whatever closes what is open while the password's keyboard is up (the app's own Who's
    /// Watching after half a minute away, a link) closes the PIN screen with it, for good: it
    /// is under the keyboard all along, and nothing brings it back.
    func test_whateverClosesWhatIsOpen_whileThePasswordsKeyboardIsUp_closesThePINScreenForGood() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u2")
        defer { RemediaProfilePIN.set(nil, for: "u2") }
        let under = UIViewController()
        try await window(showing: under)
        var told: [Bool] = []
        let pad = RemediaPINPadViewController(userID: "u2", purpose: .enter) { told.append($0) }
        under.present(pad, animated: false)
        await eventually("the PIN screen is up") { under.presentedViewController === pad && !pad.isBeingPresented }
        try XCTUnwrap(buttons(in: pad.view).first { $0.configuration?.title == "Forgot PIN" }).sendActions(for: .primaryActionTriggered)
        await eventually("tvOS's keyboard is up, over the keyboard's page") {
            (pad.presentedViewController as? TextEntryViewController)?.presentedViewController != nil
        }

        await withCheckedContinuation { gone in under.dismiss(animated: false) { gone.resume() } }
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertNil(under.presentedViewController, "nothing has come back")
        XCTAssertEqual(told, [false], "and the screen says it was left, once")
    }

    /// Forgot PIN takes no empty password: a Jellyfin user with none would otherwise lose the
    /// PIN's protection to anyone with the remote. And a password the server refuses counts as a
    /// wrong PIN toward the wait, during which Forgot PIN asks nothing.
    func test_forgotPIN_refusesAnEmptyPassword_andARefusedOneCountsTowardTheWait() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u2")
        defer { RemediaProfilePIN.set(nil, for: "u2") }
        server.answers { asked in asked.path.hasSuffix("Users/AuthenticateByName") ? Self.signedInAnswer("u2", token: "token-u2-new") : nil }
        let under = UIViewController()
        try await window(showing: under)
        var told: [Bool] = []
        let pad = RemediaPINPadViewController(userID: "u2", purpose: .enter) { told.append($0) }
        let now = Date(timeIntervalSince1970: 1_000_000)
        pad.now = { now }
        under.present(pad, animated: false)
        await eventually("the PIN screen is up") { under.presentedViewController === pad && !pad.isBeingPresented }
        func forgot(typing password: String) async throws {
            try XCTUnwrap(buttons(in: pad.view).first { $0.configuration?.title == "Forgot PIN" }).sendActions(for: .primaryActionTriggered)
            await eventually("tvOS's keyboard is up") { (pad.presentedViewController as? TextEntryViewController)?.presentedViewController != nil }
            let page = try XCTUnwrap(pad.presentedViewController as? TextEntryViewController)
            let box = try XCTUnwrap(field(in: page.view))
            box.text = password
            await withCheckedContinuation { gone in page.dismiss(animated: false) { gone.resume() } }
            box.sendActions(for: .editingDidEndOnExit)
            box.resignFirstResponder()
            await eventually("the keyboard's page is gone") { pad.presentedViewController == nil }
        }

        let before = server.asked("Users/AuthenticateByName").count   // the sign-ins that saved the two users
        try await forgot(typing: "")
        await eventually("an empty password is refused") { pad.message == "Enter the Jellyfin password." }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(server.asked("Users/AuthenticateByName").count, before, "the server is not asked")
        XCTAssertTrue(RemediaProfilePIN.has("u2"), "and the PIN stays")
        XCTAssertEqual(told, [])

        server.answers { asked in asked.path.hasSuffix("Users/AuthenticateByName") ? (401, "") : nil }
        for i in 1...RemediaProfilePIN.tries {
            try await forgot(typing: "wrong")
            await eventually("password \(i) is asked about and refused") {
                server.asked("Users/AuthenticateByName").count == before + i && !pad.checking
            }
        }
        XCTAssertEqual(server.asked("Users/AuthenticateByName").count, before + RemediaProfilePIN.tries)
        XCTAssertNotNil(RemediaProfilePIN.wait(for: "u2", now: now), "refused passwords count toward the wait")
        XCTAssertEqual(pad.message, "Try again in 30 seconds")

        // While the screen waits, Forgot PIN asks the server nothing.
        server.answers { asked in asked.path.hasSuffix("Users/AuthenticateByName") ? Self.signedInAnswer("u2", token: "token-u2-new") : nil }
        try XCTUnwrap(buttons(in: pad.view).first { $0.configuration?.title == "Forgot PIN" }).sendActions(for: .primaryActionTriggered)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(pad.presentedViewController, "no keyboard while it waits")
        XCTAssertEqual(server.asked("Users/AuthenticateByName").count, before + RemediaProfilePIN.tries)
        XCTAssertTrue(RemediaProfilePIN.has("u2"))
        XCTAssertEqual(pad.message, "Try again in 30 seconds")
    }

    /// A PIN can be typed from a user's phone. tvOS brings its
    /// keyboard up on an iPhone for a text field, and for its own digit entry, which keeps one. It
    /// has no way from a phone to a screen's own buttons, which is what the pad's keys were. So
    /// the PIN is typed on tvOS's digit entry, and the screen has no key of its own. A phone
    /// typing cannot be seen here: what is pinned is that the PIN goes in as text.
    func test_thePINScreen_isTVOSsOwnDigitEntry_whichAPhoneCanTypeInto() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u2")
        defer { RemediaProfilePIN.set(nil, for: "u2") }
        var entered: [Bool] = []
        let pad = RemediaPINPadViewController(userID: "u2", purpose: .enter) { entered.append($0) }
        try await window(showing: pad)

        XCTAssertTrue(pad.children.first is TVDigitEntryViewController, "tvOS's own digit entry")
        let field = try await entry(of: pad)
        await eventually("the screen takes the keyboard") { field.isFirstResponder }
        XCTAssertEqual(field.keyboardType, .numberPad, "digits")
        XCTAssertTrue(field.isSecureTextEntry, "which are not shown")
        XCTAssertEqual(buttons(in: pad.view).map { $0.configuration?.title ?? "" }, ["Forgot PIN"], "the screen has no key of its own")
        XCTAssertTrue(labels(in: pad.view).contains("name-u2"), "whose PIN it is: \(labels(in: pad.view))")
        XCTAssertTrue(labels(in: pad.view).contains("Enter your PIN"), "and what to type")

        "2468".forEach { field.insertText(String($0)) }   // as a keyboard hands them over
        await eventually("the PIN typed as text opens the profile") { entered == [true] }
    }

    /// tvOS's digit entry hands its four digits over again for every key pressed while it is
    /// full (measured in the simulator, tvOS 27.2). Four digits are judged once: keys pressed on
    /// a wrong PIN before it is cleared are not more wrong tries, and a fifth digit does not
    /// stand for typing a new PIN a second time.
    func test_thePINScreen_judgesFourDigitsOnce_howeverManyMoreAreTyped() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u2")
        defer {
            RemediaProfilePIN.set(nil, for: "u2")
            RemediaProfilePIN.set(nil, for: "u1")
        }
        let pad = RemediaPINPadViewController(userID: "u2", purpose: .enter) { _ in }
        pad.now = { Date(timeIntervalSince1970: 1_000_000) }
        try await window(showing: pad)
        let field = try await entry(of: pad)
        await eventually("the screen takes the keyboard") { field.isFirstResponder }

        "13579999".forEach { field.insertText(String($0)) }   // a wrong PIN, and four more keys before it is cleared
        await eventually("the wrong PIN is cleared") { field.text?.isEmpty == true }
        for _ in 1...3 { try await type("0000", on: pad) }
        XCTAssertEqual(pad.message, "Wrong PIN. Try again", "four wrong PINs so far: the first counted once")
        try await type("0000", on: pad)
        XCTAssertEqual(pad.message, "Try again in 30 seconds", "the fifth makes the screen wait")

        let setting = RemediaPINPadViewController(userID: "u1", purpose: .set) { _ in }
        try await window(showing: setting)
        let chosen = try await entry(of: setting)
        await eventually("the screen takes the keyboard") { chosen.isFirstResponder }
        "13579".forEach { chosen.insertText(String($0)) }
        await eventually("the PIN is asked for again") { setting.message == "Enter it again" }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(setting.message, "Enter it again")
        XCTAssertFalse(RemediaProfilePIN.has("u1"), "a fifth digit is not the PIN typed a second time")
    }

    /// A PIN can be typed from a user's phone. Whether a phone
    /// sends a PIN key by key or all at once cannot be seen here: a simulator has no phone. Four
    /// digits that arrive as one change are taken as four keys are: after a wrong PIN too, and
    /// both times when a PIN is set, though the second four are the same as the first.
    func test_aPINThatArrivesAllAtOnce_isTaken_afterAWrongOneToo_andBothTimesWhenOneIsSet() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u2")
        defer {
            RemediaProfilePIN.set(nil, for: "u2")
            RemediaProfilePIN.set(nil, for: "u1")
        }
        var entered: [Bool] = []
        let pad = RemediaPINPadViewController(userID: "u2", purpose: .enter) { entered.append($0) }
        try await window(showing: pad)
        let field = try await entry(of: pad)
        await eventually("the screen takes the keyboard") { field.isFirstResponder }

        field.insertText("1357")   // a wrong PIN, all at once
        await eventually("it is judged") { pad.message == "Wrong PIN. Try again" }
        await eventually("and cleared") { field.text?.isEmpty == true }
        field.insertText("2468")   // the right one, all at once
        await eventually("the profile opens") { entered == [true] }

        let setting = RemediaPINPadViewController(userID: "u1", purpose: .set) { _ in }
        try await window(showing: setting)
        let chosen = try await entry(of: setting)
        await eventually("the screen takes the keyboard") { chosen.isFirstResponder }
        chosen.insertText("1357")
        await eventually("the PIN is asked for again") { setting.message == "Enter it again" }
        await eventually("the entry is empty for it") { chosen.text?.isEmpty == true }
        chosen.insertText("1357")   // the same four digits, all at once
        await eventually("the PIN is set") { RemediaProfilePIN.has("u1") }
    }

    /// Judging four digits once leans on reading what tvOS's digit entry holds when it hands
    /// them over, which is how tvOS 27.2 builds it and no promise of its interface. An entry
    /// never seen to hold its digits then (another tvOS) must not leave the screen dead: each
    /// four it hands over are judged.
    func test_aDigitEntryNeverSeenToHoldItsDigits_stillTakesAPIN() async throws {
        try await twoUsers()
        defer { RemediaProfilePIN.set(nil, for: "u2") }
        var done: [Bool] = []
        let setting = RemediaPINPadViewController(userID: "u2", purpose: .set) { done.append($0) }
        try await window(showing: setting)
        let digits = try XCTUnwrap(setting.children.first as? TVDigitEntryViewController)
        let handOver = try XCTUnwrap(digits.entryCompletionHandler)

        handOver("1357")   // four digits handed over by an entry that is not seen to hold them
        XCTAssertEqual(setting.message, "Enter it again")
        handOver("1357")
        await eventually("the PIN is set") { done == [true] }
        XCTAssertTrue(RemediaProfilePIN.check("1357", for: "u2", now: Date()), "the second four were judged too")
    }

    func test_thePad_waitsAfterFiveWrongPINs_andSaysSo() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u2")
        defer { RemediaProfilePIN.set(nil, for: "u2") }
        var entered: [Bool] = []
        let pad = RemediaPINPadViewController(userID: "u2", purpose: .enter) { entered.append($0) }
        var now = Date(timeIntervalSince1970: 1_000_000)
        pad.now = { now }
        try await window(showing: pad)
        XCTAssertEqual(pad.message, "Enter your PIN")

        for _ in 1...5 { try await type("0000", on: pad) }
        XCTAssertEqual(pad.message, "Try again in 30 seconds")
        XCTAssertTrue(labels(in: pad.view).contains("Try again in 30 seconds"), "\(labels(in: pad.view))")
        try await type("2468", on: pad)
        XCTAssertEqual(entered, [], "the screen takes nothing while it waits: the digits are cleared, and not judged")
        XCTAssertEqual(pad.message, "Try again in 30 seconds")

        now = now.addingTimeInterval(31)
        try await type("2468", on: pad)
        XCTAssertEqual(entered, [true])
    }

    /// A PIN is typed twice when it is set, and a change asks for the current one first.
    func test_settingAPIN_asksForItTwice_andChangingOneAsksTheCurrentOneFirst() async throws {
        try await twoUsers()
        defer { RemediaProfilePIN.set(nil, for: "u2") }
        var done: [Bool] = []
        let setting = RemediaPINPadViewController(userID: "u2", purpose: .set) { done.append($0) }
        try await window(showing: setting)
        XCTAssertEqual(setting.message, "Choose a PIN")

        XCTAssertTrue(buttons(in: setting.view).isEmpty, "Forgot PIN is for opening a profile")
        try await type("1234", on: setting)
        XCTAssertEqual(setting.message, "Enter it again")
        XCTAssertFalse(RemediaProfilePIN.has("u2"))
        try await type("1243", on: setting)
        XCTAssertEqual(setting.message, "Those did not match. Choose a PIN")
        XCTAssertFalse(RemediaProfilePIN.has("u2"))
        try await type("12341234", on: setting)
        XCTAssertEqual(done, [true])
        XCTAssertTrue(RemediaProfilePIN.check("1234", for: "u2"))

        let changing = RemediaPINPadViewController(userID: "u2", purpose: .change) { done.append($0) }
        try await window(showing: changing)
        XCTAssertEqual(changing.message, "Enter the current PIN")
        try await type("0000", on: changing)
        XCTAssertEqual(changing.message, "Wrong PIN. Try again", "a wrong one goes no further, and the line says so")
        try await type("1234", on: changing)
        XCTAssertEqual(changing.message, "Choose a PIN")
        try await type("97539753", on: changing)
        XCTAssertEqual(done, [true, true])
        XCTAssertTrue(RemediaProfilePIN.check("9753", for: "u2"))
    }

    // MARK: - The sidebar's top row

    /// Focus on the profile row, at the top of the menu, has to be plain to see, with no other
    /// row highlighted at the same time.
    /// The profile row had no capsule, and the row of the page that is open kept its faint
    /// one, which then read as the row in focus. The profile row in focus is lit as any row in
    /// focus is, and while it is, no other row is lit. Pins the three lines marked "Remedia:" in
    /// `ShellSidebarViewController.swift` that name `RemediaProfileRow`.
    func test_theSidebarsProfileRow_inFocus_isLitAsAnyRowInFocusIs_andNoOtherRowIsLit() async throws {
        let sidebar = ShellSidebarViewController()
        // A request for focus is heard only from whatever holds focus: the sidebar is in a page that sends it on.
        let host = FocusSender()
        host.addChild(sidebar)
        sidebar.view.frame = host.view.bounds
        host.view.addSubview(sidebar.view)
        sidebar.didMove(toParent: host)
        let window = try await window(showing: host)
        // The rows, once the sidebar has made its own: with two users saved its top row switches profile.
        sidebar.setSections([
            ShellSidebarSection(title: nil, items: [ShellSidebarItem(tab: .account, title: "name-u1", icon: "person.crop.circle.fill",
                                                                     canSwitchProfile: true)]),
            ShellSidebarSection(title: nil, items: [ShellSidebarItem(tab: .search, title: "Search", icon: "magnifyingglass"),
                                                    ShellSidebarItem(tab: .home, title: "Home", icon: "house.fill")]),
        ])
        sidebar.setExpanded(true, animated: false)   // open, with Home the page that is open
        let list = try XCTUnwrap(sidebar.focusTarget as? UICollectionView)
        list.layoutIfNeeded()
        let (profile, search, home) = (IndexPath(item: 0, section: 0), IndexPath(item: 0, section: 1), IndexPath(item: 1, section: 1))
        func focus(_ row: IndexPath) async {
            await eventually("focus is on the row") {
                guard let cell = list.cellForItem(at: row) else { return false }
                if !cell.isFocused {
                    if !window.isKeyWindow { window.makeKey() }
                    host.sendFocus(to: cell)
                }
                return cell.isFocused
            }
        }
        /// The colour of a row's own capsule, which is its cell's first view.
        func capsule(of row: IndexPath) -> UIColor? { list.cellForItem(at: row)?.contentView.subviews.first?.backgroundColor }
        /// The profile row's capsule, where one is shown.
        func lit(in view: UIView) -> RemediaProfileRow.Capsule? {
            if let capsule = view as? RemediaProfileRow.Capsule { return capsule.isHidden ? nil : capsule }
            return view.subviews.lazy.compactMap(lit(in:)).first
        }
        func on(_ view: UIView) -> CGRect { view.convert(view.bounds, to: sidebar.view) }
        let (inFocus, open) = (UIColor.white.withAlphaComponent(0.91), UIColor.white.withAlphaComponent(0.1))

        await focus(search)
        XCTAssertEqual(capsule(of: search), inFocus, "premise: a row in focus has a white capsule")
        XCTAssertEqual(capsule(of: home), open, "premise: the row of the page that is open has a faint one")
        XCTAssertNil(lit(in: sidebar.view), "the profile row is not lit")

        await focus(profile)
        let cell = try XCTUnwrap(list.cellForItem(at: profile))
        let shown = try XCTUnwrap(lit(in: sidebar.view), "the profile row in focus has no capsule")
        XCTAssertEqual(shown.backgroundColor, inFocus, "a row's own white")
        let picture = try XCTUnwrap(cell.contentView.subviews.first { $0 is UIImageView }, "the row's picture")
        let row = try XCTUnwrap(list.cellForItem(at: search))
        XCTAssertEqual(on(shown).height, on(row).height - 6, accuracy: 0.5, "as tall as a row's capsule")
        XCTAssertEqual(on(shown).midY, on(picture).midY, accuracy: 0.5, "centred on the picture")
        XCTAssertEqual(on(shown).minX, on(row).minX, accuracy: 0.5, "and as wide as a row's")
        XCTAssertEqual(on(shown).maxX, on(row).maxX, accuracy: 0.5)
        XCTAssertFalse(shown.isDescendant(of: list), "it starts above the list's top, which would cut it")
        XCTAssertTrue(try XCTUnwrap(shown.superview).bounds.contains(shown.frame), "and it is whole inside the sidebar's card")
        let name = try XCTUnwrap(labels(of: cell).first { $0.text == "name-u1" })
        XCTAssertEqual(name.textColor, .black, "the name reads on it, as a row's does")
        XCTAssertEqual(capsule(of: home), .clear, "the row of the page that is open is not lit meanwhile")
        XCTAssertEqual(capsule(of: search), .clear)

        // The sidebar dresses a row that has lost focus a frame or two after the move (measured: 40 ms).
        await focus(search)
        await eventually("the profile row is put out when focus leaves it") { lit(in: sidebar.view) == nil }
        XCTAssertEqual(capsule(of: home), open, "and the open page's row is lit again")
        XCTAssertNotEqual(name.textColor, .black)
    }

    private func labels(of view: UIView) -> [UILabel] {
        ((view as? UILabel).map { [$0] } ?? []) + view.subviews.flatMap(labels(of:))
    }

    /// A page that sends focus where a test says.
    private final class FocusSender: UIViewController {
        private var target: UIView?
        override var preferredFocusEnvironments: [UIFocusEnvironment] { target.map { [$0] } ?? children }

        func sendFocus(to view: UIView) {
            target = view
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
            target = nil
        }
    }

    func test_aUserWithLimits_hasNoSettingsRow_unlessNoSavedUserIsWithoutLimits() async throws {
        let sections = [
            ShellSidebarSection(title: nil, items: [ShellSidebarItem(tab: .account, title: "name-u1", icon: "person.crop.circle"),
                                                    ShellSidebarItem(tab: .home, title: "Home", icon: "house")]),
            ShellSidebarSection(title: nil, items: [ShellSidebarItem(tab: .settings, title: "Settings", icon: "gearshape")]),
        ]
        func shown() -> [ShellSidebarSection] { RemediaProfileGate.sidebar(sections) }
        func tabs() -> [SidebarTab] { shown().flatMap(\.items).map(\.tab) }
        func topRow() -> ShellSidebarItem? { shown().first?.items.first }

        try signedIn("u1")
        XCTAssertEqual(tabs(), [.account, .home, .settings])
        XCTAssertEqual(topRow()?.canSwitchProfile, true, "one user: the top row opens Who's Watching too")

        try await twoUsers(policy: Self.kidPolicy)
        XCTAssertEqual(tabs(), [.account, .home, .settings], "a user without limits has Settings")
        XCTAssertEqual(topRow()?.canSwitchProfile, true, "with two users the top row opens Who's Watching")

        _ = await RemediaProfileGate().enter("u2")
        XCTAssertEqual(tabs(), [.account, .home], "a user with limits has no Settings")
        XCTAssertEqual(shown().count, 1, "and no empty group is left where the row was")

        // Nobody without limits is saved: somebody has to be able to add a user or sign out.
        server.answers { asked in
            asked.path.hasSuffix("Users/Me") ? (200, Self.userJSON(asked.token == "token-u1" ? "u1" : "u2", policy: Self.kidPolicy)) : nil
        }
        _ = await RemediaProfiles.ask("u1")
        XCTAssertEqual(tabs(), [.account, .home, .settings])
    }

    /// The screen is in a window of its own over the app's, and that window has the remote.
    func test_whosWatching_coversTheApp_andKeepsTheRemoteFromWhatIsBehind() async throws {
        try await twoUsers()
        let behind = UIViewController()
        let button = UIButton(type: .system)
        button.setTitle("Play", for: .normal)
        button.frame = CGRect(x: 200, y: 200, width: 300, height: 100)
        behind.view.addSubview(button)
        let app = try await window(showing: behind)
        let gate = aGate()
        addTeardownBlock { @MainActor in gate.uncover() }

        gate.cover(app)
        gate.arm(testRun: false)

        let over = try XCTUnwrap(gate.window, "the screen's own window")
        XCTAssertFalse(over.isHidden)
        XCTAssertTrue(over.rootViewController is RemediaWhoIsWatchingViewController)
        XCTAssertGreaterThan(over.windowLevel.rawValue, app.windowLevel.rawValue, "over the app")
        XCTAssertLessThan(over.windowLevel.rawValue, UIWindow.Level.alert.rawValue, "and under the launch film")
        XCTAssertEqual(over.frame, app.frame)
        XCTAssertTrue(over.isKeyWindow, "the remote is the screen's")
        XCTAssertTrue(over.accessibilityViewIsModal, "VoiceOver reads nothing of the app behind")
        await eventually("focus is on a face") {
            (UIFocusSystem.focusSystem(for: over)?.focusedItem as? RemediaProfileFace)?.window === over
        }

        // Whatever makes the app's window key again, the remote stays the screen's.
        app.makeKey()
        XCTAssertTrue(over.isKeyWindow)
        XCTAssertFalse(app.isKeyWindow)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(aFaceHasFocus(in: over), "and focus with it: \(whereFocusIs(app: app, over: over))")

        _ = await gate.picked("u1")
        XCTAssertTrue(app.isKeyWindow, "the app has the remote back once someone is picked")
        await eventually("and the screen's window is gone") { gate.window == nil }
        await eventually("focus is in the app again") {
            (UIFocusSystem.focusSystem(for: app)?.focusedItem as? UIView)?.window === app
        }
    }

    // MARK: - Focus as the screen takes the remote
    //
    // Who's Watching was seen up with no face in focus and focus left on the page under it, once
    // in eleven holds of Play/Pause (2026-11-20, tvOS 27.2). UIKit moves focus into a window that
    // has just become key only after its next commit. Meanwhile tvOS says, in two reports, that the
    // remote left the app's windows and that it is back in one. When the first is acted on while
    // focus is still on the page, UIKit drops focus, remembers the page's item, and at the second
    // gives focus back to it, making the page's window key to do so. So the screen moves focus
    // itself, at once (`RemediaProfileGate.stage`).

    /// A page of one button under the screen, on screen in a window of its own, the button in focus.
    private func pageInFocus() async throws -> (window: UIWindow, button: UIButton) {
        let page = UIViewController()
        let button = UIButton(type: .system)
        button.setTitle("Play", for: .normal)
        button.frame = CGRect(x: 200, y: 200, width: 300, height: 100)
        page.view.addSubview(button)
        let window = try await window(showing: page)
        await eventually("the page's button is in focus") { UIFocusSystem.focusSystem(for: window)?.focusedItem === button }
        return (window, button)
    }

    private func aFaceHasFocus(in over: UIWindow) -> Bool {
        (UIFocusSystem.focusSystem(for: over)?.focusedItem as? RemediaProfileFace)?.window === over
    }

    /// What holds focus and which window is key, for a failure's message.
    private func whereFocusIs(app: UIWindow, over: UIWindow) -> String {
        let item = UIFocusSystem.focusSystem(for: app)?.focusedItem as? UIView
        let place = item.map { $0.window === over ? "a face of the screen" : $0.window === app ? "the page under the screen" : "elsewhere" }
        return "focus is on \(place ?? "nothing"), and the screen's window is \(over.isKeyWindow ? "key" : "not key")"
    }

    /// What UIKit does when tvOS says where the remote is: away from the app's windows (UIKit drops
    /// focus and remembers the item that had it), or back in one (UIKit gives focus back to that
    /// item, and makes the item's window key to do so). No test has tvOS's reports, so this calls
    /// the step they lead to, by the name it has in UIKit (seen in the app's own calls, tvOS 27.2).
    private func tvOSSays(theRemoteIsAway away: Bool, in window: UIWindow) throws {
        let system = try XCTUnwrap(UIFocusSystem.focusSystem(for: window))
        let step = NSSelectorFromString("_setOverrideFocusDeferralBehavior:")
        // The step is handed an object, a number or nil: only while an object is what it takes.
        guard let method = class_getInstanceMethod(Swift.type(of: system), step), let taken = method_copyArgumentType(method, 2) else {
            throw XCTSkip("UIKit no longer has the step this test drives")
        }
        defer { free(taken) }
        try XCTSkipUnless(String(cString: taken) == "@", "UIKit's step no longer takes an object")
        system.perform(step, with: away ? NSNumber(value: 2) : nil)
    }

    func test_whosWatching_hasAFaceInFocus_fromTheMomentItTakesTheRemote() async throws {
        try await twoUsers()
        let app = try await pageInFocus().window
        let gate = aGate()
        addTeardownBlock { @MainActor in gate.uncover() }
        gate.cover(app)

        XCTAssertTrue(gate.open())

        // Nothing is waited for: not a turn of the main queue, not the screen's first commit.
        let over = try XCTUnwrap(gate.window)
        XCTAssertTrue(over.isKeyWindow, "the remote is the screen's")
        XCTAssertTrue(aFaceHasFocus(in: over), whereFocusIs(app: app, over: over))
    }

    /// The fault as it was seen: the screen comes up over a page, and then tvOS's two reports are
    /// acted on one after the other.
    func test_whosWatching_keepsFocusOnAFace_whenTVOSSaysTheRemoteLeftThePage_andReachedTheScreen() async throws {
        try await theRemoteIsSaidToLeaveAndComeBack(awayBeforeTheScreen: false)
    }

    /// The other order: the remote is away as the screen comes up, and is said to be back after.
    /// A return to the app after half a minute has that order with a quarter of a second between
    /// the two, in which UIKit's own update came first (walked twice). Here nothing is between.
    func test_whosWatching_takesFocus_whenTheRemoteIsAwayAsItComesUp_andComesBack() async throws {
        try await theRemoteIsSaidToLeaveAndComeBack(awayBeforeTheScreen: true)
    }

    private func theRemoteIsSaidToLeaveAndComeBack(awayBeforeTheScreen: Bool) async throws {
        try await twoUsers()
        let (app, button) = try await pageInFocus()
        // The premise, on the page alone: UIKit drops focus at the one step and gives it back at the other.
        try tvOSSays(theRemoteIsAway: true, in: app)
        try XCTSkipUnless(UIFocusSystem.focusSystem(for: app)?.focusedItem == nil, "UIKit no longer drops focus at this step")
        try tvOSSays(theRemoteIsAway: false, in: app)
        try XCTSkipUnless(UIFocusSystem.focusSystem(for: app)?.focusedItem === button, "UIKit no longer gives focus back at this step")
        let gate = aGate()
        addTeardownBlock { @MainActor in gate.uncover() }
        gate.cover(app)
        var tookKey: [String] = []
        let watching = NotificationCenter.default.addObserver(forName: UIWindow.didBecomeKeyNotification, object: nil, queue: nil) { note in
            let window = note.object as? UIWindow
            MainActor.assumeIsolated { tookKey.append(window === app ? "the page" : window === gate.window ? "the screen" : "another") }
        }
        addTeardownBlock { NotificationCenter.default.removeObserver(watching) }

        if awayBeforeTheScreen {
            try tvOSSays(theRemoteIsAway: true, in: app)
            XCTAssertTrue(gate.open())
        } else {
            XCTAssertTrue(gate.open())
            try tvOSSays(theRemoteIsAway: true, in: app)
        }
        try tvOSSays(theRemoteIsAway: false, in: app)

        let over = try XCTUnwrap(gate.window)
        XCTAssertTrue(over.isKeyWindow, "the remote is the screen's")
        XCTAssertTrue(aFaceHasFocus(in: over), whereFocusIs(app: app, over: over))
        XCTAssertEqual(tookKey, ["the screen"], "the page's window was never handed the remote back")
        // And nothing that comes after undoes it.
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(aFaceHasFocus(in: over), "300 ms on, \(whereFocusIs(app: app, over: over))")
    }

    // MARK: - A held Play/Pause
    //
    // Fast user switching: a held button on the remote brings up Who's Watching. A held Back is
    // tvOS's own (the Apple TV's Home Screen), so the button is Play/Pause.

    /// A Play/Pause press on its way to `responder`.
    private final class PlayPausePress: UIPress {
        private let reached: UIResponder?
        init(to responder: UIResponder?) { reached = responder }
        override var type: UIPress.PressType { .playPause }
        override var responder: UIResponder? { reached }
    }

    /// The hold `gate` put on `window`.
    private func hold(on window: UIWindow) throws -> RemediaProfileHold {
        try XCTUnwrap(window.gestureRecognizers?.compactMap { $0 as? RemediaProfileHold }.first, "the gate put no hold on the app's window")
    }

    func test_aHeldPlayPause_opensWhosWatching_asTheSidebarsTopRowDoes() async throws {
        try await twoUsers()
        let gate = aGate()
        let app = try await window(showing: UIViewController())
        gate.cover(app)
        addTeardownBlock { @MainActor in gate.uncover() }
        let hold = try hold(on: app)

        // The button has been down as long as a hold takes: UIKit tells whoever the recognizer
        // was given as its target.
        hold.state = .began
        await eventually("Who's Watching is up, told by UIKit itself") { gate.screen == .asking(canClose: true) }

        XCTAssertEqual(gate.screen, .asking(canClose: true), "Who's Watching is up, and Back closes it")

        // The button is let go under Who's Watching, and the screen is closed with Back.
        gate.close()
        hold.state = .cancelled
        hold.held()
        XCTAssertEqual(gate.screen, .none, "letting go of the button opens nothing again")
    }

    func test_theHold_isPlayPauses_asLongAsATilesMenuTakes_andHoldsNoPressBack() async throws {
        try await twoUsers()
        let gate = aGate()
        let app = try await window(showing: UIViewController())
        gate.cover(app)
        gate.cover(app)
        addTeardownBlock { @MainActor in gate.uncover() }

        XCTAssertEqual(app.gestureRecognizers?.filter { $0 is RemediaProfileHold }.count, 1, "one hold on the app's window, however often the gate is told of it")
        let hold = try hold(on: app)
        XCTAssertEqual(hold.allowedPressTypes, [NSNumber(value: UIPress.PressType.playPause.rawValue)], "Play/Pause, and no other button")
        // UIKit asks the rule through this alone: without it the hold takes a held press from a player or a keyboard.
        XCTAssertTrue(hold.delegate === hold, "UIKit asks the hold itself whether a press is listened to")
        XCTAssertEqual(hold.minimumPressDuration, TileLongPress.minimumPressDuration, "as long as a held Select takes to open a tile's menu")
        // Measured, tvOS 27.2: a press held back from the page and then taken by a recognizer of the
        // page's own (the Guide's Play/Pause) is dropped, and from then on tvOS sends the pages no
        // Play/Pause press the hold turns down: a film does not pause, a keyboard's keys do not change.
        XCTAssertFalse(hold.delaysTouchesBegan, "no press is held back from the page, ever")
        // A tile that waits for the button to be let go is told so when the hold begins, and plays nothing.
        XCTAssertTrue(hold.cancelsTouchesInView, "the page is told the press is over when the hold begins")
        // A recognizer that took touches would count a thumb at rest on the remote's touch surface as a hold.
        XCTAssertEqual(hold.allowedTouchTypes, [], "the button, and never the remote's touch surface (it takes: \(hold.allowedTouchTypes))")
    }

    /// A window's hold is its latest gate's: a gate that has gone leaves no hold behind that
    /// opens nothing.
    func test_aWindowsHold_isTheGatesThatCoveredItLast() async throws {
        try await twoUsers()
        let first = aGate(), second = aGate()
        let app = try await window(showing: UIViewController())
        first.cover(app)
        second.cover(app)
        addTeardownBlock { @MainActor in
            first.uncover()
            second.uncover()
        }
        XCTAssertEqual(app.gestureRecognizers?.filter { $0 is RemediaProfileHold }.count, 1, "premise: one hold on the window")

        try hold(on: app).state = .began
        await eventually("the gate that covered the window last is asked") { second.screen == .asking(canClose: true) }

        XCTAssertEqual(first.screen, .none, "and not the gate before it")
    }

    func test_aPlayPausePress_isListenedTo_onAPage_withOneUserOrMore() async throws {
        try signedIn("u1")
        let gate = aGate()
        let page = UIViewController()
        let app = try await window(showing: page)
        gate.cover(app)
        addTeardownBlock { @MainActor in gate.uncover() }
        let hold = try hold(on: app)
        let tile = UIView()
        page.view.addSubview(tile)

        XCTAssertTrue(hold.gestureRecognizer(hold, shouldReceive: PlayPausePress(to: tile)), "with one user a hold opens Who's Watching too")

        server.answers { asked in asked.path.hasSuffix("Users/AuthenticateByName") ? Self.signedInAnswer("u2") : nil }
        try await RemediaProfiles.add(named: "name-u2", password: "pw")

        XCTAssertTrue(hold.gestureRecognizer(hold, shouldReceive: PlayPausePress(to: tile)), "with two, a press on a page may be a hold")
        XCTAssertTrue(hold.gestureRecognizer(hold, shouldReceive: PlayPausePress(to: nil)), "also with nothing in focus")

        // The hold has to work from Search, whose page opens with focus on its keys. tvOS's
        // keyboards are in the app's window, each under an input view controller.
        let keyboard = UIInputViewController()
        page.addChild(keyboard)
        page.view.addSubview(keyboard.view)
        keyboard.didMove(toParent: page)
        XCTAssertTrue(hold.gestureRecognizer(hold, shouldReceive: PlayPausePress(to: keyboard.view)), "and on a keyboard's keys, as on any page")
    }

    func test_thePagesWherePlayPausePausesAndPlays_areTheAppsPlayers() {
        let players = RemediaProfileHold.players.map { String(describing: $0) }.sorted()
        XCTAssertEqual(players, ["LiveMultiviewViewController", "LiveTVAetherPlayerViewController", "MusicNowPlayingViewController",
                                 "PhotoViewerViewController", "PlayerContainerViewController"],
                       "a film or an episode, a Live TV channel, multiview, and Music's Now Playing and the photo viewer")
    }

    /// Found on a walk: Who's Watching asks for a PIN on tvOS's one keyboard, and a text entry or
    /// a PIN screen under it was left without its keys. So no hold is listened for on those two,
    /// where Play/Pause is the keyboard's own in any case.
    func test_aPlayPausePress_onATextEntryOrAPINScreen_isTheKeyboards_andNoHoldIsListenedFor() async throws {
        try await twoUsers()
        let gate = aGate()
        let app = try await window(showing: UIViewController())
        gate.cover(app)
        addTeardownBlock { @MainActor in gate.uncover() }
        let hold = try hold(on: app)
        XCTAssertTrue(hold.gestureRecognizer(hold, shouldReceive: PlayPausePress(to: UIViewController().view)),
                      "premise: with two users, a press on a plain page is listened to")

        // Neither is put on screen, where each would bring tvOS's keyboard up.
        let screens: [UIViewController] = [
            TextEntryViewController(title: "Name", initialText: "", onCommit: { _ in }),
            RemediaPINPadViewController(userID: "u2", purpose: .set) { _ in },
        ]
        for screen in screens {
            // tvOS's keyboard is a page of its own. Here it is a child of the screen, as the digit
            // entry is. A text entry presents its keyboard, and a press there is passed on to the
            // presenter: that link is in the film player's test, where a page is presented over it.
            let keys = UIViewController()
            screen.addChild(keys)
            screen.view.addSubview(keys.view)
            keys.didMove(toParent: screen)
            XCTAssertFalse(hold.gestureRecognizer(hold, shouldReceive: PlayPausePress(to: screen.view)), "\(Swift.type(of: screen)): no hold is listened for")
            XCTAssertFalse(hold.gestureRecognizer(hold, shouldReceive: PlayPausePress(to: keys.view)), "\(Swift.type(of: screen)): nor on its keys")
        }
    }

    // MARK: - Profile pictures

    /// The app with none of its pictures, until the test ends.
    private func noPictures() {
        RemediaProfilePictures.bundle = Bundle(for: RemediaProfilesTests.self)
        addTeardownBlock { @MainActor in RemediaProfilePictures.bundle = .main }
    }

    private func images(in view: UIView) -> [UIImage] {
        ((view as? UIImageView)?.image.map { [$0] } ?? []) + view.subviews.flatMap(images(in:))
    }

    /// The 32 pictures with a character, which took the place of the earlier ones that had one.
    /// They stand first, in their list's order.
    private static let approved = [
        "0001-space-alien", "0002-cinema-fox", "0003-friendly-robot", "0004-red-panda", "0005-violet-dragon", "0006-blue-whale",
        "0007-space-cat", "0008-rainbow-unicorn", "0009-cinema-chihuahua", "0010-explorer-axolotl", "0011-mellow-capybara",
        "0012-popcorn-ghost", "0013-vintage-television", "0014-antique-diving-helmet", "0015-glowing-jellyfish", "0016-wizard-owl",
        "0017-moonlit-wolf", "0018-aviator-penguin", "0019-raccoon-adventurer", "0020-octopus-pirate", "0021-otter-adventurer",
        "0022-happy-mini-planet", "0023-pirate-macaw", "0024-snow-leopard", "0025-adventure-hedgehog", "0026-sea-turtle-explorer",
        "0027-golden-retriever-headphones", "0028-constellation-cloak-owl", "0029-forest-fox-archer", "0030-fire-phoenix",
        "0031-rabbit-archer", "0032-mushroom-guardian",
    ]
    /// The earlier pictures with no character (a koi fish, a tree and the like), which were kept,
    /// under the names they have. A saved choice holds one of the
    /// first nine, which shipped in builds 16 to 19, so none is ever renamed. The tenth has not shipped.
    private static let kept = [
        "11-ringed-planet", "12-campfire", "13-retro-arcade", "14-neon-gamepad", "16-rocket-launch", "20-enchanted-treehouse",
        "21-koi-fish", "24-cherry-blossom", "25-sunset-beach", "28-desert-mesa",
    ]
    /// Fifteen with nobody in them, a scene or a thing each, where the 32 are characters. They are
    /// drawn by `Scripts/profile-pictures.py` and stand last. None has shipped.
    private static let drawn = [
        "33-lantern-sea", "34-radio-telescope", "35-misty-pines", "36-mountain-lake", "37-northern-lights", "38-volcano",
        "39-city-lights", "40-crescent-moon", "41-lighthouse", "42-golden-sunburst", "43-film-reel", "44-hot-air-balloon",
        "45-evening-sail", "46-spiral-galaxy", "47-snowy-cabin",
    ]
    /// The pictures of builds 16 to 19 that had a character, which the 32 took the place of. A profile
    /// that chose one keeps the choice, and shows its Jellyfin picture or its initial.
    private static let gone = [
        "01-cosmic-astronaut", "02-red-panda-pilot", "03-happy-robot", "04-fire-dragon", "05-starlight-fox", "06-sea-otter",
        "07-cool-sasquatch", "08-headphone-cat", "09-dream-unicorn", "10-movie-popcorn", "15-pirate-parrot", "17-space-puppy",
        "18-adventure-hedgehog", "19-snowy-owl", "22-glowing-jellyfish", "23-moonlight-wolf",
    ]

    /// The selector's rows, top to bottom, each from left to right.
    private func rows(of selector: RemediaProfilePictureViewController) -> [[RemediaProfilePictureChoice]] {
        Dictionary(grouping: selector.choices) { $0.frame.midY.rounded() }.sorted { $0.key < $1.key }
            .map { $0.value.sorted { $0.frame.minX < $1.frame.minX } }
    }

    /// Where a view of the selector stands on the screen.
    private func onScreen(_ view: UIView, in selector: RemediaProfilePictureViewController) -> CGRect {
        view.convert(view.bounds, to: selector.view)
    }

    /// Waits until the selector's place in use has focus. The app's own window takes key back from a
    /// test's now and then, and focus with it: the test's window takes key again and asks once more.
    private func focused(_ place: RemediaProfilePictureChoice, in selector: RemediaProfilePictureViewController, _ what: String) async {
        await eventually(what) {
            if !place.isFocused, let window = selector.view.window, !window.isKeyWindow {
                window.makeKey()
                selector.setNeedsFocusUpdate()
                selector.updateFocusIfNeeded()
            }
            return place.isFocused
        }
    }

    func test_everyPictureInTheApp_isInTheSelector_inFileOrder_andNoneMeansNoSelector() async throws {
        try await twoUsers()
        let all = RemediaProfilePictures.all
        XCTAssertEqual(all.map(\.name), Self.approved + Self.kept + Self.drawn,
                       "the 32 with a character, then the earlier pictures with no character, then the fifteen drawn by script, each in its own order")
        XCTAssertEqual(all.map(\.name), all.map(\.name).sorted(), "which is the order of their files' names")
        XCTAssertEqual(all.first?.spoken, "Space Alien", "VoiceOver says the name the picture has in its list")
        XCTAssertEqual(all[Self.approved.count - 1].spoken, "Mushroom Guardian")
        XCTAssertEqual(all[Self.approved.count].spoken, "Ringed Planet")
        XCTAssertEqual(all[Self.approved.count + Self.kept.count - 1].spoken, "Desert Mesa")
        XCTAssertEqual(all[Self.approved.count + Self.kept.count].spoken, "Lantern Sea")
        XCTAssertEqual(all.last?.spoken, "Snowy Cabin")
        XCTAssertEqual(Set(all.map(\.spoken)).count, all.count, "no name is said twice: each picture is in the list once")
        for picture in all { XCTAssertNotNil(UIImage(contentsOfFile: picture.url.path), picture.name) }
        XCTAssertEqual(RemediaProfilePictures.picture(named: "21-koi-fish"), all[Self.approved.count + 6], "a choice saved by an older build is still a picture")
        XCTAssertEqual(RemediaProfilePictures.picture(named: "21-koi-fish")?.url.lastPathComponent, "RemediaProfile-21-koi-fish.png")
        // A picture with a character that an older build offered is no picture any more. A profile that
        // chose it shows its Jellyfin picture or its initial (test_aPictureThatIsGone_fallsBackToTheJellyfinPicture).
        for name in Self.gone { XCTAssertNil(RemediaProfilePictures.picture(named: name), name) }
        XCTAssertNil(RemediaProfilePictures.picture(named: nil))

        let selector = RemediaProfilePictureViewController(userID: "u2") {}
        try await window(showing: selector)
        XCTAssertEqual(selector.choices.count, all.count + 1)
        XCTAssertNil(selector.choices.first?.picture, "the first place is the user's own face")
        XCTAssertEqual(selector.choices.dropFirst().map(\.picture), all.map(Optional.some), "then every picture, in order")
        XCTAssertEqual(selector.choices.prefix(3).map(\.accessibilityLabel), ["No Picture", "Space Alien", "Cinema Fox"])
        XCTAssertTrue(labels(in: selector.view).contains("Choose a Picture"), "\(labels(in: selector.view))")
        XCTAssertTrue(labels(in: selector.view).contains("name-u2"), "under whose name it is chosen")
        XCTAssertEqual(RemediaProfilePictureViewController.across, 9)
        let places = all.count + 1
        XCTAssertEqual(rows(of: selector).map(\.count), Array(repeating: 9, count: places / 9) + (places % 9 == 0 ? [] : [places % 9]), "nine across")

        // With no picture in the app there is nothing to choose.
        noPictures()
        XCTAssertTrue(RemediaProfilePictures.all.isEmpty)
        let gate = aGate()
        gate.arm(testRun: false)
        let screen = try await whosWatching(gate)
        XCTAssertNil(screen.pencil(of: try XCTUnwrap(screen.faces.first)), "and no face has a pencil")
    }

    func test_theSelector_holdsThreeRowsOfPlaces_andScrollsToTheRest_underATitleThatStays() async throws {
        try await twoUsers()
        let selector = RemediaProfilePictureViewController(userID: "u2") {}
        try await window(showing: selector)
        let rows = rows(of: selector)
        let grid = selector.grid
        XCTAssertTrue(selector.choices.allSatisfy { $0.isDescendant(of: grid) }, "the places are in the grid, which scrolls")
        let shown = try XCTUnwrap(grid.superview, "what the grid shows through")
        XCTAssertEqual(onScreen(grid, in: selector), shown.frame, "all of it")
        let words = selector.view.subviews.compactMap { $0 as? UILabel }
        XCTAssertEqual(words.compactMap(\.text), ["Choose a Picture", "name-u2"], "the title and the name are the page's own, and stay")
        let soft = ((shown.layer.mask as? CAGradientLayer)?.endPoint.y ?? 0) * shown.bounds.height
        XCTAssertTrue(words.allSatisfy { $0.frame.maxY <= shown.frame.minY + soft }, "over the grid's rows: only its soft edge reaches up under the name")

        // As it opens: three rows whole, where the one screen of 25 had them, and the top of the fourth.
        let screen = selector.view.bounds
        XCTAssertEqual(rows.prefix(3).map { onScreen($0[0], in: selector).midY }, [385, 605, 825])
        XCTAssertTrue(rows.prefix(3).joined().allSatisfy { screen.contains(onScreen($0, in: selector)) })
        let fourth = onScreen(rows[3][0], in: selector)
        XCTAssertTrue(fourth.minY < screen.maxY && fourth.maxY > screen.maxY, "the fourth row shows its top, which says there is more: \(fourth)")
        XCTAssertGreaterThan(onScreen(rows[4][0], in: selector).minY, screen.maxY)
        XCTAssertEqual(grid.contentOffset.y, -grid.adjustedContentInset.top, "at its top")

        // The room between the grid's insets is three rows, so its range ends with the last three rows
        // where the first three stand. tvOS scrolls it as focus moves.
        XCTAssertEqual(grid.bounds.height - grid.adjustedContentInset.top - grid.adjustedContentInset.bottom,
                       rows[2][0].frame.maxY - rows[0][0].frame.minY)
        XCTAssertTrue(grid.isScrollEnabled)

        // At its end the last three rows stand where the first three did. The row over them shows its foot
        // through the soft edge, which is the hint and has a test of its own. The rows over that one are out
        // of sight under the name: above where the grid shows, which shows nothing outside itself.
        grid.contentOffset.y = grid.contentSize.height + grid.adjustedContentInset.bottom - grid.bounds.height
        XCTAssertEqual(rows.suffix(3).map { onScreen($0[0], in: selector).midY }, [385, 605, 825])
        XCTAssertTrue(rows.dropLast(4).joined().allSatisfy { onScreen($0, in: selector).maxY <= shown.frame.minY })
        XCTAssertEqual(shown.layer.mask?.frame, shown.bounds)
    }

    func test_theSelector_opensOnThePictureInUse_inFocus_whicheverRowItIsIn() async throws {
        try await twoUsers()
        // The last place of the last row. It is on screen before the selector is: tvOS gives a place
        // that starts out of sight focus where it is, and scrolls nothing (seen with the opening
        // offset taken out).
        RemediaProfiles.setPicture(try XCTUnwrap(RemediaProfilePictures.all.last).name, for: "u2")
        var selector = RemediaProfilePictureViewController(userID: "u2") {}
        selector.loadViewIfNeeded()
        var inUse = try XCTUnwrap(selector.choices.last)
        XCTAssertTrue(inUse.isInUse)
        XCTAssertEqual(onScreen(inUse, in: selector).midY, 825, "its row is the last of the three on screen, as the selector opens")
        try await window(showing: selector)
        await focused(inUse, in: selector, "and it is in focus")
        await atRest(selector)
        XCTAssertEqual(onScreen(inUse, in: selector).midY, 825, "where it stays")

        // A row in between: the grid is no further down than that row takes, so the row is the third.
        let fourthRow = try XCTUnwrap(rows(of: selector)[3].first?.picture)
        RemediaProfiles.setPicture(fourthRow.name, for: "u2")
        selector = RemediaProfilePictureViewController(userID: "u2") {}
        selector.loadViewIfNeeded()
        inUse = try XCTUnwrap(selector.choices.first(where: \.isInUse))
        XCTAssertEqual(inUse.picture, fourthRow)
        XCTAssertEqual(onScreen(inUse, in: selector).midY, 825, "the fourth row, as the selector opens")
        try await window(showing: selector)
        await focused(inUse, in: selector, "and it is in focus")
        await atRest(selector)
        XCTAssertEqual(onScreen(inUse, in: selector).midY, 825, "where the fourth row stays")

        // A picture of the first three rows: the grid is at its top.
        RemediaProfiles.setPicture("0008-rainbow-unicorn", for: "u2")
        selector = RemediaProfilePictureViewController(userID: "u2") {}
        try await window(showing: selector)
        XCTAssertEqual(selector.grid.contentOffset.y, -selector.grid.adjustedContentInset.top)
        XCTAssertEqual(selector.choices.first(where: \.isInUse)?.picture?.name, "0008-rainbow-unicorn")
    }

    func test_downFromOverTheEmptyEndOfTheLastRow_isHandedToItsLastPlace() async throws {
        try await twoUsers()
        let selector = RemediaProfilePictureViewController(userID: "u2") {}
        try await window(showing: selector)
        let rows = rows(of: selector)
        let last = try XCTUnwrap(rows.last?.last)
        let over = rows[rows.count - 2]
        XCTAssertLessThan(rows[rows.count - 1].count, over.count, "the last row is short of places. Were it full there would be no guide, and nothing for this test to hold")

        // tvOS moves focus straight down or not at all, and past its last place the last row has none:
        // Down from over there did nothing. A focus guide stands where the row's missing places would be.
        let guides = selector.grid.layoutGuides.compactMap { $0 as? UIFocusGuide }
        let guide = try XCTUnwrap(guides.first, "a guide at the last row's empty end")
        XCTAssertEqual(guides.count, 1)
        selector.grid.layoutIfNeeded()
        for above in over.dropFirst(rows[rows.count - 1].count) {
            let missing = above.frame.offsetBy(dx: 0, dy: last.frame.minY - above.frame.minY)
            XCTAssertTrue(guide.layoutFrame.contains(missing), "under each place over it: \(guide.layoutFrame) holds \(missing)")
        }
        XCTAssertFalse(guide.layoutFrame.intersects(last.frame), "and beside the row's places, not over one")
        XCTAssertTrue(guide.preferredFocusEnvironments.count == 1 && guide.preferredFocusEnvironments.first === last, "it hands focus to the row's last place")
        XCTAssertTrue(guide.isEnabled)
    }

    /// Once tvOS has stopped gliding the selector's grid.
    private func atRest(_ selector: RemediaProfilePictureViewController) async {
        var last = CGFloat.nan, tries = 0
        while last != selector.grid.contentOffset.y || selector.grid.isDecelerating, tries < 40 {
            last = selector.grid.contentOffset.y
            tries += 1
            try? await Task.sleep(for: .milliseconds(120))
        }
    }

    func test_asFocusMoves_theGridRestsOnWholeRows_movedNoFurtherThanBringsTheRowOnScreen() async throws {
        try await twoUsers()
        let selector = RemediaProfilePictureViewController(userID: "u2") {}
        try await window(showing: selector)
        let rows = rows(of: selector)
        guard rows.count > 3 else { return XCTFail("the walk below wants more rows than the three on screen, and the selector has \(rows.count)") }
        await focused(selector.choices[0], in: selector, "focus is on the first place")

        // Each row focus moves to, and where that row then stands: down the grid, back up it, and across it.
        // A row on screen stays where it is. tvOS by itself stops with the place in focus well inside the
        // grid's edges, which leaves a row cut under the name.
        // The walk is made for however many rows there are, since pictures are added: with five rows it
        // is the one this test named row by row before.
        let last = rows.count - 1
        var top = 0  // the row that stands first on screen
        for row in Array(0...last) + Array((0..<last).reversed()) + [last, 0, last - 1, 1, last, 2] {
            top = min(max(top, row - 2), row)
            let y = [385, 605, 825][row - top]
            let place = rows[row][row % rows[row].count]
            // The selector's own preferred place is the one in use, so marking a place moves focus
            // to it, with tvOS's own scrolling. The remote's own moves are walked.
            selector.choices.forEach { $0.isInUse = $0 === place }
            selector.setNeedsFocusUpdate()
            selector.updateFocusIfNeeded()
            await focused(place, in: selector, "focus is on the place in row \(row)")
            await atRest(selector)
            XCTAssertEqual(onScreen(place, in: selector).midY, CGFloat(y), "row \(row)")
        }
    }

    /// The ring of a place in focus on the screen, and how far its glow is blurred.
    private func ring(of choice: RemediaProfilePictureChoice, in selector: RemediaProfilePictureViewController) throws -> (frame: CGRect, glow: CGFloat) {
        func views(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views(in:)) }
        let ring = try XCTUnwrap(views(in: choice).first { $0.layer.borderWidth > 0 }, "a place's ring")
        XCTAssertEqual(ring.alpha, 1, "shown")
        return (onScreen(ring, in: selector), ring.layer.shadowRadius)
    }

    func test_thePlaceInFocus_inTheGridsTopRow_andInItsLast_isNotCut_norItsGlowByALine() async throws {
        try await twoUsers()
        // As it opens for a user with no picture, focus is on the first place, in the top row.
        var selector = RemediaProfilePictureViewController(userID: "u2") {}
        try await window(showing: selector)
        let first = try XCTUnwrap(selector.choices.first)
        await focused(first, in: selector, "the first place is in focus")
        var seen = try ring(of: first, in: selector)
        XCTAssertGreaterThan(seen.frame.height, RemediaProfilePictureChoice.size * RemediaProfileFace.grown, "\(seen.frame)")

        // The grid shows through an upper edge that is soft. The row that has scrolled away shows its foot
        // through it and nothing more. The ring is under it. And the glow, which reaches further than the gap
        // between two rows, fades out across it: cut at a line it showed that line, faintly, over the place in
        // focus.
        let shown = try XCTUnwrap(selector.grid.superview)
        let edge = try XCTUnwrap(shown.layer.mask as? CAGradientLayer, "the grid's soft upper edge")
        XCTAssertEqual(edge.frame, shown.bounds)
        XCTAssertEqual((edge.colors as? [CGColor])?.map(\.alpha), [0, 1], "from nothing shown to all of it")
        XCTAssertNil(edge.locations, "evenly")
        XCTAssertEqual([edge.startPoint.x, edge.endPoint.x, edge.startPoint.y], [0.5, 0.5, 0], "downwards from its top")
        let soft = edge.endPoint.y * shown.bounds.height
        XCTAssertGreaterThanOrEqual(soft, 8, "over enough points that no line shows")
        XCTAssertLessThanOrEqual(shown.frame.minY + soft, seen.frame.minY, "the ring itself is under the soft edge: \(seen.frame)")
        XCTAssertEqual(shown.frame.minY + soft, first.convert(first.bounds, to: selector.view).minY - (selector.choices[9].frame.minY - first.frame.maxY),
                       "and the edge ends where the row above the top one ends, once the grid has scrolled: that row shows through the edge alone")
        XCTAssertFalse(selector.grid.clipsToBounds, "the grid itself cuts nothing")

        // The last row at the grid's end: the ring and its glow are inside what a TV shows.
        RemediaProfiles.setPicture(try XCTUnwrap(RemediaProfilePictures.all.last).name, for: "u2")
        selector = RemediaProfilePictureViewController(userID: "u2") {}
        try await window(showing: selector)
        let last = try XCTUnwrap(selector.choices.last)
        await focused(last, in: selector, "the last place is in focus")
        seen = try ring(of: last, in: selector)
        XCTAssertLessThanOrEqual(seen.frame.maxY + 2 * seen.glow, selector.view.bounds.maxY - selector.view.safeAreaInsets.bottom, "\(seen)")
    }

    func test_scrolledDown_theFootOfTheRowAbove_showsThroughTheSoftEdge_andAtTheTopNothingDoes() async throws {
        try await twoUsers()
        // A hint of the row above shows when the picture list is scrolled down.
        // The selector opens on its last row here, so rows stand over the three on screen.
        RemediaProfiles.setPicture(try XCTUnwrap(RemediaProfilePictures.all.last).name, for: "u2")
        let scrolled = RemediaProfilePictureViewController(userID: "u2") {}
        try await window(showing: scrolled)
        let rows = rows(of: scrolled)
        guard rows.count > 4 else { return XCTFail("this test wants a row above the three on screen and a row over that one, and the selector has \(rows.count) rows") }
        let shown = try XCTUnwrap(scrolled.grid.superview)
        let soft = try XCTUnwrap(shown.layer.mask as? CAGradientLayer, "the grid's soft upper edge").endPoint.y * shown.bounds.height
        XCTAssertEqual(soft, 25, accuracy: 0.01, "this much of the row above shows as the hint")

        // The row over the top one on screen ends where the soft edge ends. So its foot shows through the
        // edge, fading out upwards, and none of it at full strength: it says there are rows above.
        let above = rows[rows.count - 4]
        for place in above {
            XCTAssertEqual(onScreen(place, in: scrolled).maxY, shown.frame.minY + soft, accuracy: 0.01, "the foot of the row above stands in the soft edge")
        }
        XCTAssertTrue(rows.dropLast(4).joined().allSatisfy { onScreen($0, in: scrolled).maxY <= shown.frame.minY }, "the rows over it are out of sight, whole")
        XCTAssertTrue(rows.suffix(3).joined().allSatisfy { onScreen($0, in: scrolled).minY > shown.frame.minY + soft }, "the rows on screen stand clear of it")

        // The name stands over the hint on the screen. A label draws its one line in the middle of its
        // height: in a picture of the walk the foot of a "p" stands at 227.5 points, and the line's own
        // foot is 230.3. (`textRect(forBounds:)` says otherwise: it puts the line at the label's top,
        // 13 points higher, and a check by it let the name stand 14 points lower.) Where the line ends
        // the edge shows a third of what is under it at most, a fifth today: the foot of the place
        // under the name, in the middle column, meets the name's descenders only where it has all but
        // faded out.
        let name = try XCTUnwrap(scrolled.view.subviews.compactMap { $0 as? UILabel }.last { $0.text == "name-u2" })
        let line = name.frame.midY + name.font.lineHeight / 2
        XCTAssertLessThanOrEqual((line - shown.frame.minY) / soft, 1.0 / 3, "the name's line ends at \(line), the edge begins at \(shown.frame.minY)")

        // At its top there is no row above, and no place stands in the soft edge.
        RemediaProfiles.setPicture(nil, for: "u2")
        let atTop = RemediaProfilePictureViewController(userID: "u2") {}
        try await window(showing: atTop)
        let edge = try XCTUnwrap(atTop.grid.superview).frame.minY + soft
        XCTAssertTrue(atTop.choices.allSatisfy { onScreen($0, in: atTop).minY > edge }, "every place is under the edge")
    }

    /// The tick of a place: the white disc at its foot that holds the check mark.
    private func tick(of choice: RemediaProfilePictureChoice) throws -> UIView {
        func views(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views(in:)) }
        let mark = try XCTUnwrap(views(in: choice).first { ($0 as? UIImageView)?.image?.isSymbolImage == true }, "a place's check mark")
        return try XCTUnwrap(mark.superview)
    }

    func test_theTickOfThePictureInUse_goesAsItsPlacesFootComesToTheSoftEdge_soTheHintShowsNoHalfTick() async throws {
        try await twoUsers()
        // With nothing chosen the user's own face has the tick: the first place, in the first row. So
        // this is what everybody who has chosen no picture sees, three presses of Down into the list.
        let selector = RemediaProfilePictureViewController(userID: "u2") {}
        try await window(showing: selector)
        let rows = rows(of: selector)
        let inUse = try XCTUnwrap(selector.choices.first)
        let tick = try tick(of: inUse)
        let shown = try XCTUnwrap(selector.grid.superview)
        let soft = try XCTUnwrap(shown.layer.mask as? CAGradientLayer).endPoint.y * shown.bounds.height
        XCTAssertTrue(inUse.isInUse && !tick.isHidden)
        XCTAssertEqual(tick.alpha, 1, "on screen the tick is whole")

        // One row down, the first row is the row above, and its foot is the hint. The tick stands at its
        // place's foot: half of it showed through the soft edge, a white half disc under the name.
        let row = rows[1][0].frame.minY - rows[0][0].frame.minY
        selector.grid.contentOffset.y += row
        let half = onScreen(tick, in: selector)
        XCTAssertTrue(half.minY < shown.frame.minY && half.maxY > shown.frame.minY, "the tick stands across where the edge begins: \(half)")
        XCTAssertEqual(tick.alpha, 0, "so it has gone")
        XCTAssertFalse(tick.isHidden, "the place is still the one in use")

        // It goes with its place: none of it once the place's foot is where the edge ends, all of it while
        // that foot is the gap between two rows under there, and in between some of it.
        let gap = row - inUse.frame.height
        selector.grid.contentOffset.y -= gap / 2
        XCTAssertTrue(tick.alpha > 0 && tick.alpha < 1, "half way: \(tick.alpha)")
        selector.grid.contentOffset.y -= gap / 2
        XCTAssertEqual(tick.alpha, 1, "a gap under the edge")
        XCTAssertGreaterThanOrEqual(onScreen(tick, in: selector).minY, shown.frame.minY + soft, "where the tick is whole under the edge")
        selector.grid.contentOffset.y = -selector.grid.adjustedContentInset.top
        XCTAssertEqual(tick.alpha, 1, "and back at the top")

        // Any row's tick, not the first row's alone: the second row's is gone two rows down.
        let second = try self.tick(of: rows[1][0])
        selector.choices.forEach { $0.isInUse = $0 === rows[1][0] }
        selector.grid.contentOffset.y += 2 * row
        XCTAssertEqual(second.alpha, 0)
        selector.grid.contentOffset.y -= row
        XCTAssertEqual(second.alpha, 1, "and whole on screen")

        // A picture further down opens the selector scrolled: its own tick is whole.
        RemediaProfiles.setPicture(try XCTUnwrap(RemediaProfilePictures.all.last).name, for: "u2")
        let scrolled = RemediaProfilePictureViewController(userID: "u2") {}
        try await window(showing: scrolled)
        XCTAssertEqual(try self.tick(of: try XCTUnwrap(scrolled.choices.last)).alpha, 1)
    }

    func test_aChosenPicture_isTheUsersFace_keptOnThisAppleTVAtOnce_andNotCarriedByICloud() async throws {
        try await twoUsers()
        let picture = try XCTUnwrap(RemediaProfilePictures.picture(named: "21-koi-fish"))
        let asked = server.asked.count
        var told = 0
        let selector = RemediaProfilePictureViewController(userID: "u2") { told += 1 }
        try await window(showing: selector)
        XCTAssertEqual(selector.choices.map(\.isInUse), [true] + Array(repeating: false, count: RemediaProfilePictures.all.count),
                       "with nothing chosen the user's own face has the tick")

        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == picture }))

        let saved = try XCTUnwrap(RemediaProfiles.all.last)
        XCTAssertEqual(saved.picture, "21-koi-fish", "the saved user holds the picture's name")
        XCTAssertEqual(RemediaProfilePictures.face(of: saved), .chosen(picture))
        XCTAssertFalse(server.asked.dropFirst(asked).contains { $0.path.hasSuffix("UserImage") }, "it is kept here before the server is sent anything")
        XCTAssertFalse(SyncCatalog.isSynced(RemediaProfiles.key), "and iCloud does not carry it")
        await eventually("the selector says it is done, once") { told == 1 }

        // The face on Who's Watching is the picture.
        let gate = aGate()
        gate.arm(testRun: false)
        let screen = try await whosWatching(gate)
        let face = try XCTUnwrap(screen.faces.last)
        XCTAssertEqual(face.shown, .chosen(picture))
        let size = try XCTUnwrap(UIImage(contentsOfFile: picture.url.path)).size
        XCTAssertTrue(images(in: face).contains { $0.size == size }, "and it is drawn")
        XCTAssertEqual(screen.faces.first?.shown, .initial("N"), "a user with no picture keeps its initial")

        // The selector shows which one is in use, and two users may have the same.
        let again = RemediaProfilePictureViewController(userID: "u2") {}
        try await window(showing: again)
        XCTAssertEqual(again.choices.filter(\.isInUse).map(\.picture), [picture])
        RemediaProfiles.setPicture("21-koi-fish", for: "u1")
        XCTAssertEqual(RemediaProfiles.all.map(\.picture), ["21-koi-fish", "21-koi-fish"])
    }

    func test_aPictureThatIsGone_fallsBackToTheJellyfinPicture() async throws {
        try signedIn("u1")
        server.answers { asked in asked.path.hasSuffix("Users/AuthenticateByName") ? Self.signedInAnswer("u2", picture: "tag9") : nil }
        try await RemediaProfiles.add(named: "name-u2", password: "pw")
        RemediaProfiles.setPicture("99-no-longer-in-the-app", for: "u2")

        let saved = try XCTUnwrap(RemediaProfiles.all.last)
        guard case .jellyfin(let url) = RemediaProfilePictures.face(of: saved) else {
            return XCTFail("\(RemediaProfilePictures.face(of: saved))")
        }
        XCTAssertEqual(url.path, "/Users/u2/Images/Primary")
        XCTAssertTrue(url.query?.contains("tag=tag9") == true, "\(url)")
        XCTAssertEqual(saved.picture, "99-no-longer-in-the-app", "the choice is kept, for a build that has the picture again")

        // And with no picture on the server either, the initial.
        RemediaProfiles.setPicture("99-no-longer-in-the-app", for: "u1")
        XCTAssertEqual(RemediaProfilePictures.face(of: try XCTUnwrap(RemediaProfiles.all.first)), .initial("N"))
    }

    /// Sixteen pictures that shipped are out of the app (the 32 took their place), so this is a case
    /// real profiles meet: the selector opens on the profile's own face, which is the face it shows.
    func test_aProfileWhosePictureIsGone_opensTheSelectorOnItsOwnFace_atTheListsTop() async throws {
        try await twoUsers()
        RemediaProfiles.setPicture(try XCTUnwrap(Self.gone.first), for: "u2")
        let selector = RemediaProfilePictureViewController(userID: "u2") {}
        try await window(showing: selector)
        XCTAssertEqual(selector.choices.map(\.isInUse), [true] + Array(repeating: false, count: RemediaProfilePictures.all.count),
                       "the first place is marked, and no picture")
        XCTAssertEqual(selector.grid.contentOffset.y, -selector.grid.adjustedContentInset.top, "and the list is at its top")
        await focused(try XCTUnwrap(selector.choices.first), in: selector, "focus is on the first place")
    }

    func test_aPencilUnderEachFace_changesItsPicture_andAProfileWithAPINAsksItFirst() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u2")
        let gate = aGate()
        gate.arm(testRun: false)
        let screen = try await whosWatching(gate)

        // A pencil stands under each face, centred on it, and the face takes no hold.
        for face in screen.faces {
            let pencil = try XCTUnwrap(screen.pencil(of: face), "every face has a pencil")
            let under = pencil.convert(pencil.bounds, to: screen.view), above = face.convert(face.bounds, to: screen.view)
            XCTAssertGreaterThan(under.minY, above.maxY - 1, "under its face")
            XCTAssertEqual(under.midX, above.midX, accuracy: 1, "centred on it")
            XCTAssertGreaterThan(under.width, 0)
            XCTAssertTrue(pencil.canBecomeFocused)
            XCTAssertEqual(pencil.accessibilityLabel, String(localized: "Change Picture"))
            XCTAssertFalse(face.gestureRecognizers?.contains { $0 is UILongPressGestureRecognizer } ?? false, "no hold on the face")
        }

        screen.pencil(of: try XCTUnwrap(screen.faces.first))?.sendActions(for: .primaryActionTriggered)
        await eventually("the selector opens") { screen.presentedViewController is RemediaProfilePictureViewController }
        var selector = try XCTUnwrap(screen.presentedViewController as? RemediaProfilePictureViewController)
        selector.choose(selector.choices[3])
        await eventually("and closes on a choice") { screen.presentedViewController == nil }
        await eventually("back on Who's Watching, with the new face") { screen.faces.first?.shown == .chosen(RemediaProfilePictures.all[2]) }

        // A profile with a PIN: its PIN first.
        screen.pencil(of: try XCTUnwrap(screen.faces.last))?.sendActions(for: .primaryActionTriggered)
        await eventually("the pad first") { screen.presentedViewController is RemediaPINPadViewController }
        let pad = try XCTUnwrap(screen.presentedViewController as? RemediaPINPadViewController)
        try await type("2468", on: pad)
        // The PIN screen has left before the selector is shown. In one whole run on a loaded Mac that
        // took over two seconds; alone it passed fifty times of fifty.
        await eventually("then the selector", within: 5) { screen.presentedViewController is RemediaProfilePictureViewController }
        selector = try XCTUnwrap(screen.presentedViewController as? RemediaProfilePictureViewController)
        selector.choose(selector.choices[1])
        await eventually("which closes on a choice") { screen.presentedViewController == nil }
        XCTAssertEqual(RemediaProfiles.all.last?.picture, "0001-space-alien", "the selector's first picture")
        XCTAssertEqual(JellyfinSession.account?.userID, "u1", "changing a picture enters nobody")
        XCTAssertEqual(gate.screen, .asking(canClose: false), "and the screen still asks")
    }

    func test_addingAUser_offersThePictures_andTheFirstPlaceGivesTheJellyfinPictureBack() async throws {
        try await twoUsers()
        RemediaProfiles.setPicture("21-koi-fish", for: "u2")
        var told = 0
        let selector = RemediaProfilePictureViewController(userID: "u2") { told += 1 }
        try await window(showing: selector)
        XCTAssertEqual(selector.choices.filter(\.isInUse).map(\.picture?.name), ["21-koi-fish"])

        selector.choose(try XCTUnwrap(selector.choices.first))
        XCTAssertNil(RemediaProfiles.all.last?.picture, "the first place gives the choice back")
        XCTAssertEqual(RemediaProfilePictures.face(of: try XCTUnwrap(RemediaProfiles.all.last)), .initial("N"))
        await eventually("whoever opened it is told") { told == 1 }
        selector.choose(selector.choices[5])
        XCTAssertNil(RemediaProfiles.all.last?.picture, "a selector that is done takes no second choice")
        XCTAssertEqual(told, 1)

        // Menu closes it and changes nothing, and whoever opened it is still told.
        let host = UIViewController()
        try await window(showing: host)
        var closed = 0
        let presented = RemediaProfilePictureViewController(userID: "u2") { closed += 1 }
        host.present(presented, animated: false)
        await eventually("it is shown") { presented.view.window != nil }
        host.dismiss(animated: false)
        await eventually("told once it has gone") { closed == 1 }
        XCTAssertNil(RemediaProfiles.all.last?.picture)
    }

    func test_theSidebarsTopRow_andThePad_showThePictureOfTheirUser() async throws {
        try await twoUsers()
        let picture = RemediaProfilePictures.all[6]
        let top = [ShellSidebarSection(title: nil, items: [
            ShellSidebarItem(tab: .account, title: "name-u1", icon: "person.crop.circle.fill"),
            ShellSidebarItem(tab: .home, title: "Home", icon: "house.fill"),
        ])]
        let initial = try XCTUnwrap(RemediaProfileGate.sidebar(top).first?.items.first?.avatarURL, "with no picture the row has the user's initial, drawn")
        addTeardownBlock { try? FileManager.default.removeItem(at: initial) }
        XCTAssertTrue(initial.isFileURL)
        XCTAssertEqual(initial, RemediaProfilePictures.watching)

        RemediaProfiles.setPicture(picture.name, for: "u1")
        XCTAssertEqual(RemediaProfileGate.sidebar(top).first?.items.first?.avatarURL, picture.url, "the top row is whoever is watching")
        XCTAssertNil(RemediaProfileGate.sidebar(top).first?.items.last?.avatarURL)

        let pad = RemediaPINPadViewController(userID: "u1", purpose: .set) { _ in }
        try await window(showing: pad)
        let size = try XCTUnwrap(UIImage(contentsOfFile: picture.url.path)).size
        XCTAssertTrue(images(in: pad.view).contains { $0.size == size }, "the pad shows whose PIN it is by the same picture")
    }

    /// The colour of a picture at a place in it, from its upper left (0, 0) to its lower right (1, 1).
    private func colour(of image: UIImage, at place: CGPoint) throws -> [CGFloat] {
        let whole = try XCTUnwrap(image.cgImage)
        let one = try XCTUnwrap(whole.cropping(to: CGRect(x: Int(place.x * CGFloat(whole.width)), y: Int(place.y * CGFloat(whole.height)), width: 1, height: 1)))
        var pixel = [UInt8](repeating: 0, count: 4)
        try pixel.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return pixel.map { CGFloat($0) / 255 }
    }

    /// Who's Watching draws a user with no picture as a view: the initial on two colours made from
    /// the name. The sidebar draws a picture from a file or a server, so that drawing is kept as a file.
    func test_aUserWithNoPicture_hasItsInitialOnItsColours_keptAsAFile_forTheSidebar() async throws {
        try await twoUsers()
        let asked = server.asked.count
        // A drawing an earlier run left is taken away first, so this one is made here. tvOS may
        // empty the app's caches the same way, and the drawing is then made again.
        let left = try XCTUnwrap(RemediaProfilePictures.watching, "the drawing of whoever is watching")
        try FileManager.default.removeItem(at: left)
        let file = try XCTUnwrap(RemediaProfilePictures.watching, "made again when it is not there")
        XCTAssertEqual(file, left)
        let drawn = try XCTUnwrap(UIImage(contentsOfFile: file.path), "a picture")
        let pixels = try XCTUnwrap(drawn.cgImage)
        XCTAssertEqual(pixels.width, pixels.height)
        XCTAssertGreaterThanOrEqual(pixels.width, 200, "enough for the sidebar's 50 points on a 4K screen")

        // Its colours are the two Who's Watching makes from the name, from its upper left to its lower right.
        let colours = RemediaProfileDisc.colours(for: "name-u1").map { colour -> [CGFloat] in
            var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
            colour.getRed(&red, green: &green, blue: &blue, alpha: nil)
            return [red, green, blue]
        }
        for along in [0.25, 0.75] as [CGFloat] {
            let seen = try colour(of: drawn, at: CGPoint(x: along, y: along))
            XCTAssertEqual(seen[3], 1, "drawn there")
            for part in 0 ..< 3 {
                XCTAssertEqual(seen[part], colours[0][part] + (colours[1][part] - colours[0][part]) * along, accuracy: 0.06, "\(along) of the way: \(seen)")
            }
        }
        // And the initial is on them, in white, in the middle.
        let middle = stride(from: 0.4, through: 0.6, by: 0.01).flatMap { x in stride(from: 0.4, through: 0.6, by: 0.01).map { CGPoint(x: x, y: $0) } }
        XCTAssertTrue(try middle.contains { try colour(of: drawn, at: $0).allSatisfy { $0 > 0.97 } }, "the letter N")

        // The file's name says what it shows, the initial and the colours' hue, and names no user.
        XCTAssertFalse(file.lastPathComponent.localizedCaseInsensitiveContains("name"), file.lastPathComponent)
        XCTAssertFalse(file.lastPathComponent.contains("u1"), file.lastPathComponent)
        // The sidebar asks at every pass, so a file that is there is not drawn again: a file
        // written anew is another file to the file system, under the same name.
        func written() throws -> Int { try XCTUnwrap(FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? Int) }
        let first = try written()
        XCTAssertEqual(RemediaProfilePictures.watching, file, "the same file each time")
        XCTAssertEqual(try written(), first, "and not drawn again while it is there")
        XCTAssertEqual(server.asked.count, asked, "and the server is asked nothing for it")

        // Another user has a drawing of its own.
        try await RemediaProfiles.enter("u2")
        let other = try XCTUnwrap(RemediaProfilePictures.watching)
        XCTAssertNotEqual(other, file)

        // A picture that is chosen is the user's face, and with nobody watching there is none.
        let picture = RemediaProfilePictures.all[6]
        RemediaProfiles.setPicture(picture.name, for: "u2")
        XCTAssertEqual(RemediaProfilePictures.watching, picture.url)
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        XCTAssertNil(RemediaProfilePictures.watching)
    }

    // MARK: - The closed sidebar

    /// The sidebar's rows as the app hands them over: the top row is whoever is watching, and Home is open.
    private func sidebarRows(named name: String) -> [ShellSidebarSection] {
        RemediaProfileGate.sidebar([
            ShellSidebarSection(title: nil, items: [ShellSidebarItem(tab: .account, title: name, icon: "person.crop.circle.fill")]),
            ShellSidebarSection(title: nil, items: [ShellSidebarItem(tab: .search, title: "Search", icon: "magnifyingglass"),
                                                    ShellSidebarItem(tab: .home, title: "Home", icon: "house.fill")]),
        ])
    }

    /// The closed side menu always shows the picture of the profile that is signed in, so
    /// somebody new can tell whether to switch to their own profile without opening the
    /// side menu. The closed sidebar showed the open page's glyph and name, and nothing
    /// of the profile. Pins the line marked "Remedia:" in `ShellSidebarViewController.configurePill`.
    func test_theClosedSidebar_showsThePictureOfWhoeverIsWatching_whereThePagesGlyphStood() async throws {
        try await twoUsers()
        let picture = RemediaProfilePictures.all[6]
        RemediaProfiles.setPicture(picture.name, for: "u1")
        let sidebar = ShellSidebarViewController()
        try await window(showing: sidebar)
        sidebar.setSections(sidebarRows(named: "name-u1"))
        sidebar.setExpanded(false, animated: false)
        sidebar.view.layoutIfNeeded()

        let list = try XCTUnwrap(sidebar.focusTarget as? UICollectionView)
        func views(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views(in:)) }
        /// Closed, the sidebar is one capsule: a disc, then the open page's name. It is no part of the list of rows.
        func closed() throws -> UIStackView {
            try XCTUnwrap(views(in: sidebar.view).compactMap { $0 as? UIStackView }
                .first { !$0.isDescendant(of: list) && $0.arrangedSubviews.contains { $0 is UILabel } }, "the closed sidebar's disc and name")
        }
        /// What the closed sidebar draws that is no glyph.
        func pictures() throws -> [UIImageView] {
            views(in: try closed()).compactMap { $0 as? UIImageView }.filter { $0.image.map { !$0.isSymbolImage } == true }
        }
        func names() throws -> [String?] { try closed().arrangedSubviews.compactMap { $0 as? UILabel }.map(\.text) }
        let chosen = try XCTUnwrap(UIImage(contentsOfFile: picture.url.path))
        XCTAssertEqual(try pictures().map { $0.image?.size }, [chosen.size], "the picture of whoever is watching")
        XCTAssertEqual(try names(), ["Home"], "beside the open page's name, as before")
        let disc = try XCTUnwrap(try closed().arrangedSubviews.first)
        let face = try XCTUnwrap(try pictures().first)
        XCTAssertEqual(face.convert(face.bounds, to: disc), disc.bounds, "it fills the disc the page's glyph stood in")
        // The glyph is still there, under the face: a disc draws its later views over its earlier ones.
        let glyph = try XCTUnwrap(views(in: disc).first { ($0 as? UIImageView)?.image?.isSymbolImage == true }, "the page's glyph")
        XCTAssertLessThan(try XCTUnwrap(disc.subviews.firstIndex { glyph.isDescendant(of: $0) }),
                          try XCTUnwrap(disc.subviews.firstIndex { face.isDescendant(of: $0) }), "the face is drawn over the glyph")

        // On every page.
        sidebar.setSelectedTabExternal(.search)
        XCTAssertEqual(try names(), ["Search"])
        XCTAssertEqual(try pictures().map { $0.image?.size }, [chosen.size])

        // Another user is entered, who has no picture: the initial's drawing, here and in the open sidebar's top row.
        try await RemediaProfiles.enter("u2")
        sidebar.setSections(sidebarRows(named: "name-u2"))
        let file = try XCTUnwrap(RemediaProfilePictures.watching)
        let initial = try XCTUnwrap(UIImage(contentsOfFile: file.path))
        XCTAssertNotEqual(initial.size, chosen.size, "premise: the two are told apart by their size")
        XCTAssertEqual(try pictures().map { $0.image?.size }, [initial.size], "whoever is watching now")
        sidebar.setExpanded(true, animated: false)
        list.layoutIfNeeded()
        let topRow = try XCTUnwrap(list.cellForItem(at: IndexPath(item: 0, section: 0)), "the open sidebar's top row")
        XCTAssertTrue(images(in: topRow).contains { $0.size == initial.size }, "the same drawing where the sidebar is open")

        // Where the top row has no picture the closed sidebar is as it was: the page's glyph alone.
        sidebar.setExpanded(false, animated: false)
        sidebar.setSections([
            ShellSidebarSection(title: nil, items: [ShellSidebarItem(tab: .account, title: "name-u2", icon: "person.crop.circle.fill")]),
            ShellSidebarSection(title: nil, items: [ShellSidebarItem(tab: .home, title: "Home", icon: "house.fill")]),
        ])
        XCTAssertEqual(try pictures().count, 0)
    }

    /// As the sidebar closes it zooms its top row's picture by a quarter, where the picture
    /// gives way to the open page's glyph. With the same picture closed and open the zoom showed
    /// as a pulse of the face each time the sidebar opened or closed (filmed in the walk). Pins the
    /// condition marked "Remedia:" in `ShellSidebarViewController.applyState`.
    func test_thePictureOfWhoeverIsWatching_isNotZoomed_asTheSidebarClosesOnTheSamePicture() async throws {
        try await twoUsers()
        RemediaProfiles.setPicture(RemediaProfilePictures.all[6].name, for: "u1")
        let sidebar = ShellSidebarViewController()
        try await window(showing: sidebar)
        func views(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views(in:)) }
        /// How large the top row draws what is in it, once the sidebar has opened and closed over `rows`.
        func zoom(closedOver rows: [ShellSidebarSection]) throws -> CGFloat {
            sidebar.setSections(rows)
            sidebar.setExpanded(true, animated: false)
            sidebar.setExpanded(false, animated: false)
            let list = try XCTUnwrap(sidebar.focusTarget as? UICollectionView)
            let row = try XCTUnwrap(list.visibleCells.first { $0 is ShellSidebarProfileCell }, "the sidebar's top row")
            return try XCTUnwrap(views(in: row).compactMap { ($0 as? UIImageView)?.transform.a }.max())
        }
        XCTAssertEqual(try zoom(closedOver: sidebarRows(named: "name-u1")), 1, "the same picture closed and open: it stays as it is")
        XCTAssertEqual(try zoom(closedOver: [
            ShellSidebarSection(title: nil, items: [ShellSidebarItem(tab: .account, title: "name-u1", icon: "person.crop.circle.fill")]),
            ShellSidebarSection(title: nil, items: [ShellSidebarItem(tab: .home, title: "Home", icon: "house.fill")]),
        ]), 1.25, "premise: where the closed sidebar shows the page's glyph, the sidebar's own zoom is as it was (with Reduce Motion off, as a test simulator has it)")
    }

    /// The face is for whoever is signed in, so one saved user has it too: its row switches
    /// nothing, and still says who is watching. That is a new install: one user, no picture chosen.
    func test_withOneSavedUser_theSidebarsTopRowStillHasItsPicture_andOpensWhosWatching() async throws {
        try signedIn("u1")
        XCTAssertEqual(RemediaProfiles.all.count, 1, "premise: one saved user")
        let top = try XCTUnwrap(sidebarRows(named: "name-u1").first?.items.first)
        let drawing = try XCTUnwrap(top.avatarURL, "one user with no picture: the initial's drawing")
        XCTAssertNotNil(UIImage(contentsOfFile: drawing.path), "a picture the sidebar can draw")
        XCTAssertTrue(top.canSwitchProfile, "a lone user enters through Who's Watching too")
    }

    // MARK: - A picture on the server

    /// A server for a user's picture, as measured on Jellyfin 10.10.7 to 12.4.0: `Users/Me`
    /// answers `me` and says the user's tag and whether it may change its picture,
    /// `System/Info/Public` says the server's version, and `UserImage` answers `upload` (nil: no
    /// answer). Each picture it takes has a tag of its own. Whose token a request carries says
    /// whose answer it gets. `version` nil: it gives no answer about itself. `mayChange` nil:
    /// `Users/Me` does not say whether the user may change its picture.
    @discardableResult
    private func pictureServer(version: String? = "12.4.0", holding tags: [String: String] = [:], mayChange: Bool? = true,
                               me: Int = 200, upload: Int? = 204) -> Tags {
        let held = Tags(tags)
        server.answers { asked in
            let user = asked.token.map { String($0.dropFirst("token-".count)) }
            if asked.path.hasSuffix("Users/Me") {
                guard me == 200 else { return (me, "") }
                guard let user else { return (401, "") }
                let may = mayChange.map { #","EnableUserPreferenceAccess":\#($0)"# } ?? ""
                return (200, Self.userJSON(user, policy: #""IsAdministrator":false"# + may, picture: held.now(user)))
            }
            if asked.path.hasSuffix("System/Info/Public") {
                guard let version else { return nil }
                return (200, #"{"Id":"profiles-test","ServerName":"Den","Version":"\#(version)","ProductName":"Jellyfin Server"}"#)
            }
            if asked.path.hasSuffix("UserImage"), let user {
                guard let upload else { return nil }
                if upload == 204 { held.took(from: user) }
                return (upload, "")
            }
            return nil
        }
        return held
    }

    /// A saved user as the list has it now.
    private func kept(_ user: String) -> RemediaProfiles.Profile? { RemediaProfiles.all.first { $0.id == user } }

    /// The selector for `user`, on screen, once the server has said what it takes. It is opened
    /// as it is after the profile's PIN was typed, or for a user who has just signed in: what is
    /// chosen is also sent to the server.
    private func openedSelector(for user: String = "u2", done: @escaping () -> Void = {}) async throws -> RemediaProfilePictureViewController {
        let selector = RemediaProfilePictureViewController(userID: user, sends: true, done: done)
        try await window(showing: selector)
        await eventually("the server has said what it takes", within: 5) { selector.standing != nil }
        return selector
    }

    /// What a picture looks like, small: 16 by 16 points of red, green, blue and alpha.
    private func look(of image: UIImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 16 * 16 * 4)
        let drawn = try XCTUnwrap(CGContext(data: &bytes, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16 * 4,
                                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        drawn.draw(try XCTUnwrap(image.cgImage), in: CGRect(x: 0, y: 0, width: 16, height: 16))
        return bytes
    }

    /// The first chunk of a PNG: "IHDR" in one that any software reads.
    private func firstChunk(of png: Data) -> String { String(decoding: png.dropFirst(12).prefix(4), as: UTF8.self) }

    /// The log's lines about pictures, from here on.
    private func pictureLines() -> Lines {
        let lines = Lines()
        RemediaProfiles.pictureNote = { lines.all.append($0) }
        addTeardownBlock { @MainActor in RemediaProfiles.pictureNote = { DiagLog.notice(.profile, $0) } }
        return lines
    }

    /// Choosing a picture also sets it on the Jellyfin server.
    /// Measured: the server takes a PNG in base64 from the user's own token. Raw
    /// bytes make it throw the user's old picture away, and so does a line break in the base64
    /// on a Jellyfin 10.10. What is sent is the app's picture as a PNG that any software reads,
    /// not the app's file: Xcode rewrites a built app's PNG files into Apple's own kind (a
    /// "CgBI" chunk first), which only Apple's software reads. The token is the user's own
    /// though another user is watching: an administrator's would set anybody's picture, and is
    /// never used for it.
    func test_aPictureChosen_isSetOnTheServerToo_asAPNGInBase64_withThatUsersOwnToken() async throws {
        try await twoUsers()
        let tags = pictureServer()
        let picture = RemediaProfilePictures.all[6]
        let selector = try await openedSelector()
        XCTAssertEqual(selector.standing, .open(tag: nil), "premise: the server takes a picture, and the user has none there")
        XCTAssertEqual(server.asked("Users/Me").last?.token, "token-u2", "the server is asked about the user with the user's own token")
        XCTAssertEqual(server.asked("System/Info/Public").last.map(\.token), .some(nil), "and about itself with no token")

        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == picture }))

        XCTAssertEqual(kept("u2")?.picture, picture.name, "the choice is kept on the Apple TV at once, as before")
        await eventually("the picture is sent", within: 5) { self.server.asked("UserImage").count == 1 }
        let sent = try XCTUnwrap(server.asked("UserImage").first)
        XCTAssertEqual(sent.method, "POST")
        XCTAssertEqual(sent.type, "image/png")
        XCTAssertFalse(sent.sent.contains { $0 == UInt8(ascii: "\n") || $0 == UInt8(ascii: "\r") }, "base64 with no line break")
        let png = try XCTUnwrap(Data(base64Encoded: sent.sent), "base64, and nothing else")
        XCTAssertEqual(firstChunk(of: png), "IHDR", "a PNG that any software reads")
        XCTAssertTrue(RemediaProfiles.isPNG(png), "and a whole one")
        let there = try XCTUnwrap(UIImage(data: png)), here = try XCTUnwrap(UIImage(contentsOfFile: picture.url.path))
        XCTAssertEqual(there.cgImage?.width, here.cgImage?.width, "as large as the app's own")
        XCTAssertEqual(there.cgImage?.height, here.cgImage?.height)
        let same = zip(try look(of: there), try look(of: here)).allSatisfy { abs(Int($0) - Int($1)) <= 2 }
        XCTAssertTrue(same, "and the same picture")
        XCTAssertEqual(sent.token, "token-u2", "the user's own token, though u1 is watching")
        XCTAssertTrue(sent.query.isEmpty, "and no user is named: the token says whose picture it is")
        XCTAssertEqual(RemediaProfiles.active?.id, "u1", "who is watching still is")

        // The server's new tag is the user's, so another Apple TV shows the new face, and the
        // app knows the picture there for its own.
        await eventually("the new tag is read", within: 5) { self.kept("u2")?.sentPictureTag != nil }
        XCTAssertEqual(tags.now("u2"), "sent-1")
        XCTAssertEqual(kept("u2")?.pictureTag, "sent-1")
        XCTAssertEqual(kept("u2")?.sentPictureTag, "sent-1")
        XCTAssertNil(kept("u2")?.unsentPicture, "and nothing is left to send")
        XCTAssertEqual(server.asked("UserImage").count, 1, "once")
    }

    /// A server throws the user's old picture away before it finds that it cannot read the new
    /// one, and one before 10.11.9 then takes no other until it is started again (measured). So
    /// what is sent is checked first, and nothing but a whole PNG ever is.
    func test_nothingButAWholePNG_isEverSent() async throws {
        try await twoUsers()
        pictureServer()
        let name = RemediaProfilePictures.all[6].name
        let file = try XCTUnwrap(RemediaProfilePictures.png(of: RemediaProfilePictures.all[6]))
        XCTAssertTrue(RemediaProfiles.isPNG(file), "premise: what the app sends of one of its pictures is a whole PNG")
        let jpeg = try XCTUnwrap(UIImage(data: file)?.jpegData(compressionQuality: 0.8))
        var notPNG: [(String, Data?)] = [("no file", nil), ("an empty file", Data()), ("a JPEG", jpeg), ("half a PNG", file.prefix(file.count / 2)),
                                         ("a PNG with a byte after its end", file + Data([0])), ("text", Data("not a picture".utf8)),
                                         ("a PNG with its middle gone", file.prefix(file.count / 4) + file.suffix(file.count / 4)),
                                         ("a PNG with one byte changed", file.prefix(file.count / 2) + Data([~file[file.count / 2]]) + file.dropFirst(file.count / 2 + 1)),
                                         ("a PNG with no picture in it: its first chunk and its last", file.prefix(33) + file.suffix(12)),
                                         ("a PNG that ends with a whole chunk and has no last chunk", file.dropLast(12)),
                                         ("a PNG whose first byte is another", Data([0]) + file.dropFirst())]
        // The app's own file, where Xcode rewrote it into Apple's kind of PNG as it does by default:
        // Apple's software reads it, and a Jellyfin server's does not.
        let built = try Data(contentsOf: RemediaProfilePictures.all[6].url)
        XCTAssertEqual(firstChunk(of: built), "CgBI", "premise: Xcode has rewritten the app's own file, which is why that file is not what is sent")
        notPNG.append(("the app's file as Xcode built it", built))
        for (what, bytes) in notPNG {
            RemediaProfiles.setPicture(name, for: "u2", sends: true)
            let asked = server.asked.count
            let outcome = await RemediaProfiles.sendPicture(for: "u2") { _ in bytes }
            XCTAssertEqual(outcome, .dropped("its file is no PNG that can be read"), what)
            XCTAssertEqual(server.asked.count, asked, "\(what): the server is asked nothing")
            XCTAssertNil(kept("u2")?.unsentPicture, "\(what): and it is not tried again")
            XCTAssertEqual(kept("u2")?.picture, name, "\(what): the choice stays on the Apple TV")
        }
        // The same choice with its own file goes.
        RemediaProfiles.setPicture(name, for: "u2", sends: true)
        let outcome = await RemediaProfiles.sendPicture(for: "u2") { _ in file }
        XCTAssertEqual(outcome, .set)
        XCTAssertEqual(server.asked("UserImage").count, 1)

        // A choice whose picture is no longer in the app has no file, and no other picture goes in its place.
        RemediaProfiles.setPicture("a-picture-that-left-the-app", for: "u2", sends: true)
        let gone = await RemediaProfilePictures.send(for: "u2")
        XCTAssertEqual(gone, .dropped("its file is no PNG that can be read"))
        XCTAssertEqual(server.asked("UserImage").count, 1, "nothing more is sent")
    }

    /// A picture that is no whole PNG is never sent, with only a line of the log to say so. So
    /// every picture in the app is one once the app has made it ready, as large as its file.
    func test_everyPictureInTheApp_isSentAsAWholePNG_thatAnySoftwareReads() throws {
        XCTAssertGreaterThanOrEqual(RemediaProfilePictures.all.count, 30, "premise: the app's pictures")
        for picture in RemediaProfilePictures.all {
            let png = try XCTUnwrap(RemediaProfilePictures.png(of: picture), picture.name)
            XCTAssertTrue(RemediaProfiles.isPNG(png), picture.name)
            XCTAssertEqual(firstChunk(of: png), "IHDR", picture.name)
            let own = try XCTUnwrap(UIImage(contentsOfFile: picture.url.path)?.cgImage, picture.name)
            let sent = try XCTUnwrap(UIImage(data: png)?.cgImage, picture.name)
            XCTAssertEqual([sent.width, sent.height], [own.width, own.height], picture.name)
            // A proxy in front of a server takes a body of 1 MiB unless it is told otherwise (nginx), and answers 413 to more.
            XCTAssertLessThanOrEqual(png.base64EncodedData().count, 1_048_576, "\(picture.name), as it is sent, is more than a proxy takes as it comes")
        }
    }

    /// The selector's first place is the user's own face: the picture the server has, or the
    /// initial. Choosing it sends nothing and takes nothing off the server. Nothing in the app
    /// deletes a server's picture.
    func test_theUsersOwnFace_sendsNothing_andTakesNothingOffTheServer() async throws {
        try await twoUsers()
        pictureServer(holding: ["u2": "own-1"])
        // A picture that is still to be sent.
        RemediaProfiles.setPicture(RemediaProfilePictures.all[6].name, for: "u2", sends: true)
        let selector = try await openedSelector()
        let before = server.asked.count

        selector.choose(try XCTUnwrap(selector.choices.first))

        XCTAssertNil(kept("u2")?.picture)
        XCTAssertNil(kept("u2")?.unsentPicture, "and the picture that waited is no longer to be sent")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(server.asked.count, before, "the server is asked nothing")
        XCTAssertTrue(server.asked("UserImage").isEmpty, "nothing is sent to it")
        XCTAssertFalse(server.asked.contains { $0.method == "DELETE" }, "and nothing is deleted from it")
        XCTAssertEqual(kept("u2")?.pictureTag, "own-1", "the user's picture there is as it was")
    }

    /// The server keeps no copy of a picture that is replaced. So where the user has one there
    /// that the app did not put there, a card asks first. It opens on Replace on Jellyfin,
    /// which is the default: a picture chosen here is meant for Jellyfin.
    func test_aPictureOfTheUsersOwnOnTheServer_isReplacedOnlyAfterAsking_onACardThatOpensOnReplace() async throws {
        try await twoUsers()
        let lines = pictureLines()
        let tags = pictureServer(holding: ["u2": "own-1"])
        var told = 0
        var selector = try await openedSelector { told += 1 }
        XCTAssertEqual(selector.standing, .open(tag: "own-1"), "premise: the user has a picture there")
        let picture = RemediaProfilePictures.all[6]

        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == picture }))

        await eventually("the question is asked", within: 5) { selector.presentedViewController is ConfirmationPopupViewController }
        var card = try XCTUnwrap(selector.presentedViewController as? ConfirmationPopupViewController)
        XCTAssertFalse(card.opensOnCancel, "focus opens on Replace on Jellyfin")
        let words = labels(in: card.view)
        XCTAssertTrue(words.contains("Replace name-u2\u{2019}s Picture on Jellyfin?"), "\(words)")
        XCTAssertTrue(words.contains { $0.contains("cannot be brought back") }, "\(words)")
        XCTAssertNil(kept("u2")?.picture, "nothing is chosen while the card is up")
        XCTAssertEqual(told, 0)
        XCTAssertTrue(server.asked("UserImage").isEmpty)

        // This Apple TV Only: the choice is kept here, and the server's picture stays.
        try press("This Apple TV Only", on: card)
        await eventually("the selector closes", within: 5) { told == 1 }
        XCTAssertEqual(kept("u2")?.picture, picture.name)
        XCTAssertNil(kept("u2")?.unsentPicture)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(server.asked("UserImage").isEmpty, "nothing is sent")
        XCTAssertEqual(tags.now("u2"), "own-1")
        XCTAssertEqual(lines.all, ["Profile picture: kept on the Apple TV only, as chosen"], "and the log says whose call it was")

        // It is asked again at the next choice, and Replace on Jellyfin sends the picture.
        selector = try await openedSelector { told += 1 }
        let other = RemediaProfilePictures.all[7]
        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == other }))
        await eventually("the question is asked again", within: 5) { selector.presentedViewController is ConfirmationPopupViewController }
        card = try XCTUnwrap(selector.presentedViewController as? ConfirmationPopupViewController)
        try press("Replace on Jellyfin", on: card)
        await eventually("the picture is sent", within: 5) { self.server.asked("UserImage").count == 1 }
        XCTAssertEqual(server.asked("UserImage").first?.sent, RemediaProfilePictures.png(of: other)?.base64EncodedData(), "the picture chosen last")
        await eventually("and is the app's own from now on", within: 5) { self.kept("u2")?.sentPictureTag == "sent-1" }
        XCTAssertEqual(kept("u2")?.picture, other.name)
        XCTAssertEqual(told, 2)

        // A card that is answered twice is heard once (measured: it hands over both answers, the later
        // press's first). A picture set on the server since makes the card ask a third time.
        tags.set("own-2", for: "u2")
        selector = try await openedSelector { told += 1 }
        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == picture }))
        await eventually("the question is asked a third time", within: 5) { selector.presentedViewController is ConfirmationPopupViewController }
        card = try XCTUnwrap(selector.presentedViewController as? ConfirmationPopupViewController)
        lines.all = []
        try press("Replace on Jellyfin", on: card)
        try press("This Apple TV Only", on: card)
        await eventually("the selector closes", within: 5) { told == 3 }
        // The earlier press's answer comes when the card has gone. What either answer began is let end.
        await eventually("the card has gone", within: 5) { selector.presentedViewController == nil }
        try await Task.sleep(for: .milliseconds(300))
        await eventually("nothing is on its way", within: 5) { RemediaProfiles.sendingPictures.isEmpty && self.kept("u2")?.unsentPicture == nil }
        let here = lines.all.filter { $0.hasSuffix("as chosen") }.count, there = server.asked("UserImage").count - 1
        XCTAssertEqual(here + there, 1, "one answer is heard, whichever arrives first: \(lines.all)")
    }

    /// The card's two buttons say more than "Cancel" and "Remove" do, and a button cuts
    /// words it has no room for. So the card is as wide as its buttons' words need, in every
    /// language the app carries, and a long name still fits the title's two lines.
    func test_theQuestionsButtons_showTheirWholeWords_inEveryLanguage_andALongNameFitsItsTitle() async throws {
        try await twoUsers()
        pictureServer(holding: ["u2": "own-1"])
        let selector = try await openedSelector()
        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == RemediaProfilePictures.all[6] }))
        await eventually("the question is asked", within: 5) { selector.presentedViewController is ConfirmationPopupViewController }
        let card = try XCTUnwrap(selector.presentedViewController as? ConfirmationPopupViewController)
        card.view.layoutIfNeeded()

        func all<View: UIView>(_ kind: View.Type, in view: UIView) -> [View] {
            view.subviews.flatMap { ($0 as? View).map { [$0] } ?? all(kind, in: $0) }
        }
        let buttons = all(PopupPillButton.self, in: card.view).compactMap { all(UILabel.self, in: $0).first }
        XCTAssertEqual(buttons.map(\.text), ["This Apple TV Only", "Replace on Jellyfin"], "premise: the card's two buttons, as English has them")
        let title = try XCTUnwrap(all(UILabel.self, in: card.view).first { $0.text == "Replace name-u2\u{2019}s Picture on Jellyfin?" })
        XCTAssertEqual(title.numberOfLines, 2, "premise: the title has two lines")

        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(languages.count, 8, "premise: the app carries its languages: \(languages)")
        let longName = "Bartholomew-Maximilian-Alexander-II"
        var cut: [String] = []
        for language in languages {
            let words = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            for (key, button) in zip(["This Apple TV Only", "Replace on Jellyfin"], buttons) {
                let shown = words.localizedString(forKey: key, value: nil, table: nil)
                let width = (shown as NSString).size(withAttributes: [.font: button.font as Any]).width
                if width > button.bounds.width {
                    cut.append("\(language): \u{201C}\(shown)\u{201D} is \(Int(width.rounded(.up))) pt wide in a button with room for \(Int(button.bounds.width))")
                }
            }
            let asked = String(format: words.localizedString(forKey: "Replace %@\u{2019}s Picture on Jellyfin?", value: nil, table: nil), longName)
            XCTAssertTrue(asked.contains(longName), "\(language): the title names the user: \(asked)")
            let height = (asked as NSString).boundingRect(with: CGSize(width: title.bounds.width, height: .greatestFiniteMagnitude),
                                                          options: .usesLineFragmentOrigin, attributes: [.font: title.font as Any], context: nil).height
            if height > title.font.lineHeight * 2 + 1 {
                cut.append("\(language): \u{201C}\(asked)\u{201D} needs more than the title's two lines of \(Int(title.bounds.width)) pt")
            }
        }
        XCTAssertEqual(cut, [], "words that are cut")
    }

    /// After the app's own upload the picture on the server is one of the app's: the tag the
    /// server gave it says so. Replacing that one needs no question. A picture set there since,
    /// by anything else, is under another tag, and is asked about.
    func test_aPictureTheAppPutOnTheServer_isReplacedWithNoQuestion() async throws {
        try await twoUsers()
        let tags = pictureServer()
        var selector = try await openedSelector()
        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == RemediaProfilePictures.all[6] }))
        await eventually("the first picture is the app's own on the server", within: 5) { self.kept("u2")?.sentPictureTag == "sent-1" }

        selector = try await openedSelector()
        XCTAssertEqual(selector.standing, .open(tag: "sent-1"))
        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == RemediaProfilePictures.all[7] }))
        XCTAssertNil(selector.presentedViewController, "no question")
        await eventually("the second replaces it", within: 5) { self.kept("u2")?.sentPictureTag == "sent-2" }
        XCTAssertEqual(server.asked("UserImage").count, 2)

        tags.set("own-9", for: "u2")
        selector = try await openedSelector()
        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == RemediaProfilePictures.all[8] }))
        await eventually("a picture set there since is asked about", within: 5) { selector.presentedViewController is ConfirmationPopupViewController }
        XCTAssertEqual(server.asked("UserImage").count, 2)
    }

    /// Measured: through Jellyfin 10.11.8 an upload that is cut off half way leaves half a file
    /// as the user's picture, and the server answers 500 to every later one until it is started
    /// again. From 10.11.9 a failed upload leaves no picture, and the next is taken. So a server
    /// older than that is sent none: the choice stays on the Apple TV.
    func test_aServerOlderThanJellyfin10_11_9_isSentNoPicture() async throws {
        for (version, takes) in [("10.10.7", false), ("10.11.0", false), ("10.11.8", false), ("10.11.9", true), ("10.11.11", true),
                                 ("11.0.0", true), ("12.0.0", true), ("12.4.0", true), ("10.11.9-rc1", false), ("", false),
                                 ("12.4.0.1", true), ("10.x.11.9", false),
                                 // Part by part, as numbers, however many parts a server says.
                                 ("12.4", true), ("12", true), ("10.11", false), ("10.9.11", false), ("12.x", false),
                                 // An empty part is no number either.
                                 ("12.4.", false), ("12..4", false), (".12.4", false), (".", false)] {
            XCTAssertEqual(RemediaProfiles.takesPictures(version: version), takes, version)
        }
        XCTAssertFalse(RemediaProfiles.takesPictures(version: nil), "a server that does not say is sent none")

        try await twoUsers()
        let lines = pictureLines()
        pictureServer(version: "10.11.8", holding: ["u2": "own-1"])
        let selector = try await openedSelector()
        XCTAssertEqual(selector.standing, .closed("the server is older than Jellyfin 10.11.9"))
        let picture = RemediaProfilePictures.all[6]

        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == picture }))

        XCTAssertNil(selector.presentedViewController, "nothing is asked: nothing would be replaced")
        XCTAssertEqual(kept("u2")?.picture, picture.name, "the choice is kept on the Apple TV")
        XCTAssertNil(kept("u2")?.unsentPicture)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(server.asked("UserImage").isEmpty)
        XCTAssertEqual(lines.all, ["Profile picture: kept on the Apple TV only, the server is older than Jellyfin 10.11.9"])

        // A server that gives no answer about itself is sent none either, and is asked again later.
        pictureServer(version: nil)
        RemediaProfiles.setPicture(picture.name, for: "u2", sends: true)
        let own = try XCTUnwrap(RemediaProfilePictures.png(of: picture))
        let unsaid = await RemediaProfiles.sendPicture(for: "u2") { _ in own }
        XCTAssertEqual(unsaid, .waits("the server gave no answer"), "a server that does not say how old it is")
        XCTAssertTrue(server.asked("UserImage").isEmpty)
        XCTAssertNotNil(kept("u2")?.unsentPicture, "it is still to be sent")
    }

    /// A user the server does not let change its picture (an administrator's switch: measured,
    /// 403), a dead sign-in and a user the server refuses for now lose nothing: the choice is
    /// kept on the Apple TV as before, nothing is asked and nothing is sent.
    func test_aUserTheServerTakesNoPictureFrom_keepsItsChoiceOnTheAppleTV_andNothingIsSent() async throws {
        try await twoUsers()
        let lines = pictureLines()
        let picture = RemediaProfilePictures.all[6]
        let servers: [(() -> Void, String)] = [
            ({ _ = self.pictureServer(holding: ["u2": "own-1"], mayChange: false) }, "the server does not let the user change its picture"),
            ({ _ = self.pictureServer(me: 401) }, "the sign-in is dead"),
            ({ _ = self.pictureServer(me: 403) }, "the server refuses the user for now"),
        ]
        for (stand, why) in servers {
            stand()
            RemediaProfiles.setPicture(nil, for: "u2")
            lines.all = []
            let selector = try await openedSelector()
            XCTAssertEqual(selector.standing, .closed(why))

            selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == picture }))

            XCTAssertNil(selector.presentedViewController, "\(why): nothing is asked")
            XCTAssertEqual(kept("u2")?.picture, picture.name, "\(why): the choice is kept on the Apple TV")
            XCTAssertNil(kept("u2")?.unsentPicture, why)
            try await Task.sleep(for: .milliseconds(200))
            XCTAssertTrue(server.asked("UserImage").isEmpty, why)
            XCTAssertEqual(lines.all, ["Profile picture: kept on the Apple TV only, " + why])
        }

        // An answer that does not say whether the user may is taken for yes: the server refuses for itself.
        pictureServer(mayChange: nil)
        let unsaid = try await openedSelector()
        XCTAssertEqual(unsaid.standing, .open(tag: nil))
    }

    /// A server that gives no answer loses the user nothing: the choice is on the Apple TV. But
    /// by then the server may have thrown the user's old picture away (measured: an upload cut
    /// off half way leaves none). So a picture it gave no answer for is sent again when the
    /// servers are next read, whoever is watching: here it is u2's, while u1 watches.
    func test_aPictureTheServerGaveNoAnswerFor_isSentAgain_whenTheServersAreNextRead() async throws {
        try await twoUsers()
        let lines = pictureLines()
        pictureServer(upload: nil)
        let picture = RemediaProfilePictures.all[6]
        let selector = try await openedSelector()
        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == picture }))
        await eventually("the upload is tried, and waits", within: 5) { lines.all.count == 1 }
        XCTAssertEqual(lines.all, ["Profile picture: not set on the server yet, the server gave no answer to the picture"])
        XCTAssertEqual(server.asked("UserImage").count, 1)
        XCTAssertEqual(kept("u2")?.unsentPicture, RemediaProfiles.UnsentPicture(name: picture.name, replacing: nil), "it is still to be sent")
        XCTAssertEqual(kept("u2")?.picture, picture.name)
        XCTAssertEqual(RemediaProfiles.active?.id, "u1", "premise: another user is watching")

        // The server is back, and the servers are read again, as at each return to the app.
        pictureServer()
        RemediaLinks.serversChanged(signedIn: true, links: DeepLinkHandler(), gate: aGate())
        await eventually("the picture is sent", within: 5) { self.kept("u2")?.sentPictureTag == "sent-1" }
        XCTAssertEqual(server.asked("UserImage").last?.token, "token-u2", "with its own token")
        XCTAssertNil(kept("u2")?.unsentPicture)
        XCTAssertEqual(lines.all.count, 2, "\(lines.all)")
        XCTAssertTrue(lines.all.last?.hasPrefix("Profile picture: set on the server in ") == true, "\(lines.all)")

        // With nothing left to send, a reload of the servers sends nothing.
        RemediaLinks.serversChanged(signedIn: true, links: DeepLinkHandler(), gate: aGate())
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(server.asked("UserImage").count, 2)
        XCTAssertEqual(lines.all.count, 2)
    }

    /// A picture chosen before the server has said anything waits for its word, and is then
    /// planned as any other choice: a picture of the user's own there is asked about on the
    /// card. Before, the choice went ahead unasked and the upload dropped it with nothing on
    /// screen, which is how a user added on a second Apple TV kept the old Jellyfin picture.
    func test_aChoiceMadeBeforeTheServerAnswered_waitsForIt_andAsksAboutAPictureOfTheUsersOwn() async throws {
        try await twoUsers()
        let tags = pictureServer(holding: ["u2": "own-1"])
        var told = 0
        server.pause = .milliseconds(600)
        let selector = RemediaProfilePictureViewController(userID: "u2", sends: true) { told += 1 }
        try await window(showing: selector)
        XCTAssertNil(selector.standing, "premise: the server has not answered yet")
        let picture = RemediaProfilePictures.all[6]

        // Chosen at once, before the server's answer has landed.
        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == picture }))
        server.pause = .zero

        await eventually("the question is asked", within: 5) { selector.presentedViewController is ConfirmationPopupViewController }
        XCTAssertEqual(selector.standing, .open(tag: "own-1"))
        XCTAssertNil(kept("u2")?.picture, "nothing is chosen while the card is up")
        XCTAssertEqual(told, 0)
        let card = try XCTUnwrap(selector.presentedViewController as? ConfirmationPopupViewController)
        try press("Replace on Jellyfin", on: card)
        await eventually("the picture is sent", within: 5) { self.kept("u2")?.sentPictureTag == "sent-1" }
        XCTAssertNotEqual(tags.now("u2"), "own-1")

        // With no picture there, an early choice is sent with nothing asked.
        tags.set(nil, for: "u2")
        let again = RemediaProfilePictureViewController(userID: "u2", sends: true) {}
        try await window(showing: again)
        again.choose(try XCTUnwrap(again.choices.first { $0.picture == RemediaProfilePictures.all[7] }))
        await eventually("sent", within: 5) { self.server.asked("UserImage").count == 2 }
        XCTAssertNil(again.presentedViewController)
    }

    /// The yes on the card is for the picture the card asked about. A picture set on the server
    /// since, by anything else, is another one: a choice that waited for the server does not
    /// replace it on the strength of a yes that was said of the picture before.
    func test_aYesToReplacingOnePicture_isNoYesToAnotherSetThereSince() async throws {
        try await twoUsers()
        let lines = pictureLines()
        pictureServer(holding: ["u1": "own-1"], upload: nil)
        let picture = RemediaProfilePictures.all[6]
        let selector = try await openedSelector(for: "u1")
        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == picture }))
        await eventually("the question is asked", within: 5) { selector.presentedViewController is ConfirmationPopupViewController }
        try press("Replace on Jellyfin", on: try XCTUnwrap(selector.presentedViewController as? ConfirmationPopupViewController))
        await eventually("the upload is tried, and waits", within: 5) { lines.all.count == 1 }
        XCTAssertEqual(lines.all, ["Profile picture: not set on the server yet, the server gave no answer to the picture"])
        XCTAssertEqual(kept("u1")?.unsentPicture, RemediaProfiles.UnsentPicture(name: picture.name, replacing: "own-1"), "the yes is kept, for that picture")

        // Somebody sets another picture for the user in Jellyfin, and then the server is read again.
        let since = pictureServer(holding: ["u1": "own-2"])
        RemediaLinks.serversChanged(signedIn: true, links: DeepLinkHandler(), gate: aGate())
        await eventually("the server is asked again, and the picture is not sent", within: 5) { lines.all.count == 2 }
        XCTAssertEqual(lines.all.last, "Profile picture: not set on the server, the user has a picture there that was not chosen here, and was not asked about it")
        XCTAssertEqual(server.asked("UserImage").count, 1, "only the first try, which the server gave no answer to")
        XCTAssertEqual(since.now("u1"), "own-2", "the picture set there since stays")
        XCTAssertNil(kept("u1")?.unsentPicture, "and the choice no longer waits")
        XCTAssertEqual(kept("u1")?.picture, picture.name, "it stays on the Apple TV")
    }

    /// The last choice is the one that counts. A picture that was to be sent, and is no longer
    /// the choice by the time the server has said what it takes, is not sent: not though the
    /// user had said yes to replacing the picture there, and then chose another for this Apple
    /// TV only.
    func test_aChoiceTakenBackWhileTheServerIsAsked_isNotSent() async throws {
        try await twoUsers()
        let lines = pictureLines()
        let tags = pictureServer(holding: ["u2": "own-1"])
        // The server holds what it says of itself until it is let go.
        let held = Held()
        let plain = server.transport
        RemediaProfiles.transport = { request in
            if request.url?.path.hasSuffix("System/Info/Public") == true, held.isFirst() { await held.wait() }
            return try await plain(request)
        }
        RemediaProfiles.setPicture(RemediaProfilePictures.all[6].name, for: "u2", sends: true, replacing: "own-1")
        let sending = Task { await RemediaProfilePictures.send(for: "u2") }
        await eventually("the server is being asked", within: 5) { held.isWaiting }

        RemediaProfiles.setPicture(RemediaProfilePictures.all[7].name, for: "u2")
        held.release()
        let outcome = await sending.value

        XCTAssertEqual(outcome, .nothing)
        XCTAssertTrue(server.asked("UserImage").isEmpty, "the picture that is no longer the choice is not sent")
        XCTAssertEqual(tags.now("u2"), "own-1", "and the picture there stays")
        XCTAssertEqual(lines.all, [], "with nothing to say of it")
        XCTAssertEqual(kept("u2")?.picture, RemediaProfilePictures.all[7].name)

        // Nor is anything said of a choice that was taken back and could not have been sent: one made
        // with no yes to replacing the picture there, and then given up for the user's own face.
        let again = Held()
        RemediaProfiles.transport = { request in
            if request.url?.path.hasSuffix("System/Info/Public") == true, again.isFirst() { await again.wait() }
            return try await plain(request)
        }
        RemediaProfiles.setPicture(RemediaProfilePictures.all[6].name, for: "u2", sends: true)
        let unasked = Task { await RemediaProfilePictures.send(for: "u2") }
        await eventually("the server is being asked again", within: 5) { again.isWaiting }
        RemediaProfiles.setPicture(nil, for: "u2")
        again.release()
        let said = await unasked.value
        XCTAssertEqual(said, .nothing)
        XCTAssertEqual(lines.all, [], "a choice that is no longer one has nothing said of it")
        XCTAssertTrue(server.asked("UserImage").isEmpty)
    }

    /// A picture on the server is the app's own only under the tag the server gave the app's
    /// upload, and every upload a server takes has a tag of its own (measured). A yes that left
    /// the picture there as it was, as a proxy answers that turned the upload into a read, set
    /// nothing: the picture there stays one to ask about, and the log does not say it was set.
    func test_aYesThatLeftThePictureThereAsItWas_setNothing() async throws {
        try await twoUsers()
        let lines = pictureLines()
        let tags = pictureServer(holding: ["u2": "own-1"], upload: 200)
        let name = RemediaProfilePictures.all[6].name
        let own = try XCTUnwrap(RemediaProfilePictures.png(of: RemediaProfilePictures.all[6]))
        RemediaProfiles.setPicture(name, for: "u2", sends: true, replacing: "own-1")

        let outcome = await RemediaProfiles.sendPicture(for: "u2") { _ in own }

        XCTAssertEqual(server.asked("UserImage").count, 1, "premise: the picture was sent, and the server said yes")
        XCTAssertEqual(tags.now("u2"), "own-1", "premise: and the picture there is as it was")
        XCTAssertEqual(outcome, .dropped("the server said yes, and has no new picture"))
        XCTAssertEqual(lines.all, ["Profile picture: not set on the server, the server said yes, and has no new picture"])
        let saved = try XCTUnwrap(kept("u2"))
        XCTAssertNil(saved.sentPictureTag, "the picture there is not taken for the app's own")
        XCTAssertEqual(RemediaProfiles.picturePlan(.open(tag: "own-1"), of: saved), .ask(tag: "own-1"), "so it is asked about again")
        XCTAssertNil(saved.unsentPicture, "and it is not tried again")

        // The same with no picture there: a yes, and still none.
        pictureServer(upload: 200)
        RemediaProfiles.setPicture(name, for: "u2", sends: true)
        let none = await RemediaProfiles.sendPicture(for: "u2") { _ in own }
        XCTAssertEqual(none, .dropped("the server said yes, and has no new picture"))
    }

    /// A sent log names no user. What became of a picture is one line each time, in words and a
    /// time: no name, no id, no token, no tag and no address.
    func test_whatBecameOfAPicture_isOneLineOfTheLogEachTime_andNamesNoUser() async throws {
        try await twoUsers()
        let lines = pictureLines()
        let name = RemediaProfilePictures.all[6].name
        let own = try XCTUnwrap(RemediaProfilePictures.png(of: RemediaProfilePictures.all[6]))
        // Whether the choice still waits to be sent, after each try.
        var waiting: [Bool] = []
        func send() async -> RemediaProfiles.PictureSent {
            RemediaProfiles.setPicture(name, for: "u2", sends: true)
            let sent = await RemediaProfiles.sendPicture(for: "u2") { _ in own }
            waiting.append(kept("u2")?.unsentPicture != nil)
            return sent
        }
        pictureServer()
        let set = await send()
        pictureServer(upload: 403)
        let refused = await send()
        pictureServer(upload: 500)
        let failed = await send()
        pictureServer(upload: nil)
        let waits = await send()
        pictureServer(me: 401)
        let dead = await send()
        pictureServer(holding: ["u2": "own-1"])
        let unasked = await send()
        server.answers { _ in nil }
        let away = await send()

        XCTAssertEqual([set, refused, failed, waits, dead, unasked, away],
                       [.set, .dropped("the server answered 403"), .waits("the server answered 500"), .waits("the server gave no answer to the picture"),
                        .dropped("the sign-in is dead"), .dropped("the user has a picture there that was not chosen here, and was not asked about it"),
                        .waits("the server gave no answer")])
        // A server's last word is not tried again. No answer is, and so is an error of the server's own:
        // by then it may have thrown the picture it had away (measured), and only another try puts one back.
        XCTAssertEqual(waiting, [false, false, true, true, false, false, true], "which of them is tried again when the servers are next read")
        XCTAssertEqual(lines.all.count, 7, "one line each: \(lines.all)")
        XCTAssertTrue(lines.all.first?.hasPrefix("Profile picture: set on the server in ") == true, "\(lines.all)")
        XCTAssertEqual(Array(lines.all.dropFirst()), [
            "Profile picture: not set on the server, the server answered 403",
            "Profile picture: not set on the server yet, the server answered 500",
            "Profile picture: not set on the server yet, the server gave no answer to the picture",
            "Profile picture: not set on the server, the sign-in is dead",
            "Profile picture: not set on the server, the user has a picture there that was not chosen here, and was not asked about it",
            "Profile picture: not set on the server yet, the server gave no answer",
        ])
        for line in lines.all {
            for told in ["u2", "name-", "token", "own-1", "sent-", "127.0.0.1", name] {
                XCTAssertFalse(line.contains(told), "\(line) holds \(told)")
            }
        }
        // With nothing to send there is no line.
        RemediaProfiles.setPicture(name, for: "u2")
        let nothing = await RemediaProfiles.sendPicture(for: "u2") { _ in own }
        XCTAssertEqual(nothing, .nothing)
        XCTAssertEqual(lines.all.count, 7)
    }

    /// One picture at a time for a user. A picture chosen while another is on its way is sent
    /// after it, so the server ends with the one chosen last.
    func test_aPictureChosenWhileAnotherIsOnItsWay_isSentAfterIt() async throws {
        try await twoUsers()
        let tags = pictureServer()
        let first = RemediaProfilePictures.all[6], second = RemediaProfilePictures.all[7]
        // The server holds its answer to the first picture until it is let go.
        let held = Held()
        let plain = server.transport
        RemediaProfiles.transport = { request in
            if request.url?.path.hasSuffix("UserImage") == true, held.isFirst() { await held.wait() }
            return try await plain(request)
        }
        RemediaProfiles.setPicture(first.name, for: "u2", sends: true)
        let sending = Task { await RemediaProfilePictures.send(for: "u2") }
        await eventually("the first is on its way", within: 5) { held.isWaiting }

        RemediaProfiles.setPicture(second.name, for: "u2", sends: true)
        let meanwhile = await RemediaProfilePictures.send(for: "u2")
        XCTAssertEqual(meanwhile, .nothing, "the one on its way looks again when it ends")

        held.release()
        let last = await sending.value
        XCTAssertEqual(last, .set)
        XCTAssertEqual(server.asked("UserImage").map(\.sent),
                       [RemediaProfilePictures.png(of: first)?.base64EncodedData(), RemediaProfilePictures.png(of: second)?.base64EncodedData()], "the first, then the second")
        XCTAssertEqual(tags.now("u2"), "sent-2")
        XCTAssertEqual(kept("u2")?.sentPictureTag, "sent-2")
        XCTAssertNil(kept("u2")?.unsentPicture)
        XCTAssertEqual(kept("u2")?.picture, second.name)
    }

    /// A list of users saved by a build before pictures were sent says nothing of a picture on
    /// the server: it is read as it was, with nothing to send. What this build keeps is read back.
    func test_usersSavedByABuildBefore_areReadAsTheyWere_withNothingToSend() async throws {
        try saved(limits: [nil, nil], watching: 0)
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2"])
        XCTAssertTrue(RemediaProfiles.all.allSatisfy { $0.sentPictureTag == nil && $0.unsentPicture == nil })

        let name = RemediaProfilePictures.all[6].name
        RemediaProfiles.setPicture(name, for: "u2", sends: true, replacing: "own-1")
        XCTAssertEqual(kept("u2")?.unsentPicture, RemediaProfiles.UnsentPicture(name: name, replacing: "own-1"), "read back from what is kept")
        RemediaProfiles.setPicture(name, for: "u2")
        XCTAssertNil(kept("u2")?.unsentPicture, "a choice that is not to be sent leaves nothing to send")

        // The list is read as one. What cannot be read back of a picture leaves every user as it was.
        RemediaProfiles.setPicture(name, for: "u2", sends: true, replacing: "own-1")
        let stored = try XCTUnwrap(UserDefaults.standard.data(forKey: RemediaProfiles.key))
        var list = try XCTUnwrap(JSONSerialization.jsonObject(with: stored) as? [[String: Any]])
        XCTAssertNotNil(list[1]["unsentPicture"], "premise: this is where it is kept")
        list[1]["sentPictureTag"] = 5
        list[1]["unsentPicture"] = "a picture"
        UserDefaults.standard.set(try JSONSerialization.data(withJSONObject: list), forKey: RemediaProfiles.key)
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2"], "the users are still read")
        XCTAssertEqual(RemediaProfiles.all.last?.picture, name, "with what could be read of them")
        XCTAssertNil(RemediaProfiles.all.last?.sentPictureTag)
        XCTAssertNil(RemediaProfiles.all.last?.unsentPicture)
    }

    /// A picture changed on the Jellyfin server shows here: the choice made on this Apple TV gives
    /// way once the server's picture is one this Apple TV did not put there. Re-reading the same
    /// picture, or the one the app uploaded, keeps the choice.
    func test_aPictureChangedOnTheServer_replacesTheOneChosenHere() async throws {
        try await twoUsers()
        let picture = try XCTUnwrap(RemediaProfilePictures.all.first)
        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (200, Self.userJSON("u2", picture: "tag-1")) : nil }
        _ = await RemediaProfiles.ask("u2")
        RemediaProfiles.setPicture(picture.name, for: "u2")
        _ = await RemediaProfiles.ask("u2")
        XCTAssertEqual(kept("u2")?.picture, picture.name, "the same picture on the server keeps the choice")

        let sent = RemediaProfiles.all.map { var p = $0; if p.id == "u2" { p.sentPictureTag = "tag-sent" }; return p }
        UserDefaults.standard.set(try JSONEncoder().encode(sent), forKey: RemediaProfiles.key)
        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (200, Self.userJSON("u2", picture: "tag-sent")) : nil }
        _ = await RemediaProfiles.ask("u2")
        XCTAssertEqual(kept("u2")?.picture, picture.name, "the picture this Apple TV uploaded keeps the choice")

        server.answers { asked in asked.path.hasSuffix("Users/Me") ? (200, Self.userJSON("u2", picture: "tag-new")) : nil }
        _ = await RemediaProfiles.ask("u2")
        XCTAssertNil(kept("u2")?.picture, "a picture changed on the server replaces the one chosen here")
        XCTAssertEqual(kept("u2")?.pictureTag, "tag-new")
    }

    /// With one user saved, whoever holds the remote is that user and can reach Settings, whose
    /// Change Picture sends. So Who's Watching sends too for a lone user with no PIN.
    func test_aLoneUsersPicture_chosenOnWhosWatching_withNoPIN_isSentToJellyfin() async throws {
        try signedIn("u1")
        let gate = aGate()
        gate.arm(testRun: false)
        let screen = try await whosWatching(gate)
        await eventually("one face", within: 5) { screen.faces.count == 1 }
        screen.pencil(of: try XCTUnwrap(screen.faces.first))?.sendActions(for: .primaryActionTriggered)
        await eventually("the selector opens, with no PIN asked", within: 5) {
            (screen.presentedViewController as? RemediaProfilePictureViewController)?.isBeingPresented == false
        }
        let selector = try XCTUnwrap(screen.presentedViewController as? RemediaProfilePictureViewController)
        XCTAssertTrue(selector.sends, "a lone user's choice on Who's Watching is set on Jellyfin too")
        selector.dismiss(animated: false)
    }

    /// From Who's Watching, a profile's picture on Jellyfin is changed only with the profile's
    /// PIN typed. On Who's Watching anybody holding the remote can choose a
    /// picture for a profile that has no PIN. That picture stays on this Apple TV: nothing is
    /// sent to the Jellyfin server, nothing waits to be sent, and the server is not asked about
    /// the user, since nothing depends on its answer.
    func test_aPictureChosenOnWhosWatching_forAProfileWithNoPIN_staysOnTheAppleTV_andTheServerIsAskedNothing() async throws {
        try await twoUsers()
        let lines = pictureLines()
        let tags = pictureServer()
        let gate = aGate()
        gate.arm(testRun: false)
        let screen = try await whosWatching(gate)

        let asked = server.asked.count
        screen.pencil(of: try XCTUnwrap(screen.faces.first { $0.userID == "u2" }))?.sendActions(for: .primaryActionTriggered)
        await eventually("the selector opens, with no PIN asked", within: 5) {
            (screen.presentedViewController as? RemediaProfilePictureViewController)?.isBeingPresented == false
        }
        let selector = try XCTUnwrap(screen.presentedViewController as? RemediaProfilePictureViewController)
        // Time for a question to the server to have been asked, if one were.
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(selector.standing, "the server is not asked what it takes")
        XCTAssertFalse(RemediaProfilePictureViewController(userID: "u2") {}.sends, "and a selector sends nothing unless whoever opens it says the choice is the user's own")
        let picture = try XCTUnwrap(RemediaProfilePictures.all.first)

        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == picture }))

        XCTAssertEqual(kept("u2")?.picture, picture.name, "the picture is the profile's on this Apple TV")
        XCTAssertNil(kept("u2")?.unsentPicture, "and nothing waits to be sent")
        XCTAssertEqual(lines.all, ["Profile picture: kept on the Apple TV only, the profile has no PIN"])
        await eventually("the selector closes", within: 5) { screen.presentedViewController == nil }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(RemediaProfiles.sendingPictures.isEmpty, "nothing is on its way")
        XCTAssertTrue(server.asked("UserImage").isEmpty, "nothing is sent to the server")
        XCTAssertTrue(server.asked("System/Info/Public").isEmpty, "and it is asked nothing about pictures")
        XCTAssertEqual(server.asked.dropFirst(asked).filter { $0.token == "token-u2" }.map(\.path), [], "nor anything as that user")
        XCTAssertNil(tags.now("u2"), "the user has no picture there, as before")
        XCTAssertEqual(lines.all.count, 1, "one line of the log")
        XCTAssertEqual(JellyfinSession.account?.userID, "u1", "and nobody is entered")
    }

    /// With the profile's PIN typed, whoever chooses is taken for that user, and the picture is
    /// set on the Jellyfin server too, with that user's own token.
    func test_aPictureChosenOnWhosWatching_afterTheProfilesPINWasTyped_isSetOnTheServerToo() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u2")
        let lines = pictureLines()
        let tags = pictureServer()
        let gate = aGate()
        gate.arm(testRun: false)
        let screen = try await whosWatching(gate)

        screen.pencil(of: try XCTUnwrap(screen.faces.first { $0.userID == "u2" }))?.sendActions(for: .primaryActionTriggered)
        await eventually("the profile's PIN first", within: 5) { screen.presentedViewController is RemediaPINPadViewController }
        try await type("2468", on: try XCTUnwrap(screen.presentedViewController as? RemediaPINPadViewController))
        await eventually("then the selector", within: 5) { screen.presentedViewController is RemediaProfilePictureViewController }
        let selector = try XCTUnwrap(screen.presentedViewController as? RemediaProfilePictureViewController)
        await eventually("the server has said what it takes", within: 5) { selector.standing != nil }
        XCTAssertEqual(selector.standing, .open(tag: nil), "premise: the server takes a picture, and the user has none there")
        let picture = try XCTUnwrap(RemediaProfilePictures.all.first)

        selector.choose(try XCTUnwrap(selector.choices.first { $0.picture == picture }))

        XCTAssertEqual(kept("u2")?.picture, picture.name)
        await eventually("the picture is set on the server", within: 5) { self.kept("u2")?.sentPictureTag == "sent-1" }
        XCTAssertEqual(server.asked("UserImage").map(\.token), ["token-u2"], "once, with the user's own token")
        XCTAssertEqual(tags.now("u2"), "sent-1")
        XCTAssertNil(kept("u2")?.unsentPicture)
        XCTAssertEqual(lines.all.count, 1, "one line of the log: \(lines.all)")
        XCTAssertEqual(lines.all.first?.hasPrefix("Profile picture: set on the server in "), true, "\(lines.all)")
        XCTAssertEqual(JellyfinSession.account?.userID, "u1", "nobody is entered")
    }

    /// A PIN screen that is left is no PIN: Change Picture then opens no selector, and the
    /// profile's picture is what it was, here and on the server.
    func test_aPINScreenThatIsLeft_onTheWayToChangePicture_opensNoSelector() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u2")
        pictureServer()
        let gate = aGate()
        gate.arm(testRun: false)
        let screen = try await whosWatching(gate)
        let before = kept("u2")?.picture

        screen.pencil(of: try XCTUnwrap(screen.faces.first { $0.userID == "u2" }))?.sendActions(for: .primaryActionTriggered)
        await eventually("the profile's PIN first", within: 5) {
            (screen.presentedViewController as? RemediaPINPadViewController)?.isBeingPresented == false
        }
        // Menu closes the PIN screen, as it closes any page presented over another.
        screen.dismiss(animated: false)
        await eventually("the PIN screen has gone", within: 5) { screen.presentedViewController == nil }
        // Time for a selector to have come up, if one did.
        try await Task.sleep(for: .milliseconds(500))

        XCTAssertNil(screen.presentedViewController, "no selector opens for a PIN that was not given")
        XCTAssertEqual(kept("u2")?.picture, before)
        XCTAssertTrue(server.asked("UserImage").isEmpty)
    }

    /// A selector that was opened with a profile's PIN typed sends what is chosen in it. Left
    /// open when the app is left, it would still be open, and still sending, for whoever comes
    /// back. So after half a minute away, when the app asks again who is watching, what Who's
    /// Watching had open over it is closed: the PIN screen, a menu, the selector.
    func test_halfAMinuteAway_closesWhatWhosWatchingHadOpen_soAPINTypedBeforeIsNotStillGood() async throws {
        try await twoUsers()
        RemediaProfilePIN.set("2468", for: "u2")
        pictureServer()
        let app = try await window(showing: UIViewController())
        let gate = aGate()
        addTeardownBlock { @MainActor in gate.uncover() }
        gate.cover(app)
        gate.arm(testRun: false)
        let screen = try XCTUnwrap(gate.window?.rootViewController as? RemediaWhoIsWatchingViewController, "the gate's own screen")
        await eventually("Who's Watching is on screen", within: 5) { screen.viewIfLoaded?.window != nil && screen.faces.count == 2 }

        screen.pencil(of: try XCTUnwrap(screen.faces.first { $0.userID == "u2" }))?.sendActions(for: .primaryActionTriggered)
        await eventually("the profile's PIN first", within: 5) { screen.presentedViewController is RemediaPINPadViewController }
        try await type("2468", on: try XCTUnwrap(screen.presentedViewController as? RemediaPINPadViewController))
        await eventually("then the selector", within: 5) {
            (screen.presentedViewController as? RemediaProfilePictureViewController)?.isBeingPresented == false
        }
        let selector = try XCTUnwrap(screen.presentedViewController as? RemediaProfilePictureViewController)
        XCTAssertTrue(selector.sends, "premise: it was opened with the PIN typed")

        let left = Date(timeIntervalSince1970: 1_000_000)
        gate.left(now: left)
        gate.returned(now: left.addingTimeInterval(29))
        // A screen that is closed is gone a moment after it is told to go, not at once: looked at
        // right away, a selector that was wrongly closed here was still there.
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(screen.presentedViewController === selector, "a short absence leaves it open")

        gate.left(now: left)
        gate.returned(now: left.addingTimeInterval(RemediaProfileGate.away))
        await eventually("the selector is closed", within: 5) { screen.presentedViewController == nil }
        XCTAssertEqual(gate.screen, .asking(canClose: false), "and the app still asks who is watching")
        XCTAssertNil(kept("u2")?.unsentPicture, "nothing was chosen, and nothing waits")
        XCTAssertTrue(server.asked("UserImage").isEmpty)
    }

    // MARK: - Settings

    private func serverPage() -> [SettingsRowItem] { SettingsContent.remediaRows(for: .jellyfin) }

    private func row(_ id: String) -> SettingsRowItem? { serverPage().first { $0.id == id } }

    /// What a row shows at its trailing edge.
    private func value(of row: SettingsRowItem?) -> String? {
        switch row?.kind {
        case .selectable(_, let value, _): return value()
        case .cycle(let value, _): return value()
        case .info(let value): return value()
        default: return nil
        }
    }

    private func cycle(_ row: SettingsRowItem?) {
        if case .cycle(_, let next) = row?.kind { next() } else { XCTFail("not a row that cycles") }
    }

    func test_theServersPage_listsItsUsers_addUser_andWhenTheAppOpens() async throws {
        try signedIn("u1")
        var ids = serverPage().map(\.id)
        XCTAssertEqual(Array(ids.prefix(3)), ["hdr_Users", "profile_u1", "profileAdd"], "the users come first: \(ids)")
        XCTAssertFalse(ids.contains("profileStart"), "with one user there is nobody to ask about")
        XCTAssertFalse(ids.contains("jellyfinUserInfo"), "the user is named once, in the list")
        XCTAssertEqual(value(of: row("profile_u1")), "Watching Now")
        XCTAssertEqual(row("profile_u1")?.isFocusable, true, "with one user its row opens Change Picture")

        try await twoUsers()
        ids = serverPage().map(\.id)
        XCTAssertEqual(Array(ids.prefix(6)), ["hdr_Users", "profile_u1", "profile_u2", "profileAdd", "profileStart", "hdr_Server"], "\(ids)")
        XCTAssertEqual(Array(ids.suffix(2)), ["jellyfinRefresh", "jellyfinSignOut"], "Sign Out stays last")
        XCTAssertEqual(row("profile_u2")?.title, "name-u2")
        XCTAssertNil(value(of: row("profile_u2")))
        XCTAssertEqual(row("profile_u1")?.isFocusable, true)
        XCTAssertEqual(row("profileAdd")?.title, "Add User")

        // When the App Opens: it asks, or it is one of the users.
        XCTAssertEqual(row("profileStart")?.title, "When the App Opens")
        XCTAssertEqual(value(of: row("profileStart")), "Ask Who\u{2019}s Watching")
        cycle(row("profileStart"))
        XCTAssertEqual(value(of: row("profileStart")), "name-u1")
        XCTAssertEqual(RemediaProfiles.startUserID, "u1")
        cycle(row("profileStart"))
        XCTAssertEqual(RemediaProfiles.startUserID, "u2")
        cycle(row("profileStart"))
        XCTAssertNil(RemediaProfiles.startUserID, "and round to asking again")

        // A user with a PIN says so, and cannot be the one the app opens as.
        RemediaProfilePIN.set("2468", for: "u2")
        XCTAssertEqual(value(of: row("profile_u2")), "PIN")
        cycle(row("profileStart"))
        cycle(row("profileStart"))
        XCTAssertNil(RemediaProfiles.startUserID, "u1, then asking: \(value(of: row("profileStart")) ?? "")")

        // The left panel says what each row is for.
        for id in ["profile_u2", "profileAdd", "profileStart"] {
            XCTAssertNotNil(SettingsDescriptorStore.descriptor(for: id), id)
        }
        XCTAssertTrue(SettingsDescriptorStore.descriptor(for: "seerrSignOut")?.description.contains("every user") == true,
                      "Seerr's Sign Out is the Apple TV's, for every user")
    }

    func test_signOut_withTwoUsersSaved_asksFirst() async throws {
        try await twoUsers()
        let page = UIViewController()
        try await window(showing: page)
        guard case .action(let destructive, let signOut) = row("jellyfinSignOut")?.kind else { return XCTFail("no Sign Out row") }
        XCTAssertTrue(destructive)

        signOut(page)

        XCTAssertTrue(page.presentedViewController is ConfirmationPopupViewController, "every user would have to be added again")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(RemediaProfiles.all.count, 2, "nobody is signed out before that is confirmed")
        XCTAssertEqual(JellyfinSession.account?.userID, "u1")
    }

    func test_aUsersRow_offersItsPIN_andRemoval_butNotOfTheFirstUserOrWhoeverIsWatching() async throws {
        try await twoUsers()
        let page = UIViewController()
        try await window(showing: page)
        func offered(_ user: String) -> [String] { RemediaProfileSettings.actions(for: user, on: page).map(\.title) }
        XCTAssertEqual(offered("u1"), ["Set PIN"], "the first user, who is watching, is not removed here")
        XCTAssertEqual(offered("u2"), ["Set PIN", "Remove from This Apple TV"])
        RemediaProfilePIN.set("2468", for: "u2")
        XCTAssertEqual(offered("u2"), ["Change PIN", "Remove PIN", "Remove from This Apple TV"])

        // The second user is watching: it is not removed from under itself, and the first never is.
        _ = await RemediaProfileGate().enter("u2")
        XCTAssertEqual(offered("u2"), ["Change PIN", "Remove PIN"])
        XCTAssertEqual(offered("u1"), ["Set PIN"])
        _ = await RemediaProfileGate().enter("u1")

        // Set PIN opens the pad, which asks for the PIN twice. Each wait here is for a screen to come
        // or go, and has fifteen seconds: in a whole run of the suite on a busy Mac a simulator's
        // screen stands still for seconds now and then (this test failed so twice, the second time
        // with five seconds for a screen to go), and nothing here is about speed.
        RemediaProfileSettings.actions(for: "u1", on: page).first?.handler()
        await eventually("the pad opens", within: 15) { page.presentedViewController is RemediaPINPadViewController }
        let pad = try XCTUnwrap(page.presentedViewController as? RemediaPINPadViewController)
        try await type("13571357", on: pad)
        await eventually("the PIN is set and the pad has gone", within: 15) { RemediaProfilePIN.has("u1") && page.presentedViewController == nil }

        // Remove PIN asks for it first.
        RemediaProfileSettings.actions(for: "u1", on: page).first { $0.title == "Remove PIN" }?.handler()
        await eventually("the pad opens", within: 15) { page.presentedViewController is RemediaPINPadViewController }
        let asking = try XCTUnwrap(page.presentedViewController as? RemediaPINPadViewController)
        XCTAssertEqual(asking.message, "Enter your PIN")
        try await type("1357", on: asking)
        await eventually("the PIN is taken off", within: 15) { !RemediaProfilePIN.has("u1") && page.presentedViewController == nil }

        // Removing a user asks first.
        RemediaProfileSettings.actions(for: "u2", on: page).last?.handler()
        XCTAssertTrue(page.presentedViewController is ConfirmationPopupViewController)
        XCTAssertEqual(RemediaProfiles.all.count, 2, "nothing is removed until that is confirmed")
    }

    /// The server's users are not shown in a list of users to add: each additional user
    /// signs in. Add User shows a code and lists nobody. The server is not
    /// asked for its users, and an administrator has no shortcut: nobody's token approves the code.
    func test_addUser_showsACodeToApprove_listsNobody_andAnAdministratorHasNoShortcut() async throws {
        try await twoUsers()
        let page = UIViewController()
        try await window(showing: page)
        let interval = RemediaProfileSettings.codeInterval
        RemediaProfileSettings.codeInterval = .milliseconds(10)
        addTeardownBlock { @MainActor in RemediaProfileSettings.codeInterval = interval }
        let codes = Numbers()     // one for each code the server gave: the first is 481591
        let entered = Numbers()   // the codes that were entered in Jellyfin, on a phone
        server.answers { asked in
            if asked.path.hasSuffix("Users/Me") { return (200, Self.userJSON("u1", policy: #""IsAdministrator":true"#)) }
            if asked.path.hasSuffix("QuickConnect/Initiate") {
                codes.add(1)
                return (200, #"{"Authenticated":false,"Code":"48159\#(codes.all.count)","Secret":"secret-\#(codes.all.count)"}"#)
            }
            if asked.path.hasSuffix("QuickConnect/Connect") {
                let code = asked.query["secret"]?.last?.wholeNumberValue ?? 0
                return (200, #"{"Authenticated":\#(entered.all.contains(code)),"Code":"48159\#(code)","Secret":"secret-\#(code)"}"#)
            }
            if asked.path.hasSuffix("Users/AuthenticateWithQuickConnect") {
                return Self.signedInAnswer(asked.body["Secret"] == "secret-1" ? "u4" : "u5")
            }
            return nil
        }
        await RemediaProfiles.refreshActive()
        XCTAssertEqual(RemediaProfiles.active?.limits.isAdministrator, true, "premise: an administrator is watching")

        RemediaProfileSettings.addUser(on: page)

        await eventually("the code is shown") { page.presentedViewController is ConfirmationPopupViewController }
        let card = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController)
        XCTAssertTrue(labels(in: card.view).contains("481591"), "\(labels(in: card.view))")
        XCTAssertFalse(labels(in: card.view).contains { $0.contains("name-") }, "nobody is named: \(labels(in: card.view))")
        XCTAssertTrue(card.opensOnCancel, "whoever is added acts on a phone: a press here by mistake only closes the card")
        await eventually("the server is asked whether the code is entered") { server.asked("QuickConnect/Connect").count >= 2 }
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2"], "nobody is added before the code is entered")
        XCTAssertFalse(server.asked.contains { $0.path.hasSuffix("/Users") }, "the server is not asked for its users")
        XCTAssertTrue(server.asked("QuickConnect/Authorize").isEmpty, "and whoever is watching approves nothing")

        entered.add(1)   // the user enters the code in Jellyfin, on a phone
        await eventually("whoever entered the code is added") { RemediaProfiles.all.map(\.id) == ["u1", "u2", "u4"] }
        XCTAssertTrue(server.asked.filter { $0.path.contains("QuickConnect") }.allSatisfy { $0.token == nil },
                      "the code is asked for, and followed, with nobody's token")
        XCTAssertEqual(JellyfinSession.account?.userID, "u1", "who was watching still is")
        // The new user chooses a picture.
        await eventually("the pictures are offered") { page.presentedViewController is RemediaProfilePictureViewController }
        let selector = try XCTUnwrap(page.presentedViewController as? RemediaProfilePictureViewController)
        XCTAssertTrue(selector.sends, "whoever is added has just signed in as that user: the picture chosen now is also set on the Jellyfin server")
        selector.choose(selector.choices[2])
        await eventually("the selector closes") { page.presentedViewController == nil }
        XCTAssertEqual(RemediaProfiles.all.last?.picture, "0002-cinema-fox", "the selector's second picture")

        // Cancel, or Menu, closes the card, and the asking stops with it.
        RemediaProfileSettings.addUser(on: page)
        await eventually("the code is shown again") { page.presentedViewController is ConfirmationPopupViewController }
        let second = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController)
        await eventually("the card is on screen") { !second.isBeingPresented }
        try press("Cancel", on: second)
        await eventually("the card has gone") { page.presentedViewController == nil }
        entered.add(2)   // the code is entered all the same, a moment later
        try await Task.sleep(for: .milliseconds(60))
        let asked = server.asked("QuickConnect/Connect").count
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(server.asked("QuickConnect/Connect").count, asked, "the server is asked no more")
        XCTAssertEqual(server.asked("Users/AuthenticateWithQuickConnect").count, 1, "nobody is signed in")
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2", "u4"], "and nobody is added")
        XCTAssertNil(page.presentedViewController)
    }

    /// What the card with a code needs for the two tests after this one: a page in a window, a
    /// short interval, and a server that gives the code 481591 and signs "u4" in once `entered`.
    private func codeCard(entered: Numbers) async throws -> (page: UIViewController, card: ConfirmationPopupViewController) {
        try await twoUsers()
        let page = UIViewController()
        try await window(showing: page)
        let interval = RemediaProfileSettings.codeInterval
        RemediaProfileSettings.codeInterval = .milliseconds(10)
        addTeardownBlock { @MainActor in RemediaProfileSettings.codeInterval = interval }
        server.answers { asked in
            if asked.path.hasSuffix("QuickConnect/Initiate") { return (200, #"{"Authenticated":false,"Code":"481591","Secret":"secret-1"}"#) }
            if asked.path.hasSuffix("QuickConnect/Connect") {
                return (200, #"{"Authenticated":\#(!entered.all.isEmpty),"Code":"481591","Secret":"secret-1"}"#)
            }
            if asked.path.hasSuffix("Users/AuthenticateWithQuickConnect") { return Self.signedInAnswer("u4") }
            return nil
        }
        RemediaProfileSettings.addUser(on: page)
        await eventually("the code is shown") { page.presentedViewController is ConfirmationPopupViewController }
        let card = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController)
        await eventually("the card is on screen") { !card.isBeingPresented }
        return (page, card)
    }

    /// Cancel is final from the press. The card calls back only once it has faded, and it is
    /// still presented while it fades: a code entered in that moment must sign nobody in.
    func test_aCodeEnteredWhileItsCardIsLeaving_addsNobody() async throws {
        let entered = Numbers()
        let (page, card) = try await codeCard(entered: entered)

        try press("Cancel", on: card)
        XCTAssertTrue(card.isBeingDismissed, "premise: the card is still there, fading")
        entered.add(1)   // the code is entered in Jellyfin as the card fades
        await eventually("the card has gone") { page.presentedViewController == nil }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertTrue(server.asked("Users/AuthenticateWithQuickConnect").isEmpty, "nobody is signed in")
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2"], "and nobody is added")
        XCTAssertNil(page.presentedViewController)
    }

    /// A press on the card while the server is signing the user in comes too late: the user is
    /// added. The card is then already leaving, and asked to leave again it would never say it
    /// had gone (UIKit drops the second request with its completion). The flow has to end all
    /// the same: the user chooses a picture.
    func test_aUserSignedInAsItsCardIsCancelled_isAdded_andTheFlowEnds() async throws {
        let entered = Numbers()
        let (page, card) = try await codeCard(entered: entered)
        let answer = server.transport
        RemediaProfiles.transport = { request in
            if request.url!.path.hasSuffix("Users/AuthenticateWithQuickConnect") { try await Task.sleep(for: .milliseconds(120)) }
            return try await answer(request)
        }

        entered.add(1)
        await eventually("the server is signing the user in") { !self.server.asked("Users/AuthenticateWithQuickConnect").isEmpty }
        try press("Cancel", on: card)
        await eventually("whoever entered the code is added") { RemediaProfiles.all.map(\.id) == ["u1", "u2", "u4"] }
        XCTAssertTrue(card.isBeingDismissed, "premise: the user was signed in while the card was leaving")
        await eventually("the pictures are offered") { page.presentedViewController is RemediaProfilePictureViewController }
    }

    /// Use Password on the card, and Add User where the server has Quick Connect off: the user's
    /// name, then its password, each on the system keyboard, which a phone can type into.
    func test_addUser_takesANameAndPassword_andOpensThere_whereTheServerHasQuickConnectOff() async throws {
        try await twoUsers()
        let page = UIViewController()
        try await window(showing: page)
        var names: [(String) -> Void] = []
        var passwords: [(name: String, typed: (String) -> Void)] = []
        let (askName, askPassword, interval) = (RemediaProfileSettings.askName, RemediaProfileSettings.askPassword, RemediaProfileSettings.codeInterval)
        RemediaProfileSettings.askName = { _, done in names.append(done) }
        RemediaProfileSettings.askPassword = { name, _, done in passwords.append((name, done)) }
        RemediaProfileSettings.codeInterval = .milliseconds(10)
        addTeardownBlock { @MainActor in
            (RemediaProfileSettings.askName, RemediaProfileSettings.askPassword, RemediaProfileSettings.codeInterval) = (askName, askPassword, interval)
        }
        let quickConnect = Numbers()   // empty: Quick Connect is on
        server.answers { asked in
            if asked.path.hasSuffix("QuickConnect/Initiate") {
                return quickConnect.all.isEmpty ? (200, #"{"Authenticated":false,"Code":"481592","Secret":"s3cret"}"#) : (401, "")
            }
            if asked.path.hasSuffix("QuickConnect/Connect") { return (200, #"{"Authenticated":false,"Code":"481592","Secret":"s3cret"}"#) }
            if asked.path.hasSuffix("Users/AuthenticateByName") {
                return asked.body["Username"] == "name-u5" && asked.body["Pw"] == "pw5" ? Self.signedInAnswer("u5")
                    : asked.body["Username"] == "name-u2" ? Self.signedInAnswer("u2", token: "token-u2-new") : (401, "")
            }
            return nil
        }

        // Use Password on the card.
        RemediaProfileSettings.addUser(on: page)
        await eventually("the code is shown") { page.presentedViewController is ConfirmationPopupViewController }
        let card = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController)
        XCTAssertTrue(names.isEmpty, "nothing is typed while the code is enough")
        await eventually("the card is on screen") { !card.isBeingPresented }
        try press("Use Password", on: card)
        await eventually("the name is asked") { names.count == 1 }
        try await Task.sleep(for: .milliseconds(60))
        let asked = server.asked("QuickConnect/Connect").count
        names[0]("  name-u5 ")
        XCTAssertEqual(passwords.map(\.name), ["name-u5"], "then the password of the user that was named")
        XCTAssertEqual(RemediaProfiles.all.count, 2, "nobody is added before the password")
        passwords[0].typed("wrong")
        await eventually("a name or password the server does not take is said") { page.presentedViewController is ConfirmationPopupViewController }
        XCTAssertTrue(labels(in: try XCTUnwrap(page.presentedViewController).view).contains("That name or password was not accepted."))
        XCTAssertEqual(RemediaProfiles.all.count, 2)
        page.dismiss(animated: false)
        await eventually("the notice has gone") { page.presentedViewController == nil }
        passwords[0].typed("pw5")
        await eventually("the right one adds the user") { RemediaProfiles.all.map(\.id) == ["u1", "u2", "u5"] }
        let sent = try XCTUnwrap(server.asked("Users/AuthenticateByName").last)
        XCTAssertEqual(sent.body["Username"], "name-u5")
        XCTAssertNil(sent.token, "a sign-in carries nobody's token")
        XCTAssertEqual(server.asked("QuickConnect/Connect").count, asked, "and the code is asked about no more")
        await eventually("the pictures are offered") { page.presentedViewController is RemediaProfilePictureViewController }
        page.dismiss(animated: false)
        await eventually("the selector has gone") { page.presentedViewController == nil }

        // A name that is typed empty asks no password.
        RemediaProfileSettings.byPassword(on: page)
        names[1]("   ")
        XCTAssertEqual(passwords.count, 1)

        // Quick Connect off on the server: no card, the name at once.
        quickConnect.add(1)
        RemediaProfileSettings.addUser(on: page)
        await eventually("the name is asked at once") { names.count == 3 }
        XCTAssertNil(page.presentedViewController, "no card with a code")

        // A sign-in as a user that is here already adds nobody, and says so.
        names[2]("name-u2")
        passwords[1].typed("pw")
        await eventually("it is said") { page.presentedViewController is ConfirmationPopupViewController }
        let said = labels(in: try XCTUnwrap(page.presentedViewController).view)
        XCTAssertTrue(said.contains("name-u2 Is Already on This Apple TV"), "\(said)")
        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1", "u2", "u5"])
        XCTAssertEqual(keptToken("u2"), "token-u2-new")
    }

    func test_removingAUser_signsItOutOnTheServer_andForgetsWhatWasKeptForIt() async throws {
        try await twoUsers()
        let page = UIViewController()
        try await window(showing: page)
        RemediaProfiles.startUserID = "u2"
        RemediaProfiles.setPicture("21-koi-fish", for: "u2")
        UserDefaults.standard.set("kept", forKey: "recentSearchItems_user_u2")
        UserDefaults.standard.set(Data("{}".utf8), forKey: RemediaSeerr.accountKey + "_user_u2")
        KeychainHelper.set("cookies", forKey: RemediaSeerr.cookiesKey + "_user_u2")
        XCTAssertEqual(value(of: row("profileStart")), "name-u2", "premise: the app opens as that user")
        server.answers { asked in asked.path.hasSuffix("Sessions/Logout") ? (204, "") : nil }

        await RemediaProfileSettings.remove("u2", on: page)

        XCTAssertEqual(RemediaProfiles.all.map(\.id), ["u1"])
        XCTAssertEqual(server.asked("Sessions/Logout").map(\.token), ["token-u2"], "signed out on the server, with its own token")
        XCTAssertNil(keptToken("u2"))
        XCTAssertNil(UserDefaults.standard.object(forKey: "recentSearchItems_user_u2"))
        XCTAssertNil(UserDefaults.standard.object(forKey: RemediaSeerr.accountKey + "_user_u2"))
        XCTAssertNil(KeychainHelper.get(RemediaSeerr.cookiesKey + "_user_u2"))
        XCTAssertNil(RemediaProfiles.startUserID, "When the App Opens is back to asking")
        XCTAssertFalse(serverPage().map(\.id).contains("profile_u2"), "and the page no longer lists it")
        XCTAssertFalse(serverPage().map(\.id).contains("profileStart"), "with one user left there is nobody to ask about")
    }

    // MARK: - The limits, as rules

    /// `Localization/ParentalRatings` as a Jellyfin 12.4.0 answers it, trimmed. The inner keys of
    /// `RatingScore` are in small letters there, and "Unrated" has no value.
    private static let ratingTable = Data(#"""
    [{"Name":"Unrated"},
     {"Name":"G","Value":0,"RatingScore":{"score":0,"subScore":0}},
     {"Name":"TV-G","Value":0,"RatingScore":{"score":0,"subScore":0}},
     {"Name":"TV-Y","Value":0,"RatingScore":{"score":0,"subScore":0}},
     {"Name":"TV-Y7","Value":7,"RatingScore":{"score":7,"subScore":0}},
     {"Name":"PG","Value":10,"RatingScore":{"score":10,"subScore":0}},
     {"Name":"TV-PG","Value":10,"RatingScore":{"score":10,"subScore":0}},
     {"Name":"TV-PG-D","Value":10,"RatingScore":{"score":10,"subScore":1}},
     {"Name":"PG-13","Value":13,"RatingScore":{"score":13,"subScore":0}},
     {"Name":"TV-14","Value":14,"RatingScore":{"score":14,"subScore":0}},
     {"Name":"R","Value":17,"RatingScore":{"score":17,"subScore":0}},
     {"Name":"NC-17","Value":17,"RatingScore":{"score":17,"subScore":1}},
     {"Name":"TV-MA","Value":17,"RatingScore":{"score":17,"subScore":1}},
     {"Name":"21","Value":21,"RatingScore":{"score":21}}]
    """#.utf8)

    private func table() throws -> RemediaRatingTable { try RemediaRatingTable(parentalRatings: Self.ratingTable) }

    /// A user as `Users/Me` describes one, with `policy` as the inside of its `Policy`.
    private func user(_ policy: String, id: String = "u2", name: String = "kid") throws -> RemediaJellyfinUser {
        let json = #"{"Name":"\#(name)","ServerId":"srv","Id":"\#(id)","HasPassword":true,"Policy":{\#(policy)}}"#
        return try JellyfinJSON.decoder().decode(RemediaJellyfinUser.self, from: Data(json.utf8))
    }

    private func limits(_ policy: String) throws -> RemediaProfileLimits { try user(policy).limits }

    func test_limits_areReadFromUsersMe() throws {
        // The child of the measured server: nothing over PG, nothing unrated, one library kept from it.
        let kid = try user(#""IsAdministrator":false,"IsDisabled":false,"MaxParentalRating":10,"MaxParentalSubRating":null,"BlockUnratedItems":["Movie","Series"],"BlockedTags":[],"AllowedTags":[],"EnableAllFolders":false,"AccessSchedules":[]"#)
        XCTAssertEqual(kid.id, "u2")
        XCTAssertEqual(kid.name, "kid")
        XCTAssertNil(kid.pictureTag)
        XCTAssertEqual(kid.limits.maxScore, 10)
        XCTAssertNil(kid.limits.maxSubScore)
        XCTAssertEqual(kid.limits.blockUnrated, ["Movie", "Series"])
        XCTAssertFalse(kid.limits.allLibraries)
        XCTAssertFalse(kid.limits.isAdministrator)
        XCTAssertTrue(kid.limits.hasLimits)
        XCTAssertTrue(kid.limits.judgesTitles)

        // Kept out of some libraries and nothing else: not a user with limits.
        let adult = try limits(#""IsAdministrator":false,"BlockUnratedItems":[],"BlockedTags":[],"AllowedTags":[],"EnableAllFolders":false,"AccessSchedules":[]"#)
        XCTAssertFalse(adult.hasLimits)
        XCTAssertFalse(adult.judgesTitles)

        // Hours of its own: a user with limits, whose titles need no judging.
        let hours = try limits(#""EnableAllFolders":true,"AccessSchedules":[{"Id":1,"DayOfWeek":"Everyday","StartHour":8,"EndHour":20}]"#)
        XCTAssertTrue(hours.hasSchedule)
        XCTAssertTrue(hours.hasLimits)
        XCTAssertFalse(hours.judgesTitles)

        // An administrator, with a picture, as an entry of `Users` lists one.
        let json = #"{"Name":"prof","Id":"u1","PrimaryImageTag":"tag-1","Policy":{"IsAdministrator":true,"IsDisabled":true,"EnableAllFolders":true}}"#
        let admin = try JellyfinJSON.decoder().decode(RemediaJellyfinUser.self, from: Data(json.utf8))
        XCTAssertEqual(admin.pictureTag, "tag-1")
        XCTAssertTrue(admin.limits.isAdministrator)
        XCTAssertFalse(admin.limits.hasLimits)
        XCTAssertEqual(RemediaProfileLimits.none.hasLimits, false)

        // A user with no policy in the answer is one nothing is known of.
        let bare = try JellyfinJSON.decoder().decode(RemediaJellyfinUser.self, from: Data(#"{"Name":"x","Id":"u9"}"#.utf8))
        XCTAssertEqual(bare.limits, RemediaProfileLimits())
        XCTAssertTrue(bare.limits.hasLimits, "and is held to limits until the server says")
    }

    func test_aTitleIsAllowed_byItsStrictestRating_andOneWithNoRatingIsNot() throws {
        let table = try table()
        XCTAssertEqual(table.score(of: "PG-13"), .init(score: 13, sub: 0))
        XCTAssertEqual(table.score(of: "tv-ma"), .init(score: 17, sub: 1), "a name is found whatever its capitals")
        XCTAssertEqual(table.score(of: "21"), .init(score: 21, sub: 0))
        for name in ["NR", "", "Unrated", "XYZ"] { XCTAssertNil(table.score(of: name), name) }

        let pg = try limits(#""MaxParentalRating":10"#)
        func allowed(_ limits: RemediaProfileLimits, _ certifications: [String], series: Bool = false) -> Bool {
            limits.allows(certifications: certifications, keywords: [], isSeries: series, table: table)
        }
        XCTAssertTrue(allowed(pg, ["PG"]))
        XCTAssertTrue(allowed(pg, ["G", "PG"]))
        XCTAssertFalse(allowed(pg, ["PG", "R"]), "a film with several ratings is judged by its strictest")
        XCTAssertFalse(allowed(pg, ["PG-13"]))
        XCTAssertFalse(allowed(pg, []), "a title with no rating is left out")
        XCTAssertFalse(allowed(pg, ["NR"]))
        XCTAssertFalse(allowed(pg, ["XYZ"]), "a name the server's table does not have")
        XCTAssertFalse(allowed(pg, ["", "NR"]))
        // A release with no certification written, or an unrated cut, beside a rated one: the rated one counts.
        XCTAssertTrue(allowed(pg, ["PG", ""]))
        XCTAssertTrue(allowed(pg, ["PG", "NR"]))

        let pg13 = try limits(#""MaxParentalRating":13"#)
        XCTAssertTrue(allowed(pg13, ["PG-13"]))
        XCTAssertFalse(allowed(pg13, ["TV-14"], series: true), "TV-14 is 14, over a limit of 13")
        XCTAssertTrue(allowed(pg13, ["TV-PG"], series: true))

        // With no sub rating in the limit only the score counts; with one, both do.
        XCTAssertTrue(allowed(pg, ["TV-PG-D"], series: true))
        let pgPlain = try limits(#""MaxParentalRating":10,"MaxParentalSubRating":0"#)
        XCTAssertEqual(pgPlain.maxSubScore, 0)
        XCTAssertFalse(allowed(pgPlain, ["TV-PG-D"], series: true))
        XCTAssertTrue(allowed(pgPlain, ["TV-PG"], series: true))

        // A rating limit that cannot be read against a table lets nothing through.
        XCTAssertFalse(pg.allows(certifications: ["G"], keywords: [], isSeries: false, table: nil))

        // No limit at all: everything, rated or not, table or not.
        XCTAssertTrue(RemediaProfileLimits.none.allows(certifications: [], keywords: [], isSeries: false, table: nil))

        // Unrated films blocked, and no rating limit: a film needs a rating, any rating; a series needs none.
        let rated = try limits(#""BlockUnratedItems":["Movie"]"#)
        XCTAssertFalse(allowed(rated, []))
        XCTAssertFalse(allowed(rated, ["NR"]))
        XCTAssertTrue(allowed(rated, ["R"]))
        XCTAssertTrue(allowed(rated, [], series: true))
    }

    func test_tagRules_hideATitle_andAUserWithTagsOnlyNeedsNoRating() throws {
        let table = try table()
        let blocked = try limits(#""BlockedTags":["dinosaur","Superhero"]"#)
        XCTAssertTrue(blocked.hasLimits)
        XCTAssertTrue(blocked.judgesTitles)
        XCTAssertFalse(blocked.allows(certifications: ["PG-13"], keywords: ["Dinosaur", "island"], isSeries: false, table: table))
        XCTAssertFalse(blocked.allows(certifications: [], keywords: ["superhero"], isSeries: false, table: table))
        XCTAssertTrue(blocked.allows(certifications: [], keywords: ["island"], isSeries: false, table: table),
                      "tag rules alone ask for no rating")
        XCTAssertTrue(blocked.allows(certifications: [], keywords: [], isSeries: true, table: nil))

        let only = try limits(#""AllowedTags":["family"]"#)
        XCTAssertFalse(only.allows(certifications: ["G"], keywords: ["island"], isSeries: false, table: table))
        XCTAssertFalse(only.allows(certifications: ["G"], keywords: [], isSeries: false, table: table))
        XCTAssertTrue(only.allows(certifications: [], keywords: ["Family", "island"], isSeries: false, table: table))

        // A rating limit and a tag rule: both must hold.
        let both = try limits(#""MaxParentalRating":10,"BlockedTags":["dinosaur"]"#)
        XCTAssertFalse(both.allows(certifications: ["PG"], keywords: ["dinosaur"], isSeries: false, table: table))
        XCTAssertFalse(both.allows(certifications: ["R"], keywords: [], isSeries: false, table: table))
        XCTAssertTrue(both.allows(certifications: ["PG"], keywords: ["island"], isSeries: false, table: table))
    }

    func test_whatSeerrIsAskedFor_followsTheLimit() throws {
        let table = try table()
        typealias Ask = RemediaProfileLimits.SeerrAsk
        XCTAssertEqual(RemediaProfileLimits.none.seerrAsk(films: true, table: table), Ask.everything)
        XCTAssertEqual(RemediaProfileLimits.none.seerrAsk(films: false, table: nil), Ask.everything)

        let pg = try limits(#""MaxParentalRating":10"#)
        XCTAssertEqual(pg.seerrAsk(films: true, table: table), Ask.between("G", "PG"))
        XCTAssertEqual(pg.seerrAsk(films: false, table: table), Ask.between("TV-Y", "TV-PG"))

        let pg13 = try limits(#""MaxParentalRating":13"#)
        XCTAssertEqual(pg13.seerrAsk(films: true, table: table), Ask.between("G", "PG-13"))
        XCTAssertEqual(pg13.seerrAsk(films: false, table: table), Ask.between("TV-Y", "TV-PG"), "TV-14 is 14")

        // R with nothing said of sub ratings takes NC-17 and TV-MA with it, as the server does;
        // R with the sub rating at 0 stops at R and TV-14.
        let r = try limits(#""MaxParentalRating":17"#)
        XCTAssertEqual(r.seerrAsk(films: true, table: table), Ask.between("G", "NC-17"))
        XCTAssertEqual(r.seerrAsk(films: false, table: table), Ask.between("TV-Y", "TV-MA"))
        let rPlain = try limits(#""MaxParentalRating":17,"MaxParentalSubRating":0"#)
        XCTAssertEqual(rPlain.seerrAsk(films: true, table: table), Ask.between("G", "R"))
        XCTAssertEqual(rPlain.seerrAsk(films: false, table: table), Ask.between("TV-Y", "TV-14"))

        // The lowest limit there is: G and TV-G. TV-Y7 lies between TV-Y and TV-G in Seerr's
        // order, and each title is still judged by itself.
        let g = try limits(#""MaxParentalRating":0"#)
        XCTAssertEqual(g.seerrAsk(films: true, table: table), Ask.between("G", "G"))
        XCTAssertEqual(g.seerrAsk(films: false, table: table), Ask.between("TV-Y", "TV-G"))

        XCTAssertEqual(pg.seerrAsk(films: true, table: nil), Ask.nothing, "a limit with no table to read it by")

        // Unrated titles blocked, and no rating limit: only rated titles are asked for, of that kind.
        let rated = try limits(#""BlockUnratedItems":["Movie"]"#)
        XCTAssertEqual(rated.seerrAsk(films: true, table: table), Ask.between("G", "NC-17"))
        XCTAssertEqual(rated.seerrAsk(films: false, table: table), Ask.everything)

        // Tag rules alone cannot be asked of Seerr: everything is asked for, and each title judged.
        let tags = try limits(#""BlockedTags":["dinosaur"]"#)
        XCTAssertEqual(tags.seerrAsk(films: true, table: table), Ask.everything)
    }

    // MARK: - Seerr's titles, held to a user's limits

    private func seerrTitle(_ id: Int, film: Bool = true, status: Int? = nil) -> RemediaSeerrTitle {
        RemediaSeerrTitle(tmdb: id, isFilm: film, title: "Title \(id)", released: nil, overview: nil, posterPath: nil, backdropPath: nil,
                          popularity: 0, rating: nil, status: status, tvdb: nil, imdb: nil, votes: nil)
    }

    /// A film as Seerr describes one: the certificate of each of its United States releases.
    private nonisolated static func described(rated: [String]) -> RemediaSeerrDetails? {
        let releases = rated.map { #"{"certification":"\#($0)"}"# }.joined(separator: ",")
        let json = #"{"id":1,"title":"A Film","releases":{"results":[{"iso_3166_1":"US","release_dates":[\#(releases)]}]},"keywords":[]}"#
        return try? JSONDecoder().decode(RemediaSeerrDetails.self, from: Data(json.utf8))
    }

    private func rule(_ policy: String?, films: Bool = true, series: Bool = true) throws -> RemediaSeerrLimits.Rule {
        .init(user: "kid", limits: try policy.map(limits) ?? .none, table: try table(), films: films, series: series)
    }

    /// Every list Seerr sends passes through `shown`. So a place that asks Seerr for a list and
    /// does not have it judged shows a user with limits nothing of it, never all of it.
    func test_aSeerrListNobodyJudged_showsAUserWithLimitsNothing() async throws {
        let held = RemediaSeerrLimits()
        let titles = [seerrTitle(1), seerrTitle(2), seerrTitle(3, film: false), seerrTitle(4, status: 5), seerrTitle(5)]
        XCTAssertEqual(held.shown(titles), titles, "with no rule, every title")
        XCTAssertFalse(held.judges)

        XCTAssertTrue(held.set(try rule(#""MaxParentalRating":10"#)))
        XCTAssertTrue(held.judges)
        XCTAssertEqual(held.shown(titles).map(\.tmdb), [4],
                       "nobody judged them. The one Seerr says is on the server is the server's to judge: its own item, or left out")

        let asked = Numbers()
        await held.judge(titles) { title in
            asked.add(title.tmdb)
            switch title.tmdb {
            case 1: return Self.described(rated: ["PG"])
            case 2: return Self.described(rated: ["R"])
            case 3: return Self.described(rated: ["TV-G"])
            default: return nil   // Seerr could not say
            }
        }
        XCTAssertEqual(held.shown(titles).map(\.tmdb), [1, 3, 4], "what was judged allowed, and nothing Seerr could not describe")
        XCTAssertEqual(asked.all.sorted(), [1, 2, 3, 5], "Seerr is asked nothing about a title that is on the server")
        XCTAssertFalse(held.isJudging)

        // A verdict is kept for the session: a second list asks only about what is not known.
        await held.judge(titles) { title in
            asked.add(title.tmdb)
            return nil
        }
        XCTAssertEqual(asked.all.sorted(), [1, 2, 3, 5, 5], "only the one Seerr could not describe is asked about again")

        // The same rule set again keeps what was judged. Another starts with nothing judged.
        XCTAssertFalse(held.set(try rule(#""MaxParentalRating":10"#)))
        XCTAssertEqual(held.shown(titles).map(\.tmdb), [1, 3, 4])
        XCTAssertTrue(held.set(try rule(#""MaxParentalRating":13"#)))
        XCTAssertEqual(held.shown(titles).map(\.tmdb), [4])
        XCTAssertTrue(held.set(nil))
        XCTAssertEqual(held.shown(titles), titles)
    }

    /// Over plain http away from home, Seerr's answers could be changed on the way: a user whose
    /// titles are judged is then shown none of Seerr's, and asks for none.
    func test_aSeerrOverPlainHttpAwayFromHome_showsAUserWithLimitsNothingItJudged() async throws {
        let held = RemediaSeerrLimits()
        var untrusted = try rule(#""MaxParentalRating":10"#)
        untrusted.trusted = false
        held.set(untrusted)
        let titles = [seerrTitle(1), seerrTitle(4, status: 5)]
        await held.judge(titles) { _ in Self.described(rated: ["PG"]) }
        XCTAssertEqual(held.shown(titles).map(\.tmdb), [4], "only the server's own")
        XCTAssertFalse(held.mayRequest("1", isFilm: true))
        XCTAssertFalse(held.judged(try XCTUnwrap(Self.described(rated: ["PG"])), of: "1", isSeries: false))

        // Which addresses are trusted: https, or a server at home.
        try signedIn("u1", limits: try limits(#""MaxParentalRating":10"#))
        defer { UserDefaults.standard.removeObject(forKey: RemediaSeerr.addressKey); RemediaSeerrLimits.shared.set(nil) }
        for (address, trusted) in [("http://seerr.example.com:5055", false), ("https://seerr.example.com", true),
                                   ("http://192.168.1.100:5055", true)] {
            UserDefaults.standard.set(address, forKey: RemediaSeerr.addressKey)
            RemediaSeerr.holdToLimits()
            XCTAssertEqual(RemediaSeerrLimits.shared.rule?.trusted, trusted, address)
        }
    }

    func test_whatSeerrDoesNotLetAUserAskFor_isNotShown_andARequestNeedsATitleJudgedAllowed() throws {
        let held = RemediaSeerrLimits()
        let titles = [seerrTitle(1), seerrTitle(2, film: false), seerrTitle(3, film: false, status: 4)]
        held.set(try rule(nil, series: false))
        XCTAssertFalse(held.judges, "no title needs judging: Seerr's own word decides")
        XCTAssertEqual(held.shown(titles).map(\.tmdb), [1, 3], "films, and the series that is on the server")
        XCTAssertTrue(held.mayRequest("movie:1", isFilm: true))
        XCTAssertFalse(held.mayRequest("tv:2", isFilm: false))
        XCTAssertEqual(held.asks(films: false), .everything)
        held.set(try rule(nil, films: false, series: false))
        XCTAssertEqual(held.shown(titles).map(\.tmdb), [3])

        held.set(try rule(#""MaxParentalRating":10"#))
        XCTAssertFalse(held.mayRequest("movie:1", isFilm: true), "nobody judged it")
        XCTAssertTrue(held.judged(try XCTUnwrap(Self.described(rated: ["PG"])), of: "movie:1", isSeries: false))
        XCTAssertTrue(held.mayRequest("movie:1", isFilm: true))
        XCTAssertFalse(held.judged(try XCTUnwrap(Self.described(rated: ["R"])), of: "movie:2", isSeries: false))
        XCTAssertFalse(held.mayRequest("movie:2", isFilm: true))
        XCTAssertEqual(held.shown([seerrTitle(1), seerrTitle(2)]).map(\.tmdb), [1], "a title's own page judges it too")
        XCTAssertEqual(held.asks(films: true), .between("G", "PG"))

        held.set(nil)
        XCTAssertTrue(held.mayRequest("movie:2", isFilm: true))
        XCTAssertTrue(held.judged(try XCTUnwrap(Self.described(rated: ["R"])), of: "movie:2", isSeries: false))
        XCTAssertEqual(held.asks(films: true), .everything)
    }

    /// A limit is a score of the server's own table. A user whose titles are judged sees nothing
    /// of Seerr's that needs a rating until the table is known, so it is kept for the next start.
    func test_theRatingTable_isReadForAUserWhoseTitlesAreJudged_andKeptForTheNextStart() async throws {
        try signedIn("u1")
        let table = String(decoding: Self.ratingTable, as: UTF8.self)
        let policy = Numbers()   // 1 once the server says the user has limits
        server.answers { asked in
            if asked.path.hasSuffix("Users/Me") {
                return (200, Self.userJSON("u1", policy: policy.all.isEmpty ? #""IsAdministrator":true"# : Self.kidPolicy))
            }
            return asked.path.hasSuffix("Localization/ParentalRatings") ? (200, table) : nil
        }

        await RemediaProfiles.refreshActive()
        XCTAssertTrue(server.asked("Localization/ParentalRatings").isEmpty, "a user with no limits needs no table")
        XCTAssertNil(RemediaProfiles.ratingTable)

        policy.add(1)
        await RemediaProfiles.refreshActive()
        XCTAssertEqual(RemediaProfiles.ratingTable?.score(of: "PG"), .init(score: 10, sub: 0))
        XCTAssertEqual(server.asked("Localization/ParentalRatings").last?.token, "token-u1")

        server.answers { _ in nil }
        await RemediaProfiles.refreshActive()
        XCTAssertNotNil(RemediaProfiles.ratingTable, "kept: it is known though the server cannot be reached")

        RemediaProfiles.forgetAll()
        XCTAssertNil(RemediaProfiles.ratingTable, "and forgotten with the users")
    }

    /// Both users are users of one Seerr too. Its titles are held to the limits of whoever is
    /// watching from the moment that user is the sign-in.
    func test_aSwitch_putsTheSeerrSessionAway_andHoldsSeerrToTheNewUsersLimits() async throws {
        try await twoUsers(policy: Self.kidPolicy)
        RemediaProfiles.keep(ratingTable: Self.ratingTable)
        server.answers { asked in
            guard asked.path.hasSuffix("Users/Me") else { return nil }
            return asked.token == "token-u2" ? (200, Self.userJSON("u2", policy: Self.kidPolicy)) : (200, Self.userJSON("u1"))
        }
        XCTAssertNil(RemediaSeerrLimits.shared.rule, "premise: the first user has no limits")
        let putAway = expectation(forNotification: RemediaSeerr.changedNotification, object: nil)
        putAway.assertForOverFulfill = false

        let entered = await RemediaProfileGate.shared.enter("u2")

        XCTAssertEqual(entered, .entered)
        await fulfillment(of: [putAway], timeout: 1)
        let rule = try XCTUnwrap(RemediaSeerrLimits.shared.rule, "Seerr's titles are held to the child's limits")
        XCTAssertEqual(rule.user, "u2")
        XCTAssertEqual(rule.limits.maxScore, 10)
        XCTAssertNotNil(rule.table)

        _ = await RemediaProfileGate.shared.enter("u1")
        XCTAssertNil(RemediaSeerrLimits.shared.rule, "and to nothing once the first user is back")
    }
}

/// What a closure that runs off the main actor was handed.
private nonisolated final class Numbers: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Int] = []
    func add(_ value: Int) { lock.withLock { values.append(value) } }
    var all: [Int] { lock.withLock { values } }
}

/// The tag of each user's picture on a stand-in server. Every upload the server takes has a tag of its own.
private nonisolated final class Tags: @unchecked Sendable {
    private let lock = NSLock()
    private var tags: [String: String]
    private var taken = 0
    init(_ tags: [String: String]) { self.tags = tags }
    func now(_ user: String) -> String? { lock.withLock { tags[user] } }
    func set(_ tag: String?, for user: String) { lock.withLock { tags[user] = tag } }
    func took(from user: String) { lock.withLock { taken += 1; tags[user] = "sent-\(taken)" } }
}

/// What the log was told.
private final class Lines {
    var all: [String] = []
}

/// Holds a request back until a test lets it go.
private nonisolated final class Held: @unchecked Sendable {
    private let lock = NSLock()
    private var seen = 0, waiting = false, released = false
    private var resume: CheckedContinuation<Void, Never>?
    func isFirst() -> Bool { lock.withLock { seen += 1; return seen == 1 } }
    var isWaiting: Bool { lock.withLock { waiting } }
    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let go = lock.withLock { () -> Bool in
                if released { return true }
                waiting = true
                resume = continuation
                return false
            }
            if go { continuation.resume() }
        }
    }
    func release() {
        let waiter = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            released = true
            defer { resume = nil }
            return resume
        }
        waiter?.resume()
    }
}

/// A stand-in Jellyfin server that sees whose token a request carries. It answers by a closure;
/// nil is a server that cannot be reached.
private nonisolated final class ProfileServer: @unchecked Sendable {
    nonisolated struct Asked: Sendable {
        let method: String
        let path: String
        let token: String?
        let query: [String: String]
        /// The text values of a JSON body, by key.
        let body: [String: String]
        /// What the request says its body is, and the body as it was sent.
        let type: String?
        let sent: Data
    }

    private let lock = NSLock()
    private var log: [Asked] = []
    private var answerer: @Sendable (Asked) -> (Int, String)? = { _ in nil }
    private var paused: Duration = .zero

    /// How long every answer waits before it is given: a server that takes its time.
    var pause: Duration {
        get { lock.withLock { paused } }
        set { lock.withLock { paused = newValue } }
    }

    func answers(_ answerer: @escaping @Sendable (Asked) -> (Int, String)?) {
        lock.withLock { self.answerer = answerer }
    }

    var asked: [Asked] { lock.withLock { log } }

    func asked(_ suffix: String) -> [Asked] { asked.filter { $0.path.hasSuffix(suffix) } }

    var transport: JellyfinClient.Transport {
        { [self] request in
            let header = request.value(forHTTPHeaderField: "Authorization") ?? ""
            let token = header.range(of: #"Token="[^"]*""#, options: .regularExpression)
                .map { String(header[$0].dropFirst(#"Token=""#.count).dropLast()) }
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let json = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any] ?? [:]
            let asked = Asked(method: request.httpMethod ?? "GET", path: request.url!.path, token: token,
                              query: Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 }),
                              body: json.compactMapValues { $0 as? String },
                              type: request.value(forHTTPHeaderField: "Content-Type"), sent: request.httpBody ?? Data())
            let answer = lock.withLock { () -> (Int, String)? in
                log.append(asked)
                return answerer(asked)
            }
            let wait = pause
            if wait > .zero { try await Task.sleep(for: wait) }
            guard let (status, body) = answer else { throw URLError(.cannotConnectToHost) }
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }
}

// MARK: - The picked face, carried into the closed sidebar

extension RemediaProfilesTests {
    /// A stand-in for the closed sidebar's picture, on a page of the app's window.
    private func appWithAPicture(at frame: CGRect = CGRect(x: 96, y: 52, width: 62, height: 62)) async throws -> (UIWindow, UIView) {
        let home = UIViewController()
        let picture = UIView(frame: frame)
        home.view.addSubview(picture)
        let app = try await window(showing: home)
        RemediaProfileCarry.face = picture
        RemediaMotion.isReduced = { false }
        addTeardownBlock { @MainActor in
            RemediaProfileCarry.face = nil
            RemediaMotion.isReduced = { UIAccessibility.isReduceMotionEnabled }
        }
        return (app, picture)
    }

    private func pickedOver(_ app: UIWindow, _ userID: String) async throws -> (RemediaProfileGate, UIWindow, CGRect) {
        let gate = aGate()
        addTeardownBlock { @MainActor in gate.uncover() }
        gate.cover(app)
        gate.arm(testRun: false)
        let over = try XCTUnwrap(gate.window)
        let screen = try XCTUnwrap(over.rootViewController as? RemediaWhoIsWatchingViewController)
        let face = try XCTUnwrap(screen.faces.first { $0.userID == userID })
        let outcome = await gate.picked(userID)
        XCTAssertEqual(outcome, .entered)
        // The face as it is drawn when the carry begins: marked, so larger than at rest.
        let start = face.picture.convert(face.picture.bounds, to: over)
        return (gate, over, start)
    }

    func test_aPickedFace_isCarriedFromWhosWatching_intoTheClosedSidebarsPicture() async throws {
        try await twoUsers()
        let (app, picture) = try await appWithAPicture()

        let (_, over, start) = try await pickedOver(app, "u2")

        let copy = try XCTUnwrap(RemediaProfileCarry.flying, "a copy of the face is on its way")
        XCTAssertTrue(copy.isDescendant(of: over), "over the app")
        XCTAssertFalse(copy.isDescendant(of: try XCTUnwrap(over.rootViewController?.view)), "and not in the screen that fades")
        XCTAssertFalse(copy.isUserInteractionEnabled, "it takes no press")
        XCTAssertEqual(copy.center.x, start.midX, accuracy: 1, "it leaves from the face")
        XCTAssertEqual(copy.bounds.width, start.width, accuracy: 1)
        let lands = copy.convert(copy.bounds, to: nil), stands = picture.convert(picture.bounds, to: nil)
        XCTAssertEqual(lands.midX, stands.midX, accuracy: 1, "and lands on the sidebar's picture")
        XCTAssertEqual(lands.midY, stands.midY, accuracy: 1)
        XCTAssertEqual(lands.width, stands.width, accuracy: 1)
        XCTAssertEqual(picture.alpha, 0, "one face is seen to move")
        XCTAssertTrue(app.isKeyWindow, "the remote is Home's meanwhile")

        await eventually("the copy is gone at its end") { copy.superview == nil }
        XCTAssertEqual(picture.alpha, 1)
    }

    func test_pickingWhoeverIsWatchingAlready_carriesNothing() async throws {
        try await twoUsers()
        let (app, picture) = try await appWithAPicture()
        let watching = try XCTUnwrap(JellyfinSession.account?.userID)

        _ = try await pickedOver(app, watching)

        XCTAssertNil(RemediaProfileCarry.flying, "nothing changed: nothing travels")
        XCTAssertEqual(picture.alpha, 1)
    }

    func test_aSidebarPictureThatIsNotOnScreen_isNotTravelledTo() async throws {
        try await twoUsers()
        let (app, picture) = try await appWithAPicture()
        picture.superview?.isHidden = true

        _ = try await pickedOver(app, "u2")

        XCTAssertNil(RemediaProfileCarry.flying, "the capsule is hidden: nothing travels")
        XCTAssertEqual(picture.alpha, 1)
    }

    func test_whereAPictureShows() async throws {
        let (app, picture) = try await appWithAPicture()
        XCTAssertTrue(RemediaProfileCarry.shows(picture))
        picture.alpha = 0
        XCTAssertFalse(RemediaProfileCarry.shows(picture), "faded out")
        picture.alpha = 1
        picture.superview?.alpha = 0
        XCTAssertFalse(RemediaProfileCarry.shows(picture), "in a view faded out")
        picture.superview?.alpha = 1
        picture.frame.origin.x = -500
        XCTAssertFalse(RemediaProfileCarry.shows(picture), "off the screen")
        picture.frame.origin.x = 96
        app.isHidden = true
        XCTAssertFalse(RemediaProfileCarry.shows(picture), "in a window not shown")
        app.isHidden = false
        picture.removeFromSuperview()
        XCTAssertFalse(RemediaProfileCarry.shows(picture), "in no window")
    }

    func test_withReduceMotion_theSidebarsPictureIsLitBriefly_andNothingTravels() async throws {
        try await twoUsers()
        let (app, picture) = try await appWithAPicture()
        RemediaMotion.isReduced = { true }

        _ = try await pickedOver(app, "u2")

        XCTAssertNil(RemediaProfileCarry.flying)
        XCTAssertGreaterThan(picture.layer.borderWidth, 0, "the picture is lit")
        await eventually("and put out again", within: 3) { picture.layer.borderWidth == 0 }
        XCTAssertEqual(picture.alpha, 1)
    }
}

// MARK: - Links

extension RemediaProfilesTests {
    /// A play link from any app opens the title's page, not the player, while a profile with
    /// limits is watching: somebody has to press Play there, where the page is the profile's own.
    func test_aPlayLink_opensTheTitlesPage_forAProfileWithLimits() async throws {
        let server = "jellyfin:links-test"
        let stub = StubMediaProvider(id: server, kind: .jellyfin)
        stub.detailResultFor = { ref in
            MediaItemDetail(item: JellyfinFixtures.mediaItem(ref.itemID, providerID: server), tagline: nil, genres: [], studios: [],
                            cast: [], directors: [], writers: [], chapters: [], mediaSources: [], trailerURL: nil,
                            contentRating: nil, nextEpisode: nil, collections: [])
        }
        for (limits, action) in [(RemediaProfileLimits.none, RemediaLink.Action.play),
                                 (try limits(#""MaxParentalRating":10"#), .detail)] {
            try signedIn("u1", limits: limits)
            let handler = DeepLinkHandler()
            handler.provider = { id in id == server ? stub : nil }
            handler.isShellReady = true
            await handler.handle(RemediaLink(.play, ratingKey: "9", server: server, startOffset: 12))?.value
            XCTAssertEqual(handler.pendingProviderLink?.action, action)
            XCTAssertEqual(handler.pendingProviderLink?.startOffset, action == .play ? 12 : nil)
        }
    }
}
