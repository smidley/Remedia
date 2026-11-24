// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

/// Both apps configure the other servers' Live TV with one call.
@MainActor
final class OtherServerLiveTVTests: XCTestCase {
    private var savedClosers: [String: @MainActor (URL) -> Void] = [:]

    override func setUp() {
        super.setUp()
        savedClosers = LiveSessionCloser.closers
        LiveSessionCloser.closers = [:]
    }

    override func tearDown() {
        LiveSessionCloser.closers = savedClosers
        super.tearDown()
    }

    private let jelly = StubMediaProvider(id: "jellyfin:a", kind: .jellyfin)
    private let otherJelly = StubMediaProvider(id: "jellyfin:x", kind: .jellyfin)

    private func run(_ providers: [any MediaProvider], accounts: [MediaProviderKind: String]) -> [String: String] {
        var seen: [String: String] = [:]
        OtherServerKind.configureLiveTV(secondary: providers, accounts: accounts) { kind, provider in
            seen[kind.kind.rawValue] = provider?.id ?? "none"
        }
        return seen
    }

    func test_installsAClosersForEachKind() {
        _ = run([], accounts: [:])
        XCTAssertEqual(Set(LiveSessionCloser.closers.keys), ["jellyfin"])
    }

    func test_eachKindGetsItsSignedInServer() {
        let seen = run([otherJelly, jelly], accounts: [.jellyfin: "jellyfin:a"])
        XCTAssertEqual(seen, ["jellyfin": "jellyfin:a"])
    }

    func test_aKindWithNoServerIsToldNone() {
        let seen = run([], accounts: [:])
        XCTAssertEqual(seen, ["jellyfin": "none"])
    }

    func test_aRegistryEntryLeftFromASignOutIsNotShown() {
        let seen = run([jelly], accounts: [:])
        XCTAssertEqual(seen, ["jellyfin": "none"])
    }

    func test_shown_keepsOnlyTheSignedInAccounts() {
        let shown = OtherServerKind.shown([otherJelly, jelly], accountIDs: [.jellyfin: "jellyfin:a"])
        XCTAssertEqual(shown.map(\.id), ["jellyfin:a"])
    }
}
