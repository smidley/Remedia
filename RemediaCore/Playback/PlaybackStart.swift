// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2026 Bain Gurley

import Foundation

/// What a player session needs to start one title: the request, the backend that reports for it,
/// and a playlist's queue (which replaces Up Next).
struct PreparedPlayback {
    let request: PlaybackRequest
    let backend: any PlayerBackend
    let queue: PlayQueue<TitleMetadata>?
}

/// The routing every app's `play(item)` shares. A show or season plays the episode Play means;
/// `sourceID` picks a version; `startOffset` overrides a title's resume point (a show or season ignores it).
/// The title's provider plays it through `ProviderBackend`. A downloaded title plays its file.
@MainActor
enum PlaybackStart {
    static func prepare(_ item: MediaItem, fromBeginning: Bool, sourceID: String?,
                        queue: PlayQueue<PlaylistEntry>?, app: AppSession?,
                        startOffset: TimeInterval? = nil) async throws -> PreparedPlayback {
        guard let provider = MediaProviderRegistry.shared.provider(for: item.ref.providerID) else {
            throw MediaProviderError.notFound
        }
        var target = item
        var startOffset = startOffset
        if item.kind == .show || item.kind == .season {
            target = await EpisodePicker.resolvePlayTarget(for: item, provider: provider) ?? item
            startOffset = nil
        }
        let entries = queue.map { q in (queue: q, items: q.entries.map(\.item)) }

        let backend = ProviderBackend(provider: provider, onWatchStateChange: { [weak app] in
            await app?.watchStateDidChange()
        })
        backend.register(entries?.items ?? [])
        let request: PlaybackRequest
        if var local = ClientHost.offline.localPlayback(for: target), sourceID == nil {
            if fromBeginning { local.startTime = nil }
            if let startOffset { local.startTime = startOffset }
            request = local
        } else {
            request = try await backend.firstPlayback(of: target, fromBeginning: fromBeginning, sourceID: sourceID,
                                                      startOffset: startOffset)
        }
        let shimQueue = entries.flatMap {
            PlayQueue(entries: $0.items.map(ProviderPlaybackMetadata.listing(item:)), startingAt: $0.queue.index)
        }
        return PreparedPlayback(request: request, backend: backend, queue: shimQueue)
    }
}
