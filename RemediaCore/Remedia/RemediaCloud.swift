// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCloud.swift
//  Remedia
//
//  iCloud as `CloudSync` reaches it, and what the last look at iCloud's record of sign-ins came to.
//
//  `CloudSync` made its own key-value store and its own CloudKit vault, so nothing could run it
//  without Apple, and no test had ever switched iCloud Sync on. It takes both from here
//  (two marked lines in `CloudSync.swift`), and a test hands it stand-ins. A test run that hands
//  it none has no iCloud at all.
//
//  It also kept a refusal to itself: a CloudKit error was one line of the log while Settings went
//  on saying On. `RemediaSyncReport` keeps what each cycle came to (one marked line in
//  `CloudSync.runAccountSync`), for the Settings row (`RemediaSyncRow`) and for the log.
//
//  And a new Apple TV had no way to take a sign-in from iCloud: `signInOnOffer` is the look the
//  Welcome screen makes for one (`RemediaCloudOffer`), and `signedInHere` the mark that keeps
//  the offer from an Apple TV that is not new to Remedia.
//
//  That card is the one way a sign-in comes out of iCloud. A look with the inherited kind,
//  `SyncedAccountKind.jellyfin`, signed an Apple TV in by itself whenever nobody was signed in
//  there: `SyncedAccountKind.remediaJellyfin` is that kind without the taking, and
//  `CloudSync.syncedAccountKinds` lists it.
//

import CloudKit
import Combine
import Foundation

@MainActor
enum RemediaCloud {
    /// iCloud's record of sign-ins, with the two things `CloudSync` asks CloudKit about the Apple account.
    protocol Vault: AccountVaulting {
        func accountAvailable() async -> Bool
        func accountIdentity() async -> String?
    }

    /// What `CloudSync` is handed. A test puts its own here before it makes a `CloudSync`.
    static var vault: () -> any Vault = { appVault() }
    static var store: () -> any KeyValueStore = { appStore() }
    /// The app's own sync, as Remedia's screens read it. A test hands them one of its own.
    static var sync: CloudSync = .shared

    /// The app's own: CloudKit's vault and iCloud's key-value store. In a test run neither, so a
    /// test that switches iCloud Sync on without a stand-in asks Apple nothing and writes nothing
    /// to the simulator's own iCloud store.
    static func appVault() -> any Vault { isTestRun ? NoAccount() : AccountVault() }
    static func appStore() -> any KeyValueStore {
        guard isTestRun else { return UbiquitousKeyValueStore() }
        // Each store handed out in a test run is empty. What the settings agreed with the last one
        // goes too: kept, every setting would read as one removed on another device, and be removed here.
        UserDefaults.standard.removeObject(forKey: SyncCatalog.stateKey)
        return KeptInMemory()
    }

    nonisolated static var isTestRun: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
}

extension AccountVault: RemediaCloud.Vault {}

// MARK: - A new Apple TV

extension RemediaCloud {
    /// A Jellyfin sign-in that iCloud's record holds.
    struct SignIn: Equatable {
        let account: JellyfinSession.Account
        let token: String
        /// The entry of iCloud's record it was read from: what the sync's books take once it is signed in with.
        let entry: SyncedAccounts.Entry
    }

    /// The sign-in the Welcome screen may offer: iCloud holds one, and this Apple TV has none and
    /// shows no trace of having had one. A trace is iCloud Sync being on; the mark
    /// (`signedInHere`), which builds have set since they had it; a sign-in to the same server
    /// that is still in the Keychain, which an older build left when Remedia was deleted; or a
    /// sign-out of it that the settings still know of. A look only: nothing is written to iCloud,
    /// nobody is signed in and iCloud Sync stays as it is. Each look says in the log what it
    /// found, with no name in it.
    static func signInOnOffer() async -> SignIn? {
        guard JellyfinSession.account == nil else { return nil }
        let found = "iCloud sign-in to offer: "
        // The switch is in Settings, which opens only after a sign-in, and the card switches it on as it signs in.
        guard !sync.isEnabled else {
            RemediaSyncReport.note(found + "none, iCloud Sync is on here, so Remedia was signed in on this Apple TV before")
            return nil
        }
        // Deleted and installed again, Remedia looks new to itself: its settings went with it, and
        // with them what it was signed out of and its saved users, whose PINs then guard nothing.
        // One press would sign whoever holds the remote in as the first user. The Keychain's mark stays.
        guard !signedInHere.isSet else {
            RemediaSyncReport.note(found + "none, Remedia was signed in on this Apple TV before")
            return nil
        }
        let vault = vault()
        guard await vault.accountAvailable() else {
            RemediaSyncReport.note(found + "none, this Apple TV has no iCloud account")
            return nil
        }
        let record: SyncedAccounts
        do {
            record = try await vault.fetch().accounts
        } catch {
            RemediaSyncReport.note(found + "none, iCloud's record could not be read (\(RemediaSyncReport.name(error)))")
            return nil
        }
        // Of two servers' sign-ins, the one changed last is the one in use.
        let held = record.entries.filter { $0.kind == SyncedAccountKind.jellyfin.kind && !$0.deleted }
            .sorted { $0.updatedAt > $1.updatedAt }
        var why = "none, iCloud holds no Jellyfin sign-in"
        for entry in held {
            guard let body = SyncBodies.decode(MediaServerSyncBody<JellyfinSession.Account>.self, entry.body) else { continue }
            // Sign Out keeps its word: one press, with nothing typed, would undo it for whoever holds the remote.
            if sync.isSignedOutHere(accountID: entry.id) {
                why = "none, it was signed out of on this Apple TV"
                continue
            }
            // A build from before the mark, deleted while signed in, left its sign-in in the Keychain:
            // this Apple TV is not new to that server, and its saved users and PINs went with the app.
            if CredentialRegistry.shared.token(for: .server(providerID: body.account.providerID)) != nil {
                why = "none, this Apple TV still keeps a sign-in to its server"
                continue
            }
            RemediaSyncReport.note(found + "found")
            return SignIn(account: body.account, token: body.token, entry: entry)
        }
        RemediaSyncReport.note(found + why)
        return nil
    }
}

// MARK: - iCloud signs nobody in by itself

extension SyncedAccountKind {
    /// The kind for the Jellyfin sign-in (`SyncedAccountKind.jellyfin`) without the taking:
    /// iCloud signs no Apple TV in by itself. With the taking, a look signs in with the sign-in
    /// iCloud holds whenever nobody is signed in. So after Sign Out, All Devices and a new
    /// sign-in on one Apple TV, the others came back signed in as that user, and the users and
    /// PINs they had saved were gone. Here a look leaves the sign-in in iCloud. It still puts
    /// this Apple TV's own there, and still signs this Apple TV out when it was signed out of on
    /// every device.
    static var remediaJellyfin: SyncedAccountKind {
        let base = SyncedAccountKind.jellyfin
        return SyncedAccountKind(
            kind: base.kind, updatesInPlace: base.updatesInPlace,
            export: base.export,
            adopt: { _ in
                // Refused: the coordinator then asks once for each start and each change of iCloud's entry.
                RemediaSyncReport.note("iCloud sign-ins: iCloud holds a Jellyfin sign-in, which no look takes by itself")
                return .refused
            },
            remove: base.remove)
    }
}

// MARK: - An Apple TV that was signed in before

extension RemediaCloud {
    /// A mark that Remedia was signed in to a Jellyfin server on this Apple TV at some time.
    @MainActor
    protocol Mark: AnyObject {
        var isSet: Bool { get }
        func set()
    }

    /// The mark a sign-in sets (`RemediaLinks.serversChanged`) and `signInOnOffer` reads. Nothing
    /// takes it off. A test hands it one of its own.
    static var signedInHere: any Mark = appMark()

    /// The app's own mark is in the Keychain. In a test run it is kept in memory, so a test that
    /// signs in leaves nothing in the simulator's Keychain for the next run to find.
    static func appMark(testRun: Bool = isTestRun) -> any Mark { testRun ? MarkInMemory() : RemediaKeychainMark() }
}

/// A mark in the Keychain, which outlives the app being deleted. Its settings do not. It holds
/// nothing of the sign-in: that there was one is all it says.
final class RemediaKeychainMark: RemediaCloud.Mark {
    /// The key the mark is kept under. Once a build has shipped with it, another key makes every
    /// marked Apple TV read as new.
    static let key = "remediaSignedInHere"

    private let key: String
    private let keep: (String, String) -> Bool
    /// Once it is seen set, the Keychain is not read again. Until then each look and each note
    /// of the servers reads it.
    private var seen = false
    private var saidItFailed = false

    /// The mark is kept under the Keychain's old name too, which builds before the rename read.
    init(key: String = RemediaKeychainMark.key, keep: @escaping (String, String) -> Bool = { KeychainHelper.setUnderBothNames($0, forKey: $1) }) {
        self.key = key
        self.keep = keep
    }

    var isSet: Bool {
        if !seen { seen = KeychainHelper.get(key) != nil }
        return seen
    }

    /// Nobody can see a Keychain from outside an Apple TV, so the log says when the mark is first
    /// set, and once for each start when the Keychain will not keep it: unmarked, the Apple TV
    /// counts as new to Remedia.
    func set() {
        guard !isSet else { return }
        seen = keep("1", key)
        let marking = "iCloud sign-in to offer: this Apple TV "
        if seen {
            RemediaSyncReport.note(marking + "is marked as one Remedia was signed in on")
        } else if !saidItFailed {
            saidItFailed = true
            RemediaSyncReport.note(marking + "could not be marked as one Remedia was signed in on")
        }
    }
}

private final class MarkInMemory: RemediaCloud.Mark {
    private(set) var isSet = false
    func set() { isSet = true }
}

/// A device with no iCloud account: `CloudSync` asks for the record only once an account is there.
private final class NoAccount: RemediaCloud.Vault {
    func accountAvailable() async -> Bool { false }
    func accountIdentity() async -> String? { nil }
    func fetch() async throws -> VaultSnapshot { throw CKError(.notAuthenticated) }
    func save(_ accounts: SyncedAccounts, over snapshot: VaultSnapshot) async throws -> VaultSaveResult {
        throw CKError(.notAuthenticated)
    }
}

/// A key-value store nobody else sees. It keeps what it is given: to `PreferenceMirror`, a value
/// that is gone from the store was removed on another device, and is removed here.
private final class KeptInMemory: KeyValueStore {
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
    func allKeys() -> [String] { Array(values.keys) }
    func synchronize() {}
}

/// What the last look at iCloud's record of sign-ins came to.
@MainActor
final class RemediaSyncReport: ObservableObject {
    static let shared = RemediaSyncReport()

    /// The log's line, which Send Log carries. It holds an error's domain and code and never its
    /// words: a CloudKit error can describe the record it failed on.
    static var note: (String) -> Void = { DiagLog.notice(.sync, $0) }

    enum SignIns: Equatable {
        /// The record has not been looked at since the switch went on.
        case notAsked
        /// A look ended with no error: what this Apple TV has is in the record, and what the
        /// record holds was taken, left to wait (a Seerr address with nobody signed in) or refused
        /// (a Jellyfin sign-in, which no look takes: `SyncedAccountKind.remediaJellyfin`).
        case inStep
        /// iCloud answered, and would not give or take the record. The error's domain and code,
        /// and those of the error under it.
        case refused(String)
    }

    @Published private(set) var signIns: SignIns = .notAsked
    private var said: String?

    /// Runs one cycle and keeps what it came to. The cycle's own answer, or its error, goes on to
    /// whoever ran it.
    func noting<T>(_ cycle: () async throws -> T) async throws -> T {
        do {
            let answer = try await cycle()
            signIns = .inStep
            say("iCloud sign-ins: in step with iCloud")
            // A look answers true when it signed something in or out here, to match iCloud. Said each
            // time: each is an event, and the log's word of why an Apple TV signed out by itself. A look
            // that changed something here and then could not save throws: it says only that it failed.
            if answer as? Bool == true { Self.note("iCloud sign-ins: this Apple TV was changed to match iCloud") }
            return answer
        } catch {
            // Stopped by the app itself, for a newer cycle: iCloud said nothing.
            if Task.isCancelled { throw error }
            let why = Self.name(error)
            if Self.isNoAnswer(error) {
                // Nothing is known that was not known before, so the row says what it said.
                say("iCloud sign-ins: iCloud could not be reached (\(why))")
            } else {
                signIns = .refused(why)
                say("iCloud sign-ins: not in step with iCloud (\(why))")
            }
            throw error
        }
    }

    /// The switch went off or on: what an earlier look came to says nothing now.
    func forget() {
        signIns = .notAsked
        said = nil
    }

    /// Once for each change, so a refusal at every cycle is one line.
    private func say(_ line: String) {
        guard line != said else { return }
        said = line
        Self.note(line)
    }

    /// An error's domain and code, and those of the error under it.
    static func name(_ error: Error) -> String {
        let ns = error as NSError
        let under = (ns.userInfo[NSUnderlyingErrorKey] as? NSError).map { ", under it \($0.domain) \($0.code)" } ?? ""
        return "\(ns.domain) \(ns.code)\(under)"
    }

    /// The network, or iCloud itself, was not there to answer. Nothing was refused.
    private static func isNoAnswer(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain { return true }
        guard ns.domain == CKErrorDomain, let code = CKError.Code(rawValue: ns.code) else { return false }
        switch code {
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy,
             .operationCancelled, .serverResponseLost, .accountTemporarilyUnavailable:
            return true
        default:
            return false
        }
    }
}
