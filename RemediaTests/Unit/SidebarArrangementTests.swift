// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

@MainActor
final class SidebarArrangementTests: XCTestCase {
    private typealias A = SidebarArrangement

    func test_appRowKeys_areNeverProviderKeys_andKeepTheirServer() {
        let playlists = A.playlists(server: "jellyfin:srv")
        XCTAssertFalse(LibrarySettingsManager.isProviderKey(playlists))
        XCTAssertFalse(LibrarySettingsManager.isProviderKey(A.liveTV(source: "m3u:http://example.com/list.m3u")))
        XCTAssertTrue(LibrarySettingsManager.isProviderKey("jellyfin:srv/lib-m"))
        XCTAssertEqual(A.server(ofKey: playlists), "jellyfin:srv")
        XCTAssertEqual(A.server(ofKey: "jellyfin:test/1"), "jellyfin:test")
        XCTAssertNil(A.server(ofKey: A.favorites))
        XCTAssertNil(A.server(ofKey: A.liveTV(source: "m3u")))
    }

    func test_seed_keepsTodaysLayout() {
        XCTAssertEqual(A.seed(libraryOrder: ["jellyfin:a/1", "jellyfin:a/2"], liveTVAbove: false),
                       [A.favorites, A.librariesAnchor, "jellyfin:a/1", "jellyfin:a/2", A.liveTV])
        XCTAssertEqual(A.seed(libraryOrder: ["jellyfin:a/1"], liveTVAbove: true),
                       [A.favorites, A.liveTV, A.librariesAnchor, "jellyfin:a/1"])
    }

    /// An order stored before Favorites existed: they go just above the libraries.
    func test_favorites_joinAnOrderStoredBeforeThem_aboveTheLibraries() {
        XCTAssertEqual(A.insert(A.favorites, into: [A.librariesAnchor, "jellyfin:a/1", A.liveTV]),
                       [A.favorites, A.librariesAnchor, "jellyfin:a/1", A.liveTV])
        XCTAssertEqual(A.insert(A.favorites, into: [A.liveTV, A.librariesAnchor, "jellyfin:a/1"]),
                       [A.liveTV, A.favorites, A.librariesAnchor, "jellyfin:a/1"])
    }

    func test_newRows_goNextToTheirKin() {
        let order = A.seed(libraryOrder: ["jellyfin:a/1", "jellyfin:test/1"], liveTVAbove: false)
        // A fresh install's first library goes at the anchor, not after Live TV.
        XCTAssertEqual(A.arrange(["jellyfin:a/1", A.liveTV], order: A.seed(libraryOrder: [], liveTVAbove: false)),
                       ["jellyfin:a/1", A.liveTV])
        // A server's playlists after its last library; a new library before them.
        let playlists = A.playlists(server: "jellyfin:a")
        let withPlaylists = A.insert(playlists, into: order)
        XCTAssertEqual(A.arrange(["jellyfin:a/1", "jellyfin:a/2", playlists, "jellyfin:test/1"], order: withPlaylists),
                       ["jellyfin:a/1", "jellyfin:a/2", playlists, "jellyfin:test/1"])
        // Split Live TV sources follow the combined row's place, in turn.
        XCTAssertEqual(A.arrange([A.favorites, "jellyfin:a/1", A.liveTV(source: "a"), A.liveTV(source: "b")], order: order),
                       [A.favorites, "jellyfin:a/1", A.liveTV(source: "a"), A.liveTV(source: "b")])
    }

    func test_move_staysAmongVisibleRows_andKeepsHiddenOnesInPlace() {
        let playlists = A.playlists(server: "jellyfin:a")
        let order = [A.favorites, A.librariesAnchor, "jellyfin:a/1", "jellyfin:a/2", playlists, A.liveTV]
        let visible = [A.favorites, "jellyfin:a/1", "jellyfin:a/2", A.liveTV]   // the Playlists row is hidden
        let moved = A.move("jellyfin:a/1", up: true, visible: visible, order: order)
        XCTAssertEqual(A.arrange(visible, order: moved), ["jellyfin:a/1", A.favorites, "jellyfin:a/2", A.liveTV])
        XCTAssertTrue(moved.contains(playlists) && moved.contains(A.librariesAnchor))
        XCTAssertEqual(A.move(A.favorites, up: true, visible: visible, order: order), order)
        XCTAssertEqual(A.move(A.liveTV, up: false, visible: visible, order: order), order)
    }

    func test_sections_groupedRunsGetTheirServer_mixedGetNone() {
        let playlists = A.playlists(server: "jellyfin:a")
        let grouped = A.sections([A.favorites, "jellyfin:a/1", playlists, "jellyfin:t/1", A.liveTV])
        XCTAssertTrue(grouped.grouped)
        XCTAssertEqual(grouped.sections.map(\.server), [nil, "jellyfin:a", "jellyfin:t", nil])
        XCTAssertEqual(grouped.sections[1].keys, ["jellyfin:a/1", playlists])

        // Any row splitting a server's run ends the headers too.
        XCTAssertFalse(A.sections(["jellyfin:a/1", A.favorites, "jellyfin:a/2"]).grouped)

        let mixed = A.sections([A.favorites, "jellyfin:a/1", "jellyfin:t/1", "jellyfin:a/2", A.liveTV])
        XCTAssertFalse(mixed.grouped)
        XCTAssertEqual(mixed.sections,
                       [A.Section(server: nil, keys: [A.favorites, "jellyfin:a/1", "jellyfin:t/1", "jellyfin:a/2", A.liveTV])])
    }
}
