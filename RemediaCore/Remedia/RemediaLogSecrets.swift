// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLogSecrets.swift
//  Remedia
//
//  The logins of the Live TV sources on this device, kept out of every log.
//
//  A Live TV provider's login often travels in a stream's path, where nothing names it:
//  `http://host/<user>/<password>/12345`. Two things write such an address to the Apple TV's
//  system log, which a Mac paired with it reads: the playback engine, whole, for each stream it
//  loads, and the app's own line for a request, by its path. Send Log reads both back. Each hides
//  what it can tell is a login by its shape, and that short form neither can tell from any other
//  path. So the engine is told the value itself, the app's own lines leave it out as they are
//  written, and a sent log leaves it out wherever it stands.
//
//  What the app knows of a source is learned where the Live TV store takes its sources into use
//  (`LiveTVDataStore.providers`), and never forgotten while the app runs: a line written earlier
//  can still hold it. Two things are learned sooner or later than that: a playlist as it is typed,
//  before the request that tries it (`LiveTVSourceConnector`), and the address a playlist names
//  for its guide in its own first line (`IPTVProvider`). A login that is only in a playlist's
//  stream paths, with no name anywhere, the app does not know. A sent log cuts those paths to
//  their last part all the same.
//

import Foundation
import Synchronization

nonisolated final class RemediaLogSecrets: Sendable {
    static let shared = RemediaLogSecrets()

    /// The engine's own floor. A shorter value, cut wherever it stands, would take most of a log.
    static let shortest = 4

    // MARK: - What is a login

    /// What of a source's is a login: an account's user name and password, a Dispatcharr key, and
    /// what a playlist's or a guide's address names as one.
    static func logins(of source: IPTVProvider) -> [String] {
        var logins: [String?] = [source.apiToken]
        if let account = source.xtreamAccount { logins += [account.username, account.password] }
        if let account = source.tvheadendAccount { logins += [account.username, account.password] }
        return logins.compactMap { $0 }.filter { !$0.isEmpty } + [source.m3uURL, source.epgURL].flatMap(logins(named:))
    }

    /// What an address names as a login: in front of its host, or in its query under a name
    /// that says so. That is a name `SensitiveDataRedactor` hides a value by, one of a few plain ones,
    /// or any that holds `key`: a panel's own streams often carry the same value with no name.
    /// A value that is itself an address is none (`u` is a user's name on one panel and the
    /// panel's address on another): cut as a login, before every rule, it would leave the path
    /// behind it standing, which the rules cut by where it stands.
    static func logins(named address: URL?) -> [String] {
        guard let address, let parts = URLComponents(url: address, resolvingAgainstBaseURL: false) else { return [] }
        let named = (parts.queryItems ?? []).filter { item in
            let name = item.name.lowercased()
            return SensitiveDataRedactor.isSecretName(name) || ["user", "login", "code", "u", "p"].contains(name) || name.contains("key")
        }
        return ([parts.user, parts.password] + named.map(\.value)).compactMap { $0 }.filter { !$0.isEmpty && !$0.contains("://") }
    }

    /// The paths of the addresses a user typed for a playlist and its guide. The other kinds of
    /// source ask paths of the app's own (`/xmltv.php`), which say what a line is about.
    static func paths(of source: IPTVProvider) -> [String] {
        source.sourceType == .genericM3U ? paths(typed: [source.m3uURL, source.epgURL]) : []
    }

    /// The path of each address a user typed, as it is written and as it is read, without the
    /// slash it may end in: the app's own line for the request writes the path without it. The
    /// app keeps such an address in the Keychain whole, since a token can be any part of it.
    static func paths(typed addresses: [URL?]) -> [String] {
        addresses.compactMap { $0 }.compactMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
            .flatMap { [$0.percentEncodedPath, $0.path] }
            .map { $0.replacingOccurrences(of: "/+$", with: "", options: .regularExpression) }
    }

    /// A value as it is written, and as an address carries it when it holds a mark an address
    /// cannot: the way the app's own stream address writes it (`URL.appending(component:)`), the
    /// way a server writes it into a playlist of its own (every mark but `-._~`), and the two
    /// ways the engine looks for. None for a value under the floor.
    // ponytail: with capital hex digits, as every common encoder writes an escape. A form written
    // `%2f` is not found: compare without case if a panel shows that writes one.
    static func forms(of value: String) -> Set<String> {
        guard value.utf8.count >= shortest else { return [] }
        // Appended to an address of the web, as the app's stream address is: a file's keeps a slash.
        let asAPathPart = URL(string: "http://host")?.appending(component: value).path(percentEncoded: true).dropFirst()
        let left: [CharacterSet] = [.urlPathAllowed, .alphanumerics, .alphanumerics.union(CharacterSet(charactersIn: "-._~"))]
        return Set([value, asAPathPart.map { String($0) }].compactMap { $0 }
            + left.compactMap { value.addingPercentEncoding(withAllowedCharacters: $0) })
    }

    /// `text` with each of `values` taken out, wherever it stands. A path leaves its first slash,
    /// so what follows it still reads as a path to whatever rule sees the line next.
    static func cut(_ values: [String], from text: String) -> String {
        values.reduce(text) { text, value in
            text.replacingOccurrences(of: value, with: (value.hasPrefix("/") ? "/" : "") + SensitiveDataRedactor.redactedValue)
        }
    }

    /// What a name is made of, as the rules know names: `password=`, `X-Emby-Token:`.
    private static let nameBytes = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-".utf8)

    /// `text` with `values` taken out, around `SensitiveDataRedactor` and whatever `patterns` follow
    /// it (a sent log's), in the order that undoes none of them:
    /// 1. A login that holds a mark, before the redactor. It ends a value at a quote, a space or
    ///    an `&`, and would leave half of `it's-me` standing.
    /// 2. The redactor.
    /// 3. A path, after it. The redactor goes by places (`/live/<user>/<password>/`): a typed
    ///    path that ends in such a place, cut sooner, would take the place away and leave the
    ///    user name and password behind it standing. And before `patterns`, which cut a path to
    ///    its last part.
    /// 4. `patterns`.
    /// 5. A login made only of what a name is made of, last: `pass` cut out of `password=`, or
    ///    `Cook` out of `Cookie:`, would leave the value beside it standing.
    // ponytail: a path the redactor has cut into (one with `/live/` and two parts or more behind
    // it) is not found whole afterwards, and what is left of it is as the redactor leaves it. And a
    // login that itself begins with a slash is taken for a path. Keep each path as the redactor
    // leaves it, and logins apart from paths, if either shows.
    static func scrubbed(_ text: String, leavingOut values: [String], then patterns: (String) -> String = { $0 }) -> String {
        let paths = values.filter { $0.hasPrefix("/") }
        let names = values.filter { !$0.hasPrefix("/") && $0.utf8.allSatisfy(nameBytes.contains) }
        return cut(names, from: patterns(cut(paths, from: SensitiveDataRedactor.redact(cutBeforeTheRedactor(values, from: text)))))
    }

    /// The first step alone: the logins among `values` that hold a mark, cut from `text`. By
    /// itself for a line of a report, which `SentryEventRedaction.redactAny` reads next.
    static func cutBeforeTheRedactor(_ values: [String], from text: String) -> String {
        cut(values.filter { !$0.hasPrefix("/") && !$0.utf8.allSatisfy(nameBytes.contains) }, from: text)
    }

    // MARK: - What the engine can be told

    /// The names AetherEngine 7.70.0 hides a value by (its `LogRedaction.keys`). At each place in
    /// a line it looks for what it was told before it looks for these: told `token` or `pass`, it
    /// would step over the name in `token=…` and `password=…`, and write the value beside it.
    /// From 7.70.0 it also finds a name where a small letter is followed by a capital (`apiToken=…`).
    /// A login that ends so (`myPass`, in a line that goes on `word=…`) is still told: refusing each
    /// login whose last capital begins a name (`johnS`) would leave far more logins untold than such
    /// a line is likely, and 7.68.0 found no name there at all.
    /// ponytail: a list kept by hand. `test_theNamesTheEngineHidesAValueBy_areStillItsOwn` says
    /// when the engine has dropped one; one it has gained is found by reading `keys` at a bump.
    static let engineNames = [
        "x-mediabrowser-token", "x-emby-token", "access_token", "accesstoken", "refreshtoken",
        "sessiontoken", "auth_token", "authtoken", "connect.sid", "session_id", "sessionid",
        "signature", "password", "api_key", "api-key", "apikey", "passwd", "secret", "cookie",
        "token", "pwd",
    ]

    /// The two words it hides what follows by (`Authorization: Bearer …`), found the same way.
    static let engineSchemes = ["bearer", "basic"]

    /// The places it hides a login by (its `xtreamLayouts`: `/live/<user>/<password>/…`), each
    /// found from the slash it begins with, and each without that slash here.
    static let enginePlaces = ["live/", "movie/", "series/", "timeshift/", "hls/", "hlsr/"]

    /// Whether the engine can be told `login`, in any of its forms. Not when it is the beginning
    /// of one of the names or words: in any capitals, read through an escape as the engine reads
    /// one (`api%5Fkey`), and past the marks it may begin with, since a name can follow a mark
    /// (`-token` in `access-token=`). A login with no Latin letter or digit at all, in another
    /// script or made of marks, can be told: whatever follows it still stands where a name can begin.
    /// And not when its end could run over the slash a place begins with: one that ends in a
    /// slash, or in a slash and the beginning of a place (`anna/li`), or that holds a place. The
    /// engine finds a place from that slash, so it would step over the place and write the
    /// password behind it.
    // ponytail: letters, a mark and then the beginning of a name (`my-tok`) is told, and the
    // engine then writes the value in a line that reads `my-token=…`. Judge every part that
    // follows a mark if such a line shows; it would also keep `anna.s` from the engine.
    static func isSafeToTell(_ login: String) -> Bool {
        let whole = (login.removingPercentEncoding ?? login).lowercased()
        let read = whole.drop { !$0.isASCII || !($0.isLetter || $0.isNumber) }
        guard read.isEmpty || !(engineNames + engineSchemes).contains(where: { $0.hasPrefix(read) }) else { return false }
        return !whole.indices.contains { slash in
            guard whole[slash] == "/" else { return false }
            let rest = whole[whole.index(after: slash)...]
            return enginePlaces.contains { $0.hasPrefix(rest) || rest.hasPrefix($0) }
        }
    }

    // MARK: - What is kept

    private struct Kept {
        /// What the listener is told.
        var logins: Set<String> = []
        /// The logins and the paths, the longest first, so a value that holds another goes whole.
        var all: [String] = []
        var listener: (@Sendable (String) -> Void)?
    }

    private let kept = Mutex(Kept())

    /// Keeps each value, in each of its forms, and tells the listener the forms of the logins
    /// that are new and safe to tell (`isSafeToTell`). A path is kept and the listener is not
    /// told it. The engine plays streams, never a playlist's own address. And what it is told it
    /// looks for first: told `/live`, it would no longer see `/live/<user>/<password>/`, the
    /// place it hides a password by.
    func learn(_ logins: [String], paths: [String] = []) {
        let told = logins.filter(Self.isSafeToTell).flatMap(Self.forms(of:))
        let values = (logins + paths).flatMap(Self.forms(of:))
        let (new, listener) = kept.withLock { state in
            let all = Set(state.all).union(values)
            if all.count != state.all.count { state.all = all.sorted { ($0.utf8.count, $0) > ($1.utf8.count, $1) } }
            return (told.filter { state.logins.insert($0).inserted }, state.listener)
        }
        new.forEach { listener?($0) }
    }

    /// What the Live TV sources in use have. A server's own Live TV has nothing here: its
    /// address carries the server's token by name, which the engine hides by itself.
    func learn(from sources: some Sequence<any LiveTVProvider>) {
        let sources = sources.compactMap { $0 as? IPTVProvider }
        learn(sources.flatMap(Self.logins(of:)), paths: sources.flatMap(Self.paths(of:)))
    }

    /// A playlist and its guide as a user typed them, before either is asked for. The line for
    /// that request is written as it is made, and the playlist is a source only once it answered.
    func learn(typed addresses: [URL?]) {
        learn(addresses.flatMap(Self.logins(named:)), paths: Self.paths(typed: addresses))
    }

    /// The address a playlist names for its guide. A panel writes the login into it by name;
    /// its path is the panel's own.
    func learn(named address: URL?) { learn(Self.logins(named: address)) }

    /// Everything kept, the longest first.
    var known: [String] { kept.withLock { $0.all } }

    /// `text` as a line of the app's own is written: everything kept taken out, around the
    /// redactor's rules.
    func scrubbed(_ text: String) -> String { Self.scrubbed(text, leavingOut: known) }

    /// The first to ask is told every login kept so far, and each new one from then on. Whoever
    /// asks later is not: every player asks as it is made, and the engine counts what it is handed.
    func tell(_ listener: @escaping @Sendable (String) -> Void) {
        let soFar: Set<String>? = kept.withLock { state in
            guard state.listener == nil else { return nil }
            state.listener = listener
            return state.logins
        }
        soFar?.sorted().forEach(listener)
    }
}
