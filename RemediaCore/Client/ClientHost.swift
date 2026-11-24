// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2026 Bain Gurley

import Foundation

/// What the shared client stores ask of an app that keeps downloads and an offline progress queue.
/// Only iOS has either; the defaults here (`NoOfflineHost`) mean "nothing downloaded, nothing queued".
@MainActor
protocol OfflineHost: AnyObject {
    var visibleRecords: [DownloadRecord] { get }
    func localPlayback(for item: MediaItem) -> PlaybackRequest?
    func noteProgress(for request: PlaybackRequest, offsetMs: Int, watched: Bool, persist: Bool)

    var progressEntries: [OfflineProgressLog.Entry] { get }
    var isFlushing: Bool { get set }
    func recordProgress(providerID: String, itemID: String, offsetMs: Int, durationMs: Int?, watched: Bool, at: Date)
    func progressReached(_ providerID: String, itemID: String, at: Date)
    func removeProgress(_ entry: OfflineProgressLog.Entry)
    /// Sends what is queued for signed-in Jellyfin server. True when anything was sent.
    func flushProviders() async -> Bool
}

@MainActor
final class NoOfflineHost: OfflineHost {
    var visibleRecords: [DownloadRecord] { [] }
    func localPlayback(for item: MediaItem) -> PlaybackRequest? { nil }
    func noteProgress(for request: PlaybackRequest, offsetMs: Int, watched: Bool, persist: Bool) {}
    var progressEntries: [OfflineProgressLog.Entry] { [] }
    var isFlushing = false
    func recordProgress(providerID: String, itemID: String, offsetMs: Int, durationMs: Int?, watched: Bool, at: Date) {}
    func progressReached(_ providerID: String, itemID: String, at: Date) {}
    func removeProgress(_ entry: OfflineProgressLog.Entry) {}
    func flushProviders() async -> Bool { false }
}

/// Seams the host fills at launch, before the first `AppSession` or `BrowseStore` is made.
@MainActor
enum ClientHost {
    static var offline: any OfflineHost = NoOfflineHost()
    /// Warms the host's image cache for a URL; the default does nothing.
    static var prefetchImage: @Sendable (URL) async -> Void = { _ in }
}

/// A sidecar subtitle file registered with the player at load.
struct SubtitleSidecar {
    let url: URL
    let name: String?
    let language: String?
    let isForced: Bool
    let isHearingImpaired: Bool
    let isDefault: Bool
    /// "srt", "ass" or "vtt", for a URL that carries no extension.
    let formatHint: String?
}
