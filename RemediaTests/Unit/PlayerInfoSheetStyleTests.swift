// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  PlayerInfoSheetStyleTests.swift
//  RemediaTests
//
//  Pure formatter tests for the shared info-sheet style used by the Details
//  pane (media facts and live stats).
//

import XCTest
@testable import Remedia

final class PlayerInfoSheetStyleTests: XCTestCase {

    // New formatters for the Advanced tab.
    func testMbpsOneDecimal() {
        XCTAssertEqual(PlayerInfoSheetStyle.mbps(12.34), "12.3 Mbps")
    }

    func testFpsRoundsToWhole() {
        XCTAssertEqual(PlayerInfoSheetStyle.fps(59.9), "60 fps")
    }

    func testMillisecondsNegativeKeepsSign() {
        XCTAssertEqual(PlayerInfoSheetStyle.milliseconds(-8.2), "-8 ms")
    }

    func testMillisecondsPositiveShowsPlusSign() {
        XCTAssertEqual(PlayerInfoSheetStyle.milliseconds(3.6), "+4 ms")
    }

    // Formatters: guard the output.
    func testBitrateFormatsMbps() {
        XCTAssertEqual(PlayerInfoSheetStyle.bitrate(1_500_000), "1.5 Mbps")
    }

    func testBitrateFormatsKbps() {
        XCTAssertEqual(PlayerInfoSheetStyle.bitrate(128_000), "128 kbps")
    }

    // `bitrate(_:)` takes BITS per second, but `Media.bitrate` and `Stream.bitrate`
    // hold kbps, so `PlayerDetailsPaneView` multiplies by 1000 at the call site.
    // Without it a 25 Mbps remux printed "25 kbps" and a 640 kbps track
    // printed "640 bps".
    func testPlexVideoKbpsRendersAsMbps() {
        let serverKbps = 25_000
        XCTAssertEqual(PlayerInfoSheetStyle.bitrate(serverKbps * 1000), "25.0 Mbps")
    }

    func testPlexAudioKbpsRendersAsKbps() {
        let serverKbps = 640
        XCTAssertEqual(PlayerInfoSheetStyle.bitrate(serverKbps * 1000), "640 kbps")
    }

    func testBufferSecondsClampsNegativeToZero() {
        XCTAssertEqual(PlayerInfoSheetStyle.bufferSeconds(-2), "0s")
    }

    func testBufferSecondsRoundsToWhole() {
        XCTAssertEqual(PlayerInfoSheetStyle.bufferSeconds(3.4), "3s")
    }
}
