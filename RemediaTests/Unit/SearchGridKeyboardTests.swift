// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia

/// Down on the Search keys. tvOS reports a keyboard as one focus item, so a move between the grid
/// keyboard's rows looks to the tab like a Down the engine declined. The frames are the ones
/// tvOS 27.2 gives each layout in the simulator.
@MainActor
final class SearchGridKeyboardTests: XCTestCase {
    func test_downOnTheLinearKeys_isHandedToTheResultsUnderThem() {
        let keys = CGRect(x: 80, y: 164.5, width: 1760, height: 66)
        let results = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        XCTAssertTrue(SearchContainerViewController.handsDownToResults(keys: keys, results: results))
    }

    func test_downOnTheGridKeys_isLeftToTheKeys() {
        let keys = CGRect(x: 80, y: 164.5, width: 432, height: 750)
        let results = CGRect(x: 590, y: 195.5, width: 1330, height: 884.5)
        XCTAssertFalse(SearchContainerViewController.handsDownToResults(keys: keys, results: results))
    }
}
