// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

@MainActor
final class DownloadRulesTests: XCTestCase {
    private func record(_ id: String, _ state: DownloadState) -> DownloadRecord {
        DownloadRecord(id: id, providerID: "jellyfin:srv", itemID: id, sourceID: "1", quality: "original",
                       state: state, item: DownloadFixtures.item(id), metadata: TitleMetadata(ratingKey: id))
    }

    // MARK: - Transfer errors

    func test_transferError_forceQuitPauses() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled, userInfo: [
            NSURLErrorBackgroundTaskCancelledReasonKey: NSURLErrorCancelledReasonUserForceQuitApplication,
        ])
        XCTAssertEqual(DownloadRules.state(afterTransferError: error), .paused)
    }

    func test_transferError_expensiveNetworkWaits() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet, userInfo: [
            NSURLErrorNetworkUnavailableReasonKey: URLError.NetworkUnavailableReason.expensive.rawValue,
        ])
        XCTAssertEqual(DownloadRules.state(afterTransferError: error), .waitingForNetwork)
    }

    func test_transferError_connectivityWaitsForServer() {
        for code in [NSURLErrorTimedOut, NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost,
                     NSURLErrorNetworkConnectionLost, NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed] {
            XCTAssertEqual(DownloadRules.state(afterTransferError: NSError(domain: NSURLErrorDomain, code: code)),
                           .waitingForServer, "code \(code)")
        }
    }

    func test_transferError_otherFails() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotWriteToFile)
        guard case .failed = DownloadRules.state(afterTransferError: error) else { return XCTFail() }
    }

    func test_rejectedStatus_retryableWaits_restFail() {
        XCTAssertEqual(DownloadRules.state(afterRejectedStatus: 503), .waitingForServer)
        XCTAssertEqual(DownloadRules.state(afterRejectedStatus: 500), .waitingForServer)
        XCTAssertEqual(DownloadRules.state(afterRejectedStatus: 429), .waitingForServer)
        XCTAssertEqual(DownloadRules.state(afterRejectedStatus: 403), .failed(reason: DownloadRules.notAllowedReason))
        XCTAssertEqual(DownloadRules.state(afterRejectedStatus: 0), .failed(reason: DownloadRules.shortFileReason))
    }

    // MARK: - Path

    func test_pathAction() {
        for task in [true, false] {
            for setting in [true, false] {
                XCTAssertEqual(DownloadRules.pathAction(away: false, cellularAllowed: setting, taskAllowsCellular: task), .run)
            }
        }
        XCTAssertEqual(DownloadRules.pathAction(away: true, cellularAllowed: true, taskAllowsCellular: true), .run)
        XCTAssertEqual(DownloadRules.pathAction(away: true, cellularAllowed: true, taskAllowsCellular: false), .restart)
        XCTAssertEqual(DownloadRules.pathAction(away: true, cellularAllowed: false, taskAllowsCellular: true), .stop)
        XCTAssertEqual(DownloadRules.pathAction(away: true, cellularAllowed: false, taskAllowsCellular: false), .wait)
    }

    func test_failureReason_retriesTransientStatuses() {
        XCTAssertEqual(DownloadRules.failureReason(httpStatus: 403), DownloadRules.notAllowedReason)
        XCTAssertNotNil(DownloadRules.failureReason(httpStatus: 401))
        XCTAssertNotNil(DownloadRules.failureReason(httpStatus: 404))
        XCTAssertNil(DownloadRules.failureReason(httpStatus: 503))
        XCTAssertNil(DownloadRules.failureReason(httpStatus: 429))
        XCTAssertNil(DownloadRules.failureReason(httpStatus: 500))
    }

    // MARK: - Reconciliation

    func test_reconcile_attachesOneTaskPerOpenRecord_cancelsTheRest() {
        let records = [record("a", .downloading), record("b", .paused), record("done", .completed)]
        let plan = DownloadRules.reconcile(records, tasks: [
            (id: 5, recordID: "a"), (id: 3, recordID: "a"), (id: 7, recordID: "ghost"),
            (id: 8, recordID: nil), (id: 9, recordID: "done"),
        ])
        XCTAssertEqual(plan.attach, ["a": 3])
        XCTAssertEqual(plan.cancel.sorted(), [5, 7, 8, 9])
    }

    func test_reconcile_recordsWithoutTasksAreNotAttached() {
        let plan = DownloadRules.reconcile([record("b", .paused)], tasks: [])
        XCTAssertEqual(plan, DownloadRules.Reconciliation())
    }

    // MARK: - Host change

    func test_hostChanged() {
        let lan = URL(string: "https://192.168.1.140:8920/Items/1/Download?api_key=x")
        XCTAssertFalse(DownloadRules.hostChanged(taskURL: lan, serverURL: "https://192.168.1.140:8920"))
        XCTAssertTrue(DownloadRules.hostChanged(taskURL: lan, serverURL: "https://71.2.3.4:8920"))
        XCTAssertTrue(DownloadRules.hostChanged(taskURL: lan, serverURL: "https://192.168.1.140:443"))
        XCTAssertFalse(DownloadRules.hostChanged(taskURL: nil, serverURL: "https://media.example.com:8920"))
    }

    // MARK: - Visibility

    private func owned(_ id: String, provider: String = "jellyfin:srv", account: String? = "u1") -> DownloadRecord {
        DownloadRecord(id: id, providerID: provider, accountID: account, itemID: id, sourceID: id,
                       quality: "original", state: .completed, item: DownloadFixtures.item(id, providerID: provider),
                       metadata: TitleMetadata(ratingKey: id))
    }

    func test_visible_anotherAccountOnTheSameServerHidesTheDownload() {
        let records = [owned("mine", account: "u1"), owned("theirs", account: "u2")]
        let seen = DownloadRules.visible(records, signedInAccounts: ["jellyfin:srv": "u1"])
        XCTAssertEqual(seen.map(\.id), ["mine"])
    }

    func test_visible_signedOutOfTheServerKeepsDownloadsPlayable() {
        let records = [owned("a", account: "u1")]
        XCTAssertEqual(DownloadRules.visible(records, signedInAccounts: [:]).map(\.id), ["a"])
    }

    // MARK: - Size and reasons

    func test_totalLength_prefersTheRangeTotal() {
        XCTAssertEqual(DownloadRules.totalLength(status: 206, contentRange: "bytes 0-0/5839739171", contentLength: 1), 5_839_739_171)
        XCTAssertEqual(DownloadRules.totalLength(status: 200, contentRange: nil, contentLength: 235_691_435), 235_691_435)
        XCTAssertNil(DownloadRules.totalLength(status: 200, contentRange: nil, contentLength: -1))
        XCTAssertNil(DownloadRules.totalLength(status: 206, contentRange: nil, contentLength: 1))
        XCTAssertNil(DownloadRules.totalLength(status: 206, contentRange: "bytes 0-0/*", contentLength: 1))
    }
}
