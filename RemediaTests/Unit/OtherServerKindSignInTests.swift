// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

/// The per-kind sign-in entries iOS builds its server pages from.
@MainActor
final class OtherServerKindSignInTests: XCTestCase {
    func test_quickConnect_isOffered() {
        XCTAssertNotNil(OtherServerKind.jellyfin.quickConnect)
    }

    func test_failureMessages_comeFromTheSession() {
        let error = MediaProviderError.unauthorized
        XCTAssertEqual(OtherServerKind.jellyfin.failureMessage(error), JellyfinSession.failureMessage(for: error))
        XCTAssertEqual(OtherServerKind.jellyfin.quickConnectFailureMessage(error),
                       JellyfinSession.quickConnectFailureMessage(for: error))
    }
}
