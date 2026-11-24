// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

final class TitleMetadataHeroBrandingTests: XCTestCase {
    func testSeasonUsesParentShowTitleForBranding() {
        let season = TitleMetadata(
            type: "season",
            title: "Season 1",
            parentTitle: "Landman",
            index: 1
        )

        XCTAssertEqual(season.seriesTitleForDisplay, "Landman")
        XCTAssertEqual(season.seasonDisplayTitle, "Season 1")
    }
}
