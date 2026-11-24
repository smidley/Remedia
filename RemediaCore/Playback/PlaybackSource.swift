// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  PlaybackSource.swift
//  Remedia
//
//  Where the player's item comes from: a `MediaProvider` item played from its
//  resolved stream, reporting through the provider's own `ProgressReporter`.
//

import Foundation

/// What a provider hands the player for one item. Built by `ProviderPlayback.prepare`.
struct ProviderPlayback: Sendable {
    let provider: any MediaProvider
    let item: MediaItem
    var detail: MediaItemDetail
    var stream: StreamInfo
    var extras: PlaybackExtras
    /// True when `prepare` left the extras to the caller, who applies them as they arrive.
    var extrasPending = false
    var quality = ProviderQuality()
}

/// The streaming quality `prepare` settled on for a provider stream.
struct ProviderQuality: Sendable {
    /// The session pick, else the Home or Away setting.
    var choice: StreamingQuality = .original
    var plan: StreamPlan = .original
    var isHome = true
    /// The probe behind an Auto decision, reused for 10 minutes.
    var throughput: (kbps: Int, at: Date)?
    /// The uncapped direct stream, which a later Auto pick probes.
    var probeURL: URL?
}

enum PlaybackSource {
    case provider(ProviderPlayback)
}
