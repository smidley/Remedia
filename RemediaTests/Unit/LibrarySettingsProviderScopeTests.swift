// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

/// A server's library settings belong to its own signed-in user.
@MainActor
final class LibrarySettingsProviderScopeTests: XCTestCase {
    private let settings = LibrarySettingsManager.shared
    private let provider = "jellyfin:scope-test"
    private var savedHidden: Set<String> = []
    private var savedOrder: [String] = []

    private var movies: String { "\(provider)/movies" }
    private func scope(_ account: String?) -> LibrarySettingsManager.ProviderScope {
        .init(providerID: provider, accountID: account)
    }

    override func setUp() async throws {
        try await super.setUp()
        savedHidden = settings.hiddenLibraryKeys
        savedOrder = settings.libraryOrder
    }

    override func tearDown() async throws {
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.contains(provider) {
            defaults.removeObject(forKey: key)
        }
        settings.setProviderScopes([])
        settings.hiddenLibraryKeys = savedHidden
        settings.libraryOrder = savedOrder
        try await super.tearDown()
    }

    func test_providerSettings_unloadWhenSignedOut_andComeBackWithTheSignIn() {
        settings.setProviderScopes([scope("u1")])
        settings.hideLibrary(movies)

        settings.setProviderScopes([])
        XCTAssertTrue(settings.isLibraryVisible(movies), "signed out, the server's settings unload")
        settings.setProviderScopes([scope("u1")])
        XCTAssertFalse(settings.isLibraryVisible(movies), "signing back in brings them back")
    }

    func test_eachProviderUser_hasTheirOwnSettings() {
        settings.setProviderScopes([scope("u1")])
        settings.hideLibrary(movies)
        settings.libraryOrder = [movies, "\(provider)/shows"]

        settings.setProviderScopes([scope("u2")])
        XCTAssertTrue(settings.isLibraryVisible(movies))
        XCTAssertFalse(settings.libraryOrder.contains(movies))

        settings.setProviderScopes([scope("u1")])
        XCTAssertFalse(settings.isLibraryVisible(movies))
        XCTAssertEqual(settings.libraryOrder.filter { $0.hasPrefix(provider) }, [movies, "\(provider)/shows"])
    }

    /// The device's own list holds the sidebar's rows, never a server's libraries.
    func test_theDevicesList_neverStoresProviderKeys() {
        settings.setProviderScopes([scope("u1")])
        settings.hideLibrary(movies)
        XCTAssertFalse((UserDefaults.standard.array(forKey: "hiddenLibraryKeys") as? [String] ?? []).contains(movies))
        XCTAssertEqual(UserDefaults.standard.array(forKey: "hiddenLibraryKeys_provider_\(provider)_u1") as? [String], [movies])
    }
}
