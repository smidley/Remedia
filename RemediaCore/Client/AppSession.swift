// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  AppSession.swift
//  Remedia
//
//  The phone and desktop apps' root object: it follows the servers signed in through the registry
//  and keeps BrowseStore, what the browse screens show, up to date.
//

import Combine
import Foundation

@MainActor
final class AppSession: ObservableObject {
    /// What the browse screens show, for every server.
    let browse = BrowseStore()
    /// The registry is being rebuilt by `authChanged()`, which refreshes itself.
    private var repopulating = false
    private var secondaryIDs: [String] = []

    init() {
        // Jellyfin signs in and out through the registry; follow it.
        secondaryIDs = MediaProviderRegistry.shared.secondaryProviders.map(\.id)
        MediaProviderRegistry.shared.onSecondaryProvidersChanged = { [weak self] providers in
            // The servers' Live TV follows every sign-in and sign-out (shared with tvOS).
            OtherServerKind.configureLiveTV(secondary: providers)
            guard let self else { return }
            let ids = providers.map(\.id)
            defer { secondaryIDs = ids }
            guard !repopulating, ids != secondaryIDs else { return }
            Task { await self.refresh() }
        }
        // The registry was filled before this ran, so the first pass is ours.
        OtherServerKind.configureLiveTV()
        // Progress logged while the server was unreachable goes out once it answers.
        browse.afterRefresh = { [weak self] in
            guard let self, await flushOfflineProgress() else { return }
            Task { await self.watchStateDidChange() }
        }
        Task { await refresh() }
    }

    // MARK: - Content

    /// Pull to refresh and the stale-return refresh.
    func refresh() async {
        await browse.refresh()
    }

    /// A server was signed in or out: the registry's providers follow, then Home.
    func authChanged() async {
        repopulating = true
        MediaProviderRegistry.shared.populateFromCurrentAuth()
        repopulating = false
        await refresh()
    }

    func contentSessionChanged() { browse.contentSessionChanged() }

    /// Called after playback or a watched toggle: repaint open pages, then Home.
    func watchStateDidChange() async { await browse.watchStateDidChange() }

    /// Replays progress logged while a server was unreachable, unless the server saw a later view.
    /// True when anything was sent.
    func flushOfflineProgress() async -> Bool {
        await ClientHost.offline.flushProviders()
    }

    func clearContent() {
        browse.clearContent()
    }

    // MARK: - Artwork

    /// Which artwork a call site wants. Three distinct shapes, so this is an
    /// enum rather than flags: `.thumb` on an episode is a 16:9 still, while
    /// `.poster` on the same episode is its show's 2:3 poster. Picking the
    /// wrong one letterboxes or crops every tile in the rail.
    enum ArtworkKind {
        /// 2:3 tile art. Episodes resolve to the show poster (tvOS `PosterCell`).
        case poster
        /// The item's own image. 16:9 for episodes, square for music.
        case thumb
        /// Wide background art.
        case backdrop
    }
}

nonisolated struct PlaybackRequest: Identifiable, Sendable {
    var id: String { item.id }
    var item: TitleMetadata
    let url: URL
    let headers: [String: String]
    let markers: [TitleMarker]
    let serverURL: String
    let token: String
    /// The choice that produced this request; `plan` is what it plays as.
    var quality: StreamingQuality
    let plan: StreamPlan
    let sourceKbps: Int?
    /// The playing version's index in the server's Media order.
    let mediaIndex: Int
    /// The server's transcode session to stop when this request is replaced.
    let transcodeSessionID: String?
    var measuredKbps: Int?
    var measuredAt: Date?
    var startTime: TimeInterval?
    /// The play session of a direct-play file.
    var directPlaySessionID: String? = nil
    /// Set for a downloaded file: its saved subtitles and poster.
    var localSidecars: [SubtitleSidecar]? = nil
    var localArtworkURL: URL? = nil
    /// The server a downloaded file came from (`DownloadRecord.providerID`), which may not be the current one.
    var downloadProviderID: String? = nil
    /// Set for a Jellyfin item: `item` is then a display shim and this is the real stream.
    var providerPlayback: ProviderPlayback? = nil

    /// A throughput reading young enough for Up Next and reloads to reuse.
    var freshMeasurement: (kbps: Int?, at: Date)? {
        guard let measuredAt, Date().timeIntervalSince(measuredAt) < 600 else { return nil }
        return (measuredKbps, measuredAt)
    }
}
