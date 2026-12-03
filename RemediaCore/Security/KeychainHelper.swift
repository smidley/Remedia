// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  KeychainHelper.swift
//  Remedia
//
//  Secure storage for sensitive credentials in the Keychain.
//

import Foundation
import Security

nonisolated enum KeychainHelper {

    /// Where the app keeps its items. Builds before the rename kept them under
    /// `OldNames.keychainService`; the first use in each launch moves them here (`move`).
    static let service = "com.smidley.remedia"

    /// The move, once each launch, at the helper's first use and before any read. It says in the
    /// log how many items it moved, in counts only, and nothing when there was none to move.
    private static let moved: Void = {
        // Remedia: items earlier builds kept so a backup could carry them stay on this device from now on
        keepOnThisDevice(in: OldNames.keychainService)
        keepOnThisDevice(in: service)
        let result = move(from: OldNames.keychainService, to: service)
        guard result.moved + result.failed > 0 else { return }
        DiagLog.notice(.auth, "Keychain: \(result.moved) items moved to the new name, \(result.failed) left under the old one")
    }()

    // MARK: - Public API

    /// Retrieve a string value from the Keychain. An item that did not move is read under the old
    /// name, so nothing is lost when a move fails: a profile's PIN, above all.
    static func get(_ key: String) -> String? {
        _ = moved
        return read(key, in: service) ?? read(key, in: OldNames.keychainService)
    }

    /// Store a string value in the Keychain
    @discardableResult
    static func set(_ value: String, forKey key: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }

        // Delete any existing item first, under both names.
        delete(key)
        return add(data, account: key, in: service)
    }

    /// Store a value under both names, for an item builds before the rename must still find
    /// (`OldNames.keptUnderBothNames`). Says whether the new name holds it.
    @discardableResult
    static func setUnderBothNames(_ value: String, forKey key: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        delete(key)
        add(data, account: key, in: OldNames.keychainService)
        return add(data, account: key, in: service)
    }

    /// Delete a value from the Keychain, under both names, so a sign-out is never undone by an
    /// item the move left behind.
    @discardableResult
    static func delete(_ key: String) -> Bool {
        _ = moved
        let new = remove(key, from: service)
        let old = remove(key, from: OldNames.keychainService)
        return new && old
    }

    /// Moves every item kept under `old` to `new`, one at a time. An item `new` holds already is
    /// replaced by the old one: an older build can only have written it after the last move.
    /// An item that does not move stays under `old`, where `get` still reads it, and is tried
    /// again at the next launch. An item named in `OldNames.keptUnderBothNames` is copied once
    /// and stays under `old`, for builds before the rename.
    @discardableResult
    static func move(from old: String, to new: String) -> (moved: Int, failed: Int) {
        // Accounts first, then each item's data: the Mac's file keychain returns no data for a
        // query that matches more than one item.
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: old,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let items = result as? [[String: Any]] else { return (0, 0) }
        var moved = 0
        var failed = 0
        for account in items.compactMap({ $0[kSecAttrAccount as String] as? String }) {
            if OldNames.keptUnderBothNames.contains(account) {
                guard data(account, in: new) == nil else { continue }
                if let data = data(account, in: old), add(data, account: account, in: new) { moved += 1 } else { failed += 1 }
                continue
            }
            guard let data = data(account, in: old) else { failed += 1; continue }
            remove(account, from: new)
            if add(data, account: account, in: new), remove(account, from: old) {
                moved += 1
            } else {
                failed += 1
            }
        }
        return (moved, failed)
    }

    /// Rewrites every item `service` holds that a backup or a transfer could carry to another
    /// device, so it stays on this one. Where it already is, nothing changes.
    static func keepOnThisDevice(in service: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        SecItemUpdate(query as CFDictionary, [kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as CFDictionary)
    }

    // MARK: - One service

    static func read(_ account: String, in service: String) -> String? {
        data(account, in: service).flatMap { String(data: $0, encoding: .utf8) }
    }

    private static func data(_ account: String, in service: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    @discardableResult
    static func add(_ data: Data, account: String, in service: String,
                    // Remedia: an item leaves this device in no backup and no transfer unless asked
                    thisDeviceOnly: Bool = true) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            // Remedia: on this device only when asked
            kSecAttrAccessible as String: thisDeviceOnly ? kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly : kSecAttrAccessibleAfterFirstUnlock
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func remove(_ account: String, from service: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
