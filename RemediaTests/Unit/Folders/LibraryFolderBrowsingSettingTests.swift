// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

/// The View choice sticks per library, Titles by default.
@MainActor
final class LibraryFolderBrowsingSettingTests: XCTestCase {
    private let settings = LibrarySettingsManager.shared
    private let key = "libraryViewMode"
    private var saved: Any?

    override func setUp() async throws {
        try await super.setUp()
        saved = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.removeObject(forKey: key)
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(saved, forKey: key)
        try await super.tearDown()
    }

    func test_viewMode_roundTripsPerLibrary() {
        XCTAssertEqual(settings.viewMode("1"), .titles, "titles by default")
        for mode in [LibraryViewMode.collections, .folders, .titles] {
            settings.setViewMode(mode, for: "1")
            XCTAssertEqual(settings.viewMode("1"), mode)
        }
        settings.setViewMode(.folders, for: "1")
        XCTAssertEqual(settings.viewMode("2"), .titles, "per library")
        XCTAssertEqual(settings.viewMode("1"), .folders, "persists")
    }
}
