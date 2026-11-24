// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

// RemediaTests/Unit/MusicProviderRegistryTests.swift
import XCTest
@testable import Remedia

@MainActor
final class MusicProviderRegistryTests: XCTestCase {

    func test_register_and_lookup() {
        let registry = MusicProviderRegistry()
        let provider = StubMusicProvider(id: "jellyfin:abc")
        registry.register(provider)
        XCTAssertNotNil(registry.provider(for: "jellyfin:abc"))
        XCTAssertEqual(registry.provider(for: "jellyfin:abc")?.id, "jellyfin:abc")
    }

    func test_register_dedupes_by_id() {
        let registry = MusicProviderRegistry()
        registry.register(StubMusicProvider(id: "jellyfin:abc"))
        registry.register(StubMusicProvider(id: "jellyfin:abc"))
        XCTAssertEqual(registry.providers.count, 1)
    }

    func test_unregister_removes() {
        let registry = MusicProviderRegistry()
        registry.register(StubMusicProvider(id: "jellyfin:abc"))
        registry.unregister(providerID: "jellyfin:abc")
        XCTAssertNil(registry.provider(for: "jellyfin:abc"))
    }


    func test_primaryProvider_isTheFirstSignedInServer_byID() {
        let registry = MusicProviderRegistry()
        for id in ["jellyfin:b", "jellyfin:a"] { registry.register(StubMusicProvider(id: id)) }
        XCTAssertEqual(registry.signedInProviders.map(\.id), ["jellyfin:a", "jellyfin:b"], "the order does not follow registration")
        XCTAssertEqual(registry.primaryProvider?.id, "jellyfin:a")
        XCTAssertNotNil(registry.provider(for: MediaItemRef(providerID: "jellyfin:b", itemID: "1")))
        registry.unregister(providerID: "jellyfin:a")
        XCTAssertEqual(registry.primaryProvider?.id, "jellyfin:b")
        registry.unregister(providerID: "jellyfin:b")
        XCTAssertNil(registry.primaryProvider)
    }

    func test_missing_id_returns_nil() {
        let registry = MusicProviderRegistry()
        XCTAssertNil(registry.provider(for: "nope"))
    }
}
