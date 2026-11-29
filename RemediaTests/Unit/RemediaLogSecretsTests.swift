// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLogSecretsTests.swift
//  RemediaTests
//
//  A Live TV source's login stays out of the logs: what counts as one, that the
//  playback engine is told it, that the app's own lines leave it out, and that a sent log holds
//  it nowhere. Every login, address and token here is made up.
//

import Sentry
import XCTest
@testable import Remedia

/// What a listener was told, in order. The engine listens from its own threads.
private final class Told: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [String] = []
    func add(_ value: String) { lock.withLock { all.append(value) } }
    var values: [String] { lock.withLock { all } }
}

/// Answers every request with "cannot connect", and keeps what the app knew when the request was
/// made: the line for a request is written then.
private final class RefusingProtocol: URLProtocol {
    nonisolated(unsafe) static var knownAtTheRequest: [String]?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.knownAtTheRequest = RemediaLogSecrets.shared.known
        client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
    }
    override func stopLoading() {}
}

@MainActor
final class RemediaLogSecretsTests: XCTestCase {

    private func xtream(_ user: String, _ password: String) -> IPTVProvider {
        IPTVProvider(xtream: XtreamAccount(server: URL(string: "http://line.example.net:8080")!, username: user, password: password),
                     sourceId: "xtream:logsecrets", displayName: "Line")
    }

    private func playlist(_ address: String, guide: String? = nil) -> IPTVProvider {
        IPTVProvider(m3uURL: URL(string: address)!, epgURL: guide.flatMap { URL(string: $0) },
                     sourceId: "m3u:logsecrets", displayName: "List")
    }

    // MARK: - What is a login

    /// An Xtream Codes account is a user name and a password, and both go into every stream's
    /// address. Nothing else of the source is one: not its server, not the guide's file name.
    func test_anXtreamAccountsLogin_isItsUserNameAndItsPassword() {
        let logins = RemediaLogSecrets.logins(of: xtream("alice-11", "S3cretPw-11"))

        XCTAssertEqual(Set(logins), ["alice-11", "S3cretPw-11"])
    }

    /// The usual playlist link of an Xtream Codes panel names its login, and the panel then writes
    /// that login into each stream's path, where nothing names it. A user and a password in front
    /// of the host are one too, and so is a login a guide's address names.
    func test_aPlaylistsLogin_isWhatItsAddressNamesAsOne() {
        let named = RemediaLogSecrets.logins(of: playlist(
            "http://line.example.net:8080/get.php?username=alice-12&password=S3cretPw-12&type=m3u_plus&output=mpegts"))
        XCTAssertTrue(named.contains("alice-12") && named.contains("S3cretPw-12"), "\(named)")
        XCTAssertFalse(named.contains("m3u_plus") || named.contains("mpegts"), "the kind of list is no login: \(named)")

        let inFront = RemediaLogSecrets.logins(of: playlist("http://bob-13:Hunter-13@tv.example.org/lists/all.m3u"))
        XCTAssertTrue(inFront.contains("bob-13") && inFront.contains("Hunter-13"), "\(inFront)")

        let guide = RemediaLogSecrets.logins(of: playlist(
            "http://tv.example.org/all.m3u", guide: "http://guide.example.org/xmltv.php?user=carol-14&pass=Gu1de-14"))
        XCTAssertTrue(guide.contains("carol-14") && guide.contains("Gu1de-14"), "\(guide)")

        // A token is often under a plain name: `key`, a name that holds it, `code`, or a letter.
        let plain = RemediaLogSecrets.logins(of: playlist(
            "http://tv.example.org/list.m3u?key=Abcd1234Efgh&u=wanda-78&p=Pw-78-xyz&code=C0de-78&auth_key=Auth-78-k&type=m3u_plus"))
        XCTAssertEqual(Set(plain), ["Abcd1234Efgh", "wanda-78", "Pw-78-xyz", "C0de-78", "Auth-78-k"])
    }

    /// A value that is itself an address is no login, whatever name it stands under: `u` is a
    /// user's name on one panel and the panel's own address on another. Kept as one it would be
    /// cut before every rule, and the path behind it, which the rules cut by where it stands,
    /// would be left standing.
    func test_aValueThatIsItselfAnAddress_isNotTakenForALogin() {
        let typed = URL(string: "http://tv.example.org/get.php?u=http://panel.example.net:8080/&p=Pw-82-xyz&token=https%3A%2F%2Fpanel.example.net%2Fauth")!
        XCTAssertEqual(RemediaLogSecrets.logins(named: typed), ["Pw-82-xyz"])
        let secrets = RemediaLogSecrets()
        secrets.learn(typed: [typed])

        let sent = RemediaLogUpload.scrubbed(
            "12:00:14.000 E [engine] [ffmpeg] Failed to open http://panel.example.net:8080/owen-82/Unkn0wn-82/12345: Connection refused\n",
            leavingOut: secrets.known)

        XCTAssertFalse(sent.contains("owen-82") || sent.contains("Unkn0wn-82"), sent)
        XCTAssertTrue(sent.contains("Failed to open http://[host]/…/12345"), sent)
    }

    /// A playlist's address can carry a token as plain path, where nothing names it. The app keeps
    /// such an address in the Keychain, and its own line for the request writes the path. So the
    /// path of an address the user typed is taken whole, as it is written and as it is read. It
    /// is no login: the engine plays streams, never a playlist's own address.
    func test_aPlaylistsOwnPath_isTakenWhole_asAPath_andIsNoLogin() {
        let source = playlist("http://tv.example.org/m3u/tok%2D15-abcdef", guide: "http://guide.example.org/epg/tok-15-ghijkl.xml")

        XCTAssertEqual(Set(RemediaLogSecrets.paths(of: source)),
                       ["/m3u/tok%2D15-abcdef", "/m3u/tok-15-abcdef", "/epg/tok-15-ghijkl.xml"])
        XCTAssertEqual(RemediaLogSecrets.logins(of: source), [])
    }

    /// A playlist can name its guide in its own first line, and a panel writes the login into that
    /// address by name. The app is handed it as the playlist loads. Its path is the server's own.
    func test_aLoginThePlaylistsOwnHeaderNamesForItsGuide_isKept() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("remedia-logsecrets-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let list = folder.appendingPathComponent("list.m3u")
        try """
        #EXTM3U url-tvg="http://line.example.net:8080/xmltv.php?username=hugo-61&password=Hdr-61-pw"
        #EXTINF:-1 tvg-id="one",One
        http://line.example.net:8080/hugo-61/Hdr-61-pw/1
        """.write(to: list, atomically: true, encoding: .utf8)

        _ = try await IPTVProvider(m3uURL: list, epgURL: nil, sourceId: "m3u:logsecrets-header", displayName: "List").refreshChannels()

        let known = RemediaLogSecrets.shared.known
        XCTAssertTrue(known.contains("hugo-61") && known.contains("Hdr-61-pw"), "nobody was told the login the header names")
        XCTAssertFalse(known.contains("/xmltv.php"), "the guide's own path is no secret")
    }

    /// A typed playlist is asked for once before it is a source, to see that it holds channels,
    /// and the line for that request is written as it is made. So its address is known before
    /// it is asked for: here the request fails, and the playlist never becomes a source.
    func test_aTypedPlaylist_isKnownBeforeItIsFirstAskedFor() async throws {
        let request = try LiveTVSourceConnector.playlistRequest(
            m3uURL: "http://tv.example.org/m3u/tok-62-abcdef?username=ivy-62&password=Typ3d-62", epgURL: "")
        RefusingProtocol.knownAtTheRequest = nil
        let refusing = URLSessionConfiguration.ephemeral
        refusing.protocolClasses = [RefusingProtocol.self]

        try? await LiveTVSourceConnector(session: URLSession(configuration: refusing)).connect(request, name: "")

        let known = try XCTUnwrap(RefusingProtocol.knownAtTheRequest, "the playlist was not asked for")
        for kept in ["/m3u/tok-62-abcdef", "ivy-62", "Typ3d-62"] {
            XCTAssertTrue(known.contains(kept), "\(kept) was not known when the playlist was first asked for")
        }
    }

    /// The paths of the other kinds of source are the app's own (`/xmltv.php`, `/output/m3u`):
    /// they say which request a line is about, and are no secret.
    func test_aDispatcharrKey_andATvheadendLogin_areLogins_andTheAppsOwnPathsAreNot() {
        let dispatcharr = IPTVProvider(dispatcharrURL: URL(string: "http://192.168.1.100:9191")!,
                                       sourceId: "dispatcharr:logsecrets", displayName: "Dispatcharr", apiToken: "key-16-0123456789")
        XCTAssertEqual(RemediaLogSecrets.logins(of: dispatcharr), ["key-16-0123456789"])

        let tvheadend = IPTVProvider(
            tvheadend: TvheadendAccount(server: URL(string: "http://192.168.1.100:9981")!, username: "dave-17", password: "Tvh-17-pass"),
            sourceId: "tvheadend:logsecrets", displayName: "Tvheadend")
        XCTAssertEqual(Set(RemediaLogSecrets.logins(of: tvheadend)), ["dave-17", "Tvh-17-pass"])

        for (kind, source) in [("Dispatcharr", dispatcharr), ("Tvheadend", tvheadend), ("Xtream", xtream("alice-18", "S3cretPw-18"))] {
            XCTAssertEqual(RemediaLogSecrets.paths(of: source), [], kind)
        }
    }

    // MARK: - What is kept

    /// A login is kept as it is written, and as an address carries it when it holds a mark an
    /// address cannot: the way the app's own stream address writes it, and the two ways the engine
    /// looks for.
    func test_aLoginIsKept_asItIsWritten_andAsAnAddressCarriesIt() {
        let secrets = RemediaLogSecrets()

        secrets.learn(["p/w d-21", "p@ss-w0rd!22", "p@ss/word-23"])

        for form in ["p/w d-21", "p%2Fw%20d-21", "p/w%20d-21", "p%2Fw%20d%2D21"] {
            XCTAssertTrue(secrets.known.contains(form), "\(form) is not among \(secrets.known)")
        }
        // As a server's own playlist writes it (`rawurlencode`, `quote`): every mark but - . _ ~
        XCTAssertTrue(secrets.known.contains("p%40ss-w0rd%2122"), "\(secrets.known)")
        // As the app's own stream address writes it (`URL.appending(component:)`): a slash escaped, an at sign as it is.
        XCTAssertTrue(secrets.known.contains("p@ss%2Fword-23"), "\(secrets.known)")
    }

    /// The engine's own floor. Three letters taken out wherever they stand would take most of a log.
    func test_aValueShorterThanFourBytes_isNotKept() {
        let secrets = RemediaLogSecrets()

        secrets.learn(["abc", "", "abcd"])

        XCTAssertEqual(secrets.known, ["abcd"])
    }

    /// One login inside another: the longer goes first, or the shorter would leave its tail.
    func test_whatIsKept_isListedLongestFirst() {
        let secrets = RemediaLogSecrets()

        secrets.learn(["alice22", "alice22pass"])

        XCTAssertEqual(secrets.known, ["alice22pass", "alice22"])
    }

    /// The Live TV store loads its sources as the app starts, and a player is made later. What
    /// was learned by then is told to whoever listens first, and each value once.
    func test_whatWasLearnedBeforeAnyoneListened_isToldWhenSomeoneDoes_andEachValueOnce() {
        let secrets = RemediaLogSecrets()
        let told = Told()
        secrets.learn(["passOne23"])

        secrets.tell { told.add($0) }
        XCTAssertEqual(told.values, ["passOne23"], "learned before a player was made")

        secrets.learn(["passOne23", "passTwo23"])
        XCTAssertEqual(told.values, ["passOne23", "passTwo23"], "told as it is learned, and once")
    }

    /// A path is kept out of the app's own lines and of a sent log, and the engine is not told it.
    /// The engine never asks for a playlist's own address. And what it is told it looks for
    /// first: told a path such as `/live`, it would no longer see `/live/<user>/<password>/`, the
    /// place it hides a password by.
    func test_aPath_isKept_andTheListenerIsNotToldIt() {
        let secrets = RemediaLogSecrets()
        let told = Told()
        secrets.tell { told.add($0) }

        secrets.learn(["passOne26"], paths: ["/m3u/tok26abcdef"])

        XCTAssertEqual(secrets.known, ["%2Fm3u%2Ftok26abcdef", "/m3u/tok26abcdef", "passOne26"])
        XCTAssertEqual(told.values, ["passOne26"])
    }

    /// The engine looks for what it is told before it looks for the names it hides a value by.
    /// Told a login that begins such a name (`token`, `pass`), it would step over the name in
    /// `token=…` and write the value beside it. Such a login is kept, and the engine is not told.
    func test_aLoginThatBeginsANameTheEngineHidesAValueBy_isKept_andTheEngineIsNotToldIt() {
        let secrets = RemediaLogSecrets()
        let told = Told()
        secrets.learn(["Secret"])
        secrets.tell { told.add($0) }

        // `api_key` is a name; written into an address it is `api%5Fkey`, which the engine reads
        // as the same name. `-token` is the name with a mark in front, as in `access-token=`.
        // `%70ass` reads as `pass`. `Bearer` is one of the two words it hides what follows by.
        secrets.learn(["token", "pass", "api_key", "-token", "%70ass", "Bearer", "lena66", "MySecret1"])

        XCTAssertEqual(Set(told.values), ["lena66", "MySecret1"])
        for kept in ["token", "pass", "Secret", "api_key", "api%5Fkey", "-token", "Bearer", "lena66"] {
            XCTAssertTrue(secrets.known.contains(kept), "\(kept) is not kept: \(secrets.known)")
        }
    }

    /// The engine hides a password by its place (`/live/<user>/<password>/`), which it finds from
    /// the slash the place begins with, and it looks for what it is told first. Told a login
    /// whose end could run over that slash (one that ends in a slash, or in a slash and the
    /// beginning of a place), it would step over the place and write the password behind it.
    /// Such a login is kept, and the engine is not told.
    func test_aLoginThatCouldRunOverTheSlashAPlaceBeginsWith_isKept_andTheEngineIsNotToldIt() {
        for login in ["kate-85/", "kate-85/li", "/live", "kate-85/series/x", "kate-85%2Fmov", "kate-85/HLS"] {
            XCTAssertFalse(RemediaLogSecrets.isSafeToTell(login), "\(login) could run over the slash a place begins with")
        }
        for login in ["p@ss/word-85", "kate-85/x1", "kate/85/liv3"] {
            XCTAssertTrue(RemediaLogSecrets.isSafeToTell(login), "\(login) runs over no place")
        }
        let secrets = RemediaLogSecrets()
        let told = Told()
        secrets.tell { told.add($0) }

        secrets.learn(["kate85x/", "luke85x"])

        XCTAssertEqual(told.values, ["luke85x"])
        XCTAssertTrue(secrets.known.contains("kate85x/"), "\(secrets.known)")
    }

    /// A login with no Latin letter or digit, in another script or made of marks alone, is the
    /// beginning of no name: whatever follows it in a line still stands where a name can begin.
    /// So the engine is told it, and still hides a value by the name behind it.
    func test_aLoginWithNoLatinLetterOrDigit_isToldToTheEngine_andUnhidesNothing() {
        XCTAssertTrue(RemediaLogSecrets.isSafeToTell("пароль"), "a password in another script")
        XCTAssertTrue(RemediaLogSecrets.isSafeToTell("!~!~"), "marks alone")
        XCTAssertFalse(RemediaLogSecrets.isSafeToTell("пар-token"), "a name can follow them")

        _ = AetherPlayer()   // a stream plays through one
        RemediaLogSecrets.shared.learn(["пароль", "!~!~"])

        let address = URL(string: "http://line.example.net:8080")!.appending(component: "иван").appending(component: "пароль")
            .appending(component: "12345").absoluteString
        let stream = AetherPlayer.remediaEngineWrites("[AetherEngine] load url=\(address) source-format=mpegts effective-format=mpegts rate=n/a")
        XCTAssertFalse(stream.contains("%D0%BF%D0%B0%D1%80%D0%BE%D0%BB%D1%8C") || stream.contains("пароль"), stream)
        XCTAssertTrue(stream.contains("12345") && stream.contains("line.example.net"), "what tells the story stays: \(stream)")
        let named = AetherPlayer.remediaEngineWrites("[AetherEngine] load url=http://line.example.net:8080/play?x=!~!~password=Zq9probe79 source-format=mpegts")
        XCTAssertFalse(named.contains("Zq9probe79"), named)
    }

    /// Every player asks as it is made. Only the first is the listener: the engine counts how
    /// often a value was handed to it.
    func test_onlyTheFirstToAsk_isTold() {
        let secrets = RemediaLogSecrets()
        let first = Told(), second = Told()
        secrets.tell { first.add($0) }

        secrets.tell { second.add($0) }
        secrets.learn(["passOne24"])

        XCTAssertEqual(first.values, ["passOne24"])
        XCTAssertEqual(second.values, [])
    }

    // MARK: - The Live TV store

    /// Every source the store takes into use passes one place, at launch and when one is added.
    func test_aSourceTheLiveTVStoreTakesIntoUse_hasItsLoginKept() async {
        let source = xtream("erin-31", "Xtr3am-31")
        LiveTVDataStore.shared.debugAddTransientSource(source)

        let known = RemediaLogSecrets.shared.known
        await LiveTVDataStore.shared.removeSourceLocally(id: source.sourceId)

        XCTAssertTrue(known.contains("erin-31") && known.contains("Xtr3am-31"), "the store told nobody of its source's login")
    }

    // MARK: - The playback engine

    /// The engine writes a stream's whole address to the Apple TV's system log, which a paired Mac
    /// reads. It hides what it can tell is a login, and of the short Xtream form it can tell
    /// nothing: for that it has to be told. The lines are the engine's own (AetherEngine 7.77.0),
    /// with a login where a stream's address carries one.
    func test_theEngine_isToldALoginTheAppKnows_andWritesItNowhereInAStreamsAddress() {
        _ = AetherPlayer()   // a stream plays through one
        let unknown = "[AetherEngine] load url=http://line.example.net:8080/gina-42/N0tKnown-42/12345 source-format=mpegts effective-format=mpegts rate=n/a"
        XCTAssertTrue(AetherPlayer.remediaEngineWrites(unknown).contains("N0tKnown-42"),
                      "the engine now hides the short form by itself: is telling it still needed?")

        RemediaLogSecrets.shared.learn(["frank-41", "Sh0rtForm-41"])

        for line in [
            "[AetherEngine] load url=http://line.example.net:8080/frank-41/Sh0rtForm-41/12345 source-format=mpegts effective-format=mpegts rate=n/a",
            "[NativeAVPlayerHost] #3 asset.url=http://line.example.net:8080/frank-41/Sh0rtForm-41/12345.ts (initial)",
            "[NativeAVPlayerHost] #3 asset.load(tracks) failed: NSURLErrorDomain/-1011 'bad server response' url=http://line.example.net:8080/streaming/12345/frank-41/Sh0rtForm-41",
        ] {
            let written = AetherPlayer.remediaEngineWrites(line)
            XCTAssertFalse(written.contains("frank-41") || written.contains("Sh0rtForm-41"), written)
            XCTAssertTrue(written.contains("12345") && written.contains("line.example.net"), "what tells the story stays: \(written)")
        }
        // Where the engine hides a password by its place (`/live/<user>/<password>/`, `user:password@host`),
        // the password is gone, told or not. The name in front of it stays there: the engine's own rule.
        for line in [
            "[NativeAVPlayerHost] #3 load url=http://line.example.net:8080/live/frank-41/Sh0rtForm-41/12345.m3u8 startPos=nil headers=none",
            "[AetherEngine] load url=http://frank-41:Sh0rtForm-41@line.example.net:8080/stream/12345 source-format=mpegts effective-format=mpegts rate=n/a",
        ] {
            let written = AetherPlayer.remediaEngineWrites(line)
            XCTAssertFalse(written.contains("Sh0rtForm-41"), written)
        }
    }

    /// The names the engine hides a value by are kept as a list here (AetherEngine 7.77.0), since
    /// only the engine's own file can ask it. Each is still one: a name the engine dropped fails here.
    /// A name it gained does not: read its `LogRedaction.keys` when the engine is bumped.
    func test_theNamesTheEngineHidesAValueBy_areStillItsOwn() {
        XCTAssertGreaterThan(RemediaLogSecrets.engineNames.count, 10)
        for name in RemediaLogSecrets.engineNames {
            let written = AetherPlayer.remediaEngineWrites(
                "[AetherEngine] load url=http://line.example.net:8080/play?\(name)=Zq9probe67 source-format=mpegts")
            XCTAssertFalse(written.contains("Zq9probe67"), "\(name) is no name the engine hides a value by: \(written)")
        }
        XCTAssertEqual(RemediaLogSecrets.engineSchemes.count, 2)
        for scheme in RemediaLogSecrets.engineSchemes {
            let written = AetherPlayer.remediaEngineWrites("[AetherEngine] request Authorization: \(scheme.capitalized) Zq9probe67Zq9probe67")
            XCTAssertFalse(written.contains("Zq9probe67"), "\(scheme) is no word the engine hides what follows by: \(written)")
        }
        // And the places it hides a login by, each found from the slash it begins with.
        XCTAssertEqual(RemediaLogSecrets.enginePlaces.count, 6)
        for place in RemediaLogSecrets.enginePlaces {
            let line = "[AetherEngine] load url=http://line.example.net:8080/\(place)Zq9one67/Zq9two67/Zq9three67/12345.ts source-format=mpegts"
            XCTAssertNotEqual(AetherPlayer.remediaEngineWrites(line), line, "/\(place) is no place the engine hides a login by")
        }
    }

    // MARK: - The app's own lines

    /// The app's own lines go to the Apple TV's system log as they are written, as public text,
    /// and into the file a sent log is made of. A request's line holds its path: the path of a
    /// playlist's own address, and of a stream the app asks about before it plays.
    func test_aLineTheAppWrites_holdsNoLoginOfASourceInUse() async {
        let source = playlist("http://tv.example.org/m3u/tok-54-abcdef?username=mona-55&password=Pr0be-55")
        LiveTVDataStore.shared.debugAddTransientSource(source)
        for address in ["http://tv.example.org/m3u/tok-54-abcdef", "http://line.example.net:8080/mona-55/Pr0be-55/1234554"] {
            let crumb = Breadcrumb(level: .info, category: "http")
            crumb.data = ["method": "GET", "status_code": 200, "url": address]
            DiagLog.mirror(crumb)
        }
        // A line that is no request's: the line for a request clears its own path before this.
        DiagLog.notice(.liveTV, "tuned /mona-55/Pr0be-55/1234556 for the channel")
        PersistentLog.shared.flush()
        let lines = PersistentLog.shared.tail().current
        await LiveTVDataStore.shared.removeSourceLocally(id: source.sourceId)

        XCTAssertTrue(lines.contains { $0.hasSuffix("tuned /[redacted]/[redacted]/1234556 for the channel") }, lines.suffix(3).joined(separator: "\n"))
        let written = lines.filter { $0.contains("[http] GET 200 hostname") }.suffix(4).joined(separator: "\n")
        for login in ["tok-54-abcdef", "mona-55", "Pr0be-55"] { XCTAssertFalse(lines.contains { $0.contains(login) }, "\(login) in:\n\(written)") }
        // What tells the story stays: that the source's own address was asked, and which channel.
        XCTAssertTrue(lines.contains { $0.hasSuffix("[http] GET 200 hostname /[redacted]") }, written)
        XCTAssertTrue(lines.contains { $0.hasSuffix("[http] GET 200 hostname /[redacted]/[redacted]/1234554") }, written)
    }

    /// The line for a request keeps 120 characters of its path. A typed path longer than that is
    /// cut out before the line is shortened, or its first 120 characters would be written.
    func test_aTypedPathLongerThanARequestsLineKeeps_isLeftOutWhole() async {
        let address = "http://tv.example.org/m3u/tok-63-" + String(repeating: "abcdefghij", count: 14)
        let source = playlist(address)
        LiveTVDataStore.shared.debugAddTransientSource(source)
        let crumb = Breadcrumb(level: .info, category: "http")
        crumb.data = ["method": "GET", "status_code": 206, "url": address]
        DiagLog.mirror(crumb)
        PersistentLog.shared.flush()
        let lines = PersistentLog.shared.tail().current
        await LiveTVDataStore.shared.removeSourceLocally(id: source.sourceId)

        let written = lines.filter { $0.contains("[http] GET 206 hostname") }.joined(separator: "\n")
        XCTAssertFalse(lines.contains { $0.contains("tok-63-") }, written)
        XCTAssertTrue(lines.contains { $0.hasSuffix("[http] GET 206 hostname /[redacted]") }, written)
    }

    /// A login can be part of a name the app's redactor hides a value by: `pass` in `password=`,
    /// `user` in `username=`. Cut out first, it would take the name with it, and the value beside
    /// the name would be written. So the redactor reads a line before anything is cut from it.
    func test_aLoginThatIsPartOfANameAValueIsHiddenBy_doesNotUnhideThatValue() {
        let line = RemediaLogSecrets.scrubbed("the panel answered password=Oth3r-65-secret for username=kate-65", leavingOut: ["pass", "user"])

        XCTAssertFalse(line.contains("Oth3r-65-secret") || line.contains("kate-65"), line)
    }

    /// The redactor's rules end a value at a quote, a space or an `&`, so a login that holds one
    /// would be left half standing by them, and what is left is no longer the login to be cut.
    /// Such a login is cut out before the redactor reads the line.
    func test_aLoginWithAMarkTheRedactorStopsAt_isLeftOutWhole() {
        let line = RemediaLogSecrets.scrubbed("the panel answered password=it's-me-71 for the account", leavingOut: ["it's-me-71"])

        XCTAssertFalse(line.contains("s-me-71"), line)
    }

    /// A typed playlist's path can be a word the redactor goes by: `/live` is where it looks for
    /// the user name and the password of a stream. Cut out first, that path would take the place
    /// with it, so a path of one part goes after the redactor, as a name does.
    func test_aKnownPathThatIsAPlaceTheRedactorGoesBy_doesNotUnhideWhatStandsThere() {
        let line = RemediaLogSecrets.scrubbed("[http] GET 200 hostname /live/nora-68/Unkn0wn-68/7.ts", leavingOut: ["/live"])

        XCTAssertFalse(line.contains("nora-68") || line.contains("Unkn0wn-68"), line)
    }

    /// The same in the line for a request, whose path is cleared before it is shortened: the
    /// redactor's rules are part of that clearing, or a path of one part would go first there.
    func test_theLineForARequest_underATypedPathThatIsAPlaceTheRedactorGoesBy_holdsNoLoginThatStandsThere() async {
        let source = playlist("http://tv.example.org/timeshift")
        LiveTVDataStore.shared.debugAddTransientSource(source)
        let crumb = Breadcrumb(level: .info, category: "http")
        crumb.data = ["method": "GET", "status_code": 208, "url": "http://tv.example.org/timeshift/nora-69/Unkn0wn-69/7.ts"]
        DiagLog.mirror(crumb)
        PersistentLog.shared.flush()
        let lines = PersistentLog.shared.tail().current
        await LiveTVDataStore.shared.removeSourceLocally(id: source.sourceId)

        let written = lines.filter { $0.contains("[http] GET 208 hostname") }.joined(separator: "\n")
        XCTAssertFalse(lines.contains { $0.contains("nora-69") || $0.contains("Unkn0wn-69") }, written)
        XCTAssertTrue(lines.contains { $0.hasSuffix("[http] GET 208 hostname /[redacted]/[redacted]/[redacted]/7.ts") }, written)
    }

    /// A typed path of several parts can end in a place the redactor goes by. It is cut after the
    /// redactor has read the line, or the user name and password that follow the place would be
    /// written, where the redactor alone hid them.
    func test_aTypedPathThatEndsInAPlaceTheRedactorGoesBy_doesNotUnhideWhatFollowsIt() {
        let line = RemediaLogSecrets.scrubbed("[http] GET 200 hostname /iptv/live/alice-72/Unkn0wn-72/7.ts", leavingOut: ["/iptv/live"])

        XCTAssertFalse(line.contains("alice-72") || line.contains("Unkn0wn-72"), line)
    }

    /// A typed address can end its path in a slash, and the line for its request writes the path
    /// without it. The path is kept without it, which is found either way.
    func test_aTypedPathThatEndsInASlash_isLeftOutOfTheLineForItsRequest() async {
        let address = "http://tv.example.org/m3u/tok-73-abcdef/?type=m3u"
        let source = playlist(address)
        LiveTVDataStore.shared.debugAddTransientSource(source)
        let crumb = Breadcrumb(level: .info, category: "http")
        crumb.data = ["method": "GET", "status_code": 209, "url": address]
        DiagLog.mirror(crumb)
        PersistentLog.shared.flush()
        let lines = PersistentLog.shared.tail().current
        await LiveTVDataStore.shared.removeSourceLocally(id: source.sourceId)

        let written = lines.filter { $0.contains("[http] GET 209 hostname") }.joined(separator: "\n")
        XCTAssertFalse(lines.contains { $0.contains("tok-73-") }, written)
        XCTAssertTrue(lines.contains { $0.hasSuffix("[http] GET 209 hostname /[redacted]") }, written)
    }

    /// An error is written by its first 160 characters, and those can end in the middle of a
    /// login: the rest of the line's clearing would not know the half that is left. So what is
    /// known is cut out of the error's own words before they are shortened.
    func test_anErrorsWords_areClearedOfWhatIsKnown_beforeTheyAreShortened() async {
        let source = xtream("rosa-74", "Straddl3-74-the-160th-letter")
        LiveTVDataStore.shared.debugAddTransientSource(source)
        func failure(padding: Int) -> NSError {
            NSError(domain: "RemediaTests", code: 74, userInfo: [
                NSLocalizedDescriptionKey: String(repeating: "x", count: padding) + " http://line.example.net:8080/rosa-74/Straddl3-74-the-160th-letter/74"])
        }
        // The password begins 150 characters into the error's words, so the 160th is inside it.
        let before = String(describing: failure(padding: 0)).range(of: "Straddl3-74").map { String(describing: failure(padding: 0)).distance(from: String(describing: failure(padding: 0)).startIndex, to: $0.lowerBound) } ?? 0
        let error = failure(padding: 150 - before)
        XCTAssertTrue(String(String(describing: error).prefix(160)).hasSuffix("Straddl3-7"), "the test's own arithmetic: \(String(describing: error).prefix(160))")

        let written = DiagLog.describe(error)
        await LiveTVDataStore.shared.removeSourceLocally(id: source.sourceId)

        XCTAssertFalse(written.contains("Straddl3") || written.contains("rosa-74"), written)
    }

    /// The same for what a crumb carries beside its message: each is written by its first 80 characters.
    func test_whatACrumbCarries_isClearedOfWhatIsKnown_beforeItIsShortened() async {
        let source = xtream("tess-75", "Straddl3-75-the-80th-letter")
        LiveTVDataStore.shared.debugAddTransientSource(source)
        let crumb = Breadcrumb(level: .info, category: "remedia.tests")
        crumb.message = "a note"
        crumb.data = ["note": String(repeating: "x", count: 70) + "Straddl3-75-the-80th-letter"]
        DiagLog.mirror(crumb)
        PersistentLog.shared.flush()
        let lines = PersistentLog.shared.tail().current
        await LiveTVDataStore.shared.removeSourceLocally(id: source.sourceId)

        let written = lines.filter { $0.contains("[remedia.tests] a note") }.joined(separator: "\n")
        XCTAssertFalse(written.isEmpty, "the crumb was not written")
        XCTAssertFalse(written.contains("Straddl3"), written)
    }

    /// An error is a line of its own kind, written by a function of its own.
    func test_anErrorTheAppWrites_holdsNoLoginOfASourceInUse() async {
        let source = xtream("olga-57", "Err0r-57")
        LiveTVDataStore.shared.debugAddTransientSource(source)
        DiagLog.error(.liveTV, "the stream at /olga-57/Err0r-57/1234557 did not open")
        PersistentLog.shared.flush()
        let lines = PersistentLog.shared.tail().current
        await LiveTVDataStore.shared.removeSourceLocally(id: source.sourceId)

        XCTAssertFalse(lines.contains { $0.contains("olga-57") || $0.contains("Err0r-57") }, lines.suffix(3).joined(separator: "\n"))
        XCTAssertTrue(lines.contains { $0.hasSuffix("the stream at /[redacted]/[redacted]/1234557 did not open") }, lines.suffix(3).joined(separator: "\n"))
    }

    // MARK: - A sent log

    /// A sent log's patterns go by where a thing stands. That
    /// left open: a login in the last part of a path, a path with no slash in front, and an
    /// address with no scheme. The lines are one of each, and one of plain words. A login the app
    /// knows is cut wherever it stands.
    func test_aSentLog_holdsNoLoginTheAppKnows_whereverItStands() {
        let secrets = RemediaLogSecrets()
        secrets.learn(["helen-51", "L4stPart-51", "/m3u/tok-52-abcdef"])
        let text = """
        12:00:01.000 E [engine] [NativeAVPlayerHost] #2 asset.load(tracks) failed: NSURLErrorDomain/-1011 'bad server response' url=http://line.example.net:8080/streaming/helen-51/L4stPart-51
        12:00:02.000 [http] GET 200 hostname /m3u/tok-52-abcdef 1.2 MB
        12:00:03.000 E [engine] [ffmpeg] Failed to open line.example.net:8080/helen-51/L4stPart-51/12345: Connection refused
        12:00:04.000 [livetv] the panel said: user helen-51 is not active
        12:00:05.000 [livetv] no stream at helen-51/L4stPart-51/12346 for the channel

        """

        let sent = RemediaLogUpload.scrubbed(text, leavingOut: secrets.known)

        for login in ["helen-51", "L4stPart-51", "tok-52-abcdef"] { XCTAssertFalse(sent.contains(login), "\(login) in:\n\(sent)") }
        // What tells the story stays.
        for kept in ["asset.load(tracks) failed: NSURLErrorDomain/-1011 'bad server response' url=http://[host]/",
                     "12:00:02.000 [http] GET 200 hostname /[redacted] 1.2 MB",
                     "/12345: Connection refused", "is not active", "/12346 for the channel"] {
            XCTAssertTrue(sent.contains(kept), "\(kept) not in:\n\(sent)")
        }
    }

    /// A known path can begin a longer one. Cut out of it, it leaves its slash, so what follows is
    /// still seen as a path and cut as one: a login the app does not know, behind a path it does.
    func test_aKnownPathThatBeginsALongerOne_leavesWhatFollowsToBeCutAsAPath() {
        let secrets = RemediaLogSecrets()
        secrets.learn([], paths: ["/m3u/tok-64-zz"])

        let sent = RemediaLogUpload.scrubbed("12:00:07.000 [http] GET 200 hostname /m3u/tok-64-zz/jack-64/Unkn0wn-64/12345\n", leavingOut: secrets.known)

        XCTAssertFalse(sent.contains("jack-64") || sent.contains("Unkn0wn-64"), sent)
        XCTAssertTrue(sent.contains("[http] GET 200 hostname /…/12345"), sent)
    }

    /// A sent log has rules of its own after the redactor's, and they go by names too: a header
    /// is hidden by `Cookie:` or `Authorization:`. A login that is part of such a name goes
    /// after those rules as well, or the header's value would be sent.
    func test_aSentLog_cutsALoginThatIsPartOfAHeadersName_afterTheHeaderIsHidden() {
        let sent = RemediaLogUpload.scrubbed("12:00:08.000 [engine] sent Cookie: connect.sid=Zq9header70\n", leavingOut: ["Cook"])

        XCTAssertFalse(sent.contains("Zq9header70"), sent)
    }

    /// The address the app itself builds for an Xtream stream writes a password's marks its own
    /// way (`/` as %2F, a hyphen as it is), which is neither of the two ways the engine looks for.
    /// The report keeps 400 characters of a line (`LogBucket`), so a line can end right behind the
    /// password: it is then the path's last part, which a sent log keeps.
    func test_aSentLog_holdsNoLogin_asTheAppsOwnStreamAddressWritesIt_inALineCutShort() throws {
        let account = XtreamAccount(server: URL(string: "http://line.example.net:8080")!, username: "ivan-53", password: "p/w d-53")
        let address = XtreamService(account: account).streamURL(streamId: "12345", format: "ts").absoluteString
        let cut = try XCTUnwrap(address.range(of: "/12345.ts"), address)
        XCTAssertTrue(address[..<cut.lowerBound].hasSuffix("/live/ivan-53/p%2Fw%20d-53"), address)
        let secrets = RemediaLogSecrets()
        secrets.learn(RemediaLogSecrets.logins(of: IPTVProvider(xtream: account, sourceId: "xtream:logsecrets", displayName: "Line")))

        let sent = RemediaLogUpload.scrubbed("12:00:05.000 [engine] [AetherEngine] load url=\(address[..<cut.lowerBound])\n",
                                             leavingOut: secrets.known)

        XCTAssertFalse(sent.contains("ivan-53") || sent.contains("p%2Fw") || sent.contains("d-53"), sent)
        XCTAssertTrue(sent.contains("[AetherEngine] load url=http://[host]/"), sent)
    }

    /// A query is cut whole from where it begins. One that begins with a login the app knows is
    /// still a query once the login is cut: the rest of it goes too.
    func test_aSentLog_cutsAQueryThatBeginsWithALoginTheAppKnows_whole() {
        let secrets = RemediaLogSecrets()
        secrets.learn(["bob@x.com"])

        let sent = RemediaLogUpload.scrubbed(
            "12:00:11.000 E [engine] [ffmpeg] Failed to open http://tv.example.org/play?bob%40x.com&ticket=T1cket-80: Connection refused\n",
            leavingOut: secrets.known)

        XCTAssertFalse(sent.contains("T1cket-80") || sent.contains("bob"), sent)
        XCTAssertTrue(sent.contains("Failed to open http://[host]/play?[redacted]"), sent)

        // The engine, told a login, writes a mark of its own where the login stood: still a query.
        _ = AetherPlayer()   // a stream plays through one
        RemediaLogSecrets.shared.learn(["quinn-84@x.com"])
        let written = AetherPlayer.remediaEngineWrites(
            "[AetherEngine] load url=http://tv.example.org/play?quinn-84%40x.com&ticket=T1cket-84 source-format=mpegts")
        XCTAssertTrue(written.contains("/play?<redacted>&ticket=T1cket-84"), "the engine's mark, or what it hides, is not what it was: \(written)")
        let engines = RemediaLogUpload.scrubbed("12:00:11.500 E [engine] \(written)\n")
        XCTAssertFalse(engines.contains("T1cket-84") || engines.contains("quinn"), engines)
    }

    /// The report keeps 400 characters of a line the engine or the system wrote (`LogBucket`).
    /// A line longer than that is cut by a sent log's rules before it is shortened: shortened
    /// first, half a login could be the last of what is kept, and nothing knows the half.
    func test_aLineOfTheReportLongerThanItKeeps_isCutByASentLogsRules_beforeItIsShortened() {
        RemediaLogSecrets.shared.learn(["uma-76", "Straddl3-76-the-400th-letter"])
        let head = "12:00:09.000 E [engine] [ffmpeg] Failed to open "
        let upToTheCut = "http://line.example.net:8080/uma-76/Straddl3-7"
        let line = head + String(repeating: "x", count: 400 - head.count - upToTheCut.count - 1)
            + " http://line.example.net:8080/uma-76/Straddl3-76-the-400th-letter/12345: Connection refused"
        XCTAssertTrue(line.prefix(400).hasSuffix("/uma-76/Straddl3-7"), "the 400th letter is not inside the password")
        var bucket = LogBucket(head: 0, tail: 5)

        bucket.add(line)
        let sent = RemediaLogUpload.scrubbed(RemediaLogReport.text(of: ["log": ["engine": bucket.lines]]))

        XCTAssertFalse(sent.contains("Straddl3") || sent.contains("uma-76"), sent)
        XCTAssertTrue(sent.contains("[ffmpeg] Failed to open"), sent)
    }

    /// A line of the report reaches a sent log's cut as it was collected. The redactor's pass over
    /// a report (`SentryEventRedaction.redactAny`) reads a value up to a quote: read first, it
    /// would leave the tail of a password that holds one, for nothing to find afterwards.
    func test_aLineOfTheReport_isCutInTheCutsOwnOrder_beforeTheRedactorsRulesReadIt() {
        RemediaLogSecrets.shared.learn(["vera-77", "it's-m3-77"])
        var bucket = LogBucket(head: 0, tail: 5)

        bucket.add("12:00:10.000 E [task] finished with error -1001, url=http://line.example.net:8080/player_api.php?username=vera-77&password=it's-m3-77 {com.apple.CFNetwork}")
        let sent = RemediaLogUpload.scrubbed(RemediaLogReport.text(of: ["log": ["system_errors": bucket.lines], "log_history": ["this_launch": [
            "2026-11-16T08:00:00.000Z [live_tv] could not read http://line.example.net:8080/player_api.php?username=vera-77&password=it's-m3-77",
        ]]]))

        XCTAssertFalse(sent.contains("s-m3-77") || sent.contains("vera-77"), sent)
        XCTAssertTrue(sent.contains("finished with error -1001") && sent.contains("could not read"), sent)
    }

    /// The redactor's rules for a quoted value run on from one line into the next. A quote that a line
    /// left open (a reply cut short, or a line shortened inside what was cut from it) ends at the
    /// next line's first quote, and the value behind that quote loses the name it is hidden by.
    /// So each line of the report is read by those rules by itself first, as it was before
    /// this cut had an order, and only then the text as a whole.
    func test_aQuotedSecretOnALineOfTheReport_isHidden_whateverTheLineBeforeItLeftOpen() {
        let head = "12:00:12.000 E [sign-in] reply ", open = "{\"accessToken\":\""
        // The 400 letters that are kept end inside the mark the token leaves: `"[redac`.
        let long = head + String(repeating: "x", count: 400 - 6 - head.count - open.count) + open
            + "abc81\",\"more\":\"" + String(repeating: "y", count: 60) + "\"}"
        var system = LogBucket(head: 0, tail: 5)
        system.add(long)
        system.add("12:00:13.000 E [sign-in] password=\"Hunt3r-81b\" refused")
        XCTAssertTrue(system.lines.first?.hasSuffix("\"[redac") == true, "the 400th letter is not inside the mark: \(system.lines)")

        let sent = RemediaLogUpload.scrubbed(RemediaLogReport.text(of: ["log": ["system_errors": system.lines, "engine": [
            "12:00:10.000 E [engine] reply {\"accessToken\":\"abc81",
            "12:00:11.000 E [engine] body {\"password\":\"Hunt3r-81a\",\"u\":\"x\"}",
            "12:00:14.000 E [engine] said token='abc81",
            "12:00:15.000 E [engine] said password='Hunt3r-81c' was refused",
        ]]]))

        for value in ["Hunt3r-81a", "Hunt3r-81b", "Hunt3r-81c"] { XCTAssertFalse(sent.contains(value), "\(value) in:\n\(sent)") }
    }

    /// A sent log is also made of lines the app did not write, or wrote before it knew: the
    /// engine's, read back from the system log, and those of a launch before this build. The
    /// logins of the sources in use are left out of those when the log is sent.
    func test_aSentLog_leavesOutTheLoginsOfTheSourcesInUse() async {
        let source = xtream("nina-56", "Sent-56-pw")
        LiveTVDataStore.shared.debugAddTransientSource(source)

        let sent = RemediaLogUpload.scrubbed("12:00:06.000 E [engine] [ffmpeg] Failed to open line.example.net:8080/nina-56/Sent-56-pw/12345: Connection refused\n")
        await LiveTVDataStore.shared.removeSourceLocally(id: source.sourceId)

        XCTAssertFalse(sent.contains("nina-56") || sent.contains("Sent-56-pw"), sent)
        XCTAssertTrue(sent.contains("/12345: Connection refused"), sent)
    }
}
