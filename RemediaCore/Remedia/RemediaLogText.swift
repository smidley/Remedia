// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLogText.swift
//  Remedia
//
//  Send Log's report as the text every app hands to `RemediaLogUpload.send`, and what the app
//  says once it is done.
//

import Foundation

@MainActor
enum RemediaLogText {
    /// A collected report as the text that is handed to `RemediaLogUpload.send`, whose cut is
    /// what keeps a login from leaving the device. The redactor's own pass reads every string of a
    /// report by itself first (`SentryEventRedaction.redactAny`), and so it does here. Before
    /// it, what the app knows that holds a mark is cut from each of the report's lines, as the
    /// first step of the cut's own order (`RemediaLogSecrets.scrubbed`): the redactor's rules read a
    /// value up to a quote or a space, and read first they would leave the tail of a login that
    /// holds one (`password=it's-me`) for nothing to find. That pass stays, a line at a time:
    /// its rules for a quoted value run on from one line into the next, so over the whole text
    /// alone a quote one line left open would cost the next line's value the name it is hidden by.
    /// It needs no main thread, and each app's collector asks for it off it.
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
