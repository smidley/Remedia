// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  AccountName.swift
//  Remedia
//
//  The name the signed-in person goes by: the tvOS sidebar's profile row and
//  the iOS account button.
//

import Foundation

enum AccountName {
    /// The first non-empty of each server kind's signed-in user, in `OtherServerKind.all`
    /// order. Nil when none is signed in; each app picks its fallback.
    static func resolve(_ serverUsers: [String?]) -> String? {
        serverUsers.lazy.compactMap { $0 }.first { !$0.isEmpty }
    }

    /// The signed-in user of each server kind (Jellyfin), nil where signed out.
    @MainActor static var serverUsers: [String?] {
        OtherServerKind.all.map { $0.userName() }
    }

    /// `resolve(serverUsers)`.
    @MainActor static var current: String? { resolve(serverUsers) }
}
