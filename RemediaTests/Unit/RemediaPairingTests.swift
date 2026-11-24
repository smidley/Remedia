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
}
