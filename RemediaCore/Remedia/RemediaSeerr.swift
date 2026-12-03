// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeerr.swift
//  Remedia
//
//  The Seerr server the app is connected to: which one, as whom, and with which Jellyfin
//  sign-in. One at a time, as with the Jellyfin server. The cookies are in the Keychain and
//  the rest in UserDefaults. With iCloud Sync on, the address and the say behind it ride iCloud's
//  encrypted record (the extension at the end of this file). Nothing else of it leaves the device.
//
//  With more than one Jellyfin user on the Apple TV (`RemediaProfiles`), the address is the Apple
//  TV's and each user has its own session: Seerr's cookies and the Seerr user, kept under
//  that Jellyfin user. A user entered with no session is connected quietly, by a Quick Connect
//  its own Jellyfin token approves. One Seerr refuses has none: its pages show the library alone.
//  What Seerr lists for the user who is watching is held to that user's limits (`RemediaSeerrLimits`).
//

import Foundation

@MainActor
enum RemediaSeerr {
    struct Account: Codable, Equatable {
        let serverURL: URL
        let userName: String
        /// The Jellyfin sign-in the session was made with. Another one does not get it.
        let jellyfinProviderID: String
        let jellyfinUserID: String
        /// Seerr's permissions for the user, as its sign-in said them. nil: not known.
        var permissions: Int?

        /// The server as Settings names it: its host, with its port when it has one.
        var host: String {
            let host = serverURL.host() ?? serverURL.absoluteString
            return serverURL.port.map { "\(host):\($0)" } ?? host
        }
    }

    /// The record and the cookies of the first user. Any other user's are under
    /// `RemediaProfiles.scoped` of these.
    nonisolated static let accountKey = "remediaSeerrAccount"
    nonisolated static let cookiesKey = "remedia.seerr.cookies"
    nonisolated static let addressKey = "remediaSeerrAddress"
    /// How much say stands behind the address (`say(of:asked:)`). None kept: an administrator's, or
    /// an address from before this was kept, which counts for everybody as it did.
    nonisolated static let addressSayKey = "remediaSeerrAddressSay"
    /// Posted when a connection is made, when one is forgotten or put away, and when what Seerr
    /// may show the user who is watching has changed.
    nonisolated static let changedNotification = Notification.Name("remedia.seerr.changed")

    /// The app's own transports unless a test sets one. It serves the Seerr and the Jellyfin calls.
    static var transport: JellyfinClient.Transport?

    /// Where the line about a connection attempt goes: the app's log, unless a test sets it.
    static var note: (String) -> Void = { DiagLog.notice(.connection, $0) }

    /// The connection of the user who is watching, while its session is held, the Jellyfin
    /// sign-in is the one it was made with, and it is at the Apple TV's Seerr: when another user
    /// has connected the Apple TV to a Seerr somewhere else, a session at the old one is not used.
    static var account: Account? {
        guard let record, madeWithTheJellyfinSignIn(record), record.serverURL == address, !keptCookies.isEmpty else { return nil }
        return record
    }

    /// The Apple TV's Seerr: one address, whoever is watching. Who is signed in there by itself is
    /// `signsInByItself`: an address set by a user with no say is in use for that user alone. Set when a user connects on
    /// Settings' Seerr page. An install from before profiles kept it with its one user's session.
    static var address: URL? {
        UserDefaults.standard.string(forKey: addressKey).flatMap(URL.init(string:)) ?? record(under: accountKey)?.serverURL
    }

    /// The address Settings' Seerr page opens on: the Apple TV's, while the user who is watching
    /// would be signed in there by itself. One set by somebody with less say is not offered: a
    /// press of Connect on it approves its code, so that user types the address it means.
    static var lastAddress: String? { signsInByItself ? address?.absoluteString : nil }

    /// Whether Seerr lets the user who is watching ask for films, or for series: its sign-in says
    /// so, as a bit mask (measured on 3.5.2: 2 an administrator, 32 request, 262144 films, 524288
    /// series). Not known is yes, as before: Seerr has the last word on a request.
    static func mayRequest(films: Bool) -> Bool {
        guard let permissions = account?.permissions else { return true }
        return permissions & (2 | 32 | (films ? 262_144 : 524_288)) != 0
    }

    /// The client for the connection: one instance until the connection changes.
    static var client: RemediaSeerrClient? {
        guard let account, let jellyfin = jellyfinSide() else { return nil }
        if let held, held.account == account { return held.client }
        let (client, number) = makeClient(at: account.serverURL, cookies: keptCookies, jellyfin: jellyfin)
        held = (account, client, number)
        return client
    }

    /// Where a typed address may be: as typed, and for a home address typed with no port, on
    /// Seerr's own port too.
    static func addresses(typed: String) -> [URL] {
        guard let url = RemediaServerAddress.url(typed: typed), url.host() != nil else { return [] }
        guard url.port == nil, RemediaServerAddress.isAtHome(url),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return [url] }
        parts.port = seerrPort
        return [url] + (parts.url.map { [$0] } ?? [])
    }

    /// Connects to the Seerr at a typed address with the Jellyfin sign-in the app holds. The
    /// password is for a Jellyfin server with Quick Connect off, and is kept nowhere.
    ///
    /// An address with another still to try is a guess: port 80, which nobody typed. So whatever
    /// it answered, the next is asked. A proxy there that sends on to an https this Apple TV does
    /// not trust, or another app that answers as a Seerr, once ended the attempt before Seerr's
    /// own port was asked. When no address is a Seerr to sign in to, the last one's word is told
    /// if a Seerr answered there, and otherwise the first failure, which is the typed address's.
    static func connect(typed: String, password: String? = nil) async throws -> Account {
        guard let signedIn = JellyfinSession.account, let jellyfin = jellyfinSide() else { throw RemediaSeerrError.signedOut }
        var firstError: RemediaSeerrError?
        let tries = addresses(typed: typed)
        var asked: [String] = []
        defer { note(line(typed: typed, asked: asked)) }
        /// `work`, with its failure written down against the address it was asked of.
        func asking<Answer>(_ place: String, _ work: () async throws -> Answer) async throws -> Answer {
            do {
                return try await work()
            } catch {
                asked.append("\(place) \(kind(of: error)).")
                throw error
            }
        }
        for (index, url) in tries.enumerated() {
            let (client, number) = makeClient(at: url, cookies: [:], jellyfin: jellyfin)
            let place = "Asked \(DiagLog.describe(url: url.absoluteString)):"
            do {
                try await asking(place) { try await client.check() }
            } catch let error as RemediaSeerrError where index < tries.count - 1 || error == .unreachable || error == .notSeerr {
                firstError = firstError ?? error
                continue
            }
            let user = try await asking(place + " sign-in") { try await client.signIn(password: password) }
            let account = Account(serverURL: url, userName: user.displayName ?? user.jellyfinUsername ?? signedIn.userName,
                                  jellyfinProviderID: signedIn.providerID, jellyfinUserID: signedIn.userID, permissions: user.permissions)
            try await asking(place + " sign-in") {
                guard await keep(account, of: client, number: number, byHand: true) else { throw RemediaSeerrError.signedOut }
            }
            asked.append("\(place) connected.")
            return account
        }
        throw firstError ?? .unreachable
    }

    /// What an attempt to connect writes to the log, so Send Log can show why one failed.
    /// First the marks of what was typed, in order, with every letter
    /// and digit left out: `http://192.168.1.100:5055` is `: / / . . . :`, and a slip shows
    /// (`: \ \`). They are set apart because Send Log takes whatever follows "://" for a host.
    /// Then each address asked, by its kind as `DiagLog` names one, with what it answered.
    /// Never the address.
    private static func line(typed: String, asked: [String]) -> String {
        let marks = typed.filter { !$0.isLetter && !$0.isNumber }.prefix(40).map { $0.isWhitespace ? "space" : String($0) }
        return "Seerr address typed with marks \"\(marks.joined(separator: " "))\". "
            + (asked.isEmpty ? "No address could be read from it." : asked.joined(separator: " "))
    }

    /// A failure by its kind. Any other error is named by its domain and code alone: written
    /// out, a URL error carries the address it failed at.
    private static func kind(of error: Error) -> String {
        (error as? RemediaSeerrError).map { "\($0)" } ?? DiagLog.describe(error)
    }

    /// Forgets the connection, the address included, and tells Seerr its session is over. Seerr
    /// gone or moved is the usual reason to sign out, so nothing here waits for its answer. The
    /// task ends when Seerr has been told, or could not be.
    @discardableResult
    static func signOut() -> Task<Void, Never> {
        let leaving = client
        forget()
        // The other Apple TVs keep their Seerr, and this one does not take it from iCloud again.
        RemediaCloud.sync.signedOut(accountID: syncID, identity: nil, scope: .thisDevice)
        return Task { await leaving?.signOut() }
    }

    /// Forgets the Apple TV's Seerr on this device: its address, and every user's session there.
    /// Seerr is not told.
    // ponytail: the sessions of the users who are not watching stay alive at Seerr until they run out
    // (thirty days). Sign each out with its own cookies if that ever matters.
    static func forget() {
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(accountKey) {
            defaults.removeObject(forKey: key)
            KeychainHelper.delete(cookiesKey + String(key.dropFirst(accountKey.count)))
        }
        // Cookies can be there with no record: an install's Keychain outlives its other data.
        KeychainHelper.delete(cookiesKey)
        KeychainHelper.delete(RemediaProfiles.scoped(cookiesKey))
        defaults.removeObject(forKey: addressKey)
        defaults.removeObject(forKey: addressSayKey)
        held = nil
        permissionsRead = []
        refused = []
        heldBack = []
        saidInTheClear = false
        RemediaSeerrLimits.shared.set(rule())
        NotificationCenter.default.post(name: changedNotification, object: nil)
    }

    /// Called at every reload of the servers. With nobody signed in to Jellyfin the Apple TV's
    /// Seerr is forgotten. Otherwise Seerr's titles are held to the limits of whoever is watching,
    /// and that user's session is the one in use: one that is kept, or one made quietly now.
    static func jellyfinChanged() {
        guard JellyfinSession.account != nil else {
            return address != nil || record != nil || !keptCookies.isEmpty ? forget() : holdToLimits()
        }
        // Never another user's client.
        if let held, !madeWithTheJellyfinSignIn(held.account) { putAway() }
        holdToLimits()
        if account == nil { connectQuietly() } else { readPermissions() }
    }

    // MARK: - Whose word the address is

    // Seerr signs a Jellyfin user in by a Quick Connect: it names a code, the app approves the code
    // on Jellyfin with that user's token, and Seerr finishes with the code's secret. Whatever
    // answers at the address can name a code it started on the Jellyfin server itself, and is then
    // handed a Jellyfin sign-in as the user who approved. So the
    // address is worth what the word of whoever set it is worth. A user is signed in by itself only
    // at an address that somebody with at least as much say as it has stands
    // behind, and never at one set by somebody with none: that address is its setter's alone, by
    // the setter's own press of Connect.

    /// An administrator of the Jellyfin server 2, whoever set the app up 1, anybody else 0.
    /// `asked` is the user whose sign-in would be handed over: one the server has said nothing of
    /// may be an administrator, and counts as one. With no saved user at all the one sign-in is
    /// whoever set the app up.
    private static func say(of profile: RemediaProfiles.Profile?, asked: Bool) -> Int {
        guard let profile else { return RemediaProfiles.all.isEmpty ? 1 : (asked ? 2 : 0) }
        if profile.limits.isAdministrator || (asked && profile.limits.isUnknown) { return 2 }
        return profile.id == RemediaProfiles.first?.id ? 1 : 0
    }

    /// The say behind the Apple TV's address.
    private static var addressSay: Int { UserDefaults.standard.object(forKey: addressSayKey) as? Int ?? 2 }

    /// The say the user who is watching asks of an address before it is signed in there with no press
    /// of its own: its own, and never none.
    private static var asks: Int { max(1, say(of: RemediaProfiles.active, asked: true)) }

    /// Whether the user who is watching may be signed in at the Apple TV's address with no press of its own.
    static var signsInByItself: Bool { addressSay >= asks }

    /// A press of Connect on Settings' Seerr page stands behind `url` with the say of whoever
    /// pressed. At the address already in place, spelled as it is kept, a press with less say takes
    /// nothing away: with Quick Connect off on Jellyfin every user presses there. Called before the
    /// address is kept.
    // ponytail: the same Seerr typed another way (its name where its number is kept, other capitals)
    // is another address, and is worth the say of whoever typed it. Compare where the two lead if
    // a household ever trips on it.
    private static func vouch(for url: URL) {
        let mine = say(of: RemediaProfiles.active, asked: false)
        setAddressSay(url == address ? max(addressSay, mine) : mine)
    }

    private static func setAddressSay(_ say: Int) {
        if say >= 2 {
            UserDefaults.standard.removeObject(forKey: addressSayKey)
        } else {
            UserDefaults.standard.set(say, forKey: addressSayKey)
        }
        heldBack = []
        saidInTheClear = false
    }

    /// The users not signed in by themselves at the address as it stands, since the app started.
    /// Each is one line of the log.
    private static var heldBack: Set<String> = []

    /// The limits of whoever is watching were read again (`RemediaLinks.serversChanged`). Seerr's
    /// titles are held to them, and a user who was not signed in by itself while the server had
    /// said nothing of it is, once it is known to be no administrator.
    static func limitsRead() {
        holdToLimits()
        // Anybody else was asked for already, by `jellyfinChanged`.
        if let signedIn = JellyfinSession.account, account == nil, heldBack.contains(who(signedIn)) { connectQuietly() }
    }

    // MARK: - Under a profile

    /// The session of whoever was watching is put away: its client is let go, and what the lists
    /// and the pages kept of it is dropped. What is kept of it on disk stays, under that user.
    static func putAway() {
        held = nil
        permissionsRead = []
        NotificationCenter.default.post(name: changedNotification, object: nil)
    }

    /// Holds Seerr's titles to the limits of whoever is watching, as last read, and to what Seerr
    /// lets that user ask for. Lists made under another rule are dropped.
    static func holdToLimits() {
        if RemediaSeerrLimits.shared.set(rule()) { NotificationCenter.default.post(name: changedNotification, object: nil) }
    }

    /// None for a user with no limits whom Seerr lets ask for films and series alike.
    private static func rule() -> RemediaSeerrLimits.Rule? {
        guard let signedIn = JellyfinSession.account else { return nil }
        let limits = RemediaProfiles.active?.limits ?? .none
        let films = mayRequest(films: true), series = mayRequest(films: false)
        guard limits.judgesTitles || !films || !series else { return nil }
        let trusted = address.map { $0.scheme?.lowercased() == "https" || RemediaServerAddress.isAtHome($0) } ?? true
        return .init(user: signedIn.userID, limits: limits, table: RemediaProfiles.ratingTable, films: films, series: series,
                     trusted: trusted)
    }

    /// The users whose permissions were read from Seerr since the app started, or since they were entered.
    private static var permissionsRead: Set<String> = []
    /// The users Seerr would not sign in quietly, since the app started. They are not asked for again.
    private static var refused: Set<String> = []
    private static var connecting: Set<String> = []
    /// Whether the log was told, for the address as it stands, that it is too open for a quiet sign-in.
    private static var saidInTheClear = false

    private static func who(_ account: JellyfinSession.Account) -> String { "\(account.providerID)|\(account.userID)" }

    /// A test run asks only a Seerr it was handed.
    private static var asksSeerr: Bool { transport != nil || !RemediaProfiles.isTestRun }

    /// What ends a quiet sign-in for good: Seerr, or Jellyfin, will not have it without a person.
    private static let refusals: [RemediaSeerrError] = [
        .notSetUp, .notJellyfin, .signInOff, .otherJellyfin, .needsPassword, .wrongPassword, .refused, .signedOut,
    ]

    /// Connects the user who is watching to the Apple TV's Seerr, with no session there yet: by
    /// a Quick Connect that user's own Jellyfin token approves, as on Settings' Seerr page, and
    /// with no password. A user Seerr will not take (its administrator has new sign-ins off, or
    /// Quick Connect is off on Jellyfin) is left with no Seerr, and is not asked for again until
    /// the app starts again or somebody connects on Settings' Seerr page.
    private static func connectQuietly() {
        guard asksSeerr, let address, let signedIn = JellyfinSession.account, let jellyfin = jellyfinSide() else { return }
        // With nothing pressed, a Quick Connect code and its secret cross the network: over plain
        // http only on the home network, as the sign-in form reads it. Elsewhere a press of Connect does it.
        guard address.scheme?.lowercased() == "https" || RemediaServerAddress.isAtHome(address) else {
            if !saidInTheClear {
                saidInTheClear = true
                note("Seerr: a profile is not signed in by itself: the address is plain http away from home.")
            }
            return
        }
        let who = who(signedIn)
        guard signsInByItself else {
            if heldBack.insert(who).inserted {
                // In `say(of:asked:)`'s numbers. A profile the server has said nothing of yet asks for 2.
                note("Seerr: a profile is not signed in by itself: the address has say \(addressSay), and this profile asks for \(asks).")
            }
            return
        }
        heldBack.remove(who)
        guard !refused.contains(who), connecting.insert(who).inserted else { return }
        let (client, number) = makeClient(at: address, cookies: [:], jellyfin: jellyfin)
        Task {
            // The user was gone before Seerr had signed it in. Seerr refused nobody.
            var left = false
            do {
                try await client.check()
                let user = try await client.signIn()
                let account = Account(serverURL: address, userName: user.displayName ?? user.jellyfinUsername ?? signedIn.userName,
                                      jellyfinProviderID: signedIn.providerID, jellyfinUserID: signedIn.userID, permissions: user.permissions)
                left = !(await keep(account, of: client, number: number))
                note(left ? "Seerr: a profile was left before Seerr had signed it in." : "Seerr: a profile with no session there was signed in.")
            } catch let error as RemediaSeerrError where refusals.contains(error) {
                refused.insert(who)
                note("Seerr: a profile has no session there: \(error).")
            } catch {
                note("Seerr: a profile was not signed in: \(kind(of: error)).")
            }
            connecting.remove(who)
            // Whoever is watching by now with no session is signed in: the user who was left, when it is back.
            if left, RemediaSeerr.account == nil { connectQuietly() }
        }
    }

    /// Reads again what Seerr lets the user who is watching do: once after the app starts, and
    /// each time the user is entered. Its administrator can change it at any time, and `auth/me`
    /// says so at once (measured).
    private static func readPermissions() {
        guard asksSeerr, let account, let client, let signedIn = JellyfinSession.account, permissionsRead.insert(who(signedIn)).inserted else { return }
        Task {
            guard let me: RemediaSeerrUser = try? await client.get("auth/me"), RemediaSeerr.account == account,
                  me.permissions != account.permissions else { return }
            var now = account
            now.permissions = me.permissions
            save(now)
            if held?.account == account { held?.account = now }
            holdToLimits()
        }
    }

    /// A session just made for `account`'s Jellyfin user, kept under that user with the Apple
    /// TV's address. false when another user is watching by now: the session is kept under
    /// nobody, and ended at Seerr.
    private static func keep(_ account: Account, of client: RemediaSeerrClient, number: Int, byHand: Bool = false) async -> Bool {
        let cookies = await client.cookies
        // A session made with no press is kept only at the address as it stands: one that was under
        // way when Seerr was signed out of here, or connected somewhere else, brings no address back.
        guard madeWithTheJellyfinSignIn(account), byHand || account.serverURL == address else {
            await client.signOut()
            return false
        }
        if byHand { vouch(for: account.serverURL) }
        UserDefaults.standard.set(account.serverURL.absoluteString, forKey: addressKey)
        save(account)
        keep(cookies)
        held = (account, client, number)
        if let signedIn = JellyfinSession.account {
            permissionsRead.insert(who(signedIn))   // its permissions are as fresh as its sign-in
            refused.remove(who(signedIn))
        }
        RemediaSeerrLimits.shared.set(rule())
        NotificationCenter.default.post(name: changedNotification, object: nil)
        // An address that is new goes to iCloud for the other Apple TVs.
        RemediaCloud.sync.accountsChanged()
        return true
    }

    // MARK: - Kept

    private static let seerrPort = 5055
    private static var held: (account: Account, client: RemediaSeerrClient, number: Int)?
    /// How many clients have been made. Each has its number, and only the held one's cookies are kept.
    private static var clientsMade = 0

    /// What is kept of the user who is watching.
    private static var record: Account? { record(under: RemediaProfiles.scoped(accountKey)) }

    private static func record(under key: String) -> Account? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Account.self, from: $0) }
    }

    private static func save(_ account: Account) {
        UserDefaults.standard.set(try? JSONEncoder().encode(account), forKey: RemediaProfiles.scoped(accountKey))
    }

    private static var keptCookies: [String: String] {
        KeychainHelper.get(RemediaProfiles.scoped(cookiesKey))
            .flatMap { try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) } ?? [:]
    }

    /// An ended session leaves no entry.
    private static func keep(_ cookies: [String: String]) {
        let key = RemediaProfiles.scoped(cookiesKey)
        guard !cookies.isEmpty, let data = try? JSONEncoder().encode(cookies) else {
            KeychainHelper.delete(key)
            return
        }
        KeychainHelper.set(String(decoding: data, as: UTF8.self), forKey: key)
    }

    private static func madeWithTheJellyfinSignIn(_ account: Account) -> Bool {
        guard let signedIn = JellyfinSession.account else { return false }
        return signedIn.providerID == account.jellyfinProviderID && signedIn.userID == account.jellyfinUserID
    }

    /// A client left over from a connection that was forgotten or replaced can still renew its
    /// own session, with the Jellyfin sign-in it was made with. That session is not kept.
    private static func keep(_ cookies: [String: String], fromClient number: Int) {
        // Only for the user it was made for: the keys are those of whoever is watching.
        guard let held, held.number == number, madeWithTheJellyfinSignIn(held.account) else { return }
        keep(cookies)
    }

    private static func makeClient(
        at url: URL, cookies: [String: String], jellyfin: RemediaSeerrJellyfin
    ) -> (client: RemediaSeerrClient, number: Int) {
        clientsMade += 1
        let number = clientsMade
        let client = RemediaSeerrClient(baseURL: url, cookies: cookies, jellyfin: jellyfin,
                                        transport: transport ?? RemediaSeerrClient.defaultTransport,
                                        save: { await keep($0, fromClient: number) })
        return (client, number)
    }

    /// The Jellyfin sign-in as the client uses it. The token stays in these closures, which
    /// ask the Jellyfin server and nobody else.
    private static func jellyfinSide() -> RemediaSeerrJellyfin? {
        guard let signedIn = JellyfinSession.account,
              let token = CredentialRegistry.shared.token(for: .server(providerID: signedIn.providerID)) else { return nil }
        let client = JellyfinClient(baseURL: signedIn.serverURL, token: token,
                                    transport: transport ?? { try await JellyfinClient.defaultSession.data(for: $0) })
        let userID = signedIn.userID
        return RemediaSeerrJellyfin(
            userName: signedIn.userName,
            approve: { code in
                try await client.post("QuickConnect/Authorize", query: [
                    URLQueryItem(name: "code", value: code), URLQueryItem(name: "userId", value: userID),
                ])
            },
            quickConnectIsOn: { try await client.get("QuickConnect/Enabled") })
    }
}

// MARK: - iCloud

/// The Apple TV's Seerr follows its owner to another Apple TV.
/// What iCloud carries is the address and the say behind it, and nothing else of Seerr's: an Apple
/// TV that has them signs its users in by itself as that say allows (`connectQuietly`). The say is
/// the sending Apple TV's own, and counts on the one that takes it: whoever set that one up is
/// trusted on this one as far as whoever set this one up. An address can carry access, so it rides iCloud's
/// encrypted record as a kind of its own, and never the key-value store.
extension RemediaSeerr {
    nonisolated static let syncID = "seerr"

    private struct Synced: Codable {
        var address: String
        /// The say behind the address on the Apple TV that sent it (`say(of:asked:)`), which this
        /// build always sends. None: a record from a build before the say was kept, where any
        /// user of an Apple TV could set the address. Such a record is not taken.
        var say: Int?
    }

    fileprivate static func export() -> [AccountExport] {
        // An address somebody with no say set is that user's alone, and stays on this Apple TV.
        guard let address, addressSay >= 1 else { return [] }
        return [AccountExport(id: syncID, kind: syncID, identity: nil,
                              body: SyncBodies.encode(Synced(address: address.absoluteString, say: addressSay)))]
    }

    /// Takes the address iCloud holds, for an Apple TV that has none. One that has a Seerr keeps
    /// it, as a sign-in is kept: a connection that works is never given up for what iCloud holds.
    fileprivate static func adopt(_ entry: SyncedAccounts.Entry) -> AdoptOutcome {
        // Another Apple TV's build wrote the record, and requests go to whatever address is taken: a web address only.
        guard let synced = SyncBodies.decode(Synced.self, entry.body), let theirs = URL(string: synced.address),
              ["http", "https"].contains(theirs.scheme?.lowercased() ?? ""), theirs.host?.isEmpty == false,
              // An address with no say behind it is never sent, so a record that holds one is not this app's.
              // And one with no say at all is a build's from before the say was kept: taken as an
              // administrator's, an address any user of that Apple TV set would sign everybody in here.
              let say = synced.say, say >= 1 else { return .refused }
        // Seerr signs a user in with the Jellyfin sign-in, and with nobody signed in the app forgets its Seerr: later.
        guard JellyfinSession.account != nil else { return .unavailable }
        guard address == nil else { return .refused }
        setAddressSay(say)   // the say comes with the address
        UserDefaults.standard.set(theirs.absoluteString, forKey: addressKey)
        note("Seerr: its address was taken from iCloud.")
        jellyfinChanged()
        NotificationCenter.default.post(name: changedNotification, object: nil)
        return .adopted
    }
}

extension SyncedAccountKind {
    static var remediaSeerr: SyncedAccountKind {
        SyncedAccountKind(
            kind: RemediaSeerr.syncID, updatesInPlace: false,
            export: { RemediaSeerr.export() },
            adopt: { RemediaSeerr.adopt($0) },
            // Nothing signs Seerr out of every Apple TV. Should a build to come do so, this one follows.
            remove: { _ in RemediaSeerr.forget() })
    }
}
