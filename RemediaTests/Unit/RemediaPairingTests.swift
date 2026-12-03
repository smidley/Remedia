// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPairingTests.swift
//  RemediaTests
//
//  The Apple TV's code, the opening of what a phone's page locked to it, a package's rules and
//  the clock of the wait. The tests' own lock (`PairingLock`) stands for the page.
//

import CryptoKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaPairingTests: XCTestCase {
    private let seven = Data(repeating: 7, count: 32)

    private func vectorCode(_ v: PairingVectors.Vector) throws -> RemediaPairing.Code {
        try RemediaPairing.Code(privateKey: PairingLock.unhex(v.tvPrivate), secret: seven)
    }

    /// A package's JSON with the given Jellyfin fields.
    private func package(_ jellyfin: [String: Any]?, v: Any = 1) -> String {
        var object: [String: Any] = ["v": v]
        if let jellyfin { object["jellyfin"] = jellyfin }
        return String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private func setup(address: String = "jellyfin.example.com", username: String = "Pat",
                       password: String = "pw") -> RemediaPairing.Setup? {
        RemediaPairing.setup(from: package(["address": address, "username": username, "password": password]))
    }

    func test_aCode_givesTheVectorsLink_id_andNumber() throws {
        for v in [PairingVectors.a, PairingVectors.b] {
            let code = try vectorCode(v)
            XCTAssertEqual(PairingLock.hex(code.publicKey), v.tvPublic)
            XCTAssertEqual(code.link(), v.link)
            XCTAssertEqual(code.link().count, 117)
            XCTAssertEqual(code.id, v.id)
            XCTAssertEqual(code.number, v.number)
        }
    }

    func test_whatThePageLocks_isTheVectorsBytes_andTheAppleTVOpensIt() throws {
        for v in [PairingVectors.a, PairingVectors.b] {
            let code = try vectorCode(v)
            let sender = try P256.KeyAgreement.PrivateKey(rawRepresentation: PairingLock.unhex(v.senderPrivate))
            let sent = try PairingLock.seal(v.package, to: code.publicKey, sender: sender, nonce: PairingLock.unhex(v.nonce))
            XCTAssertEqual(sent.count, 8285)
            XCTAssertEqual(PairingLock.hex(Data(SHA256.hash(data: sent))), v.sha256)
            XCTAssertEqual(try RemediaPairing.unlock(sent, with: code), v.package)
        }
    }

    func test_aSecretsProof_isItsHash() throws {
        let code = try RemediaPairing.Code(privateKey: PairingLock.unhex(PairingVectors.a.tvPrivate), secret: seven)
        XCTAssertEqual(code.secretText, String(repeating: "07", count: 32))
        XCTAssertEqual(code.proof, PairingLock.hex(Data(SHA256.hash(data: seven))))
    }

    func test_aFreshCode_isItsOwn() {
        let a = RemediaPairing.Code(), b = RemediaPairing.Code()
        XCTAssertNotEqual(a.privateKey, b.privateKey)
        XCTAssertNotEqual(a.secret, b.secret)
        for code in [a, b] {
            XCTAssertEqual(code.publicKey.count, 65)
            XCTAssertEqual(code.publicKey.first, 0x04)
            XCTAssertEqual(code.number.count, 9)
            XCTAssertTrue(code.number.filter { $0 != "\u{a0}" }.allSatisfy(\.isNumber))
            XCTAssertEqual(code.id.count, 32)
            XCTAssertEqual(code.link().count, 117)
            XCTAssertTrue(code.link().last!.isLetter || code.link().last!.isNumber)
        }
    }

    func test_aCodeReadBack_isRefused_whenItsKeyIsNoKey() throws {
        let code = RemediaPairing.Code()
        let back = try JSONDecoder().decode(RemediaPairing.Code.self, from: JSONEncoder().encode(code))
        XCTAssertEqual(back, code)
        func decode(key: Data, secret: Data) throws -> RemediaPairing.Code {
            struct Raw: Encodable { let privateKey: Data; let secret: Data }
            return try JSONDecoder().decode(RemediaPairing.Code.self, from: JSONEncoder().encode(Raw(privateKey: key, secret: secret)))
        }
        XCTAssertThrowsError(try decode(key: Data(count: 32), secret: seven))
        XCTAssertThrowsError(try decode(key: code.privateKey, secret: Data(count: 31)))
    }

    func test_whatCannotBeOpened_isRefused() throws {
        let v = PairingVectors.a
        let code = try vectorCode(v)
        let good = try PairingLock.seal(v.package, to: code.publicKey)
        XCTAssertThrowsError(try RemediaPairing.unlock(good.dropLast(), with: code))
        XCTAssertThrowsError(try RemediaPairing.unlock(good + [0], with: code))
        var changed = good
        changed[100] ^= 1
        XCTAssertThrowsError(try RemediaPairing.unlock(changed, with: code))
        XCTAssertThrowsError(try RemediaPairing.unlock(good, with: RemediaPairing.Code()))
        XCTAssertThrowsError(try RemediaPairing.unlock(Data([0x04]) + Data(count: 8284), with: code))
        let long = try PairingLock.seal(bytes: Data(v.package.utf8), saying: 8191, to: code.publicKey)
        XCTAssertThrowsError(try RemediaPairing.unlock(long, with: code))
        let odd = try PairingLock.seal(bytes: Data([0xFF, 0xFE]), to: code.publicKey)
        XCTAssertThrowsError(try RemediaPairing.unlock(odd, with: code))
    }

    func test_aPackage_isHeldToItsRules() throws {
        let ok = try XCTUnwrap(RemediaPairing.setup(from: PairingVectors.a.package))
        XCTAssertEqual(ok.url, URL(string: "https://jellyfin.example.com"))
        XCTAssertEqual(ok.username, "Pat")
        XCTAssertEqual(ok.password, "correct horse battery")

        XCTAssertNil(RemediaPairing.setup(from: package(["address": "a.example.com", "username": "p", "password": ""], v: 2)))
        XCTAssertNil(RemediaPairing.setup(from: package(["address": "a.example.com", "username": "p", "password": ""], v: "1")))
        XCTAssertNil(RemediaPairing.setup(from: package(nil)))
        XCTAssertNil(RemediaPairing.setup(from: "[1]"))
        XCTAssertNil(RemediaPairing.setup(from: "not json"))

        for address in ["", String(repeating: "a", count: 301), "pat:secret@jellyfin.example.com", "jelly fin.example.com",
                        "a\u{202E}b.example.com", "jellyfin.example.com\nUser: admin",
                        "jellyfin.example.com/a \u{301}b", "jellyfin.example.com/a@\u{301}b"] {
            XCTAssertNil(setup(address: address), "address \(address.prefix(20))")
        }
        for name in ["", String(repeating: "a", count: 101), "Pat\u{202E}", "Pat\nServer: evil.example", "Pa\u{00A0}t"] {
            XCTAssertNil(setup(username: name), "user name \(name.prefix(20))")
        }
        for address in ["user%40jellyfin.example.com", "jellyfin.example.com%2Fevil.example",
                        "jellyfin.example.com%20User%3A%20admin", "%6aellyfin.example.com"] {
            XCTAssertNil(setup(address: address), "address \(address)")
        }
        let pathEscape = try XCTUnwrap(setup(address: "jellyfin.example.com/a%20b"))
        XCTAssertEqual(pathEscape.serverLine, "jellyfin.example.com")
        XCTAssertNil(setup(password: String(repeating: "a", count: 201)))
        XCTAssertNil(RemediaPairing.setup(from: package(["address": "a.example.com", "username": "p", "password": 5])))

        XCTAssertNotNil(setup(password: ""))
        XCTAssertEqual(setup(username: "Pat Smith")?.username, "Pat Smith")
        XCTAssertNotNil(RemediaPairing.setup(from: package(
            ["address": "a.example.com", "username": "p", "password": "x", "extra": 1], v: 1)))
    }

    func test_anAddress_isReadAsTheSignInFormReadsIt() throws {
        let cases = [("192.168.1.100:8096", "http://192.168.1.100:8096"),
                     ("jellyfin.example.com", "https://jellyfin.example.com"),
                     ("http://jellyfin.example.com", "http://jellyfin.example.com")]
        for (typed, expected) in cases {
            let result = try XCTUnwrap(setup(address: typed))
            XCTAssertEqual(result.url.absoluteString, expected)
            XCTAssertEqual(result.url, JellyfinSession.normalizedServerURL(RemediaServerAddress.url(typed: typed)!))
        }
    }

    func test_theServersLine_isReadFromTheURL() throws {
        func line(_ address: String) throws -> String { try XCTUnwrap(setup(address: address)).serverLine }
        XCTAssertEqual(try line("https://jellyfin.example.com"), "jellyfin.example.com")
        XCTAssertEqual(try line("https://jellyfin.example.com:8920"), "jellyfin.example.com:8920")
        XCTAssertEqual(try line("http://192.168.1.100:8096"), "http://192.168.1.100:8096")
        XCTAssertEqual(try line("http://nas"), "http://nas")
        XCTAssertEqual(try line("HTTP://192.168.1.100:8096"), "http://192.168.1.100:8096")
        XCTAssertEqual(try line("HTTPS://jellyfin.example.com"), "jellyfin.example.com")
        // A host that is not ASCII is shown in its ASCII form.
        XCTAssertEqual(try line("bücher.example"), "xn--bcher-kva.example")
        let lookAlike = try line("j\u{0435}llyfin.example.com")
        XCTAssertTrue(lookAlike.hasPrefix("xn--"))
        XCTAssertTrue(lookAlike.allSatisfy(\.isASCII))
    }

    // MARK: Seerr and Live TV in a package

    /// A package's JSON with a Jellyfin part that passes, and the given parts as they are.
    private func packageWith(seerr: Any? = nil, liveTV: Any? = nil) -> String {
        var object: [String: Any] = ["v": 1, "jellyfin": ["address": "jellyfin.example.com", "username": "Pat", "password": "pw"]]
        if let seerr { object["seerr"] = seerr }
        if let liveTV { object["liveTV"] = liveTV }
        return String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private func liveTVPackage(address: String = "tv.example.com", username: String = "pat", password: String = "xc pass") -> String {
        packageWith(liveTV: ["address": address, "username": username, "password": password])
    }

    private func withLiveTV(address: String = "tv.example.com", username: String = "pat",
                            password: String = "xc pass") -> RemediaPairing.Setup? {
        RemediaPairing.setup(from: liveTVPackage(address: address, username: username, password: password))
    }

    /// A part this Apple TV cannot read: the setup stands without it, and names it.
    private func assertUnread(_ parts: [RemediaPairing.Part], _ json: String, _ message: String = "",
                              file: StaticString = #filePath, line: UInt = #line) {
        guard let setup = RemediaPairing.setup(from: json) else {
            return XCTFail("the whole package was refused: \(message)", file: file, line: line)
        }
        XCTAssertEqual(setup.unread, parts, message, file: file, line: line)
        XCTAssertEqual(setup.url, URL(string: "https://jellyfin.example.com"), message, file: file, line: line)
        if parts.contains(.seerr) {
            XCTAssertNil(setup.seerr, message, file: file, line: line)
            XCTAssertNil(setup.seerrLine, message, file: file, line: line)
        }
        if parts.contains(.liveTV) { XCTAssertNil(setup.liveTV, message, file: file, line: line) }
    }

    func test_aPackageWithEveryField_givesSeerrAndLiveTV() throws {
        let setup = try XCTUnwrap(RemediaPairing.setup(from: PairingVectors.full))
        XCTAssertEqual(setup.url, URL(string: "https://jellyfin.example.com"))
        XCTAssertEqual(setup.username, "Pat")
        XCTAssertEqual(setup.password, "correct horse battery")
        XCTAssertEqual(setup.seerr, URL(string: "https://requests.example.com"))
        XCTAssertEqual(setup.seerrLine, "requests.example.com")
        let liveTV = try XCTUnwrap(setup.liveTV)
        XCTAssertEqual(liveTV.url, URL(string: "http://tv.example.com:9191"))
        XCTAssertEqual(liveTV.username, "pat")
        XCTAssertEqual(liveTV.password, "xc pass")
        XCTAssertEqual(liveTV.serverLine, "http://tv.example.com:9191")
        XCTAssertNil(setup.unread)

        // A package with neither part is as it was.
        let plain = try XCTUnwrap(RemediaPairing.setup(from: PairingVectors.a.package))
        XCTAssertNil(plain.seerr)
        XCTAssertNil(plain.seerrLine)
        XCTAssertNil(plain.liveTV)
        XCTAssertNil(plain.unread)
    }

    func test_theAddressesThePageSends_areRead_andTheOnesItSaysOnThePhone_areNot() throws {
        for address in PairingVectors.sentAddresses {
            let object: [String: Any] = ["v": 1, "jellyfin": ["address": address, "username": "Pat", "password": "pw"],
                                         "seerr": ["address": address],
                                         "liveTV": ["address": address, "username": "", "password": ""]]
            let json = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
            let setup = try XCTUnwrap(RemediaPairing.setup(from: json), address)
            XCTAssertNil(setup.unread, address)
            XCTAssertNotNil(setup.seerr, address)
            XCTAssertNotNil(setup.liveTV, address)
            XCTAssertFalse(setup.serverLine.isEmpty, address)
        }
        for address in PairingVectors.refusedAddresses + PairingVectors.localAddresses {
            XCTAssertNil(setup(address: address), "the Jellyfin address \(address)")
            assertUnread([.seerr, .liveTV], packageWith(seerr: ["address": address],
                                                        liveTV: ["address": address, "username": "", "password": ""]), address)
        }
    }

    func test_theLiveTVSource_isAskedFor_withItsOwnLogin_asTheAppleTVsOwnFormAsks() throws {
        let setup = try XCTUnwrap(RemediaPairing.setup(from: PairingVectors.full))
        let request = try RemediaPairingSession.liveTVRequest(for: XCTUnwrap(setup.liveTV))
        XCTAssertEqual(request.baseURL.absoluteString, "http://tv.example.com:9191")
        XCTAssertEqual(request.username, "pat")
        XCTAssertEqual(request.password, "xc pass")
        XCTAssertNil(request.channelProfile)
        // Where a Dispatcharr has no playlist to give, the login is tried as an Xtream Codes login.
        XCTAssertTrue(request.remediaTriesXtream)

        // A playlist's path names a channel profile, as on the Apple TV's own form.
        let kids = try XCTUnwrap(withLiveTV(address: "tv.example.com/output/m3u/Kids")?.liveTV)
        let scoped = try RemediaPairingSession.liveTVRequest(for: kids)
        XCTAssertEqual(scoped.baseURL.absoluteString, "https://tv.example.com")
        XCTAssertEqual(scoped.channelProfile, "Kids")

        // No login: a Dispatcharr needs none to watch.
        let open = try XCTUnwrap(withLiveTV(username: "", password: "")?.liveTV)
        let plain = try RemediaPairingSession.liveTVRequest(for: open)
        XCTAssertEqual(plain.username, "")
        XCTAssertEqual(plain.password, "")
    }

    func test_aSeerrAddress_isHeldToAnAddressesRules_andReadAsTheSeerrPageReadsIt() throws {
        func with(_ address: Any) -> RemediaPairing.Setup? { RemediaPairing.setup(from: packageWith(seerr: ["address": address])) }
        // An address that breaks a rule is a part this Apple TV cannot read. The sign-in is not held up by it:
        // the setup stands without the part, and names it.
        for address in ["", String(repeating: "a", count: 301), "pat:secret@requests.example.com", "requests example.com",
                        "a\u{202E}b.example.com", "requests.example.com\nServer: evil.example", "%72equests.example.com",
                        "requests.example.com%2Fevil.example", "requests.example.com:5O55", "http://"] {
            assertUnread([.seerr], packageWith(seerr: ["address": address]), "Seerr address \(address.prefix(20))")
        }
        assertUnread([.seerr], packageWith(seerr: ["address": 5]))
        // So is a part that is not one the page makes.
        let noParts: [Any] = [[String: Any](), "requests.example.com", NSNull(), ["requests.example.com"]]
        for part in noParts {
            assertUnread([.seerr], packageWith(seerr: part), "\(part)")
        }

        // What follows a ? or a # is no part of where a server is.
        let cases = [("requests.example.com", "https://requests.example.com", "requests.example.com"),
                     ("http://requests.example.com", "http://requests.example.com", "http://requests.example.com"),
                     ("192.168.1.100:5055", "http://192.168.1.100:5055", "http://192.168.1.100:5055"),
                     ("requests.example.com/seerr?next=1#top", "https://requests.example.com/seerr", "requests.example.com"),
                     ("bücher.example", "https://xn--bcher-kva.example", "xn--bcher-kva.example")]
        for (typed, url, line) in cases {
            let setup = try XCTUnwrap(with(typed), typed)
            XCTAssertEqual(setup.seerr?.absoluteString, url)
            XCTAssertEqual(setup.seerrLine, line)
            XCTAssertNil(setup.unread, typed)
            // The session hands Seerr's own connect this text: it must read it as the same address.
            XCTAssertEqual(RemediaSeerr.addresses(typed: url).first?.absoluteString, url)
        }
    }

    func test_aLiveTVPart_isHeldToItsRules() throws {
        XCTAssertNotNil(withLiveTV()?.liveTV)
        // Each of the three is a text the page wrote.
        let good: [String: Any] = ["address": "tv.example.com", "username": "pat", "password": "xc pass"]
        for key in good.keys {
            var missing = good
            missing[key] = nil
            assertUnread([.liveTV], packageWith(liveTV: missing), "no \(key)")
            var number = good
            number[key] = 5
            assertUnread([.liveTV], packageWith(liveTV: number), "\(key) is a number")
        }
        assertUnread([.liveTV], packageWith(liveTV: "tv.example.com"))

        for address in ["", String(repeating: "a", count: 301), "pat:secret@tv.example.com", "tv example.com",
                        "a\u{202E}b.example.com", "tv.example.com\nUser: admin", "%74v.example.com", "tv.example.com:9l91"] {
            assertUnread([.liveTV], liveTVPackage(address: address), "Live TV address \(address.prefix(20))")
        }
        // A name with a space at either end is not one the page sends: the Apple TV's own form would read it without.
        for name in [String(repeating: "a", count: 101), "pat\u{202E}", "pat\nServer: evil.example", "pa\u{00A0}t", " pat", "pat ", " "] {
            assertUnread([.liveTV], liveTVPackage(username: name), "Live TV user name \(name.prefix(20))")
        }
        XCTAssertEqual(withLiveTV(username: "pat smith")?.liveTV?.username, "pat smith")
        assertUnread([.liveTV], liveTVPackage(password: String(repeating: "a", count: 201)))

        // A user name and a password, or neither: the rule of the Apple TV's own form.
        assertUnread([.liveTV], liveTVPackage(username: "pat", password: ""))
        assertUnread([.liveTV], liveTVPackage(username: "", password: "xc pass"))
        let open = try XCTUnwrap(withLiveTV(username: "", password: "")?.liveTV)
        XCTAssertEqual(open.username, "")
        XCTAssertEqual(open.password, "")

        let cases = [("tv.example.com", "https://tv.example.com", "tv.example.com"),
                     ("http://tv.example.com:9191", "http://tv.example.com:9191", "http://tv.example.com:9191"),
                     ("192.168.1.100:9191", "http://192.168.1.100:9191", "http://192.168.1.100:9191"),
                     ("tv.example.com/output/m3u/Kids?x=1#y", "https://tv.example.com/output/m3u/Kids", "tv.example.com")]
        for (typed, url, line) in cases {
            let source = try XCTUnwrap(withLiveTV(address: typed)?.liveTV, typed)
            XCTAssertEqual(source.url.absoluteString, url)
            XCTAssertEqual(source.serverLine, line)
        }

        // One part that breaks a rule leaves the other as it is.
        let half = packageWith(seerr: ["address": "requests.example.com"], liveTV: ["address": "", "username": "", "password": ""])
        assertUnread([.liveTV], half)
        XCTAssertEqual(RemediaPairing.setup(from: half)?.seerr, URL(string: "https://requests.example.com"))
        assertUnread([.seerr, .liveTV], packageWith(seerr: ["address": ""], liveTV: "tv.example.com"))
        // The Jellyfin part is the setup itself: one that breaks a rule is still no setup at all.
        XCTAssertNil(RemediaPairing.setup(from: #"{"v":1,"jellyfin":{"address":"","username":"Pat","password":"pw"},"seerr":{"address":"requests.example.com"}}"#))
    }

    func test_whatIsKept_holdsSeerrAndLiveTV_andASetupKeptWithoutThem_stillReads() throws {
        let setup = try XCTUnwrap(RemediaPairing.setup(from: PairingVectors.full))
        let kept = RemediaPairingSession.Kept(code: RemediaPairing.Code(), count: 1, setup: setup,
                                              opened: Date(timeIntervalSince1970: 1_800_000_000),
                                              deadline: Date(timeIntervalSince1970: 1_800_086_400))
        let back = try JSONDecoder().decode(RemediaPairingSession.Kept.self, from: JSONEncoder().encode(kept))
        XCTAssertEqual(back, kept)
        XCTAssertEqual(back.setup?.seerr, URL(string: "https://requests.example.com"))
        XCTAssertEqual(back.setup?.liveTV?.password, "xc pass")

        // A part that could not be read is kept by its name alone, so it is still said after a restart.
        var partly = kept
        partly.setup = try XCTUnwrap(RemediaPairing.setup(from: liveTVPackage(address: "")))
        let again = try JSONDecoder().decode(RemediaPairingSession.Kept.self, from: JSONEncoder().encode(partly))
        XCTAssertEqual(again.setup?.unread, [.liveTV])
        XCTAssertNil(again.setup?.liveTV)

        let without = #"{"url":"https://jellyfin.example.com","username":"Pat","password":"pw"}"#
        let read = try JSONDecoder().decode(RemediaPairing.Setup.self, from: Data(without.utf8))
        XCTAssertEqual(read.url, URL(string: "https://jellyfin.example.com"))
        XCTAssertNil(read.seerr)
        XCTAssertNil(read.liveTV)
        XCTAssertNil(read.unread)
    }

    func test_theDeadline_isCounted_andNeverPastADayFromTheFirstYes() {
        let t = Date(timeIntervalSince1970: 5_000)
        XCTAssertEqual(RemediaPairing.deadline(opened: t, answered: t, now: 1_000, expires: 87_400), t + 86_400)
        XCTAssertEqual(RemediaPairing.deadline(opened: t, answered: t + 3_600, now: 4_600, expires: 87_400), t + 86_400)
        XCTAssertEqual(RemediaPairing.deadline(opened: t, answered: t, now: 1_000, expires: 987_400), t + 86_400)
        XCTAssertNil(RemediaPairing.deadline(opened: t, answered: t, now: 1_000, expires: 1_000))
        XCTAssertNil(RemediaPairing.deadline(opened: t, answered: t, now: 1_000, expires: 999))
        XCTAssertEqual(RemediaPairing.deadline(opened: t, answered: t + 10, now: 1_000, expires: 1_600), t + 610)
        XCTAssertEqual(RemediaPairing.deadline(opened: t, answered: t, now: .min, expires: .max), t + 86_400)
    }

    func test_looking_isEveryThreeSeconds_thenFifteen_thenStops() {
        XCTAssertEqual(RemediaPairing.wait(elapsed: 0, failures: 0), 3)
        XCTAssertEqual(RemediaPairing.wait(elapsed: 179, failures: 0), 3)
        XCTAssertEqual(RemediaPairing.wait(elapsed: 180, failures: 0), 15)
        XCTAssertEqual(RemediaPairing.wait(elapsed: 899, failures: 0), 15)
        XCTAssertNil(RemediaPairing.wait(elapsed: 900, failures: 0))
        for failures in 1...4 { XCTAssertEqual(RemediaPairing.wait(elapsed: 0, failures: failures), 30) }
        XCTAssertNil(RemediaPairing.wait(elapsed: 0, failures: 5))
        var elapsed: TimeInterval = 0, waits = 0
        while let next = RemediaPairing.wait(elapsed: elapsed, failures: 0) { waits += 1; elapsed += next }
        XCTAssertEqual(waits, 108)
    }

    // MARK: the service's three requests

    private typealias Service = RemediaPairingService

    private func reply(_ status: Int, _ body: String) -> Service {
        Service(transport: { request in
            (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        })
    }

    private func failure(_ work: () async throws -> Void) async -> Service.Failure? {
        do { try await work(); return nil } catch { return error as? Service.Failure }
    }

    func test_openTakeAndClose_areAskedAsTheServiceReadsThem() async throws {
        let desk = PairingDesk()
        let service = desk.service
        let code = try vectorCode(PairingVectors.a)
        let times = try await service.open(code)
        XCTAssertEqual(times, Service.Times(now: 1_000, expires: 87_400))
        let open = try XCTUnwrap(desk.asked.first)
        XCTAssertEqual(open.name, "open")
        XCTAssertEqual(open.url.absoluteString, "https://pair.remediatv.com/api/open")
        XCTAssertEqual(open.body["v"] as? Int, 1)
        XCTAssertEqual(open.body["id"] as? String, code.id)
        XCTAssertEqual(open.body["proof"] as? String, code.proof)
        // The service makes the code only for the key its id is the hash of.
        let key = try XCTUnwrap(open.body["key"] as? String)
        XCTAssertEqual(key, PairingLock.hex(code.publicKey))
        XCTAssertEqual(PairingLock.hex(Data(SHA256.hash(data: Data("remedia-pairing/v1/request".utf8) + PairingLock.unhex(key)).prefix(16))),
                       open.body["id"] as? String)

        var seen = try await service.take(code, have: 0)
        XCTAssertEqual(seen.count, 0)
        XCTAssertNil(seen.package)
        let sent = try PairingLock.seal(package(["address": "a.example", "username": "Pat", "password": "pw"]), to: code.publicKey)
        desk.put(sent)
        seen = try await service.take(code, have: 0)
        XCTAssertEqual(seen.count, 1)
        XCTAssertEqual(seen.package, sent)
        let take = try XCTUnwrap(desk.asked.last)
        XCTAssertEqual(take.body["secret"] as? String, code.secretText)
        XCTAssertEqual(take.body["have"] as? Int, 0)
        seen = try await service.take(code, have: 1)
        XCTAssertEqual(seen.count, 1)
        XCTAssertNil(seen.package)

        try await service.close(code)
        XCTAssertTrue(desk.isClosed)
        let after = await failure { _ = try await service.take(code, have: 0) }
        XCTAssertEqual(after, .gone)
    }

    func test_aRequest_isAJSONPost() async throws {
        let seen = LockedBox<URLRequest?>(nil)
        let service = Service(transport: { request in
            seen.value = request
            return (Data(#"{"now":1,"expires":2}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!)
        })
        _ = try await service.open(try vectorCode(PairingVectors.a))
        let request = try XCTUnwrap(seen.value)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
    }

    func test_aSecondOpen_ofTheSameCode_isAnsweredAsTheFirst() async throws {
        let service = PairingDesk().service
        let code = try vectorCode(PairingVectors.a)
        let first = try await service.open(code)
        let second = try await service.open(code)
        XCTAssertEqual(first, second)
    }

    func test_anAnswerThatIsNotTheServices_isUnavailable() async throws {
        let code = try vectorCode(PairingVectors.a)
        let timeout = Service(transport: { _ in throw URLError(.timedOut) })
        for work in [{ _ = try await timeout.open(code) }, { _ = try await timeout.take(code, have: 0) }] as [() async throws -> Void] {
            let f = await failure(work)
            guard case .unavailable(let text) = f else { return XCTFail("not unavailable: \(String(describing: f))") }
            XCTAssertEqual(text, "NSURLErrorDomain -1001")
        }
        let portal = reply(200, "<html>Sign in to the network</html>")
        let busy = reply(429, "<html>Too many</html>")
        let f429 = await failure { _ = try await busy.open(code) }
        XCTAssertEqual(f429, .unavailable("HTTP 429"))
        let badOpens = [portal, reply(503, #"{"error":"busy"}"#), reply(201, #"{"now":"soon","expires":87400}"#), reply(201, "")]
        for service in badOpens {
            let f = await failure { _ = try await service.open(code) }
            guard case .unavailable = f else { return XCTFail("open: \(String(describing: f))") }
        }
        let noCount = reply(200, #"{"now":1,"expires":2}"#)
        for service in [portal, noCount] {
            let f = await failure { _ = try await service.take(code, have: 0) }
            guard case .unavailable = f else { return XCTFail("take: \(String(describing: f))") }
        }
        let taken = await failure { _ = try await self.reply(409, #"{"error":"taken"}"#).open(code) }
        XCTAssertEqual(taken, .taken)
        let goneBody = reply(404, #"{"error":"unavailable"}"#)
        let g1 = await failure { _ = try await goneBody.take(code, have: 0) }
        let g2 = await failure { try await goneBody.close(code) }
        XCTAssertEqual(g1, .gone)
        XCTAssertEqual(g2, .gone)
        for body in ["<html>Not Found</html>", "", #"{"error":"taken"}"#] {
            let notOurs = reply(404, body)
            let t = await failure { _ = try await notOurs.take(code, have: 0) }
            let c = await failure { try await notOurs.close(code) }
            XCTAssertEqual(t, .unavailable("HTTP 404"))
            XCTAssertEqual(c, .unavailable("HTTP 404"))
        }
        for body in ["<html>Conflict</html>", #"{"error":"unavailable"}"#] {
            let o = await failure { _ = try await self.reply(409, body).open(code) }
            XCTAssertEqual(o, .unavailable("HTTP 409"))
        }
        let g3 = await failure { _ = try await goneBody.open(code) }
        guard case .unavailable = g3 else { return XCTFail("open 404: \(String(describing: g3))") }
    }

    func test_aPackageThatIsNotBase64_arrivesEmpty() async throws {
        let service = reply(200, #"{"state":"sent","count":1,"package":"***","now":1,"expires":2}"#)
        let taken = try await service.take(try vectorCode(PairingVectors.a), have: 0)
        XCTAssertEqual(taken.package, Data())
    }

    func test_inATestRun_theRealServiceIsNotAsked() async {
        XCTAssertNil(RemediaPairing.walkSite)
        let f = await failure { _ = try await Service.live.open(RemediaPairing.Code()) }
        guard case .unavailable = f else { return XCTFail("not unavailable: \(String(describing: f))") }
    }

    /// On: a build's first screen offers setting up from a phone. Off again, there is no card,
    /// no code and no request to the service, which the tests that replace `isOffered` hold.
    func test_theSwitch_isOn() {
        XCTAssertTrue(RemediaScope.pairing)
        XCTAssertTrue(RemediaPairingSession.isOffered())
    }

    // MARK: what is kept, and the flow

    private typealias Session = RemediaPairingSession
    private let sessionTestProviderID = "jellyfin:session-test"
    private var existingAccount: Data?

    override func setUp() async throws {
        try await super.setUp()
        existingAccount = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
    }

    override func tearDown() async throws {
        Session.forget()
        if JellyfinSession.account?.providerID == sessionTestProviderID {
            await JellyfinSession.signOut()
        }
        await CredentialRegistry.shared.clearToken(for: .server(providerID: sessionTestProviderID))
        if let existingAccount {
            UserDefaults.standard.set(existingAccount, forKey: JellyfinSession.accountKey)
            MediaProviderRegistry.shared.populateFromCurrentAuth()
        }
        try await super.tearDown()
    }

    private func eventually(within seconds: TimeInterval = 10, _ arrived: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !arrived(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// A moment, before a test says that nothing happened.
    private func aMoment() async { try? await Task.sleep(for: .milliseconds(200)) }

    private var vectorSetup: RemediaPairing.Setup { RemediaPairing.setup(from: PairingVectors.a.package)! }

    private func shown(_ state: Session.State) -> Session.Shown? {
        if case .code(let shown) = state { return shown }
        return nil
    }

    private func takes(_ desk: PairingDesk) -> Int { desk.asked.filter { $0.name == "take" }.count }
    /// The ids of the codes the desk was asked to close, in order.
    private func closes(_ desk: PairingDesk) -> [String] {
        desk.asked.filter { $0.name == "close" }.compactMap { $0.body["id"] as? String }
    }
    private func opens(_ desk: PairingDesk) -> [String] {
        desk.asked.filter { $0.name == "open" }.compactMap { $0.body["id"] as? String }
    }

    /// A stepping bench whose session shows a code, looking and waiting for a step.
    private func shownCode() async throws -> (PairingBench, Session) {
        let bench = PairingBench()
        bench.stepping = true
        let session = bench.session()
        session.appear()
        await eventually { self.shown(session.state) != nil }
        XCTAssertNotNil(bench.kept?.code)
        return (bench, session)
    }

    /// Puts `json` sealed to the kept code, and lets one look take it.
    private func send(_ json: String, _ bench: PairingBench) throws {
        let code = try XCTUnwrap(bench.kept?.code)
        bench.desk.put(try PairingLock.seal(json, to: code.publicKey))
        bench.step()
    }

    /// A session asking about the vector's setup.
    private func asked() async throws -> (PairingBench, Session) {
        let (bench, session) = try await shownCode()
        try send(PairingVectors.a.package, bench)
        await eventually { session.state == .question(self.vectorSetup) }
        XCTAssertEqual(session.state, .question(vectorSetup))
        return (bench, session)
    }

    func test_aCode_isShown_onlyOnceTheServiceSaidYes_andIsKeptFirst() async throws {
        let bench = PairingBench()
        bench.stepping = true
        bench.desk.held = true
        let session = bench.session()
        session.appear()
        XCTAssertEqual(session.state, .opening)
        await aMoment()
        XCTAssertEqual(session.state, .opening)
        XCTAssertNil(bench.kept)
        let start = bench.clock
        bench.desk.held = false
        await eventually { self.shown(session.state) != nil }
        let shown = try XCTUnwrap(self.shown(session.state))
        XCTAssertEqual(shown.link.count, 117)
        XCTAssertTrue(shown.link.hasPrefix("https://pair.remediatv.com/#1."))
        XCTAssertEqual(shown.number.count, 9)
        XCTAssertTrue(shown.number.filter { $0 != "\u{a0}" }.allSatisfy(\.isNumber))
        XCTAssertEqual(shown.deadline, start + 86_400)
        XCTAssertTrue(shown.looking)
        let kept = try XCTUnwrap(bench.kept)
        XCTAssertEqual(kept.code?.link(), shown.link)
        XCTAssertEqual(kept.count, 0)
        XCTAssertEqual(kept.opened, start)
    }

    func test_aServiceThatDoesNotSayYes_showsNoCode_andKeepsNothing() async throws {
        let failing = PairingBench()
        failing.desk.failing = URLError(.timedOut)
        let quiet = failing.session()
        quiet.appear()
        await eventually { quiet.state == .unavailable }
        XCTAssertEqual(quiet.state, .unavailable)
        XCTAssertNil(failing.kept)

        // A failed open keeps its pair for the next try.
        let bench = PairingBench()
        bench.stepping = true
        bench.desk.answer = { $0 == "open" ? (503, "<html>Busy</html>") : nil }
        let session = bench.session()
        session.appear()
        await eventually { session.state == .unavailable }
        XCTAssertEqual(session.state, .unavailable)
        XCTAssertNil(bench.kept)
        bench.desk.answer = nil
        session.openAgain()
        await eventually { self.shown(session.state) != nil }
        let ids = opens(bench.desk)
        XCTAssertEqual(ids.count, 2)
        XCTAssertEqual(ids.first, ids.last)
        XCTAssertEqual(bench.kept?.code?.id, ids.first)

        // A pair the service says is somebody else's is not tried again.
        let taken = PairingBench()
        taken.stepping = true
        taken.desk.answer = { $0 == "open" ? (409, #"{"error":"taken"}"#) : nil }
        let other = taken.session()
        other.appear()
        await eventually { other.state == .unavailable }
        XCTAssertEqual(other.state, .unavailable)
        taken.desk.answer = nil
        other.openAgain()
        await eventually { self.shown(other.state) != nil }
        let both = opens(taken.desk)
        XCTAssertEqual(both.count, 2)
        XCTAssertNotEqual(both.first, both.last)
    }

    func test_aCodeThatCannotBeKept_isNotShown() async {
        let bench = PairingBench()
        bench.saves = false
        let session = bench.session()
        session.appear()
        await eventually { session.state == .unavailable && bench.desk.isClosed }
        XCTAssertEqual(session.state, .unavailable)
        XCTAssertTrue(bench.desk.isClosed)
        XCTAssertNil(bench.kept)
    }

    func test_aSetupThatArrives_isAsked_andNoServerIsAskedBeforeConnect() async throws {
        let (bench, session) = try await asked()
        let kept = try XCTUnwrap(bench.kept)
        XCTAssertEqual(kept.setup, vectorSetup)
        XCTAssertFalse(kept.tried)
        XCTAssertEqual(kept.count, 1)
        let looked = takes(bench.desk)
        bench.step()
        bench.step()
        await aMoment()
        XCTAssertTrue(bench.signIns.isEmpty)
        XCTAssertEqual(takes(bench.desk), looked)
        XCTAssertEqual(session.state, .question(vectorSetup))
    }

    func test_aSetupThatArrives_isTaughtToTheLogsScrubber_beforeItsLineIsWritten() async throws {
        let (bench, session) = try await shownCode()
        let password = UUID().uuidString
        var knownAtTheLine: Bool?
        session.note = { [weak bench] line in
            bench?.notes.append(line)
            if line == "Pairing: a setup arrived and was read" {
                knownAtTheLine = RemediaLogSecrets.shared.known.contains(password)
            }
        }
        try send(package(["address": "jellyfin.example.com", "username": "Pat", "password": password]), bench)
        await eventually { knownAtTheLine != nil }
        XCTAssertEqual(knownAtTheLine, true)
    }

    func test_aSignIn_teachesTheLogsScrubber_beforeTheServerIsAsked() async throws {
        let password = UUID().uuidString
        let setup = try XCTUnwrap(RemediaPairing.setup(
            from: package(["address": "jellyfin.example.com", "username": "Pat", "password": password])))
        let bench = PairingBench()
        bench.stepping = true
        bench.kept = Session.Kept(code: RemediaPairing.Code(), count: 1, setup: setup, tried: true,
                                  opened: bench.clock, deadline: bench.clock + 86_400)
        var knownAtTheSignIn: Bool?
        let session = bench.session(signIn: { _, _, _ in
            knownAtTheSignIn = RemediaLogSecrets.shared.known.contains(password)
        })
        session.connectAgain()
        await eventually { session.state == .connected }
        XCTAssertEqual(session.state, .connected)
        XCTAssertEqual(knownAtTheSignIn, true)
    }

    func test_theLink_namesTheSiteTheServiceIsAskedAt() async throws {
        let bench = PairingBench()
        bench.stepping = true
        bench.site = URL(string: "http://127.0.0.1:8787")!
        let session = bench.session()
        session.appear()
        await eventually { self.shown(session.state) != nil }
        let link = try XCTUnwrap(shown(session.state)?.link)
        XCTAssertTrue(link.hasPrefix("http://127.0.0.1:8787/#1."), link)
    }

    func test_aSetupWhoseSignInFailedInAnEarlierRun_isAskedAboutAgain() async throws {
        let (bench, session) = try await asked()
        bench.signInFails = MediaProviderError.unauthorized
        session.connect()
        await eventually { self.shown(session.state)?.retry == true }
        XCTAssertEqual(bench.kept?.tried, true)
        session.leave()

        let again = bench.session()
        XCTAssertEqual(again.standing, .ready)
        again.appear()
        XCTAssertEqual(again.state, .question(vectorSetup))
        XCTAssertEqual(bench.kept?.tried, false)
        await aMoment()
        XCTAssertEqual(bench.signIns.count, 1)
        bench.signInFails = nil
        again.connect()
        await eventually { again.state == .connected }
        XCTAssertEqual(again.state, .connected)
        XCTAssertEqual(bench.signIns.count, 2)
    }

    func test_aLookFromTheFirstScreen_thatFindsTheCodeGone_saysSoInTheLog() async throws {
        let (bench, session) = try await shownCode()
        session.leave()
        bench.desk.answer = { $0 == "take" ? (404, #"{"error":"unavailable"}"#) : nil }
        let first = bench.session()
        await first.peek()
        XCTAssertNil(bench.kept)
        XCTAssertTrue(bench.notes.contains("Pairing: the code ran out"), "\(bench.notes)")
    }

    func test_connect_signsInAtTheURLTheQuestionShows_closesTheCode_andKeepsNothing() async throws {
        let (bench, session) = try await asked()
        session.connect()
        await eventually { session.state == .connected && bench.desk.isClosed }
        XCTAssertEqual(session.state, .connected)
        XCTAssertEqual(bench.signIns.count, 1)
        let signIn = try XCTUnwrap(bench.signIns.first)
        XCTAssertEqual(signIn.url.absoluteString, "https://jellyfin.example.com")
        XCTAssertEqual(signIn.url.host(), vectorSetup.serverLine)
        XCTAssertEqual(signIn.username, "Pat")
        XCTAssertEqual(signIn.password, "correct horse battery")
        XCTAssertNil(bench.kept)
        XCTAssertTrue(bench.desk.isClosed)
        await aMoment()
        XCTAssertEqual(bench.desk.asked.filter { $0.name == "close" }.count, 1)
    }

    func test_connect_withTheAppsOwnSignIn_signsInAtAStandInServer() async throws {
        let server = FakeJellyfinServer()
        server.respond("/System/Info/Public", body: JellyfinFixtures.publicInfo(id: "session-test"))
        server.respond("/Users/AuthenticateByName",
                       body: #"{"AccessToken":"tok-1","ServerId":"session-test","User":{"Id":"user-1","Name":"Pat"}}"#)
        let bench = PairingBench()
        bench.stepping = true
        let session = bench.session(signIn: {
            _ = try await JellyfinSession.signIn(serverURL: $0, username: $1, password: $2, transport: server.transport)
        })
        session.appear()
        await eventually { self.shown(session.state) != nil }
        try send(#"{"v":1,"jellyfin":{"address":"192.168.1.100:9","username":"Pat","password":"pw"}}"#, bench)
        await eventually { if case .question = session.state { return true }; return false }
        session.connect()
        await eventually { session.state == .connected }
        XCTAssertEqual(session.state, .connected)
        XCTAssertEqual(JellyfinSession.account?.serverURL.absoluteString, "http://192.168.1.100:9")
        XCTAssertTrue(server.requests.contains { $0.url!.path.hasSuffix("/Users/AuthenticateByName") })
    }

    func test_dontConnect_closesTheCode_keepsNothing_andSignsNobodyIn() async throws {
        let (bench, session) = try await asked()
        session.decline()
        XCTAssertEqual(session.state, .declined)
        XCTAssertNil(bench.kept)
        await eventually { bench.desk.isClosed }
        XCTAssertTrue(bench.desk.isClosed)
        await aMoment()
        XCTAssertTrue(bench.signIns.isEmpty)
    }

    func test_menuOnTheQuestion_keepsEverything() async throws {
        let (bench, session) = try await asked()
        let before = bench.kept
        session.setAside()
        XCTAssertEqual(session.state, .idle)
        await aMoment()
        XCTAssertEqual(bench.kept, before)
        XCTAssertFalse(bench.desk.isClosed)
        XCTAssertEqual(session.standing, .ready)
        let again = bench.session()
        again.appear()
        XCTAssertEqual(again.state, .question(vectorSetup))
    }

    func test_whatCannotBeRead_endsTheCode_andIsSaid() async throws {
        let (bench, session) = try await shownCode()
        try send(#"{"v":1,"jellyfin":{"address":"pat:secret@jellyfin.example.com","username":"Pat","password":"x"}}"#, bench)
        // The service keeps the first package a code is sent: one that cannot be read leaves the code no use.
        await eventually { session.state == .gone(retry: false, note: .unreadable) && bench.desk.isClosed }
        XCTAssertEqual(session.state, .gone(retry: false, note: .unreadable))
        XCTAssertTrue(bench.desk.isClosed)
        XCTAssertNil(bench.kept)
    }

    func test_aCodeSentToTwice_usesNeither() async throws {
        let (bench, session) = try await shownCode()
        let code = try XCTUnwrap(bench.kept?.code)
        // A service that took a second package for the code: anybody with the link could have sent one.
        bench.desk.put(try PairingLock.seal(PairingVectors.a.package, to: code.publicKey))
        try send(PairingVectors.a.package, bench)
        await eventually { session.state == .gone(retry: false, note: .unreadable) && bench.desk.isClosed }
        XCTAssertEqual(session.state, .gone(retry: false, note: .unreadable))
        XCTAssertTrue(bench.desk.isClosed)
        XCTAssertNil(bench.kept)

        let (held, front) = try await shownCode()
        front.leave()
        let other = try XCTUnwrap(held.kept?.code)
        held.desk.put(try PairingLock.seal(PairingVectors.a.package, to: other.publicKey))
        held.desk.put(try PairingLock.seal(PairingVectors.a.package, to: other.publicKey))
        let first = held.session()
        await first.peek()
        XCTAssertNotEqual(first.standing, .ready)
        await eventually { held.desk.isClosed }
        XCTAssertTrue(held.desk.isClosed)
        XCTAssertNil(held.kept?.setup)
    }

    func test_aSignInThatFails_keepsTheCodeAndTheSetup_andOffersItAgain() async throws {
        let failed = Session.Note.failed("Jellyfin didn't accept that username and password.")
        let (bench, session) = try await asked()
        bench.signInFails = MediaProviderError.unauthorized
        session.connect()
        await eventually { self.shown(session.state)?.note == failed }
        let shown = try XCTUnwrap(self.shown(session.state))
        XCTAssertTrue(shown.retry)
        XCTAssertEqual(shown.note, failed)
        XCTAssertEqual(bench.kept?.setup, vectorSetup)
        XCTAssertEqual(bench.kept?.tried, true)
        XCTAssertFalse(bench.desk.isClosed)
        XCTAssertEqual(session.standing, .waiting)

        session.leave()
        session.appear()
        XCTAssertEqual(self.shown(session.state)?.note, failed)
        XCTAssertEqual(self.shown(session.state)?.retry, true)

        bench.signInFails = nil
        session.connectAgain()
        await eventually { session.state == .connected }
        XCTAssertEqual(session.state, .connected)
        XCTAssertEqual(bench.signIns.count, 2)
    }

    func test_aSignInUnderWay_isNotStartedTwice() async throws {
        let (bench, session) = try await asked()
        bench.signInHeld = true
        session.connect()
        await eventually { bench.signIns.count == 1 }
        session.leave()
        session.appear()
        session.connect()
        session.connectAgain()
        await aMoment()
        XCTAssertEqual(session.state, .connecting)
        XCTAssertEqual(bench.signIns.count, 1)
        bench.signInHeld = false
        await eventually { session.state == .connected }
        XCTAssertEqual(session.state, .connected)
        XCTAssertEqual(bench.signIns.count, 1)
    }

    func test_aCodeTheServiceNoLongerKnows_isDropped_andASavedSetupStays() async throws {
        // A setup whose sign-in failed in this session, then a look the service answers with "no such code".
        let (bench, session) = try await asked()
        bench.signInFails = MediaProviderError.unauthorized
        session.connect()
        await eventually { self.shown(session.state)?.retry == true }
        bench.signInFails = nil
        bench.desk.answer = { $0 == "take" ? (404, #"{"error":"unavailable"}"#) : nil }
        bench.step()
        await eventually { if case .gone = session.state { return true }; return false }
        guard case .gone(let retry, _) = session.state else { return XCTFail("not gone: \(session.state)") }
        XCTAssertTrue(retry)
        XCTAssertEqual(bench.kept?.setup, vectorSetup)
        XCTAssertNil(bench.kept?.code)
        XCTAssertEqual(bench.kept?.count, 0)
        session.connectAgain()
        await eventually { session.state == .connected }
        XCTAssertEqual(session.state, .connected)
        XCTAssertEqual(bench.signIns.count, 2)
        await aMoment()
        XCTAssertFalse(bench.desk.asked.contains { $0.name == "close" })

        let bare = PairingBench()
        bare.desk.answer = { $0 == "take" ? (404, #"{"error":"unavailable"}"#) : nil }
        bare.kept = Session.Kept(code: RemediaPairing.Code(), opened: bare.clock, deadline: bare.clock + 86_400)
        let other = bare.session()
        other.appear()
        await eventually { other.state == .gone(retry: false, note: nil) }
        XCTAssertEqual(other.state, .gone(retry: false, note: nil))
        XCTAssertNil(bare.kept)
    }

    func test_looking_stopsAfterFifteenMinutes_orFiveFailures() async throws {
        let bench = PairingBench()
        let session = bench.session()
        session.appear()
        await eventually { self.shown(session.state)?.looking == false }
        XCTAssertEqual(self.shown(session.state)?.looking, false)
        XCTAssertEqual(takes(bench.desk), 108)
        session.lookAgain()
        await eventually { self.takes(bench.desk) > 108 }
        XCTAssertGreaterThan(takes(bench.desk), 108)

        let (failing, other) = try await shownCode()
        failing.desk.failing = URLError(.timedOut)
        failing.stepping = false
        await eventually { self.shown(other.state)?.looking == false }
        XCTAssertEqual(self.shown(other.state)?.looking, false)
        let unanswered = failing.notes.filter { $0.hasPrefix("Pairing: the service did not answer: ") }
        XCTAssertEqual(unanswered.count, 5)
        XCTAssertTrue(unanswered.allSatisfy { $0.hasSuffix("NSURLErrorDomain -1001") })
    }

    func test_aSetupPastItsDeadline_isDeleted_andADeadlineTheServiceStretches_isNotKept() async throws {
        let bench = PairingBench()
        bench.stepping = true
        bench.kept = Session.Kept(code: RemediaPairing.Code(), count: 1, setup: vectorSetup,
                                  opened: bench.clock, deadline: bench.clock + 100)
        bench.clock += 100
        let session = bench.session()
        XCTAssertEqual(session.standing, .nothing)
        XCTAssertNil(bench.kept)
        session.appear()
        await eventually { self.shown(session.state) != nil }
        XCTAssertEqual(opens(bench.desk).count, 1)
        XCTAssertNil(bench.kept?.setup)

        let (late, asking) = try await asked()
        late.clock = try XCTUnwrap(late.kept?.deadline)
        asking.connect()
        await aMoment()
        XCTAssertTrue(late.signIns.isEmpty)
        XCTAssertNil(late.kept)
        XCTAssertEqual(asking.state, .gone(retry: false, note: nil))

        let stretched = PairingBench()
        stretched.desk.clock = (now: 1_000, expires: 987_400)
        let open = stretched.session()
        open.appear()
        await eventually { self.shown(open.state)?.looking == false }
        let kept = try XCTUnwrap(stretched.kept)
        XCTAssertEqual(takes(stretched.desk), 108)
        XCTAssertEqual(kept.deadline, kept.opened + 86_400)
        XCTAssertEqual(self.shown(open.state)?.deadline, kept.opened + 86_400)
    }

    func test_somebodySignedIn_endsPairing() async throws {
        let bench = PairingBench()
        let code = RemediaPairing.Code()
        bench.kept = Session.Kept(code: code, count: 1, setup: vectorSetup,
                                  opened: bench.clock, deadline: bench.clock + 86_400)
        bench.signedIn = true
        XCTAssertEqual(bench.session().standing, .nothing)
        XCTAssertNil(bench.kept)
        await eventually { !self.closes(bench.desk).isEmpty }
        XCTAssertEqual(closes(bench.desk), [code.id])

        let (other, session) = try await asked()
        other.signedIn = true
        session.connect()
        await eventually { other.desk.isClosed }
        await aMoment()
        XCTAssertTrue(other.signIns.isEmpty)
        XCTAssertEqual(session.state, .connected)
        XCTAssertNil(other.kept)
        XCTAssertTrue(other.desk.isClosed)
        XCTAssertEqual(closes(other.desk).count, 1)
    }

    func test_aRestart_picksUpWhereItWas() async throws {
        let (bench, session) = try await shownCode()
        try send(PairingVectors.a.package, bench)
        await eventually { session.state == .question(self.vectorSetup) }
        session.leave()
        let looked = takes(bench.desk)

        let again = bench.session()
        again.appear()
        XCTAssertEqual(again.state, .question(vectorSetup))
        XCTAssertEqual(bench.kept?.count, 1)
        await aMoment()
        XCTAssertEqual(takes(bench.desk), looked)
        XCTAssertEqual(opens(bench.desk).count, 1)
    }

    func test_aNewCode_closesTheOld_andDeletesWhatWasKept() async throws {
        let (bench, session) = try await shownCode()
        let first = try XCTUnwrap(bench.kept?.code)
        bench.kept?.setup = vectorSetup
        bench.kept?.tried = true
        // The stand-in service holds one code; a second open is answered as the service would.
        bench.desk.answer = { $0 == "open" ? (201, #"{"now":1000,"expires":87400}"#) : nil }
        session.newCode()
        await eventually { self.shown(session.state).map { $0.link != first.link() } == true && bench.desk.isClosed }
        let closes = bench.desk.asked.filter { $0.name == "close" }
        XCTAssertEqual(closes.count, 1)
        XCTAssertEqual(closes.first?.body["id"] as? String, first.id)
        XCTAssertNotEqual(shown(session.state)?.link, first.link())
        XCTAssertNotEqual(bench.kept?.code, first)
        XCTAssertNil(bench.kept?.setup)
    }

    func test_aLookFromTheFirstScreen_keepsWhatArrived() async throws {
        let (bench, session) = try await shownCode()
        session.leave()
        let code = try XCTUnwrap(bench.kept?.code)
        bench.desk.put(try PairingLock.seal(PairingVectors.a.package, to: code.publicKey))
        let first = bench.session()
        XCTAssertEqual(first.state, .idle)
        await first.peek()
        XCTAssertEqual(first.standing, .ready)
        XCTAssertEqual(takes(bench.desk), 1)
        XCTAssertEqual(first.state, .idle)

        let empty = PairingBench()
        await empty.session().peek()
        XCTAssertTrue(empty.desk.asked.isEmpty)
    }

    func test_connect_withNothingKept_signsNobodyIn() async throws {
        let (bench, session) = try await asked()
        bench.kept = nil
        session.connect()
        await aMoment()
        XCTAssertTrue(bench.signIns.isEmpty)
        XCTAssertEqual(session.state, .gone(retry: false, note: nil))

        let (other, again) = try await asked()
        other.kept = nil
        other.signedIn = true
        again.connect()
        await aMoment()
        XCTAssertTrue(other.signIns.isEmpty)
        XCTAssertEqual(again.state, .connected)
    }

    func test_aLookFromTheFirstScreen_alsoAfterTheCodesScreenWasShown() async throws {
        let (bench, session) = try await shownCode()
        session.leave()
        let code = try XCTUnwrap(bench.kept?.code)
        bench.desk.put(try PairingLock.seal(PairingVectors.a.package, to: code.publicKey))
        let before = takes(bench.desk)
        await session.peek()
        XCTAssertEqual(session.standing, .ready)
        XCTAssertEqual(takes(bench.desk), before + 1)
        session.appear()
        XCTAssertEqual(session.state, .question(vectorSetup))

        let (held, front) = try await shownCode()
        let looked = takes(held.desk)
        await front.peek()
        XCTAssertEqual(takes(held.desk), looked)
    }

    func test_aCodeWhoseItemIsGone_isNoLongerGood() async throws {
        // A look that finds nothing kept before its take.
        let (bench, session) = try await shownCode()
        let looked = takes(bench.desk)
        bench.kept = nil
        bench.step()
        await eventually { session.state == .gone(retry: false, note: nil) }
        XCTAssertEqual(session.state, .gone(retry: false, note: nil))
        XCTAssertEqual(takes(bench.desk), looked)

        // Look Again, with looking stopped.
        let (stopped, idle) = try await shownCode()
        stopped.desk.failing = URLError(.timedOut)
        stopped.stepping = false
        await eventually { self.shown(idle.state)?.looking == false }
        stopped.desk.failing = nil
        stopped.kept = nil
        idle.lookAgain()
        XCTAssertEqual(idle.state, .gone(retry: false, note: nil))

        // Try Again, after a failed sign-in.
        let (failed, again) = try await asked()
        failed.signInFails = MediaProviderError.unauthorized
        again.connect()
        await eventually { self.shown(again.state)?.retry == true }
        failed.kept = nil
        again.connectAgain()
        await aMoment()
        XCTAssertEqual(again.state, .gone(retry: false, note: nil))
        XCTAssertEqual(failed.signIns.count, 1)

        // A look that finds nothing kept after its take.
        let (held, late) = try await shownCode()
        let before = takes(held.desk)
        held.desk.held = true
        held.step()
        await eventually { self.takes(held.desk) > before }
        held.kept = nil
        held.desk.held = false
        await eventually { late.state == .gone(retry: false, note: nil) }
        XCTAssertEqual(late.state, .gone(retry: false, note: nil))
    }

    func test_aLookerThatWasStopped_takesNoStep_andMovesNoClock() async throws {
        let (bench, session) = try await shownCode()
        session.leave()
        let clock = bench.clock
        let looked = takes(bench.desk)
        session.appear()
        session.leave()          // a looker made and stopped before it ran
        bench.step()
        session.appear()
        await eventually(within: 2) { self.takes(bench.desk) > looked }
        XCTAssertEqual(takes(bench.desk), looked + 1)
        XCTAssertEqual(bench.clock.timeIntervalSince(clock), 3)
    }

    func test_theLogsLines_holdNothingOfAPackage() async throws {
        let (bench, session) = try await asked()
        let code = try XCTUnwrap(bench.kept?.code)
        bench.signInFails = MediaProviderError.unauthorized
        session.connect()
        await eventually { self.shown(session.state)?.retry == true }
        session.decline()
        XCTAssertGreaterThanOrEqual(bench.notes.count, 4)
        for line in bench.notes {
            XCTAssertTrue(line.hasPrefix("Pairing: "), line)
            for secret in ["jellyfin.example.com", "Pat", "correct horse battery", code.id, code.number] {
                XCTAssertFalse(line.contains(secret), line)
            }
        }
    }

    func test_theKeychainsItem_staysOnThisDevice() throws {
        let kept = Session.Kept(code: RemediaPairing.Code(), count: 2, setup: vectorSetup, tried: true,
                                opened: Date(timeIntervalSince1970: 1_800_000_000),
                                deadline: Date(timeIntervalSince1970: 1_800_086_400))
        XCTAssertTrue(Session.Store.keychain.save(kept))
        XCTAssertEqual(Session.Store.keychain.load(), kept)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainHelper.service,
            kSecAttrAccount as String: "remediaPairing",
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        XCTAssertEqual(SecItemCopyMatching(query as CFDictionary, &result), errSecSuccess)
        let attributes = try XCTUnwrap(result as? [String: Any])
        XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String,
                       kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        Session.forget()
        XCTAssertNil(Session.Store.keychain.load())

        XCTAssertTrue(KeychainHelper.set("{}", forKey: "remediaPairing"))
        XCTAssertNil(Session.Store.keychain.load())
        XCTAssertNil(KeychainHelper.get("remediaPairing"))
    }

    func test_aSignIn_orAPassedDeadline_deletesWhatPairingKept() {
        func kept(deadline: Date) -> Session.Kept {
            Session.Kept(code: RemediaPairing.Code(), opened: deadline - 86_400, deadline: deadline)
        }
        XCTAssertTrue(Session.Store.keychain.save(kept(deadline: Date() + 3_600)))
        RemediaLinks.serversChanged(signedIn: true, links: DeepLinkHandler())
        XCTAssertNil(Session.Store.keychain.load())

        let waiting = kept(deadline: Date() + 3_600)
        XCTAssertTrue(Session.Store.keychain.save(waiting))
        RemediaLinks.serversChanged(signedIn: false, links: DeepLinkHandler())
        XCTAssertEqual(Session.Store.keychain.load(), waiting)

        XCTAssertTrue(Session.Store.keychain.save(kept(deadline: Date() - 1)))
        RemediaLinks.serversChanged(signedIn: false, links: DeepLinkHandler())
        XCTAssertNil(Session.Store.keychain.load())
    }

    // MARK: Seerr and Live TV, after the sign-in

    private var fullSetup: RemediaPairing.Setup { RemediaPairing.setup(from: PairingVectors.full)! }

    /// A session asking about the setup with every field.
    private func askedInFull() async throws -> (PairingBench, Session) {
        let (bench, session) = try await shownCode()
        try send(PairingVectors.full, bench)
        await eventually { session.state == .question(self.fullSetup) }
        XCTAssertEqual(session.state, .question(fullSetup))
        return (bench, session)
    }

    func test_connect_signsInFirst_thenConnectsSeerrAndAddsLiveTV_andKeepsNothing() async throws {
        let (bench, session) = try await askedInFull()
        bench.signInHeld = true
        session.connect()
        await eventually { bench.signIns.count == 1 }
        await aMoment()
        XCTAssertTrue(bench.seerrs.isEmpty, "Seerr was asked before anybody was signed in")
        XCTAssertTrue(bench.liveTVs.isEmpty, "Live TV was asked before anybody was signed in")
        XCTAssertEqual(session.state, .connecting)

        bench.extrasHeld = true
        bench.signInHeld = false
        // Both are under way together, and the screen still says Connecting.
        await eventually { bench.seerrs.count == 1 && bench.liveTVs.count == 1 }
        XCTAssertEqual(bench.seerrs, [URL(string: "https://requests.example.com")!])
        XCTAssertEqual(bench.liveTVs, [try XCTUnwrap(fullSetup.liveTV)])
        await aMoment()
        XCTAssertEqual(session.state, .connecting)

        bench.extrasHeld = false
        await eventually { session.state == .connected }
        XCTAssertEqual(session.state, .connected)
        XCTAssertNil(bench.kept)
        XCTAssertEqual(session.takeMissed(), [])
        await aMoment()
        XCTAssertEqual(bench.signIns.count, 1)
        XCTAssertEqual(bench.seerrs.count, 1)
        XCTAssertEqual(bench.liveTVs.count, 1)
    }

    func test_aSetupWithNeitherPart_asksNeitherSeerrNorLiveTV() async throws {
        let (bench, session) = try await asked()
        session.connect()
        await eventually { session.state == .connected }
        await aMoment()
        XCTAssertTrue(bench.seerrs.isEmpty)
        XCTAssertTrue(bench.liveTVs.isEmpty)
        XCTAssertEqual(session.takeMissed(), [])
    }

    func test_aPartThatFails_leavesTheSignIn_andIsHandedOverOnce() async throws {
        let (bench, session) = try await askedInFull()
        bench.seerrFails = RemediaSeerrError.unreachable
        session.connect()
        await eventually { session.state == .connected }
        XCTAssertEqual(session.state, .connected)
        XCTAssertEqual(bench.signIns.count, 1)
        XCTAssertEqual(bench.liveTVs.count, 1, "Live TV was not tried because Seerr failed")
        XCTAssertNil(bench.kept)
        XCTAssertEqual(session.takeMissed(), [.seerr])
        XCTAssertEqual(session.takeMissed(), [])

        let (tv, other) = try await askedInFull()
        tv.liveTVFails = LiveTVConnectError.source("No")
        other.connect()
        await eventually { other.state == .connected }
        XCTAssertEqual(tv.seerrs.count, 1)
        XCTAssertEqual(other.takeMissed(), [.liveTV])

        let (both, third) = try await askedInFull()
        both.seerrFails = RemediaSeerrError.needsPassword
        both.liveTVFails = URLError(.timedOut)
        third.connect()
        await eventually { third.state == .connected }
        XCTAssertEqual(third.state, .connected)
        XCTAssertEqual(third.takeMissed(), [.seerr, .liveTV])
        // Neither is tried a second time.
        await aMoment()
        XCTAssertEqual(both.seerrs.count, 1)
        XCTAssertEqual(both.liveTVs.count, 1)
    }

    func test_aPartThatCouldNotBeRead_isNeverTried_andIsHandedOverOnce_afterTheSignIn() async throws {
        let (bench, session) = try await shownCode()
        let json = packageWith(seerr: ["address": "requests.example.com:5O55"],
                               liveTV: ["address": "http://tv.example.com:9191", "username": "pat", "password": "xc pass"])
        let setup = try XCTUnwrap(RemediaPairing.setup(from: json))
        try send(json, bench)
        await eventually { session.state == .question(setup) }
        XCTAssertEqual(session.state, .question(setup))
        XCTAssertEqual(bench.kept?.setup?.unread, [.seerr])
        XCTAssertTrue(bench.notes.contains("Pairing: the Seerr address that arrived could not be read"), "\(bench.notes)")
        // Nothing is said of it before somebody is signed in.
        XCTAssertEqual(session.takeMissed(), [])

        session.connect()
        await eventually { session.state == .connected }
        XCTAssertEqual(session.state, .connected)
        XCTAssertEqual(bench.signIns.count, 1)
        XCTAssertTrue(bench.seerrs.isEmpty, "a Seerr address that could not be read was tried")
        XCTAssertEqual(bench.liveTVs.count, 1)
        XCTAssertEqual(session.takeMissed(), [.seerr])
        XCTAssertEqual(session.takeMissed(), [])

        // With a part that was tried and failed, each is named once, Seerr first.
        let (other, second) = try await shownCode()
        other.liveTVFails = LiveTVConnectError.source("No")
        try send(json, other)
        await eventually { second.state == .question(setup) }
        second.connect()
        await eventually { second.state == .connected }
        XCTAssertEqual(second.takeMissed(), [.seerr, .liveTV])

        // A Live TV source that could not be read is not tried either, and its line says nothing of it.
        let (third, last) = try await shownCode()
        let noTV = packageWith(seerr: ["address": "requests.example.com"], liveTV: ["address": "tv.example.com", "username": "pat", "password": ""])
        try send(noTV, third)
        let partly = try XCTUnwrap(RemediaPairing.setup(from: noTV))
        await eventually { last.state == .question(partly) }
        XCTAssertTrue(third.notes.contains("Pairing: the Live TV source that arrived could not be read"), "\(third.notes)")
        last.connect()
        await eventually { last.state == .connected }
        XCTAssertEqual(third.seerrs.count, 1)
        XCTAssertTrue(third.liveTVs.isEmpty)
        XCTAssertEqual(last.takeMissed(), [.liveTV])
        for line in bench.notes + other.notes + third.notes {
            XCTAssertTrue(line.hasPrefix("Pairing: "), line)
            for secret in ["requests", "5O55", "tv.example.com", "9191", "pat", "xc pass"] {
                XCTAssertFalse(line.contains(secret), line)
            }
        }
    }

    func test_aSignInThatFails_triesNeitherSeerrNorLiveTV_andKeepsTheWholeSetup() async throws {
        let (bench, session) = try await askedInFull()
        bench.signInFails = MediaProviderError.unauthorized
        session.connect()
        await eventually { self.shown(session.state)?.retry == true }
        await aMoment()
        XCTAssertTrue(bench.seerrs.isEmpty)
        XCTAssertTrue(bench.liveTVs.isEmpty)
        XCTAssertEqual(bench.kept?.setup, fullSetup)
        XCTAssertEqual(session.takeMissed(), [])

        bench.signInFails = nil
        session.connectAgain()
        await eventually { session.state == .connected }
        XCTAssertEqual(session.state, .connected)
        XCTAssertEqual(bench.seerrs.count, 1)
        XCTAssertEqual(bench.liveTVs.count, 1)
    }

    func test_aLiveTVLogin_isTaughtToTheLogsScrubber_beforeItsLineIsWritten() async throws {
        let (bench, session) = try await shownCode()
        let username = "user-" + UUID().uuidString, password = UUID().uuidString
        var knownAtTheLine: Bool?
        session.note = { [weak bench] line in
            bench?.notes.append(line)
            if line == "Pairing: a setup arrived and was read" {
                let known = RemediaLogSecrets.shared.known
                knownAtTheLine = known.contains(username) && known.contains(password)
            }
        }
        try send(packageWith(liveTV: ["address": "tv.example.com", "username": username, "password": password]), bench)
        await eventually { knownAtTheLine != nil }
        XCTAssertEqual(knownAtTheLine, true)
    }

    func test_theLogsLines_ofSeerrAndLiveTV_holdNothingOfAPackage() async throws {
        let (bench, session) = try await askedInFull()
        bench.seerrFails = RemediaSeerrError.unreachable
        session.connect()
        await eventually { session.state == .connected }
        XCTAssertTrue(bench.notes.contains { $0.hasPrefix("Pairing: Seerr was not connected: ") }, "\(bench.notes)")
        XCTAssertTrue(bench.notes.contains("Pairing: the Live TV source was added"), "\(bench.notes)")

        let (fine, other) = try await askedInFull()
        fine.liveTVFails = LiveTVConnectError.source("http://tv.example.com:9191 said no to pat")
        other.connect()
        await eventually { other.state == .connected }
        XCTAssertTrue(fine.notes.contains("Pairing: Seerr was connected"), "\(fine.notes)")
        XCTAssertTrue(fine.notes.contains { $0.hasPrefix("Pairing: the Live TV source was not added: ") }, "\(fine.notes)")

        for line in bench.notes + fine.notes {
            XCTAssertTrue(line.hasPrefix("Pairing: "), line)
            for secret in ["jellyfin.example.com", "Pat", "correct horse battery", "requests.example.com",
                           "tv.example.com", "9191", "pat", "xc pass"] {
                XCTAssertFalse(line.contains(secret), line)
            }
        }
    }

    func test_connect_withTheAppsOwnSeerr_connectsWithTheSignIn_andSendsNoPassword() async throws {
        let savedSeerr = (record: UserDefaults.standard.data(forKey: RemediaSeerr.accountKey),
                          cookies: KeychainHelper.get(RemediaSeerr.cookiesKey))
        RemediaSeerr.forget()
        addTeardownBlock { @MainActor in
            RemediaSeerr.transport = nil
            RemediaSeerr.forget()
            if let record = savedSeerr.record { UserDefaults.standard.set(record, forKey: RemediaSeerr.accountKey) }
            if let cookies = savedSeerr.cookies { KeychainHelper.set(cookies, forKey: RemediaSeerr.cookiesKey) }
        }
        let server = FakeJellyfinServer()
        server.respond("/System/Info/Public", body: JellyfinFixtures.publicInfo(id: "session-test"))
        server.respond("/Users/AuthenticateByName",
                       body: #"{"AccessToken":"tok-1","ServerId":"session-test","User":{"Id":"user-1","Name":"Pat"}}"#)
        let seerr = AnsweringSeerr()
        RemediaSeerr.transport = seerr.transport

        // The app's own way to Seerr: no stand-in is handed to the session for it.
        let bench = PairingBench()
        let password = "pw-" + UUID().uuidString
        let json = #"{"v":1,"jellyfin":{"address":"192.168.1.100:9","username":"Pat","password":"\#(password)"},"#
            + #""seerr":{"address":"http://192.168.1.100:5055"}}"#
        let setup = try XCTUnwrap(RemediaPairing.setup(from: json))
        bench.kept = Session.Kept(code: nil, count: 1, setup: setup, opened: bench.clock, deadline: bench.clock + 86_400)
        let store = Session.Store(load: { bench.kept }, save: { bench.kept = $0; return true })
        let session = Session(
            service: bench.desk.service, store: store,
            signIn: { _ = try await JellyfinSession.signIn(serverURL: $0, username: $1, password: $2, transport: server.transport) },
            signedIn: { false }, now: { bench.clock })
        session.appear()
        XCTAssertEqual(session.state, .question(setup))
        session.connect()
        await eventually { session.state == .connected }
        XCTAssertEqual(session.state, .connected)
        XCTAssertEqual(session.takeMissed(), [])
        XCTAssertEqual(RemediaSeerr.account?.serverURL.absoluteString, "http://192.168.1.100:5055")

        let asked = seerr.asked
        XCTAssertTrue(asked.contains { $0.url?.path == "/api/v1/auth/jellyfin/quickconnect/authenticate" }, "\(asked.map { $0.url?.path ?? "" })")
        XCTAssertFalse(asked.contains { $0.url?.path == "/api/v1/auth/jellyfin" }, "Seerr was sent a name and a password")
        for request in asked {
            let sent = [request.url?.absoluteString ?? "", String(decoding: request.httpBody ?? Data(), as: UTF8.self)]
                + (request.allHTTPHeaderFields ?? [:]).values
            XCTAssertFalse(sent.contains { $0.contains(password) }, "\(request.url?.path ?? "") was sent the Jellyfin password")
        }
    }


    /// A code the desk said yes to, kept in the Keychain as the app keeps one.
    @discardableResult
    private func keptInTheKeychain(at desk: PairingDesk, setup: RemediaPairing.Setup? = nil,
                                   deadline: Date = Date() + 3_600) async throws -> RemediaPairing.Code {
        let code = RemediaPairing.Code()
        _ = try await desk.service.open(code)
        XCTAssertTrue(Session.Store.keychain.save(.init(code: code, setup: setup, opened: deadline - 86_400, deadline: deadline)))
        return code
    }

    func test_aSignInMadeAnotherWay_closesTheCodeThatWaited_once() async throws {
        let desk = PairingDesk()
        pairingWithNoSession(closesAt: desk)
        let code = try await keptInTheKeychain(at: desk)
        Session.tidy(signedIn: true)
        XCTAssertNil(Session.Store.keychain.load())
        await eventually { desk.isClosed }
        XCTAssertTrue(desk.isClosed)
        // Later reads of the servers find nothing kept, and ask nothing.
        Session.tidy(signedIn: true)
        Session.forget()
        await aMoment()
        XCTAssertEqual(closes(desk), [code.id])
    }

    func test_whereSettingUpFromAPhoneIsNotOffered_aKeptCodeIsDeleted_andTheServiceIsAskedNothing() async throws {
        let desk = PairingDesk()
        pairingWithNoSession(closesAt: desk, offered: false)
        try await keptInTheKeychain(at: desk)
        let before = desk.asked.count
        Session.tidy(signedIn: true)
        XCTAssertNil(Session.Store.keychain.load())
        await aMoment()
        XCTAssertEqual(desk.asked.count, before, "\(desk.asked.map(\.name))")
        XCTAssertFalse(desk.isClosed)
    }

    func test_aPassedDeadline_deletesWhatIsKept_andTheServiceIsAskedNothing() async throws {
        let desk = PairingDesk()
        pairingWithNoSession(closesAt: desk)
        try await keptInTheKeychain(at: desk, deadline: Date() - 1)
        let before = desk.asked.count
        Session.tidy(signedIn: false)
        XCTAssertNil(Session.Store.keychain.load())
        await aMoment()
        XCTAssertEqual(desk.asked.count, before, "\(desk.asked.map(\.name))")
    }

    func test_aSignIn_afterTheDeadline_deletesWhatIsKept_andTheServiceIsAskedNothing() async throws {
        let desk = PairingDesk()
        pairingWithNoSession(closesAt: desk)
        try await keptInTheKeychain(at: desk, deadline: Date() - 1)
        let before = desk.asked.count
        Session.tidy(signedIn: true)
        XCTAssertNil(Session.Store.keychain.load())
        await aMoment()
        XCTAssertEqual(desk.asked.count, before, "\(desk.asked.map(\.name))")
    }

    func test_aSessionThatFindsSomebodySignedIn_afterTheDeadline_asksTheServiceNothing() async throws {
        let bench = PairingBench()
        bench.kept = Session.Kept(code: RemediaPairing.Code(), opened: bench.clock - 86_400, deadline: bench.clock)
        bench.signedIn = true
        XCTAssertEqual(bench.session().standing, .nothing)
        XCTAssertNil(bench.kept)
        await aMoment()
        XCTAssertTrue(bench.desk.asked.isEmpty, "\(bench.desk.asked.map(\.name))")
    }

    func test_theAppsOwnSignIn_whichClosesTheCodeBeforeItReturns_leavesItClosedOnce() async throws {
        let desk = PairingDesk()
        pairingWithNoSession(closesAt: desk)
        let code = try await keptInTheKeychain(at: desk, setup: vectorSetup)
        // As the app's own sign-in: the servers are read, and what pairing kept goes, before it returns.
        let session = Session(service: desk.service, store: .keychain,
                              signIn: { _, _, _ in Session.tidy(signedIn: true) }, signedIn: { false })
        session.appear()
        XCTAssertEqual(session.state, .question(vectorSetup))
        session.connect()
        await eventually { session.state == .connected && desk.isClosed }
        XCTAssertEqual(session.state, .connected)
        XCTAssertNil(Session.Store.keychain.load())
        await aMoment()
        XCTAssertEqual(closes(desk), [code.id])
    }
}

/// A Seerr, and the Jellyfin that approves its sign-in: each answers by method and path, and what
/// each was asked is kept. Whatever else is asked finds nobody there.
private final class AnsweringSeerr: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [URLRequest] = []

    var asked: [URLRequest] { lock.withLock { log } }

    var transport: JellyfinClient.Transport {
        { [self] request in
            lock.withLock { log.append(request) }
            let answers: [String: (body: String, cookie: String?)] = [
                "GET /api/v1/settings/public": (#"{"initialized":true,"mediaServerType":2,"cacheImages":true}"#, nil),
                "POST /api/v1/auth/jellyfin/quickconnect/initiate": (#"{"code":"123456","secret":"s3cr3t"}"#, nil),
                "POST /QuickConnect/Authorize": ("true", nil),
                "POST /api/v1/auth/jellyfin/quickconnect/authenticate":
                    (#"{"id":2,"displayName":"Pat","jellyfinUsername":"Pat"}"#, "connect.sid=live; Path=/; HttpOnly"),
            ]
            guard let url = request.url, let answer = answers["\(request.httpMethod ?? "GET") \(url.path)"] else {
                throw URLError(.cannotConnectToHost)
            }
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                           headerFields: answer.cookie.map { ["Set-Cookie": $0] })!
            return (Data(answer.body.utf8), response)
        }
    }
}

/// A value a `@Sendable` transport can set.
private final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T
    init(_ value: T) { stored = value }
    var value: T {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
