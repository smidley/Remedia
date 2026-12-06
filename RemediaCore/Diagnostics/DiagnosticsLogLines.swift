// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  DiagnosticsLogLines.swift
//  Remedia
//
//  What every app's Send Log takes from the device: the app's own settings, with anything that
//  could be a credential, address or name left out, and this process's log since launch.
//

import Foundation
import OSLog

@MainActor
enum DiagnosticsLogLines {
    /// The app's own settings: numbers, flags and short plain strings. Anything that could be a
    /// credential, address or name is left out.
    static func settingsSnapshot() -> [String: Any] {
        let skippedPrefixes = ["NS", "Apple", "AK", "com.apple", "PK", "WebKit", "INNext"]
        let secretWords = ["token", "pin", "password", "secret", "url", "server", "address", "user", "email", "name"]
        var result: [String: Any] = [:]
        for (key, value) in UserDefaults.standard.dictionaryRepresentation() {
            guard !skippedPrefixes.contains(where: key.hasPrefix) else { continue }
            let lower = key.lowercased()
            guard !secretWords.contains(where: lower.contains) else { continue }
            switch value {
            case let number as NSNumber:
                result[key] = number
            case let string as String where string.count <= 40
                && !string.contains("/") && !string.contains("@") && !string.contains(":"):
                result[key] = string
            default:
                continue
            }
            if result.count >= 400 { break }
        }
        return result
    }

    /// This process's log since launch, newest last, in four capped groups so one chatty source
    /// cannot push out the rest: the app's own lines (the launch kept too), its network lines,
    /// AetherEngine, and errors from everything else. `print` never reaches OSLog; see `DiagLog`.
    nonisolated static func recentLogLines() -> [String: Any] {
        guard let store = try? OSLogStore(scope: .currentProcessIdentifier),
              let entries = try? store.getEntries()
        else { return ["unavailable": true] }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        var app = LogBucket(head: 150, tail: 1350)
        var http = LogBucket(head: 0, tail: 400)
        var engine = LogBucket(head: 50, tail: 600)
        var system = LogBucket(head: 0, tail: 200)
        for case let entry as OSLogEntryLog in entries where entry.level.rawValue >= OSLogEntryLog.Level.notice.rawValue {
            let subsystem = entry.subsystem
            let isError = entry.level.rawValue >= OSLogEntryLog.Level.error.rawValue
            let line = "\(formatter.string(from: entry.date)) \(isError ? "E " : "")[\(entry.category)] \(entry.composedMessage)"
            if subsystem.hasPrefix("com.smidley.remedia") {
                entry.category == DiagLog.Category.http.rawValue ? http.add(line) : app.add(line)
            } else if subsystem.hasPrefix("de.superuser404") {
                engine.add(line)
            } else if isError {
                system.add("\(line) {\(subsystem)}")
            }
        }
        return ["app": app.lines, "http": http.lines, "engine": engine.lines, "system_errors": system.lines]
    }
}

/// Keeps the first `head` and last `tail` lines, notes how many fell between, and folds runs of
/// one repeated message into a count.
nonisolated struct LogBucket {
    let head: Int
    let tail: Int
    private var first: [String] = []
    private var last: [String] = []
    private var dropped = 0
    private var lastMessage = ""
    private var repeats = 0

    init(head: Int, tail: Int) {
        self.head = head
        self.tail = tail
    }

    mutating func add(_ line: String) {
        // Remedia: a line longer than is kept is cut by a sent log's rules before it is shortened, or half a login could be the last of what is kept.
        let line = String((line.count > 400 ? RemediaLogUpload.scrubbed(line) : line).prefix(400))
        // Everything after the timestamp, so a repeat at a new time still folds.
        let message = String(line.drop { $0 != " " })
        if message == lastMessage {
            repeats += 1
            return
        }
        flushRepeats()
        lastMessage = message
        append(line)
    }

    var lines: [String] {
        var copy = self
        copy.flushRepeats()
        return copy.first + (copy.dropped > 0 ? ["… \(copy.dropped) lines omitted …"] : []) + copy.last
    }

    private mutating func flushRepeats() {
        guard repeats > 0 else { return }
        append("  (repeated \(repeats)x)")
        repeats = 0
    }

    private mutating func append(_ line: String) {
        if first.count < head {
            first.append(line)
            return
        }
        last.append(line)
        if last.count > tail {
            // ponytail: O(n) removeFirst per overflow; fine at these sizes, ring buffer if it ever shows.
            last.removeFirst()
            dropped += 1
        }
    }
}
