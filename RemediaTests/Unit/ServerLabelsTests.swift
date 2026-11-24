// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  ServerLabelsTests.swift
//  RemediaTests
//

import XCTest
@testable import Remedia

final class ServerLabelsTests: XCTestCase {
    func test_oneServer_hasNoLabels() {
        let labels = ServerLabels([(id: "jellyfin:a", name: "Home", kind: .jellyfin)])
        XCTAssertNil(labels.badge(providerID: "jellyfin:a"))
        XCTAssertEqual(labels.title("Movies", providerID: "jellyfin:a"), "Movies")
    }

    func test_severalServers_nameTheirRowsAndTitles() {
        let labels = ServerLabels([(id: "jellyfin:a", name: "Home", kind: .jellyfin), (id: "jellyfin:s", name: "Attic", kind: .jellyfin)])
        XCTAssertEqual(labels.badge(providerID: "jellyfin:s"), "Attic")
        XCTAssertEqual(labels.title("Movies", providerID: "jellyfin:a"), "Movies (Home)")
    }

    func test_twoServersWithOneName_alsoSayTheirType() {
        let labels = ServerLabels([(id: "jellyfin:a", name: "Media", kind: .jellyfin), (id: "jellyfin:e", name: "Media", kind: .jellyfin)])
        XCTAssertEqual(labels.badge(providerID: "jellyfin:e"), "Media (Jellyfin)")
        XCTAssertEqual(labels.badge(providerID: "jellyfin:a"), "Media (Jellyfin)")
    }

    func test_anIdNoLongerRegistered_namesItsKind() {
        let labels = ServerLabels([(id: "jellyfin:a", name: "Home", kind: .jellyfin), (id: "jellyfin:s", name: "Attic", kind: .jellyfin)])
        XCTAssertEqual(labels.badge(providerID: "jellyfin:gone2"), "Jellyfin")
        XCTAssertEqual(labels.badge(providerID: "nonsense"), nil)
    }

    func test_isMulti() {
        XCTAssertFalse(ServerLabels([]).isMulti)
        XCTAssertTrue(ServerLabels([(id: "a", name: "A", kind: .jellyfin), (id: "b", name: "B", kind: .jellyfin)]).isMulti)
    }
}
