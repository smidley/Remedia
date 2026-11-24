// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import Foundation

/// What iCloud carries for a Jellyfin sign-in: the stored account and its access token.
@MainActor
struct MediaServerSyncBody<Account: Codable>: Codable {
    var account: Account
    var token: String
}

/// The Jellyfin vault kind, beside the Live TV one.
extension SyncedAccountKind {
    static var jellyfin: SyncedAccountKind {
        SyncedAccountKind(
            kind: "jellyfin", updatesInPlace: false,
            export: {
                // Remedia: iCloud carries the first saved user's sign-in, whoever is watching.
                guard let (account, token) = RemediaProfiles.syncedSignIn() else { return [] }
                return [AccountExport(id: account.providerID, kind: "jellyfin", identity: nil,
                                      body: SyncBodies.encode(MediaServerSyncBody(account: account, token: token)))]
            },
            adopt: { entry in
                guard let body = SyncBodies.decode(MediaServerSyncBody<JellyfinSession.Account>.self, entry.body) else { return .refused }
                return await JellyfinSession.adopt(account: body.account, token: body.token)
            },
            remove: { entry in
                guard JellyfinSession.account?.providerID == entry.id else { return }
                await JellyfinSession.signOut(scope: .syncedRemoval)
            })
    }
}
