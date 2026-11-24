// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLogUpload.swift
//  Remedia
//
//  Settings > About > Send Log: the app's report, as text, posted to the signed-in Jellyfin
//  server, which keeps it beside its own logs. `Scripts/fetch-log.sh` reads it back on the Mac.
//  Remedia has no backend to send a report to, and tvOS has no share sheet.
//
//  Read from Jellyfin 12.4's source (`ClientLogController`, `ClientEventLogger`):
//  - `POST ClientLog/Document` takes the body as it is. Over 1,000,000 bytes it answers 413.
//  - 403 means `AllowClientLogUpload` is off in the server's configuration. It is on unless
//    someone turned it off, and the dashboard has no switch for it.
//  - The file is `upload_<client>_<version>_<UTC yyyyMMddHHmmss>_<id>.log` in the server's log
//    folder, and its name comes back as `FileName`.
//

import Foundation

nonisolated enum RemediaLogUpload {
    /// The server's `MaxDocumentSize`.
    static let maxBytes = 1_000_000

    enum Failure: Error, Equatable {
        /// No Jellyfin sign-in on this device, or one the server no longer takes (401).
        case notSignedIn
        /// The server has client log upload switched off (403).
        case uploadsOff
        case unreachable
        /// Any other answer, by its HTTP status. A 200 that names no file stored nothing.
        case refused(status: Int)
    }

    private nonisolated struct Stored: Decodable, Sendable {
        let fileName: String?
    }

    /// Posts `text` to the server `client` is signed in to, and returns the name the server
    /// stored it under. What must not leave the device is taken out first, then the oldest
    /// lines if it is still over the limit. `transport` is the client's own unless a test
    /// passes another.
    @concurrent
    static func send(
        _ text: String, with client: JellyfinClient?,
        transport: @escaping JellyfinClient.Transport = { try await JellyfinClient.defaultSession.data(for: $0) }
    ) async -> Result<String, Failure> {
        guard let client else { return .failure(.notSignedIn) }
        var request = URLRequest(url: client.url("ClientLog/Document"))
        request.httpMethod = "POST"
        request.setValue(client.authorization, forHTTPHeaderField: "Authorization")
        request.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(newestPart(of: scrubbed(text)).utf8)

        guard let (data, response) = try? await transport(request) else { return .failure(.unreachable) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200:
            guard let name = (try? JellyfinJSON.decoder().decode(Stored.self, from: data))?.fileName, !name.isEmpty else {
                return .failure(.refused(status: status))
            }
            return .success(name)
        case 401:
            return .failure(.notSignedIn)
        case 403:
            return .failure(.uploadsOff)
        default:
            return .failure(.refused(status: status))
        }
    }

    // MARK: - What is sent

    /// Tokens, by `SensitiveDataRedactor`. Then what it has no shape for: a header written with a
    /// colon, a URL's query string, all of a path but its last part, and the address of any server
    /// but this device, whose own relay on 127.0.0.1 is part of the story. The engine writes whole
    /// URLs, with `<redacted>` where a token or a sign-in was, so a query runs to the next space or
    /// quote and a host to the next slash, whatever is in them. Cutting too much is the safe way
    /// to be wrong.
    ///
    /// A Live TV playlist can carry its login in a stream's path, where nothing names it
    /// (`/<user>/<password>/12345`). The last part is the file or the channel, which the engine
    /// also writes on lines of its own. The path is cut after an address, and where it stands
    /// alone: the app's network lines write a request's path without its address.
    private static let scrubs: [(pattern: NSRegularExpression, template: String)] = [
        (#"(?i)\b(authorization|cookie|x-[a-z-]*(?:token|key))\s*:\s*[^\r\n]+"#, "$1: [redacted]"),
        // A query can begin with a login that was cut before this, by the app or by the engine,
        // which leaves a mark of its own: it is still a query.
        (#"\?(?:[A-Za-z0-9_%.~-]|\[redacted\]|<redacted>)[^\s"']*"#, "?[redacted]"),
        (#"(?:(://[^/\s"'?#]*)/|(?<![^\s=("',:\[{])/(?!/))(?:[^/\s"'?]*/)+"#, "$1/…/"),
        (#"://(?!(?:127\.0\.0\.1|localhost|\[::1\])(?![A-Za-z0-9.-]))[^/\s"'?#]+"#, "://[host]"),
    // A pattern that does not compile must stop the tests, not quietly let a line through.
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    /// The patterns go by where a thing stands, so they leave a path's last part, and a login in
    /// an address with no scheme or in plain words. What the app knows of its Live TV sources
    /// (`logins`, from `RemediaLogSecrets`) is cut out around them, wherever it stands: the app's
    /// own lines leave it out as they are written, the engine's and an older build's may still
    /// hold it. The patterns stand in that cut's order after the redactor (`RemediaLogSecrets.scrubbed`):
    /// they cut a path to its last part, and go by names as well.
    static func scrubbed(_ text: String, leavingOut logins: [String] = RemediaLogSecrets.shared.known) -> String {
        RemediaLogSecrets.scrubbed(text, leavingOut: logins) { text in
            scrubs.reduce(text) { text, scrub in
                scrub.pattern.stringByReplacingMatches(
                    in: text, range: NSRange(text.startIndex..., in: text), withTemplate: scrub.template)
            }
        }
    }

    /// `text`, or when it is over the limit its newest whole lines, under a line that says so.
    static func newestPart(of text: String) -> String {
        let bytes = Array(text.utf8)
        guard bytes.count > maxBytes else { return text }
        let note = "[older lines left out: the server takes \(maxBytes) bytes]\n"
        var start = bytes.count - (maxBytes - note.utf8.count)
        if let lineBreak = bytes[(start - 1)..<(bytes.count - 1)].firstIndex(of: UInt8(ascii: "\n")) {
            start = lineBreak + 1
        } else {
            // One line longer than the limit: start on a whole character.
            while start < bytes.count, bytes[start] & 0xC0 == 0x80 { start += 1 }
        }
        return note + String(decoding: bytes[start...], as: UTF8.self)
    }

    // MARK: - The text

    /// The report's line lists, in the order they are written: what is cut first when the text
    /// is over the limit comes first. Not private: `RemediaLogReport` hands these to the cut as
    /// they were collected.
    static let lineSections: [(section: String, list: String, title: String)] = [
        ("log_history", "previous_launch", "previous launch"),
        ("log_history", "this_launch", "this launch"),
        ("log", "system_errors", "system errors"),
        ("log", "http", "network"),
        ("log", "app", "app"),
        ("log", "engine", "playback engine"),
    ]

    /// A diagnostics report as text: its log lines one to a line, then the rest as JSON.
    static func text(from report: [String: Any]) -> String {
        var rest = report
        var lines: [String] = []
        for (section, list, title) in lineSections {
            guard var group = rest[section] as? [String: Any], let found = group.removeValue(forKey: list) as? [String] else { continue }
            rest[section] = group.isEmpty ? nil : group
            lines.append("== \(title) ==")
            lines += found
        }
        lines.append("== setup ==")
        if JSONSerialization.isValidJSONObject(rest),
           let json = try? JSONSerialization.data(withJSONObject: rest, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
            lines.append(String(decoding: json, as: UTF8.self))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
