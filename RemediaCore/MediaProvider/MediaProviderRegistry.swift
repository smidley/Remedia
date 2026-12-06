// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

// The active MediaProvider instances (one server per kind), keyed by id.

import Foundation

@Observable @MainActor
final class MediaProviderRegistry {
    static let shared = MediaProviderRegistry()

    private(set) var providers: [String: any MediaProvider] = [:]

    /// Told the signed-in servers after each populate. tvOS loads their library settings here.
    @ObservationIgnored var onSecondaryProvidersChanged: (([any MediaProvider]) -> Void)?

    func provider(for id: String) -> (any MediaProvider)? {
        providers[id] ?? RemediaNetworkPage.provider?(id) ?? RemediaLibraryCollections.provider(id)   // Remedia: a library that stands for a network, or for a library's collections
    }

    func enabledProviders() -> [any MediaProvider] {
        Array(providers.values)
    }

    /// The kind of the server a provider id names: the registered provider's,
    /// else what the id says (a server signed out under tiles still on screen).
    func kind(of providerID: String) -> MediaProviderKind? {
        providers[providerID]?.kind ?? MediaProviderKind(providerID: providerID)
    }

    /// Every signed-in server Home and the sidebar show: each kind in
    /// `MediaProviderKind` order, a kind's servers sorted by id.
    var secondaryProviders: [any MediaProvider] {
        MediaProviderKind.allCases.flatMap { kind in
            providers.values.filter { $0.kind == kind }.sorted { $0.id < $1.id }
        }
    }

    func register(_ provider: any MediaProvider) {
        providers[provider.id] = provider
    }

    func unregister(providerID: String) {
        providers.removeValue(forKey: providerID)
    }

    /// Brings the registry in line with what is signed in: each kind's server
    /// from its stored account (`OtherServerKind`). Called at launch and after
    /// a sign-in or sign-out; the servers are rebuilt from their stored accounts each time.
    func populateFromCurrentAuth() {
        // A server's library settings belong to its own user, so they load with the sign-in.
        defer { onSecondaryProvidersChanged?(secondaryProviders) }
        providers = [:]
        for other in OtherServerKind.all {
            if let stored = other.storedProvider() { register(stored) }
        }
    }
}

extension MediaProviderRegistry {
    /// Whether `now` is the sign-in an answer was `asked` of. Two users of one server have one
    /// provider id, so the provider itself is compared: an answer for the user before is not shown
    /// to whoever is watching now. A provider that is a value has no self to compare, and counts as
    /// the same.
    nonisolated static func isSameSignIn(_ asked: any MediaProvider, _ now: (any MediaProvider)?) -> Bool {
        guard type(of: asked) is AnyClass else { return true }
        return (asked as AnyObject) === now.map { $0 as AnyObject }
    }
}
