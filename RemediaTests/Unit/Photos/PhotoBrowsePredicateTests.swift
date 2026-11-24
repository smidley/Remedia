// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

@MainActor
final class PhotoBrowsePredicateTests: XCTestCase {
    func test_sidebarIcon() {
        XCTAssertEqual(ShellSidebarModel.icon(forLibraryKind: .photos), "photo.fill")
    }

    func test_jellyfin_photoLibrariesAreBrowsable() {
        XCTAssertTrue(ServerDataStore.browsableKinds.contains(.photos))
        XCTAssertTrue(ServerDataStore.browsableKinds.contains(.music))
        XCTAssertFalse(ServerDataStore.homeRowKinds.contains(.photos))
    }
}
