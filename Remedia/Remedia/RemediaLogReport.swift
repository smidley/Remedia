// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLogReport.swift
//  Remedia
//
//  Settings > About > Send Log, shown while a Jellyfin server is signed in. It sends what
//  Send Diagnostics collects (`DiagnosticsReport`) to that server, as text (`RemediaLogUpload`),
//  and says under what name the server kept it.
//

import UIKit

@MainActor
enum RemediaLogReport {
    private(set) static var isSending = false

    static var row: SettingsRowItem {
        SettingsRowItem(id: "sendLog", title: "Send Log", kind: .action(destructive: false, handler: { vc in
            guard !isSending else { return }
            isSending = true
            let page = vc as? SettingsPageViewController
            Task { @MainActor in
                page?.reloadRows()
                _ = NetworkPathMonitor.shared  // starts the monitor if nothing has yet, so the path is known below
                // Let the row's spinner draw before the snapshot's main-thread work.
                try? await Task.sleep(for: .milliseconds(50))
                let report = await text(window: vc.view.window)
                let outcome = await RemediaLogUpload.send(report, with: JellyfinSession.storedProvider()?.client)
                isSending = false
                page?.reloadRows()
                let said = wording(for: outcome)
                // Wide enough for the name Jellyfin gives the file to stay on one line.
                vc.present(ConfirmationPopupViewController(
                    title: said.title, message: said.message,
                    confirmTitle: String(localized: "OK"), cancelTitle: nil, width: 1100, onConfirm: {}), animated: true)
            }
        }), isBusy: { isSending })
    }

    /// The report as `DiagnosticsReport.send` collects it, as text. Its `current_state` is left
    /// out: on this row it would always say Settings is in front and no player is open.
    static func text(window: UIWindow?) async -> String {
        var report = DiagnosticsReport.collect(window: window)
        // The snapshot of the settings, without the print of the Apple account that iCloud Sync
        // keeps to notice a switch of account. The print names nobody, but it is the same in every
        // log and on each of that person's devices, and its key holds none of the words the
        // snapshot leaves out.
        report["settings"] = DiagnosticsReport.settingsSnapshot().filter { $0.key != SyncCatalog.accountPrintKey }
        report["subtitles_while_muted"] = RemediaMuteCaptions.report
        report["playback_engine"] = AetherPlayer.remediaEngineBuild
        // The history is read, and every line of the report cut and written out, off the main
        // thread: over some thousands of lines the cut alone held it for about half a second on a
        // Mac, with the row's spinner standing still.
        let handed = SendableJSON(value: report)
        return await Task.detached(priority: .userInitiated) {
            var report = handed.value as? [String: Any] ?? [:]
            var sections = DiagnosticsHistory.sections()
            sections["log"] = DiagnosticsReport.recentLogLines()
            report.merge(sections) { _, new in new }
            return text(of: report)
        }.value
    }

    /// A collected report as the text that is handed to `RemediaLogUpload.send`, whose cut is
    /// what keeps a login from leaving the device. The redactor's own pass reads every string of a
    /// report by itself first (`SentryEventRedaction.redactAny`), and so it does here. Before
    /// it, what the app knows that holds a mark is cut from each of the report's lines, as the
    /// first step of the cut's own order (`RemediaLogSecrets.scrubbed`): the redactor's rules read a
    /// value up to a quote or a space, and read first they would leave the tail of a login that
    /// holds one (`password=it's-me`) for nothing to find. That pass stays, a line at a time:
    /// its rules for a quoted value run on from one line into the next, so over the whole text
    /// alone a quote one line left open would cost the next line's value the name it is hidden by.
    /// It needs no main thread, and `text(window:)` asks for it off it.
    nonisolated static func text(of report: [String: Any]) -> String {
        var report = report
        let known = RemediaLogSecrets.shared.known
        for (section, list, _) in RemediaLogUpload.lineSections {
            guard var lists = report[section] as? [String: Any], let lines = lists[list] as? [String] else { continue }
            lists[list] = lines.map { RemediaLogSecrets.cutBeforeTheRedactor(known, from: $0) }
            report[section] = lists
        }
        return RemediaLogUpload.text(from: SentryEventRedaction.redactAny(report) as? [String: Any] ?? [:])
    }

    /// What the row says once it is done: where the log went, or why it did not go.
    static func wording(for outcome: Result<String, RemediaLogUpload.Failure>) -> (title: String, message: String) {
        let reason: String
        switch outcome {
        case .success(let name):
            return (String(localized: "Log Sent"), String(localized: "Your Jellyfin server saved it as\n\(name)"))
        case .failure(.notSignedIn):
            reason = String(localized: "Sign in to your Jellyfin server again, then send the log.")
        case .failure(.uploadsOff):
            // The Jellyfin dashboard has no switch for it, so the setting is named.
            reason = String(localized: "Your Jellyfin server has client log upload switched off. It is AllowClientLogUpload in the server's system.xml.")
        case .failure(.unreachable):
            reason = String(localized: "Couldn't reach your Jellyfin server.")
        case .failure(.refused(let status)):
            reason = String(localized: "Your Jellyfin server didn't take the log (HTTP \(status)).")
        }
        return (String(localized: "Couldn't Send Log"), reason)
    }
}
