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

    /// A collected report as the text that is handed to `RemediaLogUpload.send` (`RemediaLogText`).
    nonisolated static func text(of report: [String: Any]) -> String { RemediaLogText.text(of: report) }

    /// What the row says once it is done (`RemediaLogText`).
    static func wording(for outcome: Result<String, RemediaLogUpload.Failure>) -> (title: String, message: String) {
        RemediaLogText.wording(for: outcome)
    }
}
