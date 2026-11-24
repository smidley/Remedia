// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  AetherLoadTimeoutPolicyTests.swift
//  RemediaTests
//
//  The Aether load deadline error must not count as a cancellation, or the HLS
//  fallback is skipped and the loading hang comes back.
//

import XCTest
@testable import Remedia

@MainActor
final class AetherLoadTimeoutPolicyTests: XCTestCase {

    // MARK: - The deadline error must reach the fallback

    /// The whole fix depends on this. `startWithFallback`'s catch runs
    /// `if isCancellationError(error) || Task.isCancelled { return }` before it
    /// reaches the fallback, so a timeout classified as a cancellation would be
    /// swallowed and nothing would change.
    func testTimedOutIsNotClassifiedAsCancellation() {
        let error = AetherLoadTimeoutPolicy.TimedOut(seconds: 60)
        XCTAssertFalse(
            isCancellationError(error),
            "A deadline expiry is a real startup failure and must reach the HLS fallback"
        )
    }

    /// `isCancellationError` bridges through NSError, so pin the properties it
    /// actually checks rather than only the aggregate result. The error is
    /// examined as an `Error` existential because that is how it reaches the
    /// catch, and a direct `is CancellationError` test on the concrete type is
    /// rejected at compile time as an impossible cast.
    func testTimedOutBridgesToAForeignDomain() {
        let error: Error = AetherLoadTimeoutPolicy.TimedOut(seconds: 60)
        XCTAssertFalse(error is CancellationError)
        let nsError = error as NSError
        XCTAssertNotEqual(nsError.domain, NSURLErrorDomain)
        XCTAssertNotEqual(nsError.domain, NSCocoaErrorDomain)
    }

    /// The sleep child throws `CancellationError` when the load wins the race.
    /// That error is discarded with the group, but if it ever did escape it
    /// would correctly read as a cancellation and not as a timeout.
    func testLoserCancellationRemainsACancellation() {
        XCTAssertTrue(isCancellationError(CancellationError()))
    }

    // MARK: - Reason string

    /// A hang and a thrown startup error must not merge into one Sentry issue.
    func testFallbackReasonIsDistinctFromTheThrownFailureReason() {
        XCTAssertEqual(AetherLoadTimeoutPolicy.fallbackReason, "aether_startup_timeout")
        XCTAssertNotEqual(AetherLoadTimeoutPolicy.fallbackReason, "aether_startup_load_failed")
    }

    /// No stream URL may ever appear in the error text: a server's URLs carry
    /// tokens and IPTV paths embed credentials.
    func testTimedOutDescriptionCarriesNoURL() {
        let description = AetherLoadTimeoutPolicy.TimedOut(seconds: 60).description
        XCTAssertFalse(description.contains("http"))
        XCTAssertFalse(description.lowercased().contains("api_key"))
        XCTAssertTrue(description.contains("60"))
    }

    // MARK: - Deadline value

    /// Generous on purpose. The failure being bounded is an indefinite hang, so
    /// under-waiting cuts off slow-but-healthy 4K starts, which is the worse
    /// error. The upper bound exists because the fallback then runs its own
    /// multi-poll HLS preflight on top of this wait.
    func testDeadlineIsGenerousButBounded() {
        XCTAssertGreaterThanOrEqual(AetherLoadTimeoutPolicy.startupLoadDeadline, 45)
        XCTAssertLessThanOrEqual(AetherLoadTimeoutPolicy.startupLoadDeadline, 90)
    }

    // MARK: - Audio delivery honesty (the INFO sheet)

    /// These are the codecs behind the loading hang. The engine cannot stream-copy them, so
    /// it re-encodes to FLAC on-device. That is not bit-exact Direct Play, but
    /// it is also not a server transcode, which is what the sheet used to imply.
    func testTrueHDAndDTSAreReencoded() {
        XCTAssertTrue(AetherAudioDelivery.isReencoded(codec: "truehd"))
        XCTAssertTrue(AetherAudioDelivery.isReencoded(codec: "dca"))
        XCTAssertTrue(AetherAudioDelivery.isReencoded(codec: "dts"))
        XCTAssertTrue(AetherAudioDelivery.isReencoded(codec: "mp3"))
        XCTAssertTrue(AetherAudioDelivery.isReencoded(codec: "opus"))
    }

    func testStreamCopiedCodecsAreNotReencoded() {
        XCTAssertFalse(AetherAudioDelivery.isReencoded(codec: "aac"))
        XCTAssertFalse(AetherAudioDelivery.isReencoded(codec: "ac3"))
        XCTAssertFalse(AetherAudioDelivery.isReencoded(codec: "eac3"))
        XCTAssertFalse(AetherAudioDelivery.isReencoded(codec: "ec3"))
    }

    /// Codec strings can come in mixed case or hyphenated: matching ignores both,
    /// as ContentRouter does for video codecs.
    func testCodecMatchingIsCaseAndSeparatorInsensitive() {
        XCTAssertFalse(AetherAudioDelivery.isReencoded(codec: "EAC3"))
        XCTAssertFalse(AetherAudioDelivery.isReencoded(codec: "E-AC3"))
        XCTAssertTrue(AetherAudioDelivery.isReencoded(codec: "TrueHD"))
    }

    /// Unknown codec is better described as untouched than as re-encoded: the
    /// sheet should not invent a downgrade it cannot substantiate.
    func testMissingCodecIsNotReportedAsReencoded() {
        XCTAssertFalse(AetherAudioDelivery.isReencoded(codec: nil))
        XCTAssertFalse(AetherAudioDelivery.isReencoded(codec: ""))
    }

    // MARK: - The deadline itself (`run`, which the startup load and the foreground reload share)

    @MainActor
    func test_aLoadThatFinishesInTime_returns_andIsNotCalledLate() async throws {
        let late = Counter()
        try await AetherLoadTimeoutPolicy.run(within: 5, late: { late.add() }) {}
        XCTAssertEqual(late.value, 0)
    }

    @MainActor
    func test_aLoadThatHangs_throwsTimedOut_saysItIsLateOnce_andIsCancelled() async {
        let late = Counter()
        let cancelled = Counter()
        do {
            try await AetherLoadTimeoutPolicy.run(within: 0.05, late: { late.add() }) {
                do { try await Task.sleep(for: .seconds(30)) } catch { cancelled.add(); throw error }
            }
            XCTFail("a hanging load returned")
        } catch {
            XCTAssertTrue(error is AetherLoadTimeoutPolicy.TimedOut, "\(error)")
        }
        XCTAssertEqual(late.value, 1)
        XCTAssertEqual(cancelled.value, 1)
    }

    @MainActor
    func test_aLoadThatFails_throwsItsOwnError_beforeTheDeadline() async {
        struct Refused: Error {}
        do {
            try await AetherLoadTimeoutPolicy.run(within: 5) { throw Refused() }
            XCTFail("a failed load returned")
        } catch {
            XCTAssertTrue(error is Refused, "\(error)")
        }
    }
}

/// A count several tasks may add to.
private final class Counter: @unchecked Sendable {   // read and written under `lock`
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func add() { lock.withLock { count += 1 } }
}
