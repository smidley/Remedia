// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  MediaProviderRegistryTests.swift
//  RemediaTests
//

import XCTest
@testable import Remedia

@MainActor
final class MediaProviderRegistryTests: XCTestCase {
    /// Home and the sidebar list servers in this order, whatever order they registered in.
    func test_secondaryProviders_areSortedByID() {
        let registry = MediaProviderRegistry()
        registry.register(StubMediaProvider(id: "jellyfin:b", kind: .jellyfin))
        registry.register(StubMediaProvider(id: "jellyfin:a", kind: .jellyfin))

        XCTAssertEqual(registry.secondaryProviders.map(\.id), ["jellyfin:a", "jellyfin:b"])
    }

    /// The host learns the servers on every populate (tvOS loads their library settings).
    func test_populate_rebuildsFromTheStoredAccount_andReportsToTheHost() {
        let registry = MediaProviderRegistry()
        registry.register(StubMediaProvider(id: "jellyfin:stale", kind: .jellyfin))
        var reported: [String]?
        registry.onSecondaryProvidersChanged = { reported = $0.map(\.id) }

        registry.populateFromCurrentAuth()

        XCTAssertNil(registry.provider(for: "jellyfin:stale"), "servers are rebuilt from their stored account")
        XCTAssertEqual(reported, registry.secondaryProviders.map(\.id))
    }
}
