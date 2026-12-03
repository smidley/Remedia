// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

// `os_signpost` Points of Interest for the Home perf traces (subsystem `com.smidley.remedia.perf`).
// Names: AppLaunch, HomeFirstFrameOnScreen (events); HomeDataFetch, HomeFirstRender,
// CellPrepare, ImageDecode, FocusUpdate (intervals).
// Remedia: and, from any thread through `PerfTrace`, PlayToFirstFrame, GuideApply,
// ImageFileDecode, CardCompose, TopShelfRefresh (intervals).

import Foundation
import os.log
import os.signpost
import Synchronization

/// Subsystem-scoped logger for perf signposts. Custom subsystem keeps perf
/// events isolated from the app's normal logging firehose so Instruments
/// templates can subscribe to just `com.smidley.remedia.perf`.
@MainActor
enum PerfLog {
    static let log = OSLog(subsystem: "com.smidley.remedia.perf", category: .pointsOfInterest)
}

/// Type-safe signpost names. Matches the reference table above.
enum PerfSignpost: String {
    case appLaunch = "AppLaunch"
    case homeDataFetch = "HomeDataFetch"
    case homeFirstRender = "HomeFirstRender"
    case homeFirstFrameOnScreen = "HomeFirstFrameOnScreen"
    case cellPrepare = "CellPrepare"
    case imageDecode = "ImageDecode"
    case focusUpdate = "FocusUpdate"
    // Remedia: the intervals `PerfTrace` marks.
    case playToFirstFrame = "PlayToFirstFrame"
    case guideApply = "GuideApply"
    case imageFileDecode = "ImageFileDecode"
    case cardCompose = "CardCompose"
    case topShelfRefresh = "TopShelfRefresh"
}

/// Lightweight wrapper around `os_signpost` so callers don't have to deal
/// with `OSSignpostID` plumbing. For per-instance intervals (e.g. per-cell),
/// pass a stable `key` (the cell's reuse identity is fine) so the begin/end
/// pair can be matched in Instruments.
@MainActor
enum Perf {
    /// Mark a one-shot event.
    static func event(_ signpost: PerfSignpost, message: String = "") {
        os_signpost(
            .event,
            log: PerfLog.log,
            name: signpost.rawValue.staticString,
            "msg=%{public}s",
            message
        )
    }

    /// Begin an interval keyed by `key` (defaults to the signpost name itself
    /// for singleton intervals like AppLaunch). Returns the `OSSignpostID` so
    /// the caller can hand it to `end(...)`.
    @discardableResult
    static func begin(_ signpost: PerfSignpost, key: AnyHashable? = nil, message: String = "") -> OSSignpostID {
        let id = signpostID(for: signpost, key: key)
        os_signpost(
            .begin,
            log: PerfLog.log,
            name: signpost.rawValue.staticString,
            signpostID: id,
            "msg=%{public}s",
            message
        )
        return id
    }

    /// End an interval started with `begin(_:key:)`. Same `key` must be passed.
    static func end(_ signpost: PerfSignpost, key: AnyHashable? = nil, id: OSSignpostID? = nil, message: String = "") {
        let id = id ?? signpostID(for: signpost, key: key)
        os_signpost(
            .end,
            log: PerfLog.log,
            name: signpost.rawValue.staticString,
            signpostID: id,
            "msg=%{public}s",
            message
        )
    }

    /// Convenience: time the closure and emit a begin/end pair.
    static func interval<T>(_ signpost: PerfSignpost, key: AnyHashable? = nil, _ work: () throws -> T) rethrows -> T {
        let id = begin(signpost, key: key)
        defer { end(signpost, key: key, id: id) }
        return try work()
    }

    /// Async variant.
    static func interval<T>(_ signpost: PerfSignpost, key: AnyHashable? = nil, _ work: () async throws -> T) async rethrows -> T {
        let id = begin(signpost, key: key)
        defer { end(signpost, key: key, id: id) }
        return try await work()
    }

    private static func signpostID(for signpost: PerfSignpost, key: AnyHashable?) -> OSSignpostID {
        // Stable hashing across call sites so begin/end with the same key
        // produce the same OSSignpostID. AnyHashable's hashValue is stable
        // within a process run.
        let hashSeed = (key?.hashValue ?? 0) ^ signpost.rawValue.hashValue
        return OSSignpostID(UInt64(bitPattern: Int64(hashSeed)))
    }
}

// MARK: - Remedia: intervals from any thread

/// An interval `PerfTrace.begin` opened, handed back to `PerfTrace.end`.
nonisolated struct PerfSpan: Sendable {
    let signpost: PerfSignpost
    fileprivate let state: OSSignpostIntervalState?
}

/// Remedia: `os_signpost` intervals through `OSSignposter`, callable off the main actor,
/// in the same subsystem and category as `Perf`. What an interval says is a count, a route
/// or a kind, never a title, an address or a user. With nobody recording and no test
/// watching, a begin and an end cost a flag read each: the detail is not even made.
nonisolated enum PerfTrace {
    static let signposter = OSSignposter(subsystem: "com.smidley.remedia.perf", category: .pointsOfInterest)

    /// For the tests: told of each begin (`true`) and end (`false`), with its detail.
    static let watcher = Mutex<(@Sendable (PerfSignpost, Bool, String) -> Void)?>(nil)

    static func begin(_ signpost: PerfSignpost, _ detail: @autoclosure () -> String = "") -> PerfSpan {
        let watch = watcher.withLock { $0 }
        guard signposter.isEnabled || watch != nil else { return PerfSpan(signpost: signpost, state: nil) }
        let text = detail()
        watch?(signpost, true, text)
        guard signposter.isEnabled else { return PerfSpan(signpost: signpost, state: nil) }
        let state = signposter.beginInterval(signpost.rawValue.staticString, id: signposter.makeSignpostID(),
                                             "\(text, privacy: .public)")
        return PerfSpan(signpost: signpost, state: state)
    }

    static func end(_ span: PerfSpan, _ detail: @autoclosure () -> String = "") {
        let watch = watcher.withLock { $0 }
        guard span.state != nil || watch != nil else { return }
        let text = detail()
        watch?(span.signpost, false, text)
        if let state = span.state {
            signposter.endInterval(span.signpost.rawValue.staticString, state, "\(text, privacy: .public)")
        }
    }

    /// Time `work` as one interval.
    static func measure<T>(_ signpost: PerfSignpost, _ detail: @autoclosure () -> String = "",
                           _ work: () throws -> T) rethrows -> T {
        let span = begin(signpost, detail())
        defer { end(span) }
        return try work()
    }
}

/// Remedia: Play pressed to the title's first frame. Opened by `ProviderPlayer.play`, closed by the
/// player's first `.playing` (with its route) or a failed start. One start at a time.
@MainActor
enum PerfPlayStart {
    private static var open: PerfSpan?

    static func begin() {
        end("abandoned")   // a start that never reached a frame (left, or replaced)
        open = PerfTrace.begin(.playToFirstFrame)
    }

    static func end(_ outcome: @autoclosure () -> String) {
        guard let span = open else { return }
        open = nil
        PerfTrace.end(span, outcome())
    }
}

// MARK: - StaticString bridging

nonisolated private extension String {  // Remedia: nonisolated, for PerfTrace
    /// `os_signpost` requires `StaticString`. We can't synthesize one from
    /// arbitrary input at runtime, so this helper hand-maps known PerfSignpost
    /// names. Keeps the rest of the API ergonomic (callers pass the enum).
    var staticString: StaticString {
        switch self {
        case "AppLaunch": return "AppLaunch"
        case "HomeDataFetch": return "HomeDataFetch"
        case "HomeFirstRender": return "HomeFirstRender"
        case "HomeFirstFrameOnScreen": return "HomeFirstFrameOnScreen"
        case "HomeScroll": return "HomeScroll"
        case "CellPrepare": return "CellPrepare"
        case "ImageDecode": return "ImageDecode"
        case "FocusUpdate": return "FocusUpdate"
        case "PlayToFirstFrame": return "PlayToFirstFrame"
        case "GuideApply": return "GuideApply"
        case "ImageFileDecode": return "ImageFileDecode"
        case "CardCompose": return "CardCompose"
        case "TopShelfRefresh": return "TopShelfRefresh"
        default: return "Unknown"
        }
    }
}
