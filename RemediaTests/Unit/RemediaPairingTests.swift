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
            XCTAssertEqual(code.number.count, 4)
            XCTAssertTrue(code.number.allSatisfy(\.isNumber))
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
                        "a\u{202E}b.example.com", "jellyfin.example.com\nUser: admin"] {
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

    func test_theDeadline_isCounted_andNeverPastADayFromTheFirstYes() {
        let t = Date(timeIntervalSince1970: 5_000)
        XCTAssertEqual(RemediaPairing.deadline(opened: t, answered: t, now: 1_000, expires: 87_400), t + 86_400)
        XCTAssertEqual(RemediaPairing.deadline(opened: t, answered: t + 3_600, now: 4_600, expires: 87_400), t + 86_400)
        XCTAssertEqual(RemediaPairing.deadline(opened: t, answered: t, now: 1_000, expires: 987_400), t + 86_400)
        XCTAssertNil(RemediaPairing.deadline(opened: t, answered: t, now: 1_000, expires: 1_000))
        XCTAssertNil(RemediaPairing.deadline(opened: t, answered: t, now: 1_000, expires: 999))
        XCTAssertEqual(RemediaPairing.deadline(opened: t, answered: t + 10, now: 1_000, expires: 1_600), t + 610)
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

    func test_theSwitch_isOff() {
        XCTAssertFalse(RemediaScope.pairing)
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
