// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  LibraryCollectionsRowTests.swift
//  RemediaTests
//
//  Where a library page puts its Collections row among its other rows: after
//  its last Continue Watching or recent row, else first.
//

import XCTest
@testable import Remedia

final class LibraryCollectionsRowTests: XCTestCase {
    private typealias Row = (isContinueWatching: Bool, isRecent: Bool)
    private let cw: Row = (isContinueWatching: true, isRecent: false)
    private let recent: Row = (isContinueWatching: false, isRecent: true)
    private let other: Row = (isContinueWatching: false, isRecent: false)

    private func index(_ rows: [Row]) -> Int {
        HomeViewController.collectionsRowInsertionIndex(rows: rows)
    }

    /// Measured Movies order: the row follows Recently Added.
    func test_measuredOrder_followsLastRecentRow() {
        XCTAssertEqual(index([cw, recent, recent, other]), 3)
    }

    func test_onlyDiscoveryRows_goesFirst() {
        XCTAssertEqual(index([other]), 0)
    }

    func test_essentialRowsOnly_goesLast() {
        XCTAssertEqual(index([cw, recent]), 2)
    }

    func test_noHubRows_goesFirst() {
        XCTAssertEqual(index([]), 0)
    }

    /// Recent Rows off: the gate drops the recent rows before this runs.
    func test_recentRowsOff_followsContinueWatching() {
        XCTAssertEqual(index([cw, other]), 1)
    }

    /// A genre hub moved above Continue Watching must not drag the row up.
    func test_discoveryRowAboveContinueWatching_stillFollowsRecentRow() {
        XCTAssertEqual(index([other, cw, recent]), 3)
    }

    /// A promoted custom.collection hub ahead of Continue Watching.
    func test_promotedCollectionHubFirst_stillFollowsRecentRow() {
        XCTAssertEqual(index([other, cw, recent, other]), 3)
    }

    /// A recent row is known by its identifier, whatever language its title is in.
    func test_recentRows_matchWhenPlexTranslatesTheTitle() {
        func isRecent(_ id: String, _ title: String) -> Bool {
            HomeViewController.isRecentRow(CachedHomeHub(id: id, title: title, isContinueWatching: false, hubIdentifier: id, items: []))
        }
        XCTAssertTrue(isRecent("tv.recentlyaired.2", "Kürzlich veröffentlichte Folgen"))
        XCTAssertTrue(isRecent("tv.recentlyadded.2", "Zuletzt in TV Shows hinzugefügt"))
        XCTAssertTrue(isRecent("movie.recentlyreleased.1", "Zuletzt veröffentlichte Filme"))
        XCTAssertFalse(isRecent("tv.recentlyviewed.2", "Kürzlich gesehene Folgen"))
        XCTAssertFalse(isRecent("movie.topunwatched.1", "Top-Auswahl ungesehener Filme"))
    }
}
