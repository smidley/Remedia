// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import Foundation

/// The download decisions that need no files, network or UI.
nonisolated enum DownloadRules {
    static let noSpaceReason = String(localized: "Not enough free space on this device")
    static let noFileReason = String(localized: "This item has no downloadable file")
    static let notAllowedReason = String(localized: "This account isn't allowed to download from the server")
    static let mismatchReason = String(localized: "The downloaded file didn't match the server's copy")
    static let shortFileReason = String(localized: "The download was cut short")

    /// Transfer errors that mean the server or the network is out of reach for now.
    static let connectivityErrorCodes: Set<Int> = [
        NSURLErrorTimedOut, NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost,
        NSURLErrorDNSLookupFailed, NSURLErrorNotConnectedToInternet, NSURLErrorInternationalRoamingOff,
        NSURLErrorDataNotAllowed,
    ]

    /// A background transfer that stopped with an error. Waiting is never a failure.
    static func state(afterTransferError error: NSError) -> DownloadState {
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled,
           error.userInfo[NSURLErrorBackgroundTaskCancelledReasonKey] != nil {
            return .paused
        }
        if error.userInfo[NSURLErrorNetworkUnavailableReasonKey] != nil { return .waitingForNetwork }
        if error.domain == NSURLErrorDomain, connectivityErrorCodes.contains(error.code) { return .waitingForServer }
        return .failed(reason: error.localizedDescription)
    }

    /// The transfer's own non-2xx answer, or 0 when the file came up short. Retryable statuses wait.
    static func state(afterRejectedStatus status: Int) -> DownloadState {
        if status == 0 { return .failed(reason: shortFileReason) }
        return failureReason(httpStatus: status).map { .failed(reason: $0) } ?? .waitingForServer
    }

    /// What a bound transfer needs on this path, given the setting and the cellular flag its request carries.
    nonisolated enum PathAction: Equatable, Sendable {
        case run
        /// Waits on its own for Wi-Fi; shown as waiting.
        case wait
        /// Cancel it, keeping resume data, until Wi-Fi.
        case stop
        /// Its flags can never use this path, and resume data keeps them, so start over.
        case restart
    }

    static func pathAction(away: Bool, cellularAllowed: Bool, taskAllowsCellular: Bool) -> PathAction {
        guard away else { return .run }
        switch (cellularAllowed, taskAllowsCellular) {
        case (true, true): return .run
        case (true, false): return .restart
        case (false, true): return .stop
        case (false, false): return .wait
        }
    }

    /// The reason to show for an HTTP status, or nil when it is worth retrying later.
    static func failureReason(httpStatus status: Int) -> String? {
        switch status {
        case 401: String(localized: "The server didn't accept the sign-in; sign in again, then retry")
        case 403: notAllowedReason
        case 404, 410: String(localized: "The file is no longer on the server")
        case 408, 429: nil
        case 400..<500: String(localized: "The server refused the download (HTTP \(status))")
        default: nil
        }
    }

    nonisolated struct Reconciliation: Equatable, Sendable {
        /// Record id to the task that carries it.
        var attach: [String: Int] = [:]
        /// Orphans, duplicates, and tasks of finished records.
        var cancel: [Int] = []
    }

    /// Matches live tasks to unfinished records by `taskDescription`; one task per record.
    static func reconcile(_ records: [DownloadRecord], tasks: [(id: Int, recordID: String?)]) -> Reconciliation {
        let open = Set(records.filter { !$0.state.isSettled }.map(\.id))
        var result = Reconciliation()
        for task in tasks.sorted(by: { $0.id < $1.id }) {
            if let recordID = task.recordID, open.contains(recordID), result.attach[recordID] == nil {
                result.attach[recordID] = task.id
            } else {
                result.cancel.append(task.id)
            }
        }
        return result
    }

    /// A task bound to another host than the current server URL; it can never finish there.
    static func hostChanged(taskURL: URL?, serverURL: String) -> Bool {
        guard let taskHost = taskURL?.host?.lowercased(), let current = URL(string: serverURL),
              let currentHost = current.host?.lowercased() else { return false }
        return taskHost != currentHost || taskURL?.port != current.port
    }
}

extension DownloadRules {
    /// UUID-named files in the Downloads folder that no record owns.
    static func orphanedFiles(_ names: Set<String>, records: [DownloadRecord]) -> [String] {
        let owned = Set(records.map(\.id))
        return names.filter { name in
            let owner = String(name.prefix { $0 != "." })
            return UUID(uuidString: owner) != nil && !owned.contains(owner)
        }.sorted()
    }

    /// The records that need work now: unsettled, visible, and without a transfer.
    static func pending(_ records: [DownloadRecord], visibleIDs: Set<String>, activeIDs: Set<String>) -> [DownloadRecord] {
        records.filter { !$0.state.isSettled && visibleIDs.contains($0.id) && !activeIDs.contains($0.id) }
    }

    /// The downloads the signed-in accounts may see: none from a server whose signed-in account is
    /// not the one that made them.
    static func visible(_ records: [DownloadRecord], signedInAccounts: [String: String]) -> [DownloadRecord] {
        records.filter { record in
            guard let owner = record.accountID, let current = signedInAccounts[record.providerID] else { return true }
            return owner == current
        }
    }

    /// The whole file's size from a response: a range answer's total, else a full answer's length.
    static func totalLength(status: Int, contentRange: String?, contentLength: Int64) -> Int64? {
        if let total = contentRange?.split(separator: "/").last.flatMap({ Int64($0) }) { return total }
        return status == 200 && contentLength > 0 ? contentLength : nil
    }

    /// The completed download that follows an episode of the same show on the same server, if any.
    static func nextDownloaded(afterShow showID: String?, season: Int, episode: Int, providerID: String?,
                               in records: [DownloadRecord]) -> DownloadRecord? {
        guard let showID else { return nil }
        func position(_ record: DownloadRecord) -> (Int, Int) { (record.item.seasonNumber ?? 0, record.item.episodeNumber ?? 0) }
        return records
            .filter { record in
                record.state == .completed && record.item.kind == .episode && record.item.grandparentRef?.itemID == showID
                    && (providerID.map { record.providerID == $0 } ?? true)
            }
            .filter { position($0) > (season, episode) }
            .min { position($0) < position($1) }
    }
}

extension DownloadState {
    /// Completed, failed or paused by the user: nothing runs until the user acts.
    nonisolated var isSettled: Bool {
        switch self {
        case .completed, .failed, .pausedByUser: true
        default: false
        }
    }
}
