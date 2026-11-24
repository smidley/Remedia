// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import Foundation

/// Audio and subtitle picks as server stream ids (a provider's, through the shim),
/// which survive a route change. A nil field leaves the server's choice alone.
nonisolated struct TrackPicks: Equatable, Sendable {
    var audio: Int?
    var subtitle: SubtitlePick?
}

/// A subtitle pick. Off is its own case because Jellyfin numbers a real stream 0;
/// each server's wire form for Off is applied only where the request is built.
nonisolated enum SubtitlePick: Equatable, Sendable {
    case off
    case track(Int)

    /// nil is Off.
    init(_ trackID: Int?) {
        self = trackID.map(SubtitlePick.track) ?? .off
    }

    var trackID: Int? {
        if case .track(let id) = self { id } else { nil }
    }

    /// Off as stream 0, a form no request uses now: Jellyfin numbers a real stream 0.
    var serverStreamID: Int { trackID ?? 0 }

    /// A provider's form: -1 turns subtitles off.
    var providerStreamIndex: Int { trackID ?? -1 }
}
