// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  GuideCategoryTabsTests.swift
//  RemediaTests
//
//  The Guide's category tabs: Favorites, sources in order, then groups.
//

import XCTest
@testable import Remedia

final class GuideCategoryTabsTests: XCTestCase {
    func test_tabTitles() {
        XCTAssertEqual(
            GuideLayoutView.tabTitles(groups: ["HD", "News", "", "HD"], sourceNames: ["Locals", "News", "Locals"],
                                      hasFavorites: true),
            ["Favorites", "Locals", "News", "HD"])
        XCTAssertEqual(GuideLayoutView.tabTitles(groups: ["HD"], sourceNames: [], hasFavorites: false), ["HD"])
        // Groups keep the order given (the source's), not the alphabet.
        XCTAssertEqual(
            GuideLayoutView.tabTitles(groups: ["Sports", "Movies", "Kids", "Sports"], sourceNames: ["Zed"], hasFavorites: true),
            ["Favorites", "Zed", "Sports", "Movies", "Kids"])
        // An M3U group called Favorites keeps its pinned tab.
        XCTAssertEqual(GuideLayoutView.tabTitles(groups: ["Favorites", "A"], sourceNames: [], hasFavorites: false),
                       ["Favorites", "A"])
    }
}
