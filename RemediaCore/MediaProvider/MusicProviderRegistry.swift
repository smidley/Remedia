// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  MusicProviderRegistry.swift
//  Remedia
//
//  Sibling to MediaProviderRegistry, holding MusicProvider instances keyed
//  by provider ID. The ids are the same, so a backend registered in both
//  registries is cross-referenced via MediaItemRef.providerID.
//

import Foundation

@Observable @MainActor
final class MusicProviderRegistry {
    static let shared = MusicProviderRegistry()

    private(set) var providers: [String: any MusicProvider] = [:]

    /// Counts rebuilds from auth (sign-in, sign-out, server or profile switch),
    /// so a per-account cache knows when to refetch.
    private(set) var generation = 0

    func provider(for id: String) -> (any MusicProvider)? {
        providers[id]
    }

    /// The provider that owns an item.
    func provider(for ref: MediaItemRef) -> (any MusicProvider)? {
        providers[ref.providerID]
    }

    /// The first signed-in server.
    var primaryProvider: (any MusicProvider)? { signedInProviders.first }

    /// Each signed-in server once, in `MediaProviderKind` order (a kind's servers sorted by id).
    var signedInProviders: [any MusicProvider] {
        MediaProviderKind.allCases.flatMap { kind in
            providers.values.filter { $0.kind == kind }.sorted { $0.id < $1.id }
        }
    }

    func register(_ provider: any MusicProvider) {
        providers[provider.id] = provider
    }

    func unregister(providerID: String) {
        providers.removeValue(forKey: providerID)
    }

    /// Brings the registry in line with what is signed in: each kind's server from its stored
    /// account (`OtherServerKind`). Called at app launch and after a sign-in or sign-out.
    func populateFromCurrentAuth() {
        OtherServerKind.all.forEach(populateOtherServer)
    }

    /// Rebuilt from the stored account each time, as `MediaProviderRegistry` does.
    private func populateOtherServer(_ other: OtherServerKind) {
        let stored = other.storedMusicProvider()
        let previous = providers.values.first { $0.kind == other.kind }
        let same = switch (previous, stored) {
        case (nil, nil): true
        case let (previous?, stored?): previous.id == stored.id && other.isSameMusicAccount(previous, stored)
        default: false
        }
        if !same { generation += 1 }
        providers = providers.filter { $0.value.kind != other.kind }
        if let stored { register(stored) }
    }
}
