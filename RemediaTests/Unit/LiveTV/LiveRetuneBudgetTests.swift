// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

/// Automatic retunes are bounded, because each one opens the channel again.
@MainActor
final class LiveRetuneBudgetTests: XCTestCase {
    func test_retuneBudget_spacesRetunesAndRunsOut() {
        var budget = LiveRetuneBudget()
        XCTAssertEqual(budget.reserve(now: 100), 0, "the first retune starts at once")
        XCTAssertEqual(budget.reserve(now: 105), 15, "the next waits out the spacing")
        XCTAssertEqual(budget.reserve(now: 121), 19)
        XCTAssertNil(budget.reserve(now: 141), "three inside the window is a tune loop")
        XCTAssertEqual(budget.reserve(now: 401), 0, "the oldest retune left the window")
        XCTAssertNil(budget.reserve(now: 402), "still three inside the window")
        XCTAssertEqual(budget.reserve(now: 4_000), 0, "a drop hours later still recovers")
    }
}
