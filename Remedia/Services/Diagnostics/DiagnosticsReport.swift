// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

// Settings > About > Send Diagnostics: a snapshot of app state, settings, the persisted log
// (this launch and the last) and recent playback sessions, uploaded to our server, which returns
// the short code the user quotes. A failed send is kept and tried again with the next one.
// Counts, kinds and flags only: no titles, server names or addresses.

import AVFoundation
import AVKit
import Foundation
import OSLog
import UIKit

@MainActor
enum DiagnosticsReport {
    private(set) static var isSending = false

    enum Outcome {
        case server(code: String)
        case failed
    }

    /// Uploads the report to our server for its code. If that fails the report is kept on disk
    /// for the next send.
    static func send(window: UIWindow?, onStart: () -> Void) async -> Outcome {
        isSending = true
        defer { isSending = false }
        onStart()
        _ = NetworkPathMonitor.shared  // starts the monitor if nothing has yet, so the path is known below
        // Let the row's spinner draw before the snapshot's main-thread work.
        try? await Task.sleep(for: .milliseconds(50))

        var full = collect(window: window)
        full["settings"] = settingsSnapshot()
        full["current_state"] = currentState(window: window)
        let history = await Task.detached(priority: .userInitiated) { () -> SendableJSON in
            var sections = DiagnosticsHistory.sections()
            sections["log"] = recentLogLines()
            return SendableJSON(value: sections)
        }.value
        full.merge(history.value as? [String: Any] ?? [:]) { _, new in new }
        let redacted = SentryEventRedaction.redactAny(full)
        guard JSONSerialization.isValidJSONObject(redacted),
              let data = try? JSONSerialization.data(withJSONObject: redacted, options: [.sortedKeys])
        else { return .failed }

        if case .success(let code) = await DiagnosticsUploader.send(json: data) { return .server(code: code) }
        return .failed
    }

    /// What the app was doing at send time: the frontmost screen's type and the player's state.
    private static func currentState(window: UIWindow?) -> [String: Any] {
        var top = window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        var state = DiagnosticsHistory.processState()
        state["frontmost_screen"] = top.map { String(describing: type(of: $0)) } ?? "none"
        state["player_open"] = top.map { String(describing: type(of: $0)).contains("Player") } ?? false
        state["os_available_memory_mb"] = Int(os_proc_available_memory() / 1_048_576)
        return state
    }

    // MARK: - Sections

    /// Every section, keyed by name. Values are JSON-safe (strings, numbers, bools, arrays, dictionaries).
    static func collect(window: UIWindow?) -> [String: Any] {
        [
            "remedia_app": app(),
            "remedia_device": device(window: window),
            "streaming": streaming(),
            "other_servers": otherServers(),
            "live_tv": liveTV(),
            "top_shelf": topShelf(),
        ]
    }

    private static func app() -> [String: Any] {
        let info = Bundle.main.infoDictionary ?? [:]
        return [
            "platform": "tvOS",
            "version": info["CFBundleShortVersionString"] as? String ?? "?",
            "build": info["CFBundleVersion"] as? String ?? "?",
            "locale": Locale.current.identifier,
            "languages": Array(Locale.preferredLanguages.prefix(4)),
            "time_zone": TimeZone.current.identifier,
            // Unset means the shell's default: complete when any source exists.
            "setup_complete": UserDefaults.standard.object(forKey: "setupComplete") as? Bool ?? "unset",
        ]
    }

    private static func device(window: UIWindow?) -> [String: Any] {
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let process = ProcessInfo.processInfo
        let screen = window?.screen ?? UIScreen.main
        let audio = AVAudioSession.sharedInstance()
        let freeDisk = (try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity) ?? -1
        return [
            "model": model,
            "os": "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
            "memory_mb": Int(process.physicalMemory / 1_048_576),
            "app_available_memory_mb": Int(os_proc_available_memory() / 1_048_576),
            "free_disk_mb": freeDisk / 1_048_576,
            "thermal_state": process.thermalState.rawValue,
            "system_uptime_min": Int(process.systemUptime / 60),
            "network": NetworkPathMonitor.shared.interfaceKind,
            "screen": "\(Int(screen.nativeBounds.width))x\(Int(screen.nativeBounds.height)) @\(screen.maximumFramesPerSecond)Hz",
            "hdr_eligible": AVPlayer.eligibleForHDRPlayback,
            "hdr_modes": AVPlayer.availableHDRModes.rawValue,
            "match_content": window?.avDisplayManager.isDisplayCriteriaMatchingEnabled ?? false,
            "audio_outputs": audio.currentRoute.outputs.map(\.portType.rawValue),
            "audio_max_channels": audio.maximumOutputNumberOfChannels,
            "audio_channels": audio.outputNumberOfChannels,
            "audio_sample_rate": audio.sampleRate,
            "audio_latency_ms": Int(audio.outputLatency * 1000),
        ]
    }

    /// The quality settings in effect, defaults included (the settings dump only holds changed keys).
    private static func streaming() -> [String: Any] {
        [
            "home_quality": StreamingQuality.setting(home: true).rawValue,
            "away_quality": StreamingQuality.setting(home: false).rawValue,
            "network_counts_as_away": NetworkPathMonitor.shared.isAwayPath,
        ]
    }

    private static func otherServers() -> [String: Any] {
        let store = ServerDataStore.shared
        return [
            "sources": store.sources.map { String($0.providerID.prefix { $0 != ":" }) },
            "libraries": store.libraries.count,
            "home_rows": store.homeRows.count,
        ]
    }

    private static func liveTV() -> [String: Any] {
        let store = LiveTVDataStore.shared
        return [
            "sources": store.sources.map { source -> [String: Any] in
                [
                    "type": source.sourceType.rawValue,
                    "channels": source.channelCount,
                    "connected": source.isConnected,
                    "synced_min_ago": source.lastSync.map { Int(-$0.timeIntervalSinceNow / 60) } ?? -1,
                    "channel_profile": source.channelProfile != nil,
                ]
            },
            "channels": store.channels.count,
            "guide_channels": store.epg.count,
            "guide_hours_ahead": store.epgLoadedThrough.map { Int($0.timeIntervalSinceNow / 3600) } ?? -1,
            "guide_issues": store.epgIssues.map(\.reason),
            "channels_error": store.channelsError ?? "none",
        ]
    }

    private static func topShelf() -> [String: Any] {
        TopShelfCache.shared.diagnostics()
    }

    // MARK: - Settings and log

    /// The app's own settings, as every app's Send Log takes them (`DiagnosticsLogLines`).
    static func settingsSnapshot() -> [String: Any] { DiagnosticsLogLines.settingsSnapshot() }

    /// This process's log since launch (`DiagnosticsLogLines`).
    nonisolated static func recentLogLines() -> [String: Any] { DiagnosticsLogLines.recentLogLines() }
}
