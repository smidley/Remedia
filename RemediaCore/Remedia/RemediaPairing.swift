// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPairing.swift
//  Remedia
//
//  The Apple TV's side of setting up from a phone: the code it shows as a QR link, the opening
//  of what the page locked to that code, the rules a package is held to, and the clock of the
//  wait. Pure functions and values, no network and no storage. The other side of the lock is
//  `pair-site/public/lock.js`: the two must give the same bytes, which the lock's test vectors
//  in `pair-site/test/unit/vectors.js` pin.
//

import CryptoKit
import Foundation

nonisolated enum RemediaPairing {
    static let site = URL(string: "https://pair.remediatv.com")!
    /// The number in the link, and a package's "v".
    static let version = 1
    /// The sender's public key (65), the nonce (12), the locked package (8,192) and the tag (16).
    static let envelopeSize = 8285
    static let day: TimeInterval = 86_400

    private static let requestLabel = Data("remedia-pairing/v1/request".utf8)
    private static let numberLabel = Data("remedia-pairing/v1/number".utf8)
    private static let packageLabel = Data("remedia-pairing/v1/package".utf8)
    private static let maxJSON = 8190

    private static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    /// One code: a P-256 key pair whose public half is in the link, and a secret that only this
    /// Apple TV knows and shows the service by its hash.
    struct Code: Codable, Equatable, Sendable {
        let privateKey: Data
        let secret: Data

        init() {
            let key = P256.KeyAgreement.PrivateKey()
            privateKey = key.rawRepresentation
            secret = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })
        }

        /// Refuses a key that is no P-256 key, and a secret that is not 32 bytes.
        init(privateKey: Data, secret: Data) throws {
            _ = try P256.KeyAgreement.PrivateKey(rawRepresentation: privateKey)
            guard secret.count == 32 else { throw Unreadable() }
            self.privateKey = privateKey
            self.secret = secret
        }

        /// A kept code that is no code fails to decode.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            try self.init(privateKey: c.decode(Data.self, forKey: .privateKey),
                          secret: c.decode(Data.self, forKey: .secret))
        }

        private enum CodingKeys: String, CodingKey { case privateKey, secret }

        var key: P256.KeyAgreement.PrivateKey {
            // The initializers refuse a key that is no key, so this holds for every Code.
            try! P256.KeyAgreement.PrivateKey(rawRepresentation: privateKey)
        }

        /// 65 bytes, uncompressed.
        var publicKey: Data { key.publicKey.x963Representation }

        /// The first 16 bytes of the hash of the request label and the public key, as hex.
        var id: String { hex(idBytes) }
        /// The public key as the service is shown it, so it can see that `id` is its hash.
        var publicKeyHex: String { hex(publicKey) }

        var idBytes: Data { Data(SHA256.hash(data: requestLabel + publicKey).prefix(16)) }

        /// Eight digits in two groups, made from the key, that both screens show, so the person can
        /// tell this Apple TV's code from another's: a key made to show this number takes about 10^8
        /// tries, where four digits took 10^4. The last group is the four digits builds before showed.
        // ponytail: still a hash of the key alone; a slow hash would make each try cost more
        var number: String {
            let h = Array(SHA256.hash(data: numberLabel + publicKey))
            let n = h[0..<4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            let digits = String(format: "%08d", n % 100_000_000)
            return "\(digits.prefix(4))\u{a0}\(digits.suffix(4))"
        }

        /// The SHA-256 of the secret, which is what the service is told.
        var proof: String { hex(Data(SHA256.hash(data: secret))) }

        /// The secret itself, which the service is shown to hand over a package.
        var secretText: String { hex(secret) }

        func link(at site: URL = RemediaPairing.site) -> String {
            let text = publicKey.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            return "\(site.absoluteString)/#\(RemediaPairing.version).\(text)"
        }
    }

    struct Unreadable: Error {}

    /// Opens what the page locked to `code`, and gives the package's JSON text. Anything that is
    /// not exactly what the page makes is refused.
    static func unlock(_ envelope: Data, with code: Code) throws -> String {
        guard envelope.count == envelopeSize else { throw Unreadable() }
        let bytes = Data(envelope) // indices from zero
        do {
            let sender = bytes.prefix(65)
            let senderKey = try P256.KeyAgreement.PublicKey(x963Representation: sender)
            let shared = try code.key.sharedSecretFromKeyAgreement(with: senderKey)
            let packageKey = shared.hkdfDerivedSymmetricKey(
                using: SHA256.self,
                salt: Data("remedia-pairing/v1".utf8),
                sharedInfo: Data("package".utf8) + sender + code.publicKey,
                outputByteCount: 32)
            let box = try AES.GCM.SealedBox(combined: bytes.dropFirst(65))
            let padded = try AES.GCM.open(box, using: packageKey, authenticating: packageLabel + code.idBytes)
            let length = Int(padded[padded.startIndex]) << 8 | Int(padded[padded.startIndex + 1])
            guard length <= maxJSON, padded.count >= 2 + length,
                  let text = String(data: padded.dropFirst(2).prefix(length), encoding: .utf8) else { throw Unreadable() }
            return text
        } catch {
            throw Unreadable()
        }
    }

    /// What a setup can name beside Jellyfin.
    enum Part: String, Codable, Equatable, Sendable { case seerr, liveTV }

    /// What the person is asked to approve.
    struct Setup: Codable, Equatable, Sendable {
        /// The URL the sign-in uses.
        let url: URL
        let username: String
        let password: String
        /// The Seerr to connect once somebody is signed in, where the page named one.
        var seerr: URL?
        /// The Live TV source to add once somebody is signed in, where the page named one.
        var liveTV: LiveTV?
        /// The parts the package names that break a part's rules, Seerr first: nothing of one is kept,
        /// shown or asked, and it is said as not added once somebody is signed in. Nil when there is none.
        var unread: [Part]?

        /// A Dispatcharr server or an Xtream Codes login, as the Apple TV's own form takes one.
        /// The user name and the password are both there, or both empty.
        struct LiveTV: Codable, Equatable, Sendable {
            let url: URL
            let username: String
            let password: String

            var serverLine: String { RemediaPairing.line(of: url) }
        }

        /// What the question shows for the server.
        var serverLine: String { RemediaPairing.line(of: url) }
        var seerrLine: String? { seerr.map(RemediaPairing.line(of:)) }
    }

    /// What the question shows for an address: the host, the port when there is one, and
    /// `http://` in front when the scheme is plain http.
    static func line(of url: URL) -> String {
        var host = url.host(percentEncoded: false) ?? ""
        if host.contains(":") { host = "[\(host)]" }
        if let port = url.port { host += ":\(port)" }
        return url.scheme?.lowercased() == "http" ? "http://" + host : host
    }

    /// A package held to its rules, or nil: a stranger can send anything to a code that is shown.
    /// Seerr and Live TV are parts the page adds only when they are typed. A part that is there is
    /// held to its rules too. One that breaks them is left out and named in `unread`: the sign-in
    /// it came with is not held up by a slip in an address nobody has to give.
    static func setup(from json: String) -> Setup? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let v = object["v"] as? NSNumber, CFGetTypeID(v) != CFBooleanGetTypeID(), v == 1,
              let jellyfin = object["jellyfin"] as? [String: Any],
              let address = jellyfin["address"] as? String,
              let username = jellyfin["username"] as? String,
              let password = jellyfin["password"] as? String,
              (1...100).contains(username.utf16.count), isPlain(username),
              password.utf16.count <= 200,
              let typed = server(address)
        else { return nil }
        var setup = Setup(url: JellyfinSession.normalizedServerURL(typed), username: username, password: password)
        guard shows(setup.url) else { return nil }
        var unread: [Part] = []
        if let part = object["seerr"] {
            if let seerr = part as? [String: Any], let address = seerr["address"] as? String,
               let url = server(address).map(bare), shows(url) {
                setup.seerr = url
            } else {
                unread.append(.seerr)
            }
        }
        if let part = object["liveTV"] {
            // A user name and a password, or neither, and a name as the Apple TV's own form reads one.
            if let liveTV = part as? [String: Any], let address = liveTV["address"] as? String,
               let username = liveTV["username"] as? String, let password = liveTV["password"] as? String,
               username.utf16.count <= 100, isPlain(username), !username.hasPrefix(" "), !username.hasSuffix(" "),
               password.utf16.count <= 200, username.isEmpty == password.isEmpty,
               let url = server(address).map(bare), shows(url) {
                setup.liveTV = Setup.LiveTV(url: url, username: username, password: password)
            } else {
                unread.append(.liveTV)
            }
        }
        setup.unread = unread.isEmpty ? nil : unread
        return setup
    }

    /// A typed address held to an address's rules and read as the sign-in form reads one: https,
    /// unless `http://` is typed in front or the server is on the home network.
    private static func server(_ address: String) -> URL? {
        guard (1...300).contains(address.utf16.count),
              !address.unicodeScalars.contains(" "), !address.unicodeScalars.contains("@"), isPlain(address),
              let typed = RemediaServerAddress.url(typed: address),
              typed.user == nil, typed.password == nil,
              let host = typed.host(percentEncoded: false), !host.isEmpty, host.allSatisfy(\.isASCII),
              !isLocal(host)
        else { return nil }
        return typed
    }

    /// Whether a host is this machine or its local link, which a setup must not aim the Apple TV at:
    /// localhost, 0/8, 127/8, 169.254/16, :: and ::1, fe80::/10, and IPv4 inside IPv6. An IPv4
    /// address is read as the system's resolver reads one, short and hex forms included.
    static func isLocal(_ host: String) -> Bool {
        var name = host.lowercased()
        while name.hasSuffix(".") { name.removeLast() }
        if name.hasPrefix("["), name.hasSuffix("]") { name = String(name.dropFirst().dropLast()) }
        if name == "localhost" || name.hasSuffix(".localhost") { return true }
        func local(_ a: UInt32) -> Bool { a >> 24 == 0 || a >> 24 == 127 || a >> 16 == 0xa9fe }
        var v4 = in_addr()
        if inet_aton(name, &v4) != 0 { return local(UInt32(bigEndian: v4.s_addr)) }
        var v6 = in6_addr()
        guard inet_pton(AF_INET6, name, &v6) == 1 else { return false }
        let b = withUnsafeBytes(of: v6) { Array($0) }
        if b[0..<15].allSatisfy({ $0 == 0 }), b[15] <= 1 { return true }
        if b[0] == 0xfe, b[1] & 0xc0 == 0x80 { return true }
        if b[0..<10].allSatisfy({ $0 == 0 }), b[10] == 0xff, b[11] == 0xff {
            return local(b[12..<16].reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
        }
        return false
    }

    /// Where a server is: what follows a ? or a # is no part of it.
    private static func bare(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.query = nil
        parts.fragment = nil
        return parts.url ?? url
    }

    /// Whether an address can be shown as it is: a name needs no percent escape, and one would show
    /// decoded in its line.
    private static func shows(_ url: URL) -> Bool {
        !(url.host(percentEncoded: true) ?? "").contains("%") && isPlain(line(of: url))
    }

    /// No control, format or line-breaking character, and no space but the plain one.
    private static func isPlain(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: false
            case .spaceSeparator: scalar.value == 0x20
            default: true
            }
        }
    }

    /// When a setup stops being good: the service's own end, but never more than a day after the
    /// first yes by this Apple TV's clock. Nil when the service says it is over already.
    static func deadline(opened: Date, answered: Date, now: Int, expires: Int) -> Date? {
        guard expires > now else { return nil }
        // As TimeIntervals: two whole numbers from the service could overflow when subtracted.
        return min(answered.addingTimeInterval(TimeInterval(expires) - TimeInterval(now)), opened.addingTimeInterval(day))
    }

    /// How long to wait before the next look: 3 seconds for 3 minutes, 15 seconds until 15
    /// minutes, then nil. After a failed look 30 seconds, and nil after five in a row.
    static func wait(elapsed: TimeInterval, failures: Int) -> TimeInterval? {
        guard failures < 5, elapsed < 900 else { return nil }
        if failures > 0 { return 30 }
        return elapsed < 180 ? 3 : 15
    }
}
