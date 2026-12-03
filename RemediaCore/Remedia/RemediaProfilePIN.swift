// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfilePIN.swift
//  Remedia
//
//  The 4-digit PIN a profile can be given on this Apple TV.
//  It keeps a child with the remote out of a parent's profile. It is no defence against someone
//  with the device: the tokens are in the same Keychain. The pad is `RemediaPINPadViewController`.
//

import Foundation

@MainActor
enum RemediaProfilePIN {
    /// Five wrong PINs in a row make the pad wait, and each further wrong one again.
    static let tries = 5
    static let pause: TimeInterval = 30

    // ponytail: the count lives while the app runs, so quitting the app starts it again
    // (five tries a start). Keep it on disk if that ever matters.
    private static var wrong: [String: Int] = [:]
    private static var waitsUntil: [String: Date] = [:]

    private static func key(_ userID: String) -> String { "remedia.profile.pin.\(userID)" }

    static func has(_ userID: String) -> Bool { KeychainHelper.get(key(userID)) != nil }

    /// Sets a user's PIN, or with nil takes it off. Anything but four digits is refused. The
    /// user the app opens as cannot have one, so giving it one leaves the app asking.
    static func set(_ pin: String?, for userID: String) {
        if let pin {
            guard pin.count == 4, pin.allSatisfy({ ("0"..."9").contains($0) }) else { return }
            KeychainHelper.set(pin, forKey: key(userID))
            if UserDefaults.standard.string(forKey: RemediaProfiles.startKey) == userID {
                UserDefaults.standard.removeObject(forKey: RemediaProfiles.startKey)
            }
        } else {
            KeychainHelper.delete(key(userID))
        }
        wrong[userID] = nil
        waitsUntil[userID] = nil
    }

    /// Whether `pin` is that user's. A wrong one is counted; nothing is taken while the pad waits.
    static func check(_ pin: String, for userID: String, now: Date = Date()) -> Bool {
        guard wait(for: userID, now: now) == nil, let saved = KeychainHelper.get(key(userID)) else { return false }
        if pin == saved {
            wrong[userID] = nil
            waitsUntil[userID] = nil
            return true
        }
        missed(for: userID, now: now)
        return false
    }

    /// Counts a wrong try toward the wait: a wrong PIN, or a password Forgot PIN gave that the
    /// server did not take.
    static func missed(for userID: String, now: Date = Date()) {
        wrong[userID, default: 0] += 1
        if wrong[userID, default: 0] >= tries { waitsUntil[userID] = now.addingTimeInterval(pause) }
    }

    /// How long that user's pad still waits. Nil: it takes a PIN.
    static func wait(for userID: String, now: Date = Date()) -> TimeInterval? {
        guard let until = waitsUntil[userID], until > now else { return nil }
        return until.timeIntervalSince(now)
    }
}
