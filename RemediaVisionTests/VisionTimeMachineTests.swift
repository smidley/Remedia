// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

@MainActor
final class VisionTimeMachineTests: XCTestCase {
    func test_timeMachine_opensNearestTheNineties() async {
        let model = VisionTimeMachineModel(years: { [1962, 1975, 1984, 2011, 2019] }, titles: { _ in [] })
        await model.start()
        XCTAssertEqual(model.decades, [1960, 1970, 1980, 2010])
        XCTAssertEqual(model.decade, 1980)
    }

    func test_timeMachine_aStaleSignIn_changesNothing() async {
        let model = VisionTimeMachineModel(years: { [1990] }, titles: { _ in [] }, isCurrentUser: { false })
        await model.start()
        XCTAssertTrue(model.decades.isEmpty)
    }

    func test_caseFormat_followsTheYear() {
        XCTAssertEqual(VisionTimeMachineModel.format(forYear: 1976), .film)
        XCTAssertEqual(VisionTimeMachineModel.format(forYear: 1996), .vhs)
        XCTAssertEqual(VisionTimeMachineModel.format(forYear: 2005), .dvd)
        XCTAssertEqual(VisionTimeMachineModel.format(forYear: 2006), .bluRay)
    }

    func test_aTypedYear_opensItsDecade() async {
        let model = VisionTimeMachineModel(years: { [1962, 1975, 1984, 2011] }, titles: { _ in [] })
        await model.start()
        await model.select(year: 1975)
        XCTAssertEqual(model.decade, 1970)
        XCTAssertEqual(model.exactYear, 1975)
        await model.select(year: 1999)
        XCTAssertEqual(model.exactYear, 1975, "a year with no film is ignored")
        await model.step(by: 1)
        XCTAssertEqual(model.exactYear, 1984)
        XCTAssertEqual(model.decade, 1980)
    }
}
