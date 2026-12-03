// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  PairingStandIns.swift
//  RemediaTests
//
//  The lock's two test vectors, and a lock of the tests' own that stands for the page. It keeps
//  its own derivation on purpose: it must not call `RemediaPairing`, so a wrong derivation
//  there fails the vector tests.
//

import CryptoKit
import Foundation
import XCTest
@testable import Remedia

enum PairingVectors {
    struct Vector {
        let tvPrivate, tvPublic, link, id, number, senderPrivate, senderPublic, nonce, package, sha256: String
    }

    private static let json = #"{"v":1,"jellyfin":{"address":"jellyfin.example.com","username":"Pat","password":"correct horse battery"}}"#

    static let a = Vector(
        tvPrivate: "739faebe874b524606c5164f4f04606c196d28c3136d4726b1a4d0aafa7cffa3",
        tvPublic: "04a28b3d85c945ce043796987106f786a4347fa4b17fa5cd904d3da2d25bc29a"
            + "643497ff367fa3bfdc38b801da246ee2e4818e6039fb834d26d93321c395ba1a"
            + "8d",
        link: "https://pair.remediatv.com/#1.BKKLPYXJRc4EN5aYcQb3hqQ0f6Sxf6XNkE09otJbwppkNJf_Nn-jv9w4uAHaJG7i5IGOYDn7g00m2TMhw5W6Go0",
        id: "60167df90017dfaecaf3eb8318884b64",
        number: "8467\u{a0}0715",
        senderPrivate: "808f59d3bb4aa0aae83b8ee7c609922033eaf08a90582c9bceefdbc07569bb45",
        senderPublic: "043ca65000fc226d6e2182251151f564f47bbb49d0e7f176021b165b9bd12275"
            + "dd51bf1956814ef81e0081615e2224d6cd4640e86f70757a496c81572fd50335"
            + "c7",
        nonce: "000000000000000000000001",
        package: json,
        sha256: "afb37a4b73545d757035bba28320d06a6f75f94a596d93e4623ed38ad4ea65b2")

    static let b = Vector(
        tvPrivate: "64bd62c1db4c52b72a01d038fe8227d4a234c35873fa6df7c67316197e884ba1",
        tvPublic: "04b4b78bacdfe2743e58c552eec94a9ea73ef27abb3d75efee1aa8959f765c2b"
            + "1f0bf2486af1a038fa8fa05922d17c1b36eea5d19264de5a4fbb7249acb2e927"
            + "b6",
        link: "https://pair.remediatv.com/#1.BLS3i6zf4nQ-WMVS7slKnqc-8nq7PXXv7hqolZ92XCsfC_JIavGgOPqPoFki0XwbNu6l0ZJk3lpPu3JJrLLpJ7Y",
        id: "2595bd06c0754c5e9058ad724a5f6010",
        number: "6362\u{a0}1825",
        senderPrivate: "5db62d3dcd062c71663875ef3d14a4139d5bacf29fe9646d1b6c7468c9c9c217",
        senderPublic: "046d8ee54eb601c7bbe76d839173ebf2f28495f6f8bb7e762de1de3eceaf4eb6"
            + "4c8c7694c2af4f8918a3fdc1b16ac9d5087fbb7c74a1583a469ddd0bd5546fbe"
            + "dc",
        nonce: "0102030405060708090a0b0c",
        package: json,
        sha256: "79f9dded627b307f330adbcee17620e6c22c4c80a8ab7cbe56f595aa7bb494eb")

    /// A package with every field, as the page makes one: the same text as `FULL` in
    /// `pair-site/test/unit/vectors.js`.
    /// Addresses the two sides have to read alike: what the page sends, this side reads, and what this
    /// side could not read, the page says on the phone. `pair-site/test/unit/vectors.js` holds the same two lists.
    static let sentAddresses = [
        "jellyfin.example.com", "jellyfin.example.com:8920", "https://jellyfin.example.com/", "http://192.168.1.100:8096",
        "192.168.1.100:8096", "nas:5055", "nas.local", "HTTPS://Jellyfin.Example.com", "jellyfin.example.com/jellyfin",
        "[fd00::1]:8096", "bücher.example", #"http:\\nas:5055"#, "tv.example.com/output/m3u/Kids", "requests.example.com/seerr?next=1#top",
        "[192.168.1.100]:8096"]
    static let refusedAddresses = [
        "requests.example.com:5O55", "http://", "https://", "host:80:90", "fd00::1", "%72equests.example.com",
        "requests.example.com%2Fevil.example", "nas|box:8096", "jellyfin.example.com`"]
    /// This machine or its local link: what the Apple TV must not be aimed at. `local` in the same file.
    static let localAddresses = [
        "127.0.0.1:8096", "http://127.1", "localhost:8096", "media.localhost", "0x7f000001", "0.0.0.0:8096",
        "[::1]:8096", "[::]", "[::ffff:127.0.0.1]", "169.254.10.20", "[fe80::1]:8096", "[FEBF::1]"]

    static let full = #"{"v":1,"jellyfin":{"address":"jellyfin.example.com","username":"Pat","password":"correct horse battery"},"#
        + #""seerr":{"address":"requests.example.com"},"#
        + #""liveTV":{"address":"http://tv.example.com:9191","username":"pat","password":"xc pass"}}"#
}

enum PairingLock {
    /// What the page does, for tests: locks `json` to `tvPublic`. A fresh sender key and nonce unless given.
    static func seal(_ json: String, to tvPublic: Data, sender: P256.KeyAgreement.PrivateKey = .init(), nonce: Data? = nil) throws -> Data {
        try lock(Data(json.utf8), saying: json.utf8.count, to: tvPublic, sender: sender, nonce: nonce)
    }

    /// The same for bytes that need not be JSON, and a length of the test's own choosing.
    static func seal(bytes: Data, saying length: Int? = nil, to tvPublic: Data) throws -> Data {
        try lock(bytes, saying: length ?? bytes.count, to: tvPublic, sender: .init(), nonce: nil)
    }

    private static func lock(_ body: Data, saying length: Int, to tvPublic: Data,
                             sender: P256.KeyAgreement.PrivateKey, nonce: Data?) throws -> Data {
        let tvKey = try P256.KeyAgreement.PublicKey(x963Representation: tvPublic)
        let senderPublic = sender.publicKey.x963Representation
        let shared = try sender.sharedSecretFromKeyAgreement(with: tvKey)
        let key = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: Data("remedia-pairing/v1".utf8),
            sharedInfo: Data("package".utf8) + senderPublic + tvPublic, outputByteCount: 32)
        var padded = Data([UInt8(length >> 8 & 255), UInt8(length & 255)]) + body
        padded += Data(count: 8192 - padded.count)
        let id = Data(SHA256.hash(data: Data("remedia-pairing/v1/request".utf8) + tvPublic).prefix(16))
        let box = try AES.GCM.seal(padded, using: key,
                                   nonce: AES.GCM.Nonce(data: nonce ?? Data((0..<12).map { _ in UInt8.random(in: .min ... .max) })),
                                   authenticating: Data("remedia-pairing/v1/package".utf8) + id)
        return senderPublic + box.combined!
    }

    static func unhex(_ text: String) -> Data {
        var data = Data()
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(index, offsetBy: 2)
            data.append(UInt8(text[index..<next], radix: 16)!)
            index = next
        }
        return data
    }

    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}

/// The pairing service, in memory: one code, by the service's own table of states. Safe to ask from any thread.
final class PairingDesk: @unchecked Sendable {
    private let lock = NSLock()
    private var proof: String?
    private var closed = false
    private var package: Data?
    private var log: [(name: String, url: URL, body: [String: Any])] = []
    private var _count = 0
    private var _clock = (now: 1_000, expires: 87_400)
    private var _answer: (@Sendable (String) -> (status: Int, body: String)?)?
    private var _failing: Error?
    private var _held = false

    var clock: (now: Int, expires: Int) {
        get { lock.withLock { _clock } }
        set { lock.withLock { _clock = newValue } }
    }
    var answer: (@Sendable (String) -> (status: Int, body: String)?)? {
        get { lock.withLock { _answer } }
        set { lock.withLock { _answer = newValue } }
    }
    var failing: Error? {
        get { lock.withLock { _failing } }
        set { lock.withLock { _failing = newValue } }
    }
    var held: Bool {
        get { lock.withLock { _held } }
        set { lock.withLock { _held = newValue } }
    }
    var asked: [(name: String, url: URL, body: [String: Any])] { lock.withLock { log } }
    var isClosed: Bool { lock.withLock { closed } }
    var count: Int { lock.withLock { _count } }

    /// As the page's put: the count goes up by one.
    func put(_ envelope: Data) {
        lock.withLock { package = envelope; _count += 1 }
    }

    var transport: JellyfinClient.Transport {
        { [self] request in
            while held { try await Task.sleep(for: .milliseconds(10)) }
            if let error = failing { throw error }
            let (status, body) = respond(to: request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        }
    }

    var service: RemediaPairingService { RemediaPairingService(site: RemediaPairing.site, transport: transport) }

    private func respond(to request: URLRequest) -> (status: Int, body: String) {
        let url = request.url!
        let name = url.lastPathComponent
        let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any] ?? [:]
        return lock.withLock {
            log.append((name, url, body))
            if let own = _answer?(name) { return own }
            let gone = (404, #"{"error":"unavailable"}"#)
            let (now, expires) = _clock
            let times = #""now":\#(now),"expires":\#(expires)"#
            switch name {
            case "open":
                guard let shown = body["proof"] as? String else { return (400, #"{"error":"bad"}"#) }
                if closed || (proof != nil && proof != shown) { return (409, #"{"error":"taken"}"#) }
                proof = shown
                return (201, "{\(times)}")
            case "take", "close":
                guard !closed, let proof, let secret = body["secret"] as? String,
                      PairingLock.hex(Data(SHA256.hash(data: PairingLock.unhex(secret)))) == proof else { return gone }
                if name == "close" {
                    closed = true
                    package = nil
                    return (200, "{\(times)}")
                }
                var more = ""
                if let package, _count > (body["have"] as? Int ?? 0) { more = #","package":"\#(package.base64EncodedString())""# }
                return (200, #"{"state":"\#(_count > 0 ? "sent" : "open")","count":\#(_count)\#(more),\#(times)}"#)
            default:
                return gone
            }
        }
    }
}

@MainActor extension XCTestCase {
    /// For this test: setting up from a phone is offered, or not, and a code that no session holds is closed at `desk`.
    func pairingWithNoSession(closesAt desk: PairingDesk, offered: Bool = true) {
        let wasOffered = RemediaPairingSession.isOffered, wasService = RemediaPairingSession.liveService
        RemediaPairingSession.isOffered = { offered }
        RemediaPairingSession.liveService = { desk.service }
        addTeardownBlock { @MainActor in
            RemediaPairingSession.isOffered = wasOffered
            RemediaPairingSession.liveService = wasService
        }
    }
}

/// A session over a desk, with everything else a stand-in the test can read and set.
@MainActor final class PairingBench {
    let desk = PairingDesk()
    var kept: RemediaPairingSession.Kept?          // what the store holds
    var saves = true                               // false: the store refuses
    var signIns: [(url: URL, username: String, password: String)] = []
    var signInFails: Error?                        // thrown by the sign-in while set
    var signInHeld = false                         // the sign-in waits while true
    var seerrs: [URL] = []                         // what the Seerr stand-in was handed
    var seerrFails: Error?                         // thrown by it while set
    var liveTVs: [RemediaPairing.Setup.LiveTV] = []   // what the Live TV stand-in was handed
    var liveTVFails: Error?                        // thrown by it while set
    var extrasHeld = false                         // Seerr and Live TV wait while true
    var signedIn = false
    var clock = Date(timeIntervalSince1970: 1_800_000_000)   // moved on by each sleep, and by the test
    var notes: [String] = []
    var site = RemediaPairing.site                 // the site the stand-in service is asked at
    /// While true, each sleep waits for a `step()`, so looking stands still between two events.
    var stepping = false
    private var steps = 0

    /// Lets one waiting sleep return.
    func step() { steps += 1 }

    /// A new one over the same desk and store: a restart. `signIn` replaces the stand-in's own.
    func session(signIn: ((URL, String, String) async throws -> Void)? = nil) -> RemediaPairingSession {
        let store = RemediaPairingSession.Store(
            load: { [weak self] in self?.kept },
            save: { [weak self] new in
                guard let self, saves else { return false }
                kept = new
                return true
            })
        let session = RemediaPairingSession(
            service: RemediaPairingService(site: site, transport: desk.transport), store: store,
            signIn: signIn ?? { [weak self] url, username, password in
                guard let self else { return }
                signIns.append((url, username, password))
                while signInHeld { try await Task.sleep(for: .milliseconds(5)) }
                if let signInFails { throw signInFails }
            },
            connectSeerr: { [weak self] url in
                guard let self else { return }
                seerrs.append(url)
                while extrasHeld { try await Task.sleep(for: .milliseconds(5)) }
                if let seerrFails { throw seerrFails }
            },
            addLiveTV: { [weak self] source in
                guard let self else { return }
                liveTVs.append(source)
                while extrasHeld { try await Task.sleep(for: .milliseconds(5)) }
                if let liveTVFails { throw liveTVFails }
            },
            signedIn: { [weak self] in self?.signedIn ?? false },
            now: { [weak self] in self?.clock ?? Date() },
            sleep: { [weak self] seconds in
                // As Task.sleep: a cancelled sleep throws, and takes no step and moves no clock.
                try Task.checkCancellation()
                guard let self else { throw CancellationError() }
                while stepping, steps == 0 { try await Task.sleep(for: .milliseconds(5)) }
                try Task.checkCancellation()
                if stepping { steps -= 1 }
                clock += seconds
            })
        session.note = { [weak self] in self?.notes.append($0) }
        return session
    }
}
