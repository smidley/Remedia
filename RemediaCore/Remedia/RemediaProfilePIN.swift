// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfilePIN.swift
//  Remedia
//
//  The 4-digit PIN a profile can be given on this Apple TV.
//  It keeps a child with the remote out of a parent's profile. It is no defence against someone
//  with the device: the tokens are in the same Keychain. The pad is `RemediaPINPadViewController`.
//

import CryptoKit
import Foundation

@MainActor
enum RemediaProfilePIN {
    /// Five wrong PINs in a row make the pad wait, and each further wrong one again.
    static let tries = 5
    static let pause: TimeInterval = 30

    private static func key(_ userID: String) -> String { "remedia.profile.pin.\(userID)" }
    /// The wrong tries in a row and when the wait ends, "count|seconds since 1970", kept in the
    /// Keychain beside the PIN so a new start of the app gives no new tries.
    private static func triesKey(_ userID: String) -> String { key(userID) + ".tries" }

    /// A PIN as it is kept: "v1:" a random salt, ":" and the SHA-256 of salt and PIN, in hex.
    /// ponytail: four digits are 10,000 tries for whoever reads the Keychain; the hash keeps the
    /// PIN off a dump, it is no defence against that (the file's header says why that is enough).
    private static func hashed(_ pin: String, salt: [UInt8]? = nil) -> String {
        let salt = salt ?? (0..<16).map { _ in UInt8.random(in: .min ... .max) }
        return "v1:" + hex(salt) + ":" + hex(Array(SHA256.hash(data: Data(salt + Array(pin.utf8)))))
    }

    private static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    /// Whether `pin` is the one `saved` holds. A PIN an earlier build kept as typed is compared as
    /// it is, and written again hashed.
    private static func matches(_ pin: String, saved: String, for userID: String) -> Bool {
        let parts = saved.split(separator: ":")
        guard parts.count == 3, parts[0] == "v1" else {
            KeychainHelper.set(hashed(saved), forKey: key(userID))
            return pin == saved
        }
        let saltHex = Array(parts[1])
        let salt = stride(from: 0, to: saltHex.count - 1, by: 2).compactMap { UInt8(String(saltHex[$0...$0 + 1]), radix: 16) }
        return hashed(pin, salt: salt) == saved
    }

    private static func wrongTries(_ userID: String) -> (count: Int, until: Date?) {
        let parts = (KeychainHelper.get(triesKey(userID)) ?? "").split(separator: "|")
        let count = parts.first.flatMap { Int($0) } ?? 0
        let until = parts.count > 1 ? Double(parts[1]).map { Date(timeIntervalSince1970: $0) } : nil
        return (count, until)
    }

    static func has(_ userID: String) -> Bool { KeychainHelper.get(key(userID)) != nil }

    /// Sets a user's PIN, or with nil takes it off. Anything but four digits is refused. The
    /// user the app opens as cannot have one, so giving it one leaves the app asking.
    static func set(_ pin: String?, for userID: String) {
        if let pin {
            guard pin.count == 4, pin.allSatisfy({ ("0"..."9").contains($0) }) else { return }
            KeychainHelper.set(hashed(pin), forKey: key(userID))
            if UserDefaults.standard.string(forKey: RemediaProfiles.startKey) == userID {
                UserDefaults.standard.removeObject(forKey: RemediaProfiles.startKey)
            }
        } else {
            KeychainHelper.delete(key(userID))
        }
        KeychainHelper.delete(triesKey(userID))
    }

    /// Whether `pin` is that user's. A wrong one is counted; nothing is taken while the pad waits.
    static func check(_ pin: String, for userID: String, now: Date = Date()) -> Bool {
        guard wait(for: userID, now: now) == nil, let saved = KeychainHelper.get(key(userID)) else { return false }
        if matches(pin, saved: saved, for: userID) {
            KeychainHelper.delete(triesKey(userID))
            return true
        }
        missed(for: userID, now: now)
        return false
    }

    /// Counts a wrong try toward the wait: a wrong PIN, or a password Forgot PIN gave that the
    /// server did not take.
    static func missed(for userID: String, now: Date = Date()) {
        let count = wrongTries(userID).count + 1
        let until = count >= tries ? "|\(now.addingTimeInterval(pause).timeIntervalSince1970)" : ""
        KeychainHelper.set("\(count)\(until)", forKey: triesKey(userID))
    }

    /// How long that user's pad still waits. Nil: it takes a PIN.
    static func wait(for userID: String, now: Date = Date()) -> TimeInterval? {
        guard let until = wrongTries(userID).until, until > now else { return nil }
        return until.timeIntervalSince(now)
    }
}
