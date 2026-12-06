// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// Settings > About > Send Log, while a Jellyfin server is signed in: the app's log and a
/// snapshot of its settings, posted to that server (`RemediaLogUpload`), cut by the same rules as
/// on the Apple TV (`RemediaLogText`), with the name the server kept it under said afterwards.
@MainActor
enum VisionLogReport {
    /// The report as text. The settings leave out anything that could be a credential, an address or
    /// a name (`DiagnosticsLogLines.settingsSnapshot`), and the print of the Apple account iCloud Sync
    /// keeps, which is the same in every log of that person. The log is read and cut off the main thread.
    static func text() async -> String {
        let info = Bundle.main.infoDictionary
        let report: [String: Any] = [
            "platform": "visionOS",
            "app_version": "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))",
            "os_version": ProcessInfo.processInfo.operatingSystemVersionString,
            "settings": DiagnosticsLogLines.settingsSnapshot().filter { $0.key != SyncCatalog.accountPrintKey },
        ]
        let handed = SendableJSON(value: report)
        return await Task.detached(priority: .userInitiated) {
            var report = handed.value as? [String: Any] ?? [:]
            var sections = DiagnosticsHistory.sections()
            sections["log"] = DiagnosticsLogLines.recentLogLines()
            report.merge(sections) { _, new in new }
            return RemediaLogText.text(of: report)
        }.value
    }
}

/// The Send Log row and what it says once done.
struct VisionSendLogRow: View {
    @State private var isSending = false
    @State private var said: (title: String, message: String)?

    var body: some View {
        Button {
            isSending = true
            Task {
                let outcome = await RemediaLogUpload.send(await VisionLogReport.text(), with: JellyfinSession.storedProvider()?.client)
                isSending = false
                said = RemediaLogText.wording(for: outcome)
            }
        } label: {
            HStack { Text("Send Log"); if isSending { ProgressView() } }
        }
        .disabled(isSending)
        .alert(said?.title ?? "", isPresented: Binding(get: { said != nil }, set: { if !$0 { said = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(said?.message ?? "")
        }
    }
}
