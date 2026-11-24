// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import Foundation

extension PlaybackRequest {
    /// A downloaded file rather than a server stream.
    var isLocal: Bool { url.isFileURL }

    /// External subtitle tracks, registered with the engine at load. None on a transcode,
    /// which carries the server's own subtitle rendition.
    var sidecarSubtitles: [SubtitleSidecar] {
        if let localSidecars { return localSidecars }
        // A provider's sidecars are its external tracks, with their own URL and auth.
        guard let providerPlayback, plan == .original else { return [] }
        return providerPlayback.stream.source.subtitleTracks.filter { !$0.isEmbedded }.compactMap { track in
            guard let url = track.externalURL else { return nil }
            return SubtitleSidecar(
                url: url, name: track.extendedTitle ?? track.title, language: track.language,
                isForced: track.isForced, isHearingImpaired: track.isHearingImpaired,
                isDefault: track.isDefault, formatHint: track.codec)
        }
    }
}
