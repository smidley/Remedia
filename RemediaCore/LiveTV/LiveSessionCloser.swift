// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import Foundation

/// Closes a live stream on the server that opened it once its player is done with it. Every
/// teardown path ends here. A server that counts consumers needs exactly one close per open,
/// so a second `stop` closes nothing.
@MainActor
final class LiveSessionCloser {

    /// The closers, by server kind (the text before the ":" of a provider id). Each ignores URLs
    /// not its own.
    static var closers: [String: @MainActor (URL) -> Void] = [:]

    /// The stream `start` was given, closed at `stop`.
    private var session: (url: URL, sourceID: String?)?

    /// Hands `url` to the closer of `sourceID`'s kind. A URL cannot say which server opened it,
    /// so callers pass the channel's source id; nil offers it to every closer. Also releases a
    /// stream nobody will play: a tune that finished after its player had gone.
    static func release(_ url: URL, sourceID: String? = nil) {
        if let kind = sourceID?.split(separator: ":").first {
            closers[String(kind)]?(url)
        } else {
            closers.values.forEach { $0(url) }
        }
    }

    /// Remembers the stream `url` plays, to close it at `stop`. Closes the one before it.
    func start(url: URL, sourceID: String? = nil) {
        stop()
        session = (url, sourceID)
    }

    func stop() {
        guard let session else { return }
        self.session = nil
        Self.release(session.url, sourceID: session.sourceID)
    }
}
