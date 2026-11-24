import XCTest
@testable import Remedia

/// Skip Recap could show and stay on a short episode. A recap marker that ends past the middle of a
/// title is not read as one, and the log names each title's markers.
@MainActor
final class RemediaMarkersTests: XCTestCase {
    private func marker(_ type: String, _ start: TimeInterval, _ end: TimeInterval) -> TitleMarker {
        TitleMarker(id: 1, type: type, startTimeOffset: Int(start * 1000), endTimeOffset: Int(end * 1000))
    }

    func test_aRecap_readsAsOne_onlyWhenItEndsInTheFirstHalf() {
        XCTAssertTrue(RemediaMarkers.readsAsRecap(marker("recap", 0, 90), duration: 1320))
        XCTAssertTrue(RemediaMarkers.readsAsRecap(marker("recap", 0, 660), duration: 1320))
        XCTAssertFalse(RemediaMarkers.readsAsRecap(marker("recap", 0, 661), duration: 1320))
        XCTAssertFalse(RemediaMarkers.readsAsRecap(marker("recap", 0, 1500), duration: 1320))
        XCTAssertTrue(RemediaMarkers.readsAsRecap(marker("recap", 0, 1500), duration: 0), "an unknown length judges nothing")
    }

    func test_theLogLine_namesEachKindAndSpan_andTheLength_andNoTitle() {
        let line = RemediaMarkers.line([marker("intro", 30, 90.4), marker("recap", 0, 700)], duration: 1320.2)
        XCTAssertEqual(line, "Markers: intro 30-90 s, recap 0-700 s (ignored, past the middle); the title is 1320 s")
        XCTAssertEqual(RemediaMarkers.line([], duration: 600), "Markers: none; the title is 600 s")
    }
}
