// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

final class ContentRatingDisplayTests: XCTestCase {
    func test_countryPrefixIsStripped() {
        XCTAssertEqual(TitleMetadata.displayContentRating("uk/12A"), "12A")
        XCTAssertEqual(TitleMetadata.displayContentRating("au/M"), "M")
    }

    func test_unprefixedRatingIsUnchanged() {
        XCTAssertEqual(TitleMetadata.displayContentRating("PG-13"), "PG-13")
        XCTAssertNil(TitleMetadata.displayContentRating(nil))
    }

    func test_emptyRemainderKeepsRaw() {
        XCTAssertEqual(TitleMetadata.displayContentRating("uk/"), "uk/")
    }

    func testGermanAgesReadAsTheTVAppShowsThem() {
        XCTAssertEqual(TitleMetadata.displayContentRating("de/16"), "ab 16 Jahren")
        XCTAssertEqual(TitleMetadata.displayContentRating("de/FSK"), "FSK")
    }
}
