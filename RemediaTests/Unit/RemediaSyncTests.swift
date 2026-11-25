// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSyncTests.swift
//  Remedia
//
//  iCloud Sync as the Apple TV app has it. Every test here runs the app's own `CloudSync`
//  against a stand-in for iCloud (`RemediaCloud`): no test reaches Apple, and a test run has no
//  iCloud of its own accord.
//

import CloudKit
import XCTest
@testable import Remedia

/// iCloud's record of sign-ins, as a test wants it to answer.
@MainActor
private final class FakeICloud: RemediaCloud.Vault {
    /// Whether the Apple TV has an iCloud account CloudKit may use. nil: iCloud has not answered yet.
    var account: Bool?
    var stored = SyncedAccounts()
    /// What iCloud answers a save with, where it refuses one.
    var refusal: Error?
    private(set) var saves = 0
    /// How often it was asked whether the Apple TV has an account.
    private(set) var accountAsks = 0

    func accountAvailable() async -> Bool {
        accountAsks += 1
        while account == nil { try? await Task.sleep(for: .milliseconds(5)) }
        return account ?? false
    }

    func accountIdentity() async -> String? { "an-apple-account" }

    /// What iCloud answers a read with, where it will not give the record.
    var unreadable: Error?
    private(set) var fetches = 0

    func fetch() async throws -> VaultSnapshot {
        fetches += 1
        if let unreadable { throw unreadable }
        return VaultSnapshot(accounts: stored, token: nil)
    }

    func save(_ accounts: SyncedAccounts, over snapshot: VaultSnapshot) async throws -> VaultSaveResult {
        if let refusal { throw refusal }
        saves += 1
        stored = accounts
        return .saved
    }
}

/// What the stand-in server was asked.
private final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [URLRequest] = []
    func add(_ request: URLRequest) { lock.withLock { requests.append(request) } }
    var all: [URLRequest] { lock.withLock { requests } }
}

/// Whether Remedia was signed in on this Apple TV before, as one test sees it.
private final class FakeMark: RemediaCloud.Mark {
    private(set) var isSet = false
    func set() { isSet = true }
}

/// The made-up Jellyfin server for the one caller that cannot be handed a server:
/// `SyncedAccountKind.jellyfin` takes a sign-in through `URLSession.shared`. It answers at the
/// made-up address only, and says yes, so a sign-in that is tried is taken.
private final class DenServer: URLProtocol, @unchecked Sendable {
    static let asked = Asked()

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "127.0.0.1" && request.url?.port == 9
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.asked.add(request)
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"Id":"u1","Name":"alex"}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}

@MainActor
final class RemediaSyncTests: XCTestCase {
    private var iCloud: FakeICloud!
    private var store: FakeKeyValueStore!
    /// The app's own class, with a sync of the test's own: what one test does is gone with it.
    private var sync: CloudSync!
    /// What Remedia's screens read when no test has handed them a sync.
    private var appsOwnSync: CloudSync!
    private var animationsWereOn = true

    /// Everything iCloud Sync keeps on the device, and the settings these tests set.
    private static let touched = [
        SyncCatalog.enabledKey, SyncCatalog.stateKey, SyncCatalog.accountStateKey, SyncCatalog.accountPrintKey,
        SyncCatalog.heldKey, "autoplayCountdown", "photoSlidePlaysClips", JellyfinSession.accountKey,
    ]

    /// A made-up sign-in. Its server is a closed port of this machine: nothing a test starts can leave the Mac.
    private static let alex = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "sync-tests",
                                                      serverName: "Den", userID: "u1", userName: "alex")
    /// A sign-in to another made-up server.
    private static let sam = JellyfinSession.Account(serverURL: alex.serverURL, serverID: "sync-tests-other", serverName: "Attic",
                                                     userID: "u0", userName: "sam")

    override func setUp() async throws {
        try await super.setUp()
        let defaults = UserDefaults.standard
        let was = Self.touched.map { ($0, defaults.object(forKey: $0)) }
        Self.touched.forEach(defaults.removeObject(forKey:))
        let vaultWas = RemediaCloud.vault
        let storeWas = RemediaCloud.store
        let syncWas = RemediaCloud.sync
        appsOwnSync = syncWas
        // A token that a run which died left for the made-up server would read as a sign-in kept from before.
        KeychainHelper.delete(CredentialScope.server(providerID: Self.alex.providerID).keychainKey)
        let noteWas = RemediaSyncReport.note
        let seerrNoteWas = RemediaSeerr.note
        let markWas = RemediaCloud.signedInHere
        RemediaCloud.signedInHere = FakeMark()
        let iCloud = FakeICloud(), store = FakeKeyValueStore()
        self.iCloud = iCloud
        self.store = store
        RemediaCloud.vault = { iCloud }
        RemediaCloud.store = { store }
        RemediaSyncReport.shared.forget()
        let sync = CloudSync()
        self.sync = sync
        RemediaCloud.sync = sync
        animationsWereOn = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        addTeardownBlock { @MainActor [animationsWereOn] in
            // An answer still awaited ends, and the sync is off before what it was handed goes.
            iCloud.account = iCloud.account ?? false
            sync.setEnabled(false)
            RemediaCloud.vault = vaultWas
            RemediaCloud.store = storeWas
            RemediaCloud.sync = syncWas
            RemediaSyncReport.note = noteWas
            RemediaSeerr.note = seerrNoteWas
            RemediaCloud.signedInHere = markWas
            RemediaSyncReport.shared.forget()
            for (key, value) in was { defaults.set(value, forKey: key) }
            UIView.setAnimationsEnabled(animationsWereOn)
        }
    }

    // MARK: - A test run has no iCloud

    /// The app's own iCloud is Apple's. A test that forgot to hand `CloudSync` a stand-in would
    /// ask CloudKit about the simulator's Apple account and write the simulator's key-value store.
    func test_aTestRun_hasNoICloud_unlessATestHandsItOne() async {
        let vault = RemediaCloud.appVault()
        let store = RemediaCloud.appStore()
        XCTAssertFalse(vault is AccountVault, "CloudKit's own vault, in a test run")
        XCTAssertFalse(store is UbiquitousKeyValueStore, "iCloud's own key-value store, in a test run")
        let hasAccount = await vault.accountAvailable()
        XCTAssertFalse(hasAccount, "and it says the device has no iCloud account, so nothing is ever read or saved")
        XCTAssertFalse(RemediaCloud.appMark() is RemediaKeychainMark, "the Keychain's own mark, in a test run")
    }

    /// A test run's key-value store is kept in memory and is empty each time it is handed out,
    /// while what the settings last agreed with a store is kept on the simulator. Left there, the
    /// next switch-on read every setting as one removed on another device, and removed it here.
    func test_inATestRun_iCloudSyncSwitchedOnAgain_keepsThisAppleTVsSettings() {
        RemediaCloud.store = RemediaCloud.appStore
        let sync = CloudSync()
        let defaults = UserDefaults.standard
        // Where this test fails, every synced setting the simulator holds was removed, not the one it looks at: they are put back.
        let domain = Bundle.main.bundleIdentifier ?? ""
        let held = defaults.persistentDomain(forName: domain) ?? [:]
        addTeardownBlock { @MainActor in
            sync.setEnabled(false)
            // By what the settings themselves hold: a removed setting that has a default still reads as set.
            let left = defaults.persistentDomain(forName: domain) ?? [:]
            for (key, value) in held where left[key] == nil { defaults.set(value, forKey: key) }
        }
        UserDefaults.standard.set(15, forKey: "autoplayCountdown")

        sync.setEnabled(true)
        sync.setEnabled(false)
        sync.setEnabled(true)

        XCTAssertEqual(UserDefaults.standard.object(forKey: "autoplayCountdown") as? Int, 15, "switched on again, the setting was removed")
    }

    // MARK: - The record type CloudKit has to know

    /// A store-signed build saves the record in CloudKit's Production environment, which takes only
    /// a record type that was deployed there. `CloudKit/schema.ckdb` is what is deployed: the
    /// record it describes has to be one the vault reads, with the sign-ins in an encrypted field.
    func test_aRecordShapedAsTheSchemaFileSays_isOneTheVaultReads() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CloudKit/schema.ckdb")
        let schema = try String(contentsOf: file, encoding: .utf8)
        let types = schema.components(separatedBy: "RECORD TYPE ").dropFirst()
        XCTAssertEqual(types.count, 1, "one record carries every sign-in")
        let type = try XCTUnwrap(types.first)
        let name = String(type.prefix { !$0.isWhitespace && $0 != "(" })
        let body = try XCTUnwrap(type.components(separatedBy: "(").dropFirst().first?.components(separatedBy: ");").first)
        var fields: [String: String] = [:]
        for entry in body.components(separatedBy: ",") {
            let words = entry.split(whereSeparator: \.isWhitespace).map(String.init)
            guard words.count >= 2, words[0] != "GRANT" else { continue }
            fields[words[0]] = words.dropFirst().joined(separator: " ")
        }
        XCTAssertEqual(fields, ["payload": "ENCRYPTED BYTES", "version": "INT64"])

        let accounts = SyncedAccounts(entries: [.init(id: "jellyfin:abc", kind: "jellyfin", identity: nil,
                                                      updatedAt: Date(timeIntervalSince1970: 5), deleted: false, body: Data("{}".utf8))])
        let record = CKRecord(recordType: name, recordID: CKRecord.ID(recordName: "accounts-v1"))
        for (field, kind) in fields {
            switch kind {
            case "ENCRYPTED BYTES": record.encryptedValues[field] = try JSONEncoder().encode(accounts)
            case "INT64": record[field] = accounts.version
            default: XCTFail("\(field) is \(kind), which the vault writes nowhere")
            }
        }
        XCTAssertEqual(try AccountVault.accounts(from: record), accounts)
    }

    // MARK: - Settings ride iCloud's key-value store

    /// The settings half needs nothing at Apple: switched on, a setting made here goes to iCloud's
    /// store, and one that is there comes in.
    func test_switchingICloudSyncOn_putsASettingOfThisAppleTVInICloud_andTakesOneThatIsThere() {
        UserDefaults.standard.set(15, forKey: "autoplayCountdown")
        store.values["photoSlidePlaysClips"] = true

        sync.setEnabled(true)

        XCTAssertEqual(store.values["autoplayCountdown"] as? Int, 15, "this Apple TV's setting is in iCloud's store")
        XCTAssertEqual(UserDefaults.standard.object(forKey: "photoSlidePlaysClips") as? Bool, true, "and iCloud's is here")
    }

    // MARK: - The Settings row

    /// The row used to read what iCloud last answered, and iCloud is only asked once the switch is
    /// on: the row still said Off after the press that switched it on, and the press after that
    /// switched it off again.
    func test_iCloudSyncsRow_saysOn_fromThePressThatSwitchesItOn() throws {
        XCTAssertEqual(try syncRow().valueText, "Off")

        try press(syncRow())

        XCTAssertTrue(sync.isEnabled)
        XCTAssertEqual(try syncRow().valueText, "On", "iCloud has not answered yet, and the switch is on")
    }

    func test_iCloudSyncsRow_saysOff_fromThePressThatSwitchesItOff() async throws {
        iCloud.account = true
        try press(syncRow())
        await eventually { self.sync.status == .on }

        try press(syncRow())

        XCTAssertFalse(sync.isEnabled)
        XCTAssertEqual(try syncRow().valueText, "Off")
    }

    /// iCloud answers after the press. The page that is open redraws the row then, with no press.
    func test_iCloudSyncsRow_onTheOpenPage_followsWhatICloudAnswers() async throws {
        let page = SettingsPageViewController(page: .root)
        try await show(page)
        let index = try XCTUnwrap(SettingsContent.remediaRows(for: .root).firstIndex { $0.id == "iCloudSync" })
        let shown = { self.words(in: page.collectionView.cellForItem(at: IndexPath(item: index, section: 0))) }
        XCTAssertEqual(Set(shown()), ["iCloud Sync", "Off"])

        page.collectionView(page.collectionView, didSelectItemAt: IndexPath(item: index, section: 0))
        XCTAssertEqual(Set(shown()), ["iCloud Sync", "On"], "at the press")

        iCloud.account = false
        await eventually { !shown().contains("On") }
        XCTAssertEqual(Set(shown()), ["iCloud Sync", "Sign in to iCloud on this device"],
                       "iCloud said the Apple TV has no account, and the open page says so")
    }

    /// A store-signed build saves the record of sign-ins in CloudKit's Production environment,
    /// which refuses a record type nobody deployed there (reported as CKError 12). The row used
    /// to go on saying On.
    func test_iCloudSyncsRow_saysSettingsOnly_whileICloudRefusesTheSignIns() async throws {
        try await signedInToJellyfin()
        iCloud.account = true
        iCloud.refusal = CKError(.invalidArguments)

        try press(syncRow())
        await eventually { (try? self.syncRow().valueText) == "On, Settings Only" }

        XCTAssertEqual(try syncRow().valueText, "On, Settings Only")
        XCTAssertEqual(iCloud.saves, 0)
    }

    func test_iCloudSyncsRow_saysOn_onceICloudHasTheSignIn() async throws {
        try await signedInToJellyfin()
        iCloud.account = true

        try press(syncRow())
        await eventually { self.iCloud.saves == 1 && RemediaSyncReport.shared.signIns == .inStep }

        XCTAssertEqual(iCloud.stored.entries.map(\.kind), ["jellyfin"], "the sign-in is in iCloud's record")
        XCTAssertEqual(RemediaSyncReport.shared.signIns, .inStep)
        XCTAssertEqual(try syncRow().valueText, "On")
    }

    /// Switched off and on again, the row says On until iCloud has answered the new press: what
    /// an earlier look came to says nothing of the next one.
    func test_iCloudSyncsRow_switchedOffAndOnAgain_saysOn_untilICloudAnswersAgain() async throws {
        try await signedInToJellyfin()
        iCloud.account = true
        iCloud.refusal = CKError(.invalidArguments)
        try press(syncRow())
        await eventually { (try? self.syncRow().valueText) == "On, Settings Only" }
        XCTAssertEqual(try syncRow().valueText, "On, Settings Only")

        try press(syncRow())
        XCTAssertEqual(try syncRow().valueText, "Off")
        iCloud.account = nil   // iCloud takes its time over the next press
        try press(syncRow())

        XCTAssertEqual(try syncRow().valueText, "On", "the refusal was the last look's, and this press has not been answered")
    }

    // MARK: - What a cycle came to

    /// The row and the log go by what the last look at iCloud's record came to. The log's line is
    /// written when that changes, and holds the error's domain and code and nothing it describes.
    func test_whatACycleCameTo_isKept_andSaidInTheLogOnceForEachChange() async throws {
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }
        let report = RemediaSyncReport()
        let refused = NSError(domain: CKErrorDomain, code: CKError.Code.invalidArguments.rawValue, userInfo: [
            NSUnderlyingErrorKey: NSError(domain: "CKInternalErrorDomain", code: 2006),
            NSLocalizedDescriptionKey: "Cannot create new type Accounts in production schema, record accounts-v1",
        ])

        for _ in 0..<2 {
            do {
                _ = try await report.noting { throw refused }
                XCTFail("the cycle's own failure has to reach whoever ran it")
            } catch {
                XCTAssertEqual((error as NSError).code, 12)
            }
        }
        XCTAssertEqual(report.signIns, .refused("CKErrorDomain 12, under it CKInternalErrorDomain 2006"))
        XCTAssertEqual(said, ["iCloud sign-ins: not in step with iCloud (CKErrorDomain 12, under it CKInternalErrorDomain 2006)"],
                       "twice refused the same way is said once")

        let changed = try await report.noting { false }
        XCTAssertFalse(changed, "what the cycle answered is handed on")
        XCTAssertEqual(report.signIns, .inStep)
        XCTAssertEqual(said.last, "iCloud sign-ins: in step with iCloud")
        XCTAssertEqual(said.count, 2)
        XCTAssertFalse(said.joined().contains("accounts-v1"), "an error's own words can name what it failed on")

        // A look that signed something in or out here, to match iCloud, says so each time: each is
        // an event, and the only word a sent log has of why an Apple TV signed out by itself.
        for _ in 0..<2 {
            let changedHere = try await report.noting { true }
            XCTAssertTrue(changedHere, "what the cycle answered is handed on")
        }
        XCTAssertEqual(Array(said.dropFirst(2)), Array(repeating: "iCloud sign-ins: this Apple TV was changed to match iCloud", count: 2))

        report.forget()
        XCTAssertEqual(report.signIns, .notAsked)
    }

    /// An Apple TV that wakes before its network does gets no answer from iCloud. That is no
    /// refusal: the row says what it said, and the log says iCloud could not be reached.
    func test_aCycleThatGotNoAnswer_isNoRefusal() async throws {
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }
        let report = RemediaSyncReport()
        _ = try await report.noting { false }

        for unreachable in [CKError(.networkUnavailable) as Error, CKError(.serviceUnavailable), URLError(.notConnectedToInternet)] {
            _ = try? await report.noting { throw unreachable }
            XCTAssertEqual(report.signIns, .inStep, "\(unreachable)")
        }
        XCTAssertEqual(said, [
            "iCloud sign-ins: in step with iCloud",
            "iCloud sign-ins: iCloud could not be reached (CKErrorDomain 3)",
            "iCloud sign-ins: iCloud could not be reached (CKErrorDomain 6)",
            "iCloud sign-ins: iCloud could not be reached (NSURLErrorDomain -1009)",
        ])
    }

    /// `CloudSync` cancels a cycle that is running when a newer one is asked for. iCloud refused nothing.
    func test_aCycleTheAppItselfStopped_saysNothingOfICloud() async {
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }
        let report = RemediaSyncReport()

        let cycle = Task { try await report.noting { try await Task.sleep(for: .seconds(30)) } }
        try? await Task.sleep(for: .milliseconds(20))
        cycle.cancel()
        _ = try? await cycle.value

        XCTAssertEqual(report.signIns, .notAsked)
        XCTAssertEqual(said, [])
    }

    // MARK: - A new Apple TV: the sign-in iCloud holds

    /// A new Apple TV cannot reach the iCloud Sync switch until it is signed in, so it could never
    /// take the Jellyfin sign-in iCloud holds. It is offered that sign-in when one is found. The
    /// look itself changes nothing, in iCloud or here: iCloud Sync stays off until the offer is
    /// taken.
    func test_aSignInICloudHolds_isOnOffer_toAnAppleTVWithNone_andLookingChangesNothing() async {
        iCloud.account = true
        iCloud.stored = SyncedAccounts(entries: [entry()])

        let found = await RemediaCloud.signInOnOffer()

        XCTAssertEqual(found, RemediaCloud.SignIn(account: Self.alex, token: "a-token", entry: entry()))
        XCTAssertFalse(sync.isEnabled, "looking is not switching iCloud Sync on")
        XCTAssertEqual(iCloud.saves, 0, "and nothing is written to iCloud")
        XCTAssertNil(JellyfinSession.account, "nor is anybody signed in")
    }

    func test_noSignInIsOnOffer_whereICloudHasNoneToGive_orThisAppleTVHasOne() async throws {
        iCloud.stored = SyncedAccounts(entries: [entry()])
        iCloud.account = false
        var found = await RemediaCloud.signInOnOffer()
        XCTAssertNil(found, "the Apple TV has no iCloud account")
        XCTAssertEqual(iCloud.fetches, 0, "and then the record is not asked for")

        iCloud.account = true
        iCloud.stored = SyncedAccounts()
        found = await RemediaCloud.signInOnOffer()
        XCTAssertNil(found, "iCloud's record holds nothing")

        var gone = entry()
        gone.deleted = true
        iCloud.stored = SyncedAccounts(entries: [gone])
        found = await RemediaCloud.signInOnOffer()
        XCTAssertNil(found, "the sign-in was signed out of on every device")

        iCloud.stored = SyncedAccounts(entries: [entry()])
        iCloud.unreadable = CKError(.networkFailure)
        found = await RemediaCloud.signInOnOffer()
        XCTAssertNil(found, "iCloud would not give the record")
        iCloud.unreadable = nil

        // Signed in, the Apple TV is not looked at any further: iCloud is asked nothing, and the log says nothing of a look.
        try await signedInToJellyfin()
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }
        let asks = iCloud.accountAsks, fetches = iCloud.fetches
        found = await RemediaCloud.signInOnOffer()
        XCTAssertNil(found, "this Apple TV is signed in already")
        XCTAssertEqual([iCloud.accountAsks, iCloud.fetches], [asks, fetches], "signed in already, and iCloud was asked")
        XCTAssertEqual(said, [], "signed in already, and a look was made")
    }

    /// The switch is in Settings, which opens only after a sign-in, and the card switches it on
    /// as it signs in. So an Apple TV whose iCloud Sync is on is not new to Remedia, whatever
    /// else it kept: nothing is offered, and iCloud is not asked.
    func test_withICloudSyncOn_noSignInIsOnOffer_sinceThatAppleTVWasSignedInBefore() async {
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }
        iCloud.account = true
        iCloud.stored = SyncedAccounts(entries: [entry()])
        // On, with no look started.
        UserDefaults.standard.set(true, forKey: SyncCatalog.enabledKey)

        let found = await RemediaCloud.signInOnOffer()

        XCTAssertNil(found, "an Apple TV with iCloud Sync on is not new to Remedia")
        XCTAssertEqual([iCloud.accountAsks, iCloud.fetches], [0, 0], "and iCloud is not asked")
        XCTAssertEqual(said, ["iCloud sign-in to offer: none, iCloud Sync is on here, so Remedia was signed in on this Apple TV before"])
    }

    /// Sign Out keeps its word. An Apple TV that was signed out of is not offered that sign-in
    /// again: one press, with nothing typed, would undo the sign-out for whoever holds the
    /// remote, and would stand in front of somebody who signed out to sign in as another user.
    /// The sync's own cycle passes over such a sign-in too ("not taken from iCloud again until
    /// signed in here"). Since the mark, every Apple TV that was signed in under a build that has
    /// it is offered nothing at all, so this is the guard for one that was signed out of under
    /// an older build and updated: it has no mark, and its settings still say what it was signed
    /// out of. Each sign-in is judged by itself.
    func test_aSignInThatWasSignedOutOfOnThisAppleTV_isNotOnOffer() async {
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }
        iCloud.account = true
        iCloud.stored = SyncedAccounts(entries: [entry()])
        sync.signedOut(accountID: Self.alex.providerID, identity: nil, scope: .thisDevice)

        var found = await RemediaCloud.signInOnOffer()
        XCTAssertNil(found, "offered again, on the Apple TV it was signed out of")
        XCTAssertEqual(said.last, "iCloud sign-in to offer: none, it was signed out of on this Apple TV")

        // Another server's sign-in was never signed out of here.
        iCloud.stored = SyncedAccounts(entries: [entry(at: 9), entry(Self.sam, at: 5)])
        found = await RemediaCloud.signInOnOffer()
        XCTAssertEqual(found?.account, Self.sam)
        XCTAssertEqual(said.last, "iCloud sign-in to offer: found")
    }

    func test_ofTwoSignInsInICloud_theOneChangedLastIsOnOffer() async {
        let before = JellyfinSession.Account(serverURL: Self.alex.serverURL, serverID: "sync-tests-before", serverName: "Attic",
                                             userID: "u0", userName: "sam")
        iCloud.account = true
        iCloud.stored = SyncedAccounts(entries: [entry(at: 9), entry(before, at: 5)])
        var found = await RemediaCloud.signInOnOffer()
        XCTAssertEqual(found?.account, Self.alex)

        iCloud.stored = SyncedAccounts(entries: [entry(at: 5), entry(before, at: 9)])
        found = await RemediaCloud.signInOnOffer()
        XCTAssertEqual(found?.account, before)
    }

    /// Nobody can see iCloud from outside an Apple TV, so each look says in the log what it
    /// found. Send Log carries the line: it names no user, no server and no address.
    func test_aLookInICloud_writesWhatItFound_andNamesNoUserAndNoServer() async {
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }

        iCloud.account = false
        _ = await RemediaCloud.signInOnOffer()
        iCloud.account = true
        _ = await RemediaCloud.signInOnOffer()
        iCloud.unreadable = CKError(.networkFailure)
        _ = await RemediaCloud.signInOnOffer()
        iCloud.unreadable = nil
        iCloud.stored = SyncedAccounts(entries: [entry()])
        _ = await RemediaCloud.signInOnOffer()

        XCTAssertEqual(said, [
            "iCloud sign-in to offer: none, this Apple TV has no iCloud account",
            "iCloud sign-in to offer: none, iCloud holds no Jellyfin sign-in",
            "iCloud sign-in to offer: none, iCloud's record could not be read (CKErrorDomain 4)",
            "iCloud sign-in to offer: found",
        ])
        for word in ["alex", "Den", "127.0.0.1", "a-token", "sync-tests", "u1"] {
            XCTAssertFalse(said.joined().contains(word), "the log names \(word)")
        }
    }

    // MARK: - An Apple TV where Remedia was signed in before

    /// Deleting Remedia takes its settings with it: what it was signed out of, and its saved
    /// users, whose PINs then guard nothing. Installed again, such an Apple TV looked like a new
    /// one, and one press on the card signed whoever held the remote in as the first user. A
    /// mark that the app's deletion does not take says Remedia was signed in here before: then
    /// nothing is offered, and iCloud is not asked.
    func test_anAppleTVWhereRemediaWasSignedInBefore_isOfferedNoSignIn_andICloudIsNotAsked() async {
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }
        iCloud.account = true
        iCloud.stored = SyncedAccounts(entries: [entry()])
        RemediaCloud.signedInHere.set()

        let found = await RemediaCloud.signInOnOffer()

        XCTAssertNil(found, "offered to an Apple TV where Remedia was signed in before")
        XCTAssertEqual(iCloud.accountAsks, 0, "iCloud is not asked whether the Apple TV has an account")
        XCTAssertEqual(iCloud.fetches, 0, "and iCloud's record is not asked for")
        XCTAssertEqual(said, ["iCloud sign-in to offer: none, Remedia was signed in on this Apple TV before"])
    }

    /// The mark is set where the app notes its servers: after a sign-in, and at each start while
    /// signed in, so an install from before the mark has it from its first start.
    func test_aJellyfinSignIn_marksThisAppleTV_andAnAppleTVWithNoSignInIsNotMarked() async throws {
        RemediaLinks.serversChanged(signedIn: false, links: DeepLinkHandler())
        XCTAssertFalse(RemediaCloud.signedInHere.isSet, "marked with nobody signed in")

        try await signedInToJellyfin()
        addTeardownBlock { @MainActor in RemediaProfiles.forgetAll() }
        RemediaLinks.serversChanged(signedIn: true, links: DeepLinkHandler())

        XCTAssertTrue(RemediaCloud.signedInHere.isSet, "a sign-in left no mark")
    }

    /// The app's own mark is in the Keychain, which the app being deleted does not empty. The
    /// settings, which go with the app, do not hold it.
    func test_theMarkThatRemediaWasSignedInHere_isTheKeychains_andNotTheSettings() {
        let key = "remediaSyncTests.signedInHere"
        KeychainHelper.delete(key)
        addTeardownBlock { KeychainHelper.delete(key) }
        XCTAssertFalse(RemediaKeychainMark(key: key).isSet)

        RemediaKeychainMark(key: key).set()

        XCTAssertTrue(RemediaKeychainMark(key: key).isSet, "the mark went with the object that set it")
        XCTAssertNotNil(KeychainHelper.get(key), "the Keychain holds it")
        XCTAssertNil(UserDefaults.standard.object(forKey: key), "and the settings do not")
        XCTAssertTrue(RemediaCloud.appMark(testRun: false) is RemediaKeychainMark, "outside a test run the app's mark is not the Keychain's")
        XCTAssertEqual(RemediaKeychainMark.key, "remediaSignedInHere", "the key the mark is kept under: once a build has it, another makes every marked Apple TV read as new")
    }

    /// A build from before the mark left a trace of its own. The token of a sign-in that was
    /// never signed out of is in the Keychain, and stays there when Remedia is deleted. An Apple
    /// TV that still keeps one for a server is not new to Remedia, whatever its settings say, and
    /// is not offered that server's sign-in: its saved users and their PINs went with the app.
    func test_anAppleTVThatStillKeepsASignInToTheServer_isNotOfferedItFromICloud() async throws {
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }
        iCloud.account = true
        iCloud.stored = SyncedAccounts(entries: [entry()])
        let kept = CredentialScope.server(providerID: Self.alex.providerID)
        try await CredentialRegistry.shared.setToken("kept-from-before", for: kept)
        addTeardownBlock { await CredentialRegistry.shared.clearToken(for: kept) }

        var found = await RemediaCloud.signInOnOffer()

        XCTAssertNil(found, "offered to an Apple TV that still keeps a sign-in to that server")
        XCTAssertEqual(said.last, "iCloud sign-in to offer: none, this Apple TV still keeps a sign-in to its server")
        XCTAssertEqual(CredentialRegistry.shared.token(for: kept), "kept-from-before", "a look changes nothing")
        XCTAssertFalse(said.joined().contains("kept-from-before"), "the log holds the token")

        // Another server's sign-in was never kept here.
        iCloud.stored = SyncedAccounts(entries: [entry(at: 9), entry(Self.sam, at: 5)])
        found = await RemediaCloud.signInOnOffer()
        XCTAssertEqual(found?.account, Self.sam)
        XCTAssertEqual(said.last, "iCloud sign-in to offer: found")
    }

    /// Nobody has seen the mark on an Apple TV, so the log says when it is first set, and when
    /// the Keychain would not keep it: unmarked, an Apple TV counts as new. Send Log carries both.
    func test_theMark_saysInTheLog_whenItIsFirstSet_andWhenTheKeychainWouldNotKeepIt() {
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }
        let key = "remediaSyncTests.signedInHere"
        KeychainHelper.delete(key)
        addTeardownBlock { KeychainHelper.delete(key) }

        let refused = RemediaKeychainMark(key: key) { _, _ in false }
        refused.set()
        refused.set()
        XCTAssertFalse(refused.isSet)
        XCTAssertEqual(said, ["iCloud sign-in to offer: this Apple TV could not be marked as one Remedia was signed in on"],
                       "once, however often it is tried")

        said = []
        let mark = RemediaKeychainMark(key: key)
        mark.set()
        mark.set()
        RemediaKeychainMark(key: key).set()
        XCTAssertEqual(said, ["iCloud sign-in to offer: this Apple TV is marked as one Remedia was signed in on"],
                       "once: a mark that is there is not set again")
    }

    // MARK: - A new Apple TV: the Welcome screen

    /// The first screen offers one thing, the Jellyfin server, with one exception: a sign-in
    /// found in iCloud is offered on a card of its own, in front of the Jellyfin card, and focus
    /// starts on it.
    func test_theWelcomeScreen_offersTheSignInICloudHolds_onACardInFrontOfTheJellyfinCard_whereFocusStarts() async throws {
        let (landing, card) = try await welcomeWithTheOffer()

        XCTAssertEqual(titles(landing), ["iCloud", "Jellyfin", "QR Code"])
        XCTAssertEqual(prompt(card), "Sign In as alex")
        let said = words(in: landing.view)
        XCTAssertTrue(said.contains("Your sign-in to Den is in iCloud."), "\(said)")
        XCTAssertFalse(said.contains("Connect your Jellyfin server to get started."), "\(said)")
        XCTAssertTrue(said.contains("Signing in from iCloud turns on iCloud Sync for this Apple TV."), "\(said)")
        XCTAssertTrue(landing.preferredFocusEnvironments.first === card, "focus starts on the offer")
        landing.view.layoutIfNeeded()
        let others = cards(landing).filter { $0 !== card }
        XCTAssertEqual(others.map(\.bounds.size), [card.bounds.size, card.bounds.size], "a card as the other two are")
        for other in others {
            XCTAssertTrue(landing.view.bounds.contains(other.convert(other.bounds, to: landing.view)), "three cards fit the screen")
        }
        XCTAssertGreaterThan(card.bounds.width, 300)
        XCTAssertFalse(sync.isEnabled, "an offer is not iCloud Sync switched on")
    }

    func test_theWelcomeScreen_ofAnAppleTVWhoseICloudHoldsNoSignIn_isAsItWas() async throws {
        iCloud.account = true
        let landing = SetupLandingViewController()
        try await show(landing)
        await eventually { self.iCloud.fetches > 0 }
        await Self.settled()

        XCTAssertEqual(iCloud.fetches, 1, "the Welcome screen looks in iCloud once")
        XCTAssertEqual(titles(landing), ["Jellyfin", "QR Code"])
        let said = words(in: landing.view)
        XCTAssertTrue(said.contains("Connect your Jellyfin server to get started."), "\(said)")
        XCTAssertFalse(said.contains { $0.contains("iCloud") }, "\(said)")
    }

    /// One press: the server is asked once whether it takes the sign-in, iCloud Sync goes on,
    /// and the Welcome screen is left with no Start Watching to press. iCloud holds this sign-in
    /// already, so nothing is written back.
    func test_theICloudCard_signsInWithTheSignInICloudHolds_switchesICloudSyncOn_andLeavesTheWelcomeScreen() async throws {
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }
        let asked = server { 200 }
        let (landing, card) = try await welcomeWithTheOffer()
        var left = 0
        landing.onDone = { left += 1 }

        card.sendActions(for: .primaryActionTriggered)
        card.sendActions(for: .primaryActionTriggered)
        await eventually { left > 0 }

        XCTAssertEqual(JellyfinSession.account, Self.alex)
        XCTAssertEqual(CredentialRegistry.shared.token(for: .server(providerID: Self.alex.providerID)), "a-token")
        XCTAssertTrue(sync.isEnabled, "taking the sign-in from iCloud switches iCloud Sync on")
        XCTAssertEqual(left, 1, "and the Welcome screen is left")
        XCTAssertEqual(asked.all.map { $0.url?.path }, ["/Users/Me"], "the server is asked once, however often the card is pressed")
        XCTAssertEqual(asked.all.first?.timeoutInterval, 10, "and has ten seconds to answer, not a request's whole minute")
        await eventually { RemediaSyncReport.shared.signIns == .inStep }
        XCTAssertEqual(RemediaSyncReport.shared.signIns, .inStep)
        XCTAssertEqual(iCloud.saves, 0, "iCloud holds this sign-in already")
        XCTAssertTrue(said.contains("iCloud sign-in to offer: taken"), "\(said)")
        // The screen is on its way out: it does not go back to the Jellyfin card alone for its last moment.
        XCTAssertEqual(titles(landing), ["iCloud", "Jellyfin"])
        XCTAssertTrue(words(in: landing.view).contains("Your sign-in to Den is in iCloud."), "\(words(in: landing.view))")
    }

    /// The card's sign-in came out of iCloud's record, so it is one iCloud shares from the press
    /// on, as a sign-in that a look took is. Signed out of on this Apple TV alone, its token must
    /// not be ended: the other Apple TVs use it. That holds also when iCloud stops answering
    /// right after the press, and no look gets through to the record.
    func test_aSignInTakenThroughTheCard_isOneICloudShares_thoughICloudStopsAnsweringAfterThePress() async throws {
        _ = server { 200 }
        let (landing, card) = try await welcomeWithTheOffer()
        var left = 0
        landing.onDone = { left += 1 }
        iCloud.unreadable = CKError(.networkFailure)

        card.sendActions(for: .primaryActionTriggered)
        await eventually { left > 0 }
        await Self.settled()

        XCTAssertEqual(JellyfinSession.account, Self.alex)
        let shared = sync.wasShared(accountID: Self.alex.providerID)
        XCTAssertTrue(shared, "taken out of iCloud's record, and not counted as shared")
        XCTAssertFalse(SignOutScope.thisDevice.revokesToken(everShared: shared), "a sign-out of this Apple TV alone would end the token the others use")
        XCTAssertTrue(CloudSync().wasShared(accountID: Self.alex.providerID), "and it is kept: started again before a look gets through, the app still knows")
        // Sign Out asks the app's own sync whether a sign-in was shared. In the app that is the sync the card wrote to.
        XCTAssertTrue(appsOwnSync === CloudSync.shared, "Remedia's screens read another sync than the one Sign Out asks")
    }

    /// Once the server has taken the sign-in, the app keeps it, whether or not the Welcome screen
    /// is still there to hear of it. Its place on the sync's books must not hang on the screen:
    /// unbooked, a sign-out of this Apple TV alone would end the token the others use.
    func test_aCardWhoseScreenWentBeforeTheServerAnswered_stillPutsItsSignInOnTheSyncsBooks() async throws {
        let answers = Flag()
        _ = server({ 200 }, once: answers)
        iCloud.account = true
        iCloud.stored = SyncedAccounts(entries: [entry()])
        var landing: SetupLandingViewController? = SetupLandingViewController()
        let card = UIButton(configuration: .plain()), cards = UIStackView(), subtitle = UILabel()
        landing?.view.addSubview(cards)
        var offer: RemediaCloudOffer? = try RemediaCloudOffer(on: XCTUnwrap(landing), card: card, cards: cards, subtitle: subtitle)
        await eventually { offer?.focus != nil }
        XCTAssertNotNil(offer?.focus, "premise: the sign-in is on offer")

        card.sendActions(for: .primaryActionTriggered)
        weak var screen = landing
        offer = nil
        landing = nil
        XCTAssertNil(screen, "premise: the Welcome screen went while the server was still to answer")
        answers.set()
        await eventually { JellyfinSession.account != nil }
        await Self.settled()

        XCTAssertEqual(JellyfinSession.account, Self.alex, "premise: the server took the sign-in")
        XCTAssertTrue(sync.wasShared(accountID: Self.alex.providerID), "signed in, and not on the sync's books")
        XCTAssertTrue(sync.isEnabled, "signed in from iCloud, and iCloud Sync is off")
    }

    /// A card can be older than iCloud's record. The sign-in was signed out of on every device
    /// since the look, and its server was out of that Apple TV's reach, so the token still works
    /// and the card signs in. The sign-in is dated as iCloud's entry was, so the removal, which
    /// is newer, stands: iCloud's record is not written over with the sign-in, and the first
    /// look signs this Apple TV out again as it signed the others out.
    func test_aCardPressedAfterItsSignInWasRemovedFromEveryDevice_doesNotBringItBack() async throws {
        _ = server { 200 }
        let (landing, card) = try await welcomeWithTheOffer()
        var left = 0
        landing.onDone = { left += 1 }
        var removed = entry()
        removed.deleted = true
        removed.body = nil
        removed.updatedAt = Date().addingTimeInterval(-60)
        iCloud.stored = SyncedAccounts(entries: [removed])

        card.sendActions(for: .primaryActionTriggered)
        await eventually { left > 0 }
        await eventually { RemediaSyncReport.shared.signIns == .inStep }

        XCTAssertEqual(iCloud.saves, 0, "the sign-in was written over its removal")
        XCTAssertEqual(iCloud.stored.entries.map(\.deleted), [true], "iCloud's record still holds the removal")
        await eventually { JellyfinSession.account == nil }
        XCTAssertNil(JellyfinSession.account, "and the removal reached this Apple TV")
    }

    /// A token the server has ended since: the offer goes, since pressing it again would fail
    /// again, and the Jellyfin card is what is left.
    func test_theICloudCard_whoseSignInTheServerWillNotTake_saysSo_andLeavesTheJellyfinCard() async throws {
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }
        _ = server { 401 }
        let (landing, card) = try await welcomeWithTheOffer()
        var left = 0
        landing.onDone = { left += 1 }

        card.sendActions(for: .primaryActionTriggered)
        await eventually { self.titles(landing) == ["Jellyfin", "QR Code"] }

        XCTAssertEqual(titles(landing), ["Jellyfin", "QR Code"])
        let shown = words(in: landing.view)
        XCTAssertTrue(shown.contains("That sign-in no longer works. Sign in to your Jellyfin server."), "\(shown)")
        XCTAssertTrue(shown.contains("Connect your Jellyfin server to get started."), "\(shown)")
        XCTAssertEqual((landing.preferredFocusEnvironments.first as? UIButton)?.configuration?.title, "Jellyfin")
        XCTAssertNil(JellyfinSession.account)
        XCTAssertFalse(sync.isEnabled, "iCloud Sync is not switched on for a sign-in that was not taken")
        XCTAssertEqual(left, 0)
        XCTAssertTrue(said.contains("iCloud sign-in to offer: the server would not take it"), "\(said)")
    }

    /// A server that is asleep, or not on this network: the offer stays, to be pressed again.
    func test_theICloudCard_whoseServerDoesNotAnswer_saysSo_andCanBePressedAgain() async throws {
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }
        let reachable = Flag()
        _ = server { if reachable.isSet { return 200 } else { throw URLError(.timedOut) } }
        let (landing, card) = try await welcomeWithTheOffer()
        var left = 0
        landing.onDone = { left += 1 }

        card.sendActions(for: .primaryActionTriggered)
        await eventually { self.words(in: landing.view).contains("Couldn\u{2019}t reach the server.") || self.words(in: landing.view).contains("Couldn't reach the server.") }

        let shown = words(in: landing.view)
        XCTAssertTrue(shown.contains { $0.hasSuffix("reach the server.") }, "\(shown)")
        XCTAssertEqual(titles(landing), ["iCloud", "Jellyfin", "QR Code"])
        XCTAssertNil(JellyfinSession.account)
        XCTAssertFalse(sync.isEnabled)
        XCTAssertEqual(left, 0)
        XCTAssertTrue(said.contains("iCloud sign-in to offer: the server did not answer"), "\(said)")

        reachable.set()
        card.sendActions(for: .primaryActionTriggered)
        await eventually { left > 0 }
        XCTAssertEqual(left, 1)
        XCTAssertEqual(JellyfinSession.account, Self.alex)
    }

    /// Whoever signs in through the Jellyfin card instead has no use for the offer.
    func test_aSignInMadeByHand_takesTheOfferAway() async throws {
        let (landing, _) = try await welcomeWithTheOffer()

        try await signedInToJellyfin()
        await eventually { self.titles(landing) == ["Jellyfin"] }

        XCTAssertEqual(titles(landing), ["Jellyfin"])
        XCTAssertFalse(words(in: landing.view).contains { $0.contains("iCloud") }, "\(words(in: landing.view))")
    }

    // MARK: - iCloud signs nobody in by itself

    /// iCloud never signs an Apple TV in by itself. With iCloud Sync on, after Sign Out, All
    /// Devices and a new sign-in on one Apple TV, the other Apple TVs signed back in by themselves
    /// as that user, and the users and PINs they had were gone: a look used to take the sign-in
    /// iCloud holds whenever nobody was signed in. Here a look leaves it in iCloud: the Welcome
    /// screen's card, on an Apple TV that is new to Remedia, is the one way a sign-in comes out of
    /// iCloud, and anywhere else it is typed.
    func test_withICloudSyncOn_aLookSignsNobodyIn_thoughICloudHoldsASignInItsServerWouldTake() async throws {
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }
        let asked = aServerThatWouldTakeTheSignIn()
        iCloud.stored = SyncedAccounts(entries: [entry()])

        await synced()

        XCTAssertNil(JellyfinSession.account, "a look at iCloud signed this Apple TV in by itself")
        XCTAssertEqual(DenServer.asked.all.count, asked, "and the server was asked about a sign-in nobody is taking")
        XCTAssertEqual(iCloud.stored.entries, [entry()], "iCloud keeps the sign-in, for a new Apple TV's card")
        XCTAssertEqual(RemediaSyncReport.shared.signIns, .inStep)
        XCTAssertEqual(said, ["iCloud sign-ins: iCloud holds a Jellyfin sign-in, which no look takes by itself",
                              "iCloud sign-ins: in step with iCloud"])

        // Refused, and not put off until the next look: it is asked about once for a start, and said once.
        await synced()
        XCTAssertNil(JellyfinSession.account, "the next look signed this Apple TV in")
        XCTAssertEqual(said.filter { $0.contains("no look takes") }.count, 1, "asked about again at the next look: \(said)")
    }

    /// What `SyncedAccountKind.jellyfin` does besides taking is as it was: this Apple TV's sign-in
    /// goes to iCloud, and a sign-out of every device signs this one out.
    func test_withICloudSyncOn_thisAppleTVsSignInStillGoesToICloud_andASignOutOfEveryDeviceStillSignsItOut() async throws {
        try await signedInToJellyfin()
        await synced()
        XCTAssertEqual(iCloud.stored.entries.map(\.id), [Self.alex.providerID], "the sign-in did not go to iCloud")

        var gone = entry(at: Date().addingTimeInterval(60).timeIntervalSince1970)
        gone.deleted = true
        gone.body = nil
        iCloud.stored = SyncedAccounts(entries: [gone])
        await synced()

        XCTAssertNil(JellyfinSession.account, "signed out of on every device, and still signed in here")
    }

    /// The whole sequence. This Apple TV is signed out of on every device,
    /// another Apple TV then signs in anew, so iCloud holds a sign-in again, and this one stays
    /// signed out, with no card on its Welcome screen. A look used to sign it back in.
    func test_afterASignOutOfEveryDevice_andANewSignInElsewhere_thisAppleTVStaysSignedOut_withNoCard() async throws {
        try await signedInToJellyfin()
        await synced()
        var gone = entry(at: Date().addingTimeInterval(60).timeIntervalSince1970)
        gone.deleted = true
        gone.body = nil
        iCloud.stored = SyncedAccounts(entries: [gone])
        await synced()
        XCTAssertNil(JellyfinSession.account, "premise: the sign-out of every device signed this Apple TV out")

        let asked = aServerThatWouldTakeTheSignIn()
        var said: [String] = []
        RemediaSyncReport.note = { said.append($0) }
        let anew = entry(at: Date().addingTimeInterval(120).timeIntervalSince1970)
        iCloud.stored = SyncedAccounts(entries: [anew])
        await synced()

        XCTAssertNil(JellyfinSession.account, "a sign-in made on another Apple TV signed this one in")
        XCTAssertEqual(DenServer.asked.all.count, asked, "and its server was asked")
        XCTAssertEqual(iCloud.stored.entries, [anew], "iCloud keeps the other Apple TV's sign-in as it is")
        XCTAssertTrue(said.contains("iCloud sign-ins: iCloud holds a Jellyfin sign-in, which no look takes by itself"), "\(said)")

        let offered = await RemediaCloud.signInOnOffer()
        XCTAssertNil(offered, "and the Welcome screen offers that sign-in on a card")
        XCTAssertEqual(said.last, "iCloud sign-in to offer: none, iCloud Sync is on here, so Remedia was signed in on this Apple TV before")
    }

    // MARK: - Seerr follows

    /// iCloud Sync carries the settings, the Jellyfin sign-in and the Live TV sources, and Seerr
    /// follows to another Apple TV too. The people on Who's Watching stay on each Apple TV. What
    /// follows is the Apple TV's Seerr address and nothing else of Seerr's. An address can carry
    /// access, so it goes in iCloud's encrypted record and never in the key-value store.
    func test_theSeerrAddress_goesToICloud_inTheEncryptedRecord_andNotAmongTheSettings() async throws {
        try await signedInToJellyfin()
        try connectedToSeerr()

        await synced()

        XCTAssertEqual(RemediaSyncReport.shared.signIns, .inStep)
        XCTAssertEqual(iCloud.stored.entries.map(\.kind).sorted(), ["jellyfin", "seerr"])
        XCTAssertEqual(try JSONSerialization.jsonObject(with: XCTUnwrap(iCloud.stored["seerr"]?.body)) as? NSDictionary,
                       ["address": Self.seerr.absoluteString, "say": 2],
                       "the address, and the say behind it, always: a record with none is a build's from before the say was kept")
        XCTAssertFalse(SyncCatalog.isSynced(RemediaSeerr.addressKey), "the address is no setting the key-value store carries")
        XCTAssertFalse("\(store.values)".contains("localhost"), "the key-value store holds the address: \(store.values)")
    }

    /// An Apple TV that is signed in to Jellyfin and has no Seerr takes the address, and then
    /// asks that Seerr to sign its user in, as it does for a profile with no session there:
    /// nothing is typed.
    func test_anAppleTVWithNoSeerr_takesTheAddressICloudHolds_andAsksThatSeerrToSignItsUserIn() async throws {
        var said: [String] = []
        RemediaSeerr.note = { said.append($0) }
        try await signedInToJellyfin()
        iCloud.stored = SyncedAccounts(entries: [entry(), seerrEntry()])
        let asked = Asked()
        seerrAnswers { request in
            asked.add(request)
            throw URLError(.cannotConnectToHost)
        }

        await synced()

        XCTAssertEqual(RemediaSeerr.address, Self.seerr)
        await eventually { !asked.all.isEmpty }
        XCTAssertEqual(asked.all.first?.url?.host, "localhost", "the Seerr at the address is asked, with nothing typed")
        XCTAssertEqual(iCloud.saves, 0, "iCloud's record is as it was")
        // The log says where the address came from, and Send Log carries the line: it holds no address.
        XCTAssertTrue(said.contains("Seerr: its address was taken from iCloud."), "\(said)")
        XCTAssertFalse(said.joined().contains("localhost"), "the log holds the address: \(said)")
    }

    /// Connecting to Seerr on an Apple TV whose iCloud Sync is on puts the address in iCloud
    /// within seconds, as a sign-in does, and not only when the app next starts or comes back.
    func test_aSeerrConnectedWithICloudSyncOn_goesToICloud_withoutAnotherStart() async throws {
        try await signedInToJellyfin()
        await synced()
        XCTAssertNil(iCloud.stored["seerr"])
        seerrSignsItsUserIn()

        _ = try await RemediaSeerr.connect(typed: Self.seerr.absoluteString)

        // `CloudSync` looks at iCloud three seconds after a change, so that several changes are one look.
        await eventually { self.iCloud.stored["seerr"] != nil }
        let body = try XCTUnwrap(iCloud.stored["seerr"]?.body)
        XCTAssertEqual(try JSONSerialization.jsonObject(with: body) as? NSDictionary, ["address": Self.seerr.absoluteString, "say": 1],
                       "the address, with the say of whoever connected: this Apple TV's first user, who is no administrator")
    }

    /// Seerr signs a user in with the Jellyfin sign-in. With nobody signed in the address waits
    /// in iCloud: taken then, the app would forget it at once, as it forgets Seerr at a sign-out.
    func test_aSeerrAddressInICloud_waitsForAJellyfinSignIn() async throws {
        var said: [String] = []
        RemediaSeerr.note = { said.append($0) }
        RemediaSyncReport.note = { said.append($0) }
        iCloud.stored = SyncedAccounts(entries: [seerrEntry()])

        await synced()
        XCTAssertNil(RemediaSeerr.address)
        XCTAssertEqual(iCloud.stored.entries, [seerrEntry()], "iCloud keeps it")
        // Taken and forgotten at once, it would be taken again at every look, and each look would say this Apple TV was changed.
        XCTAssertEqual(said, ["iCloud sign-ins: in step with iCloud"], "nothing was taken, and nothing here was changed")

        try await signedInToJellyfin()
        forgettingSeerrAfterwards()
        await synced()
        XCTAssertEqual(RemediaSeerr.address, Self.seerr)
        XCTAssertTrue(said.contains("Seerr: its address was taken from iCloud."), "\(said)")
    }

    /// Settings' Seerr Sign Out says "This Apple TV forgets the Seerr server", and means this
    /// Apple TV: the others keep theirs, and it is not taken from iCloud again here.
    func test_seerrSignedOutOfOnThisAppleTV_staysInICloudForTheOthers_andIsNotTakenAgainHere() async throws {
        try await signedInToJellyfin()
        try connectedToSeerr()
        await synced()
        XCTAssertEqual(iCloud.stored["seerr"]?.deleted, false)

        RemediaSeerr.signOut()
        XCTAssertNil(RemediaSeerr.address)
        await synced()

        XCTAssertNil(RemediaSeerr.address, "taken from iCloud again, after a sign-out here")
        XCTAssertEqual(iCloud.stored["seerr"]?.deleted, false, "the other Apple TVs keep their Seerr")
        XCTAssertEqual(try JSONSerialization.jsonObject(with: XCTUnwrap(iCloud.stored["seerr"]?.body)) as? NSDictionary,
                       ["address": Self.seerr.absoluteString, "say": 2])
    }

    /// An Apple TV that has a Seerr keeps it, whatever iCloud holds, as it keeps its sign-in: a
    /// connection that works is never given up for another Apple TV's.
    func test_anAppleTVThatHasASeerr_keepsIt_whenICloudHoldsAnother() async throws {
        try await signedInToJellyfin()
        try connectedToSeerr()
        await synced()
        let session = UserDefaults.standard.data(forKey: RemediaSeerr.accountKey)
        XCTAssertNotNil(session)

        let other = try XCTUnwrap(URL(string: "http://localhost:9/other"))
        iCloud.stored.entries.removeAll { $0.kind == "seerr" }
        iCloud.stored.entries.append(seerrEntry(other, at: Date().addingTimeInterval(60)))
        await synced()

        XCTAssertEqual(RemediaSeerr.address, Self.seerr)
        XCTAssertEqual(UserDefaults.standard.data(forKey: RemediaSeerr.accountKey), session, "its session there is as it was")
        XCTAssertEqual(RemediaSyncReport.shared.signIns, .inStep)

        // Asked directly, as when Seerr is connected by hand while a look at iCloud is under way.
        let asked = await SyncedAccountKind.remediaSeerr.adopt(seerrEntry(other, at: Date().addingTimeInterval(120)))
        XCTAssertEqual(asked, .refused)
        XCTAssertEqual(RemediaSeerr.address, Self.seerr, "and Seerr's own kind refuses iCloud's address")
    }

    /// What iCloud's record holds was written by another Apple TV's build, which this one cannot
    /// vouch for, and the app sends requests to whatever address it takes. Only a web address
    /// with a host is taken.
    func test_whatICloudHoldsForSeerr_isTaken_onlyWhenItIsAWebAddress() async throws {
        try await signedInToJellyfin()
        forgettingSeerrAfterwards()
        for text in ["file:///private/etc/hosts", "localhost:5055", "http://", "seerr", ""] {
            iCloud.stored = SyncedAccounts(entries: [entry(), .init(
                id: "seerr", kind: "seerr", identity: nil, updatedAt: Date(timeIntervalSince1970: 5), deleted: false,
                body: Self.seerrBody(text))])

            await synced()

            XCTAssertNil(RemediaSeerr.address, "taken from iCloud as the Apple TV's Seerr: \"\(text)\"")
            RemediaSeerr.forget()
        }
    }

    /// A record with no say behind its address was written by a build from before the say was kept, where any user
    /// of an Apple TV could set the address. It is not taken: taken as an administrator's, it would sign every user
    /// of this Apple TV in there by itself.
    func test_aSeerrAddressInICloud_withNoSayBehindIt_asABuildBeforeWroteIt_isNotTaken() async throws {
        try await signedInToJellyfin()
        forgettingSeerrAfterwards()
        iCloud.stored = SyncedAccounts(entries: [entry(), .init(
            id: "seerr", kind: "seerr", identity: nil, updatedAt: Date(timeIntervalSince1970: 5), deleted: false,
            body: Self.seerrBody(Self.seerr.absoluteString, say: nil))])

        await synced()

        XCTAssertNil(RemediaSeerr.address, "an address with no say behind it was taken from iCloud")

        iCloud.stored = SyncedAccounts(entries: [entry(), seerrEntry()])
        await synced()
        XCTAssertEqual(RemediaSeerr.address, Self.seerr, "premise: the same address with a say behind it is taken")
    }

    // The say behind the address (`RemediaSeerr.signsInByItself`).

    /// An address set by a user with no say over this Apple TV is that user's alone. It stays out of iCloud, so no
    /// other Apple TV takes it and signs its users in there.
    func test_aSeerrAddressSetBySomebodyWithNoSay_staysOutOfICloud() async throws {
        try await signedInToJellyfin()
        try watching(.none)
        // Alex, who is watching, did not set the app up and is no administrator.
        let users = [Self.mia, Self.alex].map { RemediaProfiles.Profile(account: $0, limits: .none) }
        UserDefaults.standard.set(try JSONEncoder().encode(users), forKey: RemediaProfiles.key)
        RemediaProfiles.noteActive()
        await synced()
        XCTAssertNil(iCloud.stored["seerr"], "premise: iCloud holds no Seerr")
        seerrSignsItsUserIn()

        _ = try await RemediaSeerr.connect(typed: Self.seerr.absoluteString)
        await synced()

        XCTAssertEqual(RemediaSeerr.address, Self.seerr, "premise: it is this Apple TV's address")
        XCTAssertNil(iCloud.stored["seerr"], "an address a user with no say set went to iCloud")
    }

    /// The say behind an address comes with it from iCloud. At one that whoever set an Apple TV up stands behind, an
    /// administrator is not signed in by itself here either. An address with no say behind it is never sent, so a
    /// record that holds one is not this app's, and is not taken.
    func test_theSayBehindASeerrAddress_comesWithItFromICloud() async throws {
        struct Body: Encodable {
            let address: String
            let say: Int
        }
        func held(say: Int) -> SyncedAccounts.Entry {
            .init(id: "seerr", kind: "seerr", identity: nil, updatedAt: Date(timeIntervalSince1970: 5), deleted: false,
                  body: SyncBodies.encode(Body(address: Self.seerr.absoluteString, say: say)))
        }
        try await signedInToJellyfin()
        try watching(RemediaProfileLimits(isAdministrator: true, isRead: true))
        let asked = Asked()
        seerrAnswers { request in
            asked.add(request)
            throw URLError(.cannotConnectToHost)
        }

        iCloud.stored = SyncedAccounts(entries: [entry(), held(say: 0)])
        await synced()
        XCTAssertNil(RemediaSeerr.address, "an address with no say behind it was taken from iCloud")

        iCloud.stored = SyncedAccounts(entries: [entry(), held(say: 1)])
        await synced()
        XCTAssertEqual(RemediaSeerr.address, Self.seerr, "premise: the address is taken")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(asked.all.isEmpty, "an administrator was signed in by itself at an address somebody who is none stands behind")

        // The same address with an administrator behind it, as another of the user's Apple TVs would send it.
        RemediaSeerr.forget()
        iCloud.stored = SyncedAccounts(entries: [entry(), held(say: 2)])
        await synced()
        await eventually { !asked.all.isEmpty }
        XCTAssertEqual(asked.all.first?.url?.host, "localhost", "at an address an administrator stands behind it is")
    }

    // MARK: - A profile with limits

    /// A profile with limits may not sign the other Apple TVs out. Where every saved user has
    /// limits such a profile has Settings, and iCloud Sync is not its to switch. A user the
    /// server has said nothing of is held the same.
    func test_aProfileWithLimits_hasNoICloudSyncRow_andTheRestOfThePageIsAsItWas() async throws {
        try await signedInToJellyfin()
        try watching(.none)
        let free = SettingsContent.remediaRows(for: .root).map(\.id)
        XCTAssertTrue(free.contains("iCloudSync"), "premise: a profile with no limits has the row: \(free)")

        try watching(Self.kid)
        let limited = SettingsContent.remediaRows(for: .root).map(\.id)
        XCTAssertFalse(limited.contains("iCloudSync"), "a profile with limits can switch iCloud Sync")
        // The Live TV row is another rule's, with a test of its own (`RemediaLiveTVHoldTests`): a profile held to
        // limits has none while it has no Live TV to set. So this rule's test leaves that row out of both lists.
        let rest: (String) -> Bool = { $0 != "iCloudSync" && $0 != "cat_liveTV" }
        XCTAssertEqual(limited.filter(rest), free.filter(rest), "and nothing else of the page went")

        try watching(.unknown)
        XCTAssertFalse(SettingsContent.remediaRows(for: .root).map(\.id).contains("iCloudSync"),
                       "a user the server has said nothing of can switch iCloud Sync")
    }

    /// Sign Out asks "this device only, or every device" when the sign-in is one iCloud
    /// shares. A profile with no limits is still asked.
    func test_signOut_ofASignInICloudShares_asksAProfileWithNoLimits_thisDeviceOrAllDevices() async throws {
        try await signedInToJellyfin()
        try watching(.none)
        let page = try await serversPageWithTheSignInShared()

        try pressSignOut(on: page)

        let question = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController, "nothing was asked")
        XCTAssertTrue(words(in: question.view).contains("All Devices"), "\(words(in: question.view))")
        XCTAssertTrue(words(in: question.view).contains("This Device Only"), "\(words(in: question.view))")
        // A sign-out is a task of its own: looked for at once, it could not have run yet.
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNotNil(JellyfinSession.account, "and nobody is signed out before it is answered")
    }

    /// "All Devices" signs out every Apple TV that has iCloud Sync on, and each then forgets its
    /// saved users and PINs. A profile with limits is not asked: its Sign Out is this Apple TV's.
    func test_signOut_asAProfileWithLimits_asksNothingOfTheOtherDevices_andSignsThisAppleTVOut() async throws {
        try await signedInToJellyfin()
        try watching(Self.kid)
        let page = try await serversPageWithTheSignInShared()

        try pressSignOut(on: page)

        XCTAssertNil(page.presentedViewController, "a profile with limits was asked: \(words(in: page.presentedViewController?.view))")
        await eventually { JellyfinSession.account == nil }
        XCTAssertNil(JellyfinSession.account, "and its Sign Out did not sign this Apple TV out")
    }

    /// The same for a user the server has said nothing of, who is held to limits until it has.
    func test_signOut_asAUserTheServerHasSaidNothingOf_asksNothingOfTheOtherDevices() async throws {
        try await signedInToJellyfin()
        try watching(.unknown)
        let page = try await serversPageWithTheSignInShared()

        try pressSignOut(on: page)

        XCTAssertNil(page.presentedViewController, "a user nothing is known of was asked: \(words(in: page.presentedViewController?.view))")
        await eventually { JellyfinSession.account == nil }
        XCTAssertNil(JellyfinSession.account, "and its Sign Out did not sign this Apple TV out")
    }

    /// With two or more users saved Remedia asks before every one of them is signed out, unless
    /// the question about the other devices is coming. For a profile with no limits it is,
    /// and that is the one question asked.
    func test_signOut_withTwoUsersSaved_asksAProfileWithNoLimits_aboutTheOtherDevices_andNothingBeforeThat() async throws {
        try await signedInToJellyfin()
        try watching(.none, beside: Self.mia)
        let page = try await serversPageWithTheSignInShared()

        try pressSignOut(on: page)

        let question = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController, "nothing was asked")
        XCTAssertTrue(words(in: question.view).contains("All Devices"), "\(words(in: question.view))")
        XCTAssertFalse(words(in: question.view).contains("Sign Out of Den?"), "Remedia's own question came first: \(words(in: question.view))")
    }

    /// For a profile with limits the question about the other devices is not coming, so Remedia's
    /// own is asked: with two users saved nobody is signed out of this Apple TV by one press.
    func test_signOut_asAProfileWithLimits_withTwoUsersSaved_asksBeforeEveryUserIsSignedOut_andNotAboutTheOtherDevices() async throws {
        try await signedInToJellyfin()
        try watching(Self.kid, beside: Self.mia)
        let page = try await serversPageWithTheSignInShared()

        try pressSignOut(on: page)

        let question = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController, "every user was signed out with nothing asked")
        let asked = words(in: question.view)
        XCTAssertTrue(asked.contains("Sign Out of Den?"), "\(asked)")
        XCTAssertTrue(asked.contains { $0.contains("alex") && $0.contains("mia") }, "it names who is signed out: \(asked)")
        XCTAssertFalse(asked.contains("All Devices"), "a profile with limits is offered the other devices: \(asked)")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNotNil(JellyfinSession.account, "nobody is signed out before that is confirmed")
        XCTAssertEqual(RemediaProfiles.all.count, 2)
    }

    /// Confirmed, that question is the last one: the question about the other devices, with its
    /// "All Devices", does not follow it for a profile with limits, and this Apple TV is signed out.
    func test_signOut_asAProfileWithLimits_withTwoUsersSaved_confirmed_signsThisAppleTVOut_andAsksNothingMore() async throws {
        try await signedInToJellyfin()
        try watching(Self.kid, beside: Self.mia)
        let page = try await serversPageWithTheSignInShared()
        try pressSignOut(on: page)
        let question = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController, "nothing was asked")

        try press("Sign Out", in: question)

        // Signed out, or asked something more: whichever comes.
        await eventually { JellyfinSession.account == nil || page.presentedViewController.map { $0 !== question } == true }
        XCTAssertNil(page.presentedViewController.flatMap { $0 === question ? nil : $0 },
                     "after its own question a profile with limits was asked: \(words(in: page.presentedViewController?.view))")
        XCTAssertNil(JellyfinSession.account, "confirmed, and this Apple TV is still signed in")
        XCTAssertTrue(RemediaProfiles.all.isEmpty, "and its users are still saved: \(RemediaProfiles.all.map(\.account.userName))")
    }

    /// A page builds its rows as it appears, and the server can say a user's limits after that.
    /// Sign Out goes by who is watching at the press: no press signs every user out with
    /// nothing asked because the page was built a moment before the limits came.
    func test_signOut_asAUserWhoseLimitsCameAfterThePageBuiltItsRows_stillAsksBeforeEveryUserIsSignedOut() async throws {
        try await signedInToJellyfin()
        try watching(.none, beside: Self.mia)
        let page = try await serversPageWithTheSignInShared()
        let signOut = try signOutRow()

        try watching(Self.kid, beside: Self.mia)
        signOut(page)

        let question = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController, "every user was signed out with nothing asked")
        let asked = words(in: question.view)
        XCTAssertTrue(asked.contains("Sign Out of Den?"), "\(asked)")
        XCTAssertFalse(asked.contains("All Devices"), "a profile with limits is offered the other devices: \(asked)")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNotNil(JellyfinSession.account, "nobody is signed out before that is confirmed")
        XCTAssertEqual(RemediaProfiles.all.count, 2)
    }

    /// The other way round: a user whose limits the server lifted after the page built its rows
    /// is asked the question about the other devices, and not Remedia's own before it.
    func test_signOut_asAUserWhoseLimitsWereLiftedAfterThePageBuiltItsRows_isAskedAboutTheOtherDevices_andNothingBeforeThat() async throws {
        try await signedInToJellyfin()
        try watching(Self.kid, beside: Self.mia)
        let page = try await serversPageWithTheSignInShared()
        let signOut = try signOutRow()

        try watching(.none, beside: Self.mia)
        signOut(page)

        let question = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController, "nothing was asked")
        XCTAssertTrue(words(in: question.view).contains("All Devices"), "\(words(in: question.view))")
        XCTAssertFalse(words(in: question.view).contains("Sign Out of Den?"), "Remedia's own question came first: \(words(in: question.view))")
        // A sign-out is a task of its own: looked for at once, it could not have run yet.
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNotNil(JellyfinSession.account, "and nobody is signed out before it is answered")
    }

    /// The same for the switch: a row that Settings' first page built for a user with no limits
    /// does not switch iCloud Sync for one who has them by the press.
    func test_iCloudSyncsRow_builtBeforeAUsersLimitsCame_doesNotSwitchForThatUser() async throws {
        try await signedInToJellyfin()
        try watching(.none)
        let row = try syncRow()
        XCTAssertFalse(sync.isEnabled, "premise: iCloud Sync is off")

        try watching(Self.kid)
        try press(row)

        XCTAssertFalse(sync.isEnabled, "a profile with limits switched iCloud Sync on, from a row built before its limits came")

        try watching(.none)
        try press(row)
        XCTAssertTrue(sync.isEnabled, "and a profile with no limits can no longer switch it")
    }

    // MARK: - A sent log

    /// With iCloud Sync on, the sync keeps a print of the Apple account, to notice a switch of
    /// account: sixteen hex characters of a hash of its CloudKit record name. It names nobody and
    /// cannot be turned back into an account, but it is the same in every log and on each of that
    /// person's devices, and its key holds none of the words the snapshot of the settings
    /// (`DiagnosticsReport.settingsSnapshot`) leaves out. A sent log holds neither the print nor
    /// its key.
    func test_aSentLog_holdsNoPrintOfTheAppleAccount() async {
        let print = "0123456789abcdef"
        UserDefaults.standard.set(print, forKey: SyncCatalog.accountPrintKey)
        XCTAssertEqual(DiagnosticsReport.settingsSnapshot()[SyncCatalog.accountPrintKey] as? String, print,
                       "premise: the report's snapshot of the settings carries it")

        let text = await RemediaLogReport.text(window: nil)

        XCTAssertFalse(text.contains(print), "a sent log holds the print of the Apple account")
        XCTAssertFalse(text.contains(SyncCatalog.accountPrintKey), "or the key it is kept under")
        XCTAssertTrue(text.contains("\"settings\""), "premise: the log still carries the settings")
    }

    // MARK: - What the row's description promises

    /// The description's original words promise every Apple TV, iPhone, iPad and Mac, and speak
    /// of servers. Remedia is an Apple TV app with one server. Its description says what follows,
    /// that each Apple TV has the switch, and what stays behind. Reworded in the catalog.
    func test_iCloudSyncsDescription_saysWhatFollows_andPromisesNoIPhoneOrMac() throws {
        let words = try XCTUnwrap(SettingsDescriptorStore.descriptor(for: "iCloudSync")?.description)
        for followed in ["settings", "Seerr", "Live TV sources"] {
            XCTAssertTrue(words.contains(followed), "\(followed) follows, and the description does not say so: \(words)")
        }
        // The sign-in is not kept the same on each Apple TV: iCloud signs nobody in by itself. It is kept for a new one.
        XCTAssertTrue(words.contains("the same on your Apple TVs that have this on, and your Jellyfin sign-in encrypted in iCloud for a new Apple TV"),
                      "what the sign-in is kept for: \(words)")
        for promised in ["iPhone", "iPad", "Mac"] {
            XCTAssertFalse(words.contains(promised), "the description promises \(promised): \(words)")
        }
        XCTAssertTrue(words.contains("your Apple TVs that have this on"), "each Apple TV has the switch: \(words)")
        XCTAssertTrue(words.contains("Users you add stay where you add them"), "what stays on each Apple TV: \(words)")
    }

    /// The panel beside Settings shows three lines of a description. `SettingsDescriptorLengthTests`
    /// measures that, but finds a translation by the English words on screen, which for a reworded
    /// description are not the catalog's key: it measures the English and no other language. Here
    /// each of the app's eight languages is measured.
    func test_iCloudSyncsDescription_fitsThePanel_inEveryLanguageItIsWrittenIn() throws {
        let key = "Keeps your settings, servers and Live TV sources the same on every Apple TV, iPhone, iPad and Mac on your Apple "
            + "Account. Sign-ins are encrypted in iCloud. Watch progress stays with your servers."
        var measured: [String] = []
        for language in Bundle.main.localizations where language != "Base" {
            guard let path = Bundle.main.path(forResource: language, ofType: "lproj"), let bundle = Bundle(path: path) else { continue }
            let words = bundle.localizedString(forKey: key, value: "\u{0}", table: nil)
            guard words != "\u{0}" else { continue }
            measured.append(language)
            let label = UILabel()
            label.font = SettingsLeftPanelView.descriptionFont
            label.numberOfLines = 0
            label.text = words
            let height = label.sizeThatFits(CGSize(width: SettingsLeftPanelView.width, height: .greatestFiniteMagnitude)).height
            let lines = Int((height / label.font.lineHeight).rounded())
            XCTAssertLessThanOrEqual(lines, SettingsLeftPanelView.descriptionLines, "\(language) takes \(lines) lines: \(words)")
            XCTAssertFalse(words.contains("iPhone") || words.contains("iPad") || words.contains("Mac"), "\(language) promises another device: \(words)")
        }
        for language in ["en", "de", "el", "es", "fr", "it", "nl", "pt-BR"] {
            XCTAssertTrue(measured.contains(language), "the description was not found in \(language), so nothing was measured there: \(measured)")
        }
    }

    /// A row never shortens its value: the title gives way. "Activé, réglages seulement" left the
    /// French row reading "Synchronisati…", seen with the remote. Measured in Settings' own row, as
    /// wide as it is beside the panel, at rest, which is its narrower state.
    func test_theRowsWordsForARefusal_leaveItsTitleWhole_inEveryLanguage() async throws {
        let settings = SettingsContainerViewController()
        try await show(settings)
        let index = try XCTUnwrap(SettingsContent.remediaRows(for: .root).firstIndex { $0.id == "iCloudSync" })
        let list = try XCTUnwrap(views(settings.view).compactMap { $0 as? UICollectionView }.first, "Settings shows no list")
        list.layoutIfNeeded()
        let cell = try XCTUnwrap(list.cellForItem(at: IndexPath(item: index, section: 0)) as? SettingsCell)
        /// How much of a title's own width the row gives it, beside a value.
        func room(for title: String, beside value: String) throws -> (has: CGFloat, wants: CGFloat) {
            cell.configure(title: title, value: value, showsChevron: false, destructive: false)
            cell.applyAppearance(focused: false)
            cell.layoutIfNeeded()
            let label = try XCTUnwrap(views(cell).compactMap { $0 as? UILabel }.first { $0.text == title }, "the row shows no title")
            return (label.bounds.width, label.intrinsicContentSize.width)
        }
        // The measure itself: a value too long for any row does cut the title here.
        let crowded = try room(for: "iCloud Sync", beside: String(repeating: "W", count: 30))
        XCTAssertLessThan(crowded.has, crowded.wants - 1, "this row is wider than the one on screen, so nothing is measured")

        for language in ["en", "de", "el", "es", "fr", "it", "nl", "pt-BR"] {
            let bundle = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), "the app is not in \(language)")
            // English is the key itself, and the built app keeps no entry for it.
            let title = bundle.localizedString(forKey: "iCloud Sync", value: "iCloud Sync", table: nil)
            let value = bundle.localizedString(forKey: "On, Settings Only", value: "On, Settings Only", table: nil)
            if language != "en" { XCTAssertNotEqual(value, "On, Settings Only", "the row's words are not translated into \(language)") }
            let given = try room(for: title, beside: value)
            XCTAssertGreaterThanOrEqual(given.has + 0.5, given.wants, "\(language): \"\(title)\" is cut beside \"\(value)\"")
        }
    }

    // MARK: - Helpers

    /// A made-up Seerr: a closed port of this machine, under another name than the Jellyfin server's.
    private static let seerr = URL(string: "http://localhost:9")!

    /// The Apple TV's Seerr as iCloud's record holds it.
    /// Seerr's entry as an Apple TV with this build sends it: the address, with an administrator's say behind it.
    private func seerrEntry(_ address: URL? = nil, at time: Date = Date(timeIntervalSince1970: 5)) -> SyncedAccounts.Entry {
        .init(id: "seerr", kind: "seerr", identity: nil, updatedAt: time, deleted: false,
              body: Self.seerrBody((address ?? Self.seerr).absoluteString))
    }

    /// The body of Seerr's entry. No say: as a build from before the say was kept wrote it.
    private static func seerrBody(_ address: String, say: Int? = 2) -> Data? {
        struct Body: Encodable {
            let address: String
            let say: Int?
        }
        return SyncBodies.encode(Body(address: address, say: say))
    }

    /// This Apple TV connected to Seerr, as a connection made on Settings' Seerr page leaves it,
    /// with no Seerr asked.
    private func connectedToSeerr() throws {
        let session = RemediaSeerr.Account(serverURL: Self.seerr, userName: "alex", jellyfinProviderID: Self.alex.providerID,
                                           jellyfinUserID: Self.alex.userID, permissions: nil)
        UserDefaults.standard.set(Self.seerr.absoluteString, forKey: RemediaSeerr.addressKey)
        UserDefaults.standard.set(try JSONEncoder().encode(session), forKey: RemediaSeerr.accountKey)
        forgettingSeerrAfterwards()
    }

    /// A Seerr for the app to ask, where a test wants to see it asked. A test run asks no other.
    private func seerrAnswers(_ answer: @escaping JellyfinClient.Transport) {
        RemediaSeerr.transport = answer
        forgettingSeerrAfterwards()
    }

    /// A Seerr that signs a Jellyfin user in by Quick Connect, and the Jellyfin that approves
    /// its code: the four answers a connection takes, as the app's own Seerr tests script them.
    private func seerrSignsItsUserIn() {
        seerrAnswers { request in
            let path = request.url?.path ?? ""
            var cookie: String?
            let body: String
            if path.hasSuffix("settings/public") {
                body = #"{"initialized":true,"mediaServerType":2}"#
            } else if path.hasSuffix("quickconnect/initiate") {
                body = #"{"code":"123456","secret":"s3cr3t"}"#
            } else if path.hasSuffix("quickconnect/authenticate") {
                body = #"{"id":2,"displayName":"alex","jellyfinUsername":"alex"}"#
                cookie = "connect.sid=live; Path=/; HttpOnly"
            } else if path.hasSuffix("QuickConnect/Authorize") {
                body = "true"
            } else {
                throw URLError(.cannotConnectToHost)
            }
            let response = request.url.flatMap {
                HTTPURLResponse(url: $0, statusCode: 200, httpVersion: nil, headerFields: cookie.map { ["Set-Cookie": $0] })
            }
            return (Data(body.utf8), response ?? URLResponse())
        }
    }

    private func forgettingSeerrAfterwards() {
        addTeardownBlock { @MainActor in
            RemediaSeerr.transport = nil
            RemediaSeerr.forget()
        }
    }

    /// A server that takes the sign-in iCloud holds, so that a look which takes one signs in
    /// (`DenServer`). What a taken sign-in leaves is cleared afterwards, where a test fails by it.
    /// Returns how often the server has been asked so far.
    private func aServerThatWouldTakeTheSignIn() -> Int {
        URLProtocol.registerClass(DenServer.self)
        addTeardownBlock { @MainActor in
            URLProtocol.unregisterClass(DenServer.self)
            await CredentialRegistry.shared.clearToken(for: .server(providerID: Self.alex.providerID))
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
            RemediaProfiles.forgetAll()
            MediaProviderRegistry.shared.populateFromCurrentAuth()
            MusicProviderRegistry.shared.populateFromCurrentAuth()
            JellyfinSession.onChanged?()
        }
        return DenServer.asked.all.count
    }

    /// iCloud Sync switched on, and its look at iCloud's record over. Called again: another look.
    private func synced() async {
        RemediaSyncReport.shared.forget()
        sync.setEnabled(false)
        iCloud.account = true
        sync.setEnabled(true)
        await eventually { RemediaSyncReport.shared.signIns != .notAsked }
    }

    /// A Jellyfin sign-in as iCloud's record holds one.
    private func entry(_ other: JellyfinSession.Account? = nil, at time: TimeInterval = 5) -> SyncedAccounts.Entry {
        let account = other ?? Self.alex
        return .init(id: account.providerID, kind: "jellyfin", identity: nil, updatedAt: Date(timeIntervalSince1970: time), deleted: false,
              body: SyncBodies.encode(MediaServerSyncBody(account: account, token: "a-token")))
    }

    /// The Welcome screen's cards as they stand on the screen, from the left: every button with a
    /// picture. Start Watching has none.
    private func cards(_ landing: SetupLandingViewController) -> [UIButton] {
        landing.view.layoutIfNeeded()
        return views(landing.view).compactMap { $0 as? UIButton }.filter { $0.configuration?.image != nil }
            .sorted { $0.convert($0.bounds, to: landing.view).minX < $1.convert($1.bounds, to: landing.view).minX }
    }

    private func titles(_ landing: SetupLandingViewController) -> [String] { cards(landing).compactMap { $0.configuration?.title } }

    /// The line under a card's title.
    private func prompt(_ card: UIButton) -> String? { card.configuration?.attributedSubtitle.map { String($0.characters) } }

    /// The Welcome screen of an Apple TV whose iCloud holds alex's sign-in, with the offer on it.
    private func welcomeWithTheOffer() async throws -> (landing: SetupLandingViewController, card: UIButton) {
        iCloud.account = true
        iCloud.stored = SyncedAccounts(entries: [entry()])
        let landing = SetupLandingViewController()
        try await show(landing)
        await eventually { self.titles(landing).first == "iCloud" }
        return (landing, try XCTUnwrap(cards(landing).first { $0.configuration?.title == "iCloud" }, "the Welcome screen offers nothing from iCloud"))
    }

    /// The server the sign-in from iCloud is tried on. It answers `Users/Me` as `answer` says and keeps what it was asked.
    /// With `once`, it answers only when that is set.
    private func server(_ answer: @escaping @Sendable () throws -> Int, once ready: Flag? = nil) -> Asked {
        let asked = Asked()
        let transportWas = RemediaCloudOffer.transport
        RemediaCloudOffer.transport = { request in
            asked.add(request)
            while let ready, !ready.isSet { try await Task.sleep(for: .milliseconds(5)) }
            let status = try answer()
            let response = request.url.flatMap { HTTPURLResponse(url: $0, statusCode: status, httpVersion: nil, headerFields: nil) }
            return (Data(#"{"Id":"u1","Name":"alex"}"#.utf8), response ?? URLResponse())
        }
        addTeardownBlock { @MainActor in
            RemediaCloudOffer.transport = transportWas
            // What a taken sign-in left: the account goes with `touched`, and the app's own stores let go of the stand-in server.
            await CredentialRegistry.shared.clearToken(for: .server(providerID: Self.alex.providerID))
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
            RemediaProfiles.forgetAll()
            MediaProviderRegistry.shared.populateFromCurrentAuth()
            MusicProviderRegistry.shared.populateFromCurrentAuth()
            JellyfinSession.onChanged?()
        }
        return asked
    }

    private func syncRow() throws -> SettingsRowItem {
        try XCTUnwrap(SettingsContent.remediaRows(for: .root).first { $0.id == "iCloudSync" }, "Settings' first page has no iCloud Sync row")
    }

    private func press(_ row: SettingsRowItem) throws {
        guard case .cycle(_, let next) = row.kind else { return XCTFail("the row is no switch") }
        next()
    }

    /// A child, as a Jellyfin server says one: nothing over PG, and nothing unrated.
    private static let kid = RemediaProfileLimits(maxScore: 10, blockUnrated: ["Movie", "Series"], isRead: true)

    /// A second user of the made-up server.
    private static let mia = JellyfinSession.Account(serverURL: alex.serverURL, serverID: alex.serverID, serverName: alex.serverName,
                                                     userID: "u2", userName: "mia")

    /// This Apple TV's saved users, as the app keeps them: whoever is signed in, with `limits` as
    /// the server said them, and `other` beside it with the same. No server is asked.
    private func watching(_ limits: RemediaProfileLimits, beside other: JellyfinSession.Account? = nil) throws {
        let users = ([Self.alex] + [other].compactMap { $0 }).map { RemediaProfiles.Profile(account: $0, limits: limits) }
        UserDefaults.standard.set(try JSONEncoder().encode(users), forKey: RemediaProfiles.key)
        RemediaProfiles.noteActive()
        addTeardownBlock { @MainActor in
            // The sign-in goes first. Teardowns run last in, first out, so the one that signed in is
            // still to come, and with a sign-in there the app's stores save its user again.
            await CredentialRegistry.shared.clearToken(for: .server(providerID: Self.alex.providerID))
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
            RemediaProfiles.forgetAll()
            MediaProviderRegistry.shared.populateFromCurrentAuth()
            MusicProviderRegistry.shared.populateFromCurrentAuth()
            JellyfinSession.onChanged?()
        }
    }

    /// A page for Sign Out to ask on, with the sign-in in step with iCloud: one iCloud shares.
    private func serversPageWithTheSignInShared() async throws -> UIViewController {
        await synced()
        XCTAssertTrue(sync.isSynced(accountID: Self.alex.providerID), "premise: the sign-in is one iCloud shares")
        let page = UIViewController()
        try await show(page)
        return page
    }

    /// Sign Out, as the Jellyfin server's page has the row when it builds its rows: what a press on it does.
    private func signOutRow() throws -> (UIViewController) -> Void {
        let row = try XCTUnwrap(SettingsContent.remediaRows(for: .jellyfin).first { $0.id == "jellyfinSignOut" }, "the server's page has no Sign Out")
        guard case .action(_, let signOut) = row.kind else {
            XCTFail("Sign Out is no button")
            return { _ in }
        }
        return signOut
    }

    /// Sign Out pressed on a page that has just built its rows.
    private func pressSignOut(on page: UIViewController) throws {
        try signOutRow()(page)
    }

    /// Presses a question's button by its title. The button takes Select through a recognizer
    /// of its own, which a test cannot press, so what that recognizer calls is called by name.
    /// A button that no longer has that name ends the test there: called all the same, it would end the run.
    private func press(_ title: String, in question: UIViewController) throws {
        let button = try XCTUnwrap(views(question.view).compactMap { $0 as? PopupPillButton }.first { words(in: $0) == [title] },
                                   "the question has no \(title): \(words(in: question.view))")
        let pressed = NSSelectorFromString("pressed")
        _ = try XCTUnwrap(button.responds(to: pressed) ? pressed : nil, "the button is pressed another way now")
        button.perform(pressed)
    }

    /// A Jellyfin sign-in as the app keeps one, with no server asked: something for iCloud to carry.
    private func signedInToJellyfin() async throws {
        let account = Self.alex
        let scope = CredentialScope.server(providerID: account.providerID)
        let accountWas = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        try await CredentialRegistry.shared.setToken("a-token", for: scope)
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        addTeardownBlock { @MainActor in
            await CredentialRegistry.shared.clearToken(for: scope)
            UserDefaults.standard.set(accountWas, forKey: JellyfinSession.accountKey)
        }
    }

    /// A window of the test's own on the simulator's screen, so a page appears as it does in the app.
    private func show(_ screen: UIViewController) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let wasKey = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.screen.bounds
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = screen
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            await Self.settled()
            window.rootViewController?.dismiss(animated: false)
            await Self.settled()
            window.isHidden = true
            wasKey?.makeKey()
            await Self.settled()
        }
        await Self.settled()
    }

    private static func settled() async {
        for _ in 0..<2 { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func views(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views) }

    /// The words a view shows, in the order it holds them. A hidden label shows none.
    private func words(in view: UIView?) -> [String] {
        guard let view else { return [] }
        return views(view).compactMap { $0 as? UILabel }.filter { !$0.isHidden }.compactMap(\.text).filter { !$0.isEmpty }
    }

    /// Waits for `arrived`, ten seconds at most by the clock: with other test runs beside this
    /// one, the Mac takes that long now and then. A test that passes does not wait.
    private func eventually(within seconds: TimeInterval = 10, _ arrived: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !arrived(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
    }
}
