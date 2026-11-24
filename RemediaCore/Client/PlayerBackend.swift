// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import Foundation

/// What the iOS and Mac players ask of the server behind a title (`ProviderBackend`).
@MainActor
protocol PlayerBackend: AnyObject {
    /// The next title's playback (Up Next, a playlist entry): `quality` is the player's pick,
    /// `previous` lends its fresh throughput reading.
    func upNextPlayback(for item: TitleMetadata, quality: StreamingQuality?,
                        previous: PlaybackRequest?) async throws -> PlaybackRequest
    /// The playing title again at `time`: a quality change, a step-down, a fallback, a track
    /// change on a transcode (`streams` are the picks as the player's stream ids).
    func reloadedPlayback(of request: PlaybackRequest, quality: StreamingQuality, plan: StreamPlan?,
                          at time: TimeInterval, streams: TrackPicks?) async throws -> PlaybackRequest
    /// After a subtitle download: the playing title with the server's track list as it is now and
    /// the new subtitle's id, nil if the server never listed one `known` lacks. The player loads it at `time`.
    func requestWithNewSubtitle(_ request: PlaybackRequest, known: Set<Int>,
                                at time: TimeInterval) async throws -> (request: PlaybackRequest, trackID: Int)?
    /// Returns the server's reason when it has ended this play session.
    @discardableResult
    func reportProgress(for request: PlaybackRequest, time: TimeInterval, state: String) async -> String?
    func markWatched(_ request: PlaybackRequest) async
    func nextEpisode(after episode: TitleMetadata, in request: PlaybackRequest) async -> TitleMetadata?
    /// Frees the server's transcoder; a reload or exit leaves it running otherwise.
    func stopTranscode(_ request: PlaybackRequest) async
    /// Opens the server's play session before the player asks for media.
    func openPlaySession(_ request: PlaybackRequest) async
    /// Sets the audio or subtitle stream a new transcode session reads.
    func selectStream(_ picks: TrackPicks, in request: PlaybackRequest) async
    func artworkURL(for item: TitleMetadata, kind: AppSession.ArtworkKind, width: Int, height: Int) -> URL?
    func imageURL(path: String?, width: Int, height: Int, serverID: String?) -> URL?
    /// Repaint what shows watch state.
    func watchStateDidChange() async
}

/// What a playback alert says for a failed start.
nonisolated enum PlaybackFailure {
    static func message(for error: Error) -> String {
        switch error as? MediaProviderError {
        case .transcodeRequired: String(localized: "This server can't stream this title to this device.")
        case .unreachable: String(localized: "Couldn't reach the server.")
        case .unauthorized: String(localized: "The server didn't accept your sign-in.")
        case .none: (error as? LocalizedError)?.errorDescription ?? String(localized: "Something went wrong starting playback.")
        default: String(localized: "Something went wrong starting playback.")
        }
    }
}
