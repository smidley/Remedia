// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfiles.swift
//  Remedia
//
//  The Jellyfin users saved on this Apple TV. The app holds one Jellyfin sign-in
//  (`JellyfinSession.account` and its token), which every screen reads. Remedia keeps the saved
//  users beside it, each with a token of its own, and makes one of them that sign-in when its
//  profile is entered (`enter`). To every inherited screen somebody has simply signed in.
//
//  The list follows the sign-in (`noteActive`, at every reload of the servers). Its first user is
//  whoever set the app up, it is of one server, and it is empty when nobody is signed in. The
//  first user's data stays under the keys the app has always used; any other user's is under
//  `<key>_user_<id>` (`scoped`).
//
//  Measured on a Jellyfin 12.4.0, 2026-11-13. Several users under one device id all keep
//  working. A user who signs in again from the same device gets a new token and the old one is
//  dead, so a fresh sign-in always replaces the saved token. `Users/Me` answers 401 for a dead
//  sign-in and 403 for a user the server refuses for now (outside its hours). Signing one user
//  out leaves the others' sign-ins alone.
//
//  A user is added by signing in as that user, with a Quick Connect code or with its name and
//  password, and never picked from a list of the server's users. The server is not asked for
//  its users, which it lists for anyone who is signed in, and nobody's token approves a code
//  for somebody else, which an administrator's could (measured on 12.4.0, 2026-11-14).
//

import Foundation
import zlib

@MainActor
enum RemediaProfiles {
    struct Profile: Codable, Equatable {
        var account: JellyfinSession.Account
        /// The tag of the user's picture on the server, as last read.
        var pictureTag: String?
        /// The name of the picture chosen on this Apple TV. Nil: none chosen.
        var picture: String?
        /// The tag the server gave the picture this Apple TV last set there. A picture the server
        /// has under any other tag is not one the app put there, and is not replaced unasked.
        var sentPictureTag: String?
        /// The chosen picture, while it is still to be set on the server too.
        var unsentPicture: UnsentPicture?
        /// The user's limits as last read, so they are known at once and with no server. Until
        /// the server has said them nothing is known of the user (`.unknown`), who is held to limits.
        var limits: RemediaProfileLimits

        var id: String { account.userID }

        /// The server's picture tag, as just read. A picture there that changed since last read,
        /// and is not the one this Apple TV put there, was changed on the server: it shows here,
        /// in place of the one chosen on this Apple TV. One still on its way up keeps the choice.
        mutating func heard(pictureTag tag: String?) {
            if tag != pictureTag, tag != sentPictureTag, unsentPicture == nil { picture = nil }
            pictureTag = tag
        }
    }

    /// A chosen picture that is still to be set on the server: its name, and the tag of the
    /// picture there that the user agreed to replace with it (nil: nothing was asked).
    struct UnsentPicture: Codable, Equatable {
        let name: String
        var replacing: String?
    }

    nonisolated static let key = "remediaProfiles"
    // Both hold a user's Jellyfin id, so both keys say "user": Send Log's snapshot of the settings
    // leaves out every key that does (`DiagnosticsReport.settingsSnapshot`), and a sent log names no user.
    nonisolated static let startKey = "remediaProfilesStartUser"
    nonisolated static let scopeKey = "remediaProfilesScopeUser"
    nonisolated static let changedNotification = Notification.Name("remedia.profiles.changed")

    /// A test's stand-in server. Nil: the app's own session.
    static var transport: JellyfinClient.Transport?

    /// A test run asks a server nothing of its own accord: without a stand-in the saved users
    /// send no request. `REMEDIA_PROFILES=on` is for a walk in a simulator, where the app is
    /// started as a test run so that the search of the home network refuses.
    nonisolated static var isTestRun: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil && environment["REMEDIA_PROFILES"] != "on"
    }

    private static var live: JellyfinClient.Transport? {
        if let transport { return transport }
        guard !isTestRun else { return nil }
        return { try await JellyfinClient.defaultSession.data(for: $0) }
    }

    // MARK: - The list

    /// The saved users, in the order they were added.
    static var all: [Profile] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Profile].self, from: data)) ?? []
    }

    /// Whoever set the app up. Its data is under the keys the app has always used.
    static var first: Profile? { all.first }

    /// Whoever is watching: the saved user the app's own sign-in names.
    static var active: Profile? {
        guard let account = JellyfinSession.account else { return nil }
        return all.first { $0.account.providerID == account.providerID && $0.id == account.userID }
    }

    /// Whether whoever is watching is held to limits: the server gave the user some, or has not
    /// said yet (`RemediaProfileLimits.unknown`).
    static var activeHasLimits: Bool { active?.limits.hasLimits ?? false }

    /// Whoever is watching has no Settings when a saved user is freer: a user with limits when
    /// somebody is not known to have any, a user nothing is known of when somebody is known to
    /// have none. So the freest saved user always has Settings, and somebody there can add a
    /// user or sign out, also while the server cannot be reached.
    static var hidesSettings: Bool {
        guard let mine = active?.limits.standing else { return false }
        return all.contains { $0.limits.standing > mine }
    }

    /// The user the app opens as, with no question. Nil: it asks who is watching. A profile with
    /// a PIN cannot be that user.
    static var startUserID: String? {
        get {
            guard let id = UserDefaults.standard.string(forKey: startKey),
                  all.contains(where: { $0.id == id }), !RemediaProfilePIN.has(id) else { return nil }
            return id
        }
        set { UserDefaults.standard.set(newValue, forKey: startKey) }
    }

    private static func save(_ profiles: [Profile]) {
        if profiles.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: key)
        }
        NotificationCenter.default.post(name: changedNotification, object: nil)
        // What is known of whoever is watching may have changed: a user saved just now, limits the
        // server gave, a sign-out. Seerr's titles and the Apple TV's own Live TV sources follow
        // what is saved, wherever it was read, so neither waits for a reload of the servers.
        RemediaSeerr.holdToLimits()
        LiveTVDataStore.shared.profileRestrictionsChanged()
    }

    private static func update(_ userID: String, _ change: (inout Profile) -> Void) {
        var profiles = all
        guard let index = profiles.firstIndex(where: { $0.id == userID }) else { return }
        let before = profiles[index]
        change(&profiles[index])
        if profiles[index] != before { save(profiles) }
    }

    /// The picture chosen for the user on this Apple TV (nil: none). `sends`: it is to be the
    /// user's picture on the Jellyfin server too (`sendPicture`), in place of the one there
    /// under `replacing` where the user agreed to that.
    static func setPicture(_ name: String?, for userID: String, sends: Bool = false, replacing: String? = nil) {
        update(userID) {
            $0.picture = name
            $0.unsentPicture = name.flatMap { sends ? UnsentPicture(name: $0, replacing: replacing) : nil }
        }
    }

    // MARK: - Keys of a user's own

    /// The id of whoever is watching when that is not the first user. Kept as plain text so it
    /// can be read from any thread, by code that reads a setting.
    nonisolated static var scope: String? { UserDefaults.standard.string(forKey: scopeKey) }

    /// `base` for the first user, `base_user_<id>` for any other.
    nonisolated static func scoped(_ base: String) -> String {
        scope.map { "\(base)_user_\($0)" } ?? base
    }

    private static func noteScope(of userID: String?) {
        UserDefaults.standard.set(userID.flatMap { $0 == first?.id ? nil : $0 }, forKey: scopeKey)
    }

    // MARK: - Following the sign-in

    /// Called at every reload of the servers (`RemediaLinks.serversChanged`). A sign-in that
    /// names no saved user is a new one (the first sign-in, one from iCloud), and the list starts
    /// again with it. No sign-in leaves no list.
    static func noteActive() {
        guard let account = JellyfinSession.account else { return forget(revoking: true) }
        var profiles = all
        if let index = profiles.firstIndex(where: { $0.account.providerID == account.providerID && $0.id == account.userID }) {
            if profiles[index].account != account {
                profiles[index].account = account
                save(profiles)
            }
        } else {
            forget(revoking: true)
            // The Keychain outlives the app's own data: a PIN older than the list is nobody's.
            RemediaProfilePIN.set(nil, for: account.userID)
            // Only here is the app's own token copied to the user. Later it is never copied
            // back: a reload that ran halfway through a switch would give one user another's.
            if let token = CredentialRegistry.shared.token(for: .server(providerID: account.providerID)) {
                keep(token, for: account)
            }
            save([Profile(account: account, limits: asSaved)])
        }
        noteScope(of: account.userID)
    }

    /// What is kept of a user as it is first saved: nothing, so the user is held to limits until
    /// the server has said what they are. A test run with no stand-in server asks nobody
    /// (`live`), and nothing there could ever lift the hold: such a run saves a user as one the
    /// server said has no limits.
    private static var asSaved: RemediaProfileLimits { live == nil ? .none : .unknown }

    /// Reads the limits of whoever is watching again, and the server's rating table when a title
    /// from outside the server has to be judged against them.
    static func refreshActive() async {
        guard let id = active?.id else { return }
        _ = await ask(id)
        // Not for a user nothing is known of: no title could be judged by the table.
        if let limits = active?.limits, limits.judgesTitles, !limits.isUnknown { await readRatingTable() }
    }

    // MARK: - The server's rating table

    nonisolated static let ratingsKey = "remediaRatingTable"

    /// The server's rating table as last read, which a rating limit is a score of. Kept on this
    /// Apple TV, so it is known at once at the next start: until it is, a user with a rating
    /// limit is shown nothing of Seerr's. nil: never read.
    static var ratingTable: RemediaRatingTable? {
        UserDefaults.standard.data(forKey: ratingsKey).flatMap { try? RemediaRatingTable(parentalRatings: $0) }
    }

    /// Keeps the table as the server sent it. An answer that is no table is not kept.
    static func keep(ratingTable data: Data) {
        guard (try? RemediaRatingTable(parentalRatings: data)) != nil else { return }
        UserDefaults.standard.set(data, forKey: ratingsKey)
    }

    /// `Localization/ParentalRatings`, which any user of the server may read (measured: a user
    /// outside its hours too).
    private static func readRatingTable() async {
        guard let active, let token = token(of: active.id), let send = live else { return }
        let client = JellyfinClient(baseURL: active.account.serverURL, token: token)
        var request = URLRequest(url: client.url("Localization/ParentalRatings"))
        request.setValue(client.authorization, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await send(request), (response as? HTTPURLResponse)?.statusCode == 200 else { return }
        keep(ratingTable: data)
    }

    // MARK: - Tokens

    private static func tokenKey(_ account: JellyfinSession.Account) -> String {
        CredentialScope.serverUser(providerID: account.providerID, userID: account.userID).keychainKey
    }

    private static func keep(_ token: String, for account: JellyfinSession.Account) {
        KeychainHelper.set(token, forKey: tokenKey(account))
    }

    static func token(of userID: String) -> String? {
        all.first { $0.id == userID }.flatMap { KeychainHelper.get(tokenKey($0.account)) }
    }

    // MARK: - Asking the server about a user

    enum Answer: Equatable {
        case fine(RemediaJellyfinUser)
        /// 401: signed out elsewhere, or the user was disabled or deleted. Its password signs it in again.
        case dead
        /// 403: the server knows the user and refuses for now, as it does outside the user's hours.
        case refused
        case unreachable
    }

    /// `Users/Me` with that user's own token. A request of Remedia's own, because the status has
    /// to be read: `JellyfinClient` takes 401 and 403 for the same thing.
    static func ask(_ userID: String) async -> Answer {
        guard let profile = all.first(where: { $0.id == userID }), let token = token(of: userID), let send = live else {
            return .unreachable
        }
        let client = JellyfinClient(baseURL: profile.account.serverURL, token: token)
        var request = URLRequest(url: client.url("Users/Me"))
        request.setValue(client.authorization, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await send(request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return .unreachable }
        switch status {
        case 200...299:
            guard let user = try? JellyfinJSON.decoder().decode(RemediaJellyfinUser.self, from: data), user.id == userID else {
                return .unreachable
            }
            update(userID) {
                // An answer with no policy says nothing of the limits: the ones last read stand.
                if !user.limits.isUnknown { $0.limits = user.limits }
                $0.heard(pictureTag: user.pictureTag)
            }
            return .fine(user)
        case 401: return .dead
        case 403: return .refused
        default: return .unreachable
        }
    }

    // MARK: - A picture on the server

    // A picture chosen on the Apple TV is also set as the user's picture on the Jellyfin server.
    // The choice is kept here whatever becomes of that. Which choices are sent is
    // for whoever opens the selector to say (`setPicture`'s `sends`): those made with the profile's
    // PIN given, or right after the user signed in.
    //
    // Measured on 10.10.7 to 12.4.0: `POST UserImage` with the user's own token, the file in base64
    // with no line break, as `image/png`, answers 204 and replaces the picture there for good. A
    // user sets only its own. What a server makes of an upload that fails depends on its age.

    /// The first Jellyfin a picture is sent to. From 10.11.9 a server that fails to store one
    /// leaves the user with none, and takes the next. Before it (measured on 10.10.7 and on
    /// 10.11.0, .5 and .8) an upload cut off half way leaves half a file as the user's picture,
    /// and every later one answers 500 until the server is started again.
    nonisolated static let pictureFloor = [10, 11, 9]

    /// Whether a server of this version is sent a picture. Part by part, as numbers, however many
    /// parts it says: "10.9.11" is older than "10.11.9", and "12.4" is newer. A part that is no
    /// number (an empty one too: "12.4."), or no version at all -> false: refuse rather than guess.
    nonisolated static func takesPictures(version: String?) -> Bool {
        guard let parts = version?.split(separator: ".", omittingEmptySubsequences: false).map({ Int($0) }), !parts.contains(nil) else { return false }
        // ponytail: a version that is the floor's own beginning ("10.11") counts as older than the floor. Right while the floor's last part is no 0: count the parts left out as 0 if it ever is.
        return !parts.compactMap { $0 }.lexicographicallyPrecedes(pictureFloor)
    }

    /// Whether `data` is a whole PNG that any software reads. Nothing else is ever sent as a
    /// user's picture: a server does not look at what it is sent (measured on 12.4.0: plain text
    /// in base64 was answered 204, and was the user's picture afterwards), and the picture the
    /// user had is gone either way. A PNG is its signature and then chunks to its last byte, each with a
    /// check sum of its own: "IHDR" first, picture data ("IDAT") among them, "IEND" last. One
    /// that Xcode has rewritten for a built app begins with "CgBI", and is read by Apple's
    /// software alone.
    nonisolated static func isPNG(_ data: Data) -> Bool {
        let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        guard data.starts(with: signature) else { return false }
        let bytes = [UInt8](data)
        var at = signature.count, kinds: [String] = []
        // A chunk: the length of its data, its kind, the data, and a check sum of kind and data.
        while at + 12 <= bytes.count {
            let length = bytes[at..<at + 4].reduce(0) { $0 << 8 | Int($1) }
            let end = at + 8 + length
            guard end + 4 <= bytes.count else { return false }
            let said = bytes[end..<end + 4].reduce(UInt(0)) { $0 << 8 | UInt($1) }
            guard bytes[(at + 4)..<end].withUnsafeBufferPointer({ crc32(0, $0.baseAddress, uInt($0.count)) }) == said else { return false }
            kinds.append(String(decoding: bytes[(at + 4)..<(at + 8)], as: UTF8.self))
            at = end + 4
        }
        return at == bytes.count && kinds.first == "IHDR" && kinds.contains("IDAT") && kinds.last == "IEND"
    }

    /// What the server says of taking a picture from the user.
    enum PictureStanding: Equatable {
        /// It takes one. `tag`: the picture the user has there now, if any.
        case open(tag: String?)
        /// It takes none, and why, in words for the log.
        case closed(String)
        /// It gave no answer.
        case unknown
    }

    /// Asks the server about the user with the user's own token, and for its version with none.
    static func pictureStanding(of userID: String) async -> PictureStanding {
        switch await ask(userID) {
        case .unreachable: return .unknown
        case .dead: return .closed("the sign-in is dead")
        case .refused: return .closed("the server refuses the user for now")
        case .fine(let user):
            guard user.maySetPicture else { return .closed("the server does not let the user change its picture") }
            guard let profile = all.first(where: { $0.id == userID }), let send = live else { return .unknown }
            let server = JellyfinClient(baseURL: profile.account.serverURL, token: nil, transport: send)
            guard let info: JFPublicSystemInfo = try? await server.get("System/Info/Public") else { return .unknown }
            return takesPictures(version: info.version) ? .open(tag: user.pictureTag) : .closed("the server is older than Jellyfin 10.11.9")
        }
    }

    /// What choosing a picture does about the user's picture on the server.
    enum PicturePlan: Equatable {
        /// It is sent, with no question: the user has no picture there, or one the app put there.
        case send
        /// The user is asked first: the picture there, under `tag`, is not one the app put there.
        case ask(tag: String)
        /// It stays on the Apple TV, and why, in words for the log.
        case local(String)
    }

    /// `standing` nil or unknown: the server has not said. The picture is then sent once it
    /// does, and only where nothing would have been asked (`sendPicture` looks again).
    static func picturePlan(_ standing: PictureStanding?, of profile: Profile) -> PicturePlan {
        switch standing {
        case .closed(let why)?: return .local(why)
        case .open(let tag?)? where tag != profile.sentPictureTag: return .ask(tag: tag)
        case .open?, .unknown?, nil: return .send
        }
    }

    /// What became of a picture that was to be set on the server.
    enum PictureSent: Equatable {
        case set
        /// Not set, and not tried again: why, in words for the log.
        case dropped(String)
        /// Not set yet: the server gave no answer, and it is tried again when the server is next asked.
        case waits(String)
        /// There was nothing to send, or the choice changed while the server was asked.
        case nothing
    }

    /// The log's line for what became of a picture. It names no user.
    static var pictureNote: (String) -> Void = { DiagLog.notice(.profile, $0) }

    /// The users a picture is on its way for. The tests read it: they wait for none before the next begins.
    private(set) static var sendingPictures: Set<String> = []

    /// Sets the user's chosen picture on the server too, where that is still to be done
    /// (`unsentPicture`). `file` gives a picture by its name, as the PNG to send. One at a time
    /// for a user: a picture chosen while another is on its way is sent after it, so the server
    /// ends with the one chosen last.
    @discardableResult
    static func sendPicture(for userID: String, file: (String) async -> Data?) async -> PictureSent {
        guard !sendingPictures.contains(userID) else { return .nothing }
        sendingPictures.insert(userID)
        defer { sendingPictures.remove(userID) }
        var last = PictureSent.nothing, tried: UnsentPicture?
        while let unsent = all.first(where: { $0.id == userID })?.unsentPicture, unsent != tried {
            tried = unsent
            let began = Date()
            last = await deliver(unsent, for: userID, png: await file(unsent.name))
            switch last {
            case .set: pictureNote("Profile picture: set on the server in " + String(format: "%.1f s", Date().timeIntervalSince(began)))
            case .dropped(let why): pictureNote("Profile picture: not set on the server, " + why)
            case .waits(let why): pictureNote("Profile picture: not set on the server yet, " + why)
            case .nothing: break
            }
        }
        return last
    }

    /// One picture, once: checked, then sent where the server takes it and the user was asked what had to be asked.
    private static func deliver(_ unsent: UnsentPicture, for userID: String, png: Data?) async -> PictureSent {
        /// The outcome, with the choice it is about no longer waiting. A choice made since still is.
        func over(_ sent: PictureSent) -> PictureSent {
            update(userID) { if $0.unsentPicture == unsent { $0.unsentPicture = nil } }
            return sent
        }
        guard let png, isPNG(png) else { return over(.dropped("its file is no PNG that can be read")) }
        let standing = await pictureStanding(of: userID)
        // The server took its time, and the choice may have changed since: the last word is sent, or
        // nothing, and nothing is said of a choice that is no longer one.
        guard let profile = all.first(where: { $0.id == userID }), profile.unsentPicture == unsent else { return .nothing }
        let before: String?
        switch standing {
        case .unknown: return .waits("the server gave no answer")
        case .closed(let why): return over(.dropped(why))
        case .open(let tag):
            // Asked just now, so the tag is the server's own word. A picture there that the app did
            // not put there is replaced only where the user said so of that very picture.
            guard tag == nil || tag == profile.sentPictureTag || tag == unsent.replacing else {
                return over(.dropped("the user has a picture there that was not chosen here, and was not asked about it"))
            }
            before = tag
        }
        guard let token = token(of: userID), let send = live else { return .waits("the server gave no answer") }
        let client = JellyfinClient(baseURL: profile.account.serverURL, token: token)
        var request = URLRequest(url: client.url("UserImage"))
        request.httpMethod = "POST"
        request.setValue(client.authorization, forHTTPHeaderField: "Authorization")
        request.setValue("image/png", forHTTPHeaderField: "Content-Type")
        // Base64 with no line break: a Jellyfin 10.10 refuses one with any, as it refuses raw bytes.
        request.httpBody = png.base64EncodedData()
        guard let (_, response) = try? await send(request), let status = (response as? HTTPURLResponse)?.statusCode else {
            // The server may have thrown the old picture away by now (measured): only another try puts one there.
            return .waits("the server gave no answer to the picture")
        }
        // An error of the server's own (a proxy's 502 while the server starts, say) is like no answer.
        // ponytail: a server that answers so every time is sent the picture each time the servers are read. Count the tries if that ever shows.
        guard status < 500 else { return .waits("the server answered \(status)") }
        guard (200...299).contains(status) else { return over(.dropped("the server answered \(status)")) }
        // Every picture a server takes has a tag of its own (measured). The picture there is the app's
        // own only under a new tag: a yes that left it as it was (a proxy that made the upload a read,
        // say) set nothing, and what is there stays a picture to ask about.
        guard case .fine(let user) = await ask(userID) else { return over(.set) }
        guard let tag = user.pictureTag, tag != before else { return over(.dropped("the server said yes, and has no new picture")) }
        update(userID) { $0.sentPictureTag = tag }
        return over(.set)
    }

    // MARK: - Adding, signing in again, entering, removing

    /// What a sign-in answers: its token, and the user as the server has it, limits included
    /// (measured: for a password and for a Quick Connect code alike).
    private nonisolated struct SignedIn: Decodable, Sendable {
        let accessToken: String?
        let user: RemediaJellyfinUser?
    }

    /// The app's own server, asked with no sign-in: a sign-in carries nobody's token.
    private static func unsigned() throws -> (server: JellyfinClient, account: JellyfinSession.Account) {
        guard let account = JellyfinSession.account, let send = live else { throw MediaProviderError.unreachable }
        return (JellyfinClient(baseURL: account.serverURL, token: nil, transport: send), account)
    }

    /// Saves the user that `name` and `password` sign in as, beside the others. Both go to the
    /// server once and are kept nowhere. Whoever was watching still is.
    @discardableResult
    static func add(named name: String, password: String) async throws -> Profile {
        let (server, account) = try unsigned()
        return try await saved(server.post("Users/AuthenticateByName", body: JFAuthenticateByName(username: name, pw: password)), on: account)
    }

    /// Saves whoever enters a Quick Connect code in Jellyfin, signed in there as the user to add.
    /// `showCode` is handed the code. The server is then asked every `interval` whether the code
    /// is approved, for as long as `wanted` says so. A server with Quick Connect off answers
    /// `unauthorized` before any code is shown, and a code that ran out `notFound`.
    @discardableResult
    static func addByCode(every interval: Duration = .seconds(3), showCode: (String) -> Void,
                          wanted: () -> Bool = { true }) async throws -> Profile {
        let (server, account) = try unsigned()
        let started: JFQuickConnect = try await server.post("QuickConnect/Initiate")
        guard let code = started.code, let secret = started.secret else { throw MediaProviderError.notFound }
        showCode(code)
        var approved = false
        while !approved {
            try await Task.sleep(for: interval)
            guard wanted() else { throw CancellationError() }
            let status: JFQuickConnect = try await server.get("QuickConnect/Connect", [URLQueryItem(name: "secret", value: secret)])
            approved = status.authenticated == true
        }
        // The card may have gone while the server answered: then nobody is signed in.
        guard wanted() else { throw CancellationError() }
        return try await saved(server.post("Users/AuthenticateWithQuickConnect", body: JFQuickConnectAuthenticate(secret: secret)), on: account)
    }

    /// Saves whoever the server has just signed in, with its token and its limits. A user that
    /// is saved already is not saved twice: its new token is kept, since the server ended the
    /// one before, and its PIN and picture stay.
    private static func saved(_ signed: SignedIn, on asked: JellyfinSession.Account) async throws -> Profile {
        guard let token = signed.accessToken, let user = signed.user else { throw MediaProviderError.unauthorized }
        // Signed out, or signed in to another server, while the server answered: nobody is saved.
        guard JellyfinSession.account?.providerID == asked.providerID else { throw MediaProviderError.unauthorized }
        if let known = all.first(where: { $0.id == user.id }) {
            try await renew(token, for: known)
            update(user.id) {
                if !user.limits.isUnknown { $0.limits = user.limits }
                $0.heard(pictureTag: user.pictureTag)
            }
            return all.first { $0.id == user.id } ?? known
        }
        let profile = Profile(account: JellyfinSession.Account(serverURL: asked.serverURL, serverID: asked.serverID, serverName: asked.serverName,
                                                               userID: user.id, userName: user.name),
                              pictureTag: user.pictureTag, limits: user.limits)
        keep(token, for: profile.account)
        RemediaProfilePIN.set(nil, for: user.id)   // a PIN older than the user here is nobody's
        save(all + [profile])
        return profile
    }

    /// A saved user's password, for a sign-in that is dead or a PIN that is forgotten. The new
    /// token replaces the saved one, which the server has just ended.
    static func signInAgain(_ userID: String, password: String) async throws {
        guard let profile = all.first(where: { $0.id == userID }) else { throw MediaProviderError.notFound }
        let signed: SignedIn = try await unsigned().server.post(
            "Users/AuthenticateByName", body: JFAuthenticateByName(username: profile.account.userName, pw: password))
        guard let token = signed.accessToken, signed.user?.id == userID else { throw MediaProviderError.unauthorized }
        try await renew(token, for: profile)
    }

    /// A fresh token for a saved user. It replaces the saved one, and the app's own with it when
    /// that user is watching: the server ends a user's token when the user signs in again from
    /// the same device (measured, for a password and for a code).
    private static func renew(_ token: String, for profile: Profile) async throws {
        keep(token, for: profile.account)
        if JellyfinSession.account?.userID == profile.id {
            // The server's Live TV holds the token it was added with, and is only added when
            // none is there: left in place it would go on asking with the token that has ended.
            JellyfinLiveTVProvider.sync(nil)
            try await JellyfinSession.remediaEnter(profile.account, token: token)
        }
    }

    /// Makes a saved user the app's sign-in. What the user before left has to be emptied first,
    /// which is `RemediaProfileGate.enter`'s work: nothing else calls this.
    static func enter(_ userID: String) async throws {
        guard let profile = all.first(where: { $0.id == userID }), let token = token(of: userID) else {
            throw MediaProviderError.unauthorized
        }
        // Whatever happens, the keys follow the sign-in as it then stands.
        defer { noteActive() }
        noteScope(of: userID)
        try await JellyfinSession.remediaEnter(profile.account, token: token)
    }

    /// Forgets a saved user and signs it out on the server. Not the first user, who goes only
    /// with Sign Out, and not whoever is watching.
    static func remove(_ userID: String) async {
        var profiles = all
        guard let index = profiles.firstIndex(where: { $0.id == userID }), index > 0,
              userID != JellyfinSession.account?.userID else { return }
        let profile = profiles.remove(at: index)
        let token = token(of: userID)
        if UserDefaults.standard.string(forKey: startKey) == userID { UserDefaults.standard.removeObject(forKey: startKey) }
        forgetWhatWasKept(for: profile)
        save(profiles)
        await signOutOnServer(profile.account, token: token)?.value
    }

    // MARK: - Sign Out, and iCloud

    /// The sign-in iCloud carries: the first user's, whoever is watching.
    static func syncedSignIn() -> (account: JellyfinSession.Account, token: String)? {
        guard let account = JellyfinSession.account else { return nil }
        if let first, first.id != account.userID, first.account.providerID == account.providerID, let token = token(of: first.id) {
            return (first.account, token)
        }
        return CredentialRegistry.shared.token(for: .server(providerID: account.providerID)).map { (account, $0) }
    }

    /// Puts the first user back as the app's sign-in, so Sign Out, with its question about
    /// other devices, acts on the user iCloud knows. Nothing is told: the sign-out that
    /// follows empties everything.
    static func beforeSignOut() {
        guard let signIn = syncedSignIn(), signIn.account != JellyfinSession.account,
              let data = try? JSONEncoder().encode(signIn.account) else { return }
        KeychainHelper.set(signIn.token, forKey: CredentialScope.server(providerID: signIn.account.providerID).keychainKey)
        UserDefaults.standard.set(data, forKey: JellyfinSession.accountKey)
        UserDefaults.standard.removeObject(forKey: scopeKey)
    }

    /// The saved users and what was kept for them, with nothing asked of a server.
    static func forgetAll() { forget(revoking: false) }

    private static func forget(revoking: Bool) {
        let profiles = all
        for (index, profile) in profiles.enumerated() {
            let token = token(of: profile.id)
            forgetWhatWasKept(for: profile)
            // The first user's sign-in is the app's own, which Sign Out ends by its own rule.
            if revoking, index > 0 { _ = signOutOnServer(profile.account, token: token) }
        }
        UserDefaults.standard.removeObject(forKey: startKey)
        UserDefaults.standard.removeObject(forKey: scopeKey)
        UserDefaults.standard.removeObject(forKey: ratingsKey)
        if !profiles.isEmpty { save([]) }
    }

    /// A user's token, PIN, Seerr session, and what the app kept under its id. Not what iCloud
    /// carries (Home's layout): deleting that here would take it from the owner's other devices too.
    private static func forgetWhatWasKept(for profile: Profile) {
        KeychainHelper.delete(tokenKey(profile.account))
        RemediaProfilePIN.set(nil, for: profile.id)
        let suffix = "_user_\(profile.id)"
        // Seerr's cookies for the user. Its Seerr record goes with the other keys below.
        KeychainHelper.delete(RemediaSeerr.cookiesKey + suffix)
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasSuffix(suffix) && !SyncCatalog.isSynced(key) {
            UserDefaults.standard.removeObject(forKey: key)
        }
        RemediaKeptFiles.shared.removeAll(endingIn: suffix)   // rows of cards kept in files, the user's own
    }

    /// Ends a sign-in on the server. Nobody waits for it but `remove`: a server that cannot be
    /// reached must not hold Sign Out.
    private static func signOutOnServer(_ account: JellyfinSession.Account, token: String?) -> Task<Void, Never>? {
        guard let token, let send = live else { return nil }
        let client = JellyfinClient(baseURL: account.serverURL, token: token, transport: send)
        return Task { try? await client.post("Sessions/Logout") }
    }
}

extension RemediaProfiles.Profile {
    /// Only the account must be there. A list that could not be read would make whoever is
    /// watching the first user, with the first user's data, so a list written by another build
    /// has to stay readable.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        account = try values.decode(JellyfinSession.Account.self, forKey: .account)
        pictureTag = try values.decodeIfPresent(String.self, forKey: .pictureTag)
        picture = try values.decodeIfPresent(String.self, forKey: .picture)
        // What cannot be read back of a picture on the server is not known: nothing is sent, and
        // the picture there is asked about before it is replaced.
        sentPictureTag = try? values.decodeIfPresent(String.self, forKey: .sentPictureTag)
        unsentPicture = try? values.decodeIfPresent(RemediaProfiles.UnsentPicture.self, forKey: .unsentPicture)
        // Limits that cannot be read back are not known, and the user is held until the server says.
        limits = (try? values.decode(RemediaProfileLimits.self, forKey: .limits)) ?? .unknown
    }
}
