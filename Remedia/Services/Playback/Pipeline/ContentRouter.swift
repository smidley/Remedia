// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  ContentRouter.swift
//  Remedia
//
//  The playback paths for VOD content and the plan between them. Aether is
//  the only engine: whenever a direct-play URL exists the plan is Aether
//  primary with the server's HLS conversion as its fallback; otherwise HLS
//  is primary.
//

import Foundation

/// The ingestion path for a piece of content.
enum PlaybackRoute: Sendable, CustomStringConvertible {
    /// HLS via server-side remux/transcode — no direct-play URL, or
    /// fallback after an Aether startup failure.
    case hls(url: URL, headers: [String: String]?)

    /// AetherEngine — FFmpeg demux + HLS-fMP4 remux + AVPlayer with
    /// HDR10+ / HLG / EAC3+JOC Atmos stream-copy, and software decode
    /// for codecs Apple TV has no hardware decoder for (AV1 / VP9 /
    /// MPEG-2 / VC-1 / MPEG-4 Part 2). The only VOD engine; routed
    /// whenever a direct-play URL is available.
    case aether(url: URL, headers: [String: String]?)

    var description: String {
        switch self {
        case .hls: return "HLS"
        case .aether: return "Aether"
        }
    }
}

/// Playback policy for routed startup and fallback behavior.
enum PlaybackPolicy: String, Sendable {
    case directPlayFirst

    static let `default`: PlaybackPolicy = .directPlayFirst
}

/// Classification of direct-play failures used for fallback decisions and diagnostics.
enum DirectPlayFailureKind: String, Sendable {
    case unsupportedCodec
    case demuxInit
    case decodeInit
    case runtimeFatal
    case network
    case unknown
}

extension DirectPlayFailureKind {

    /// Map an AetherEngine `PlaybackErrorKind` raw value onto our own buckets.
    ///
    /// Do not match on the engine's message: much of it is localized.
    /// Unlisted kinds map to `.runtimeFatal`, since the engine publishes one only when a
    /// session died; the raw kind goes to Sentry beside it.
    init(engineKind: String) {
        switch engineKind {
        case EngineFailureKind.sourceRefused,
             EngineFailureKind.sourceRateLimited,
             EngineFailureKind.liveSourceUnavailable:
            self = .network
        case EngineFailureKind.sourceOpenFailed,
             "customSourceProbeFailed",
             "hlsPlaylistOnRawLivePath",
             "masterPlaylistRejected",
             "noPlayableTrackWithinBudget":
            self = .demuxInit
        case EngineFailureKind.dolbyVisionRequiresHardware,
             "demuxedAudioLiveUnsupported":
            self = .unsupportedCodec
        case EngineFailureKind.softwarePipelineFailed:
            self = .decodeInit
        default:
            self = .runtimeFatal
        }
    }
}

/// Playback startup plan with primary route, fallback routes, and routing reasons.
struct PlaybackPlan: Sendable, CustomStringConvertible {
    let policy: PlaybackPolicy
    let primary: PlaybackRoute
    let fallbacks: [PlaybackRoute]
    let reasoning: [String]

    var description: String {
        let fallbackSummary = fallbacks.map(\.description).joined(separator: ",")
        return "policy=\(policy.rawValue) primary=\(primary.description) fallbacks=[\(fallbackSummary)]"
    }
}
