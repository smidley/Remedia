// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

@MainActor
final class PlayerVersionSelectionTests: XCTestCase {

    private func providerViewModel(picked: String?) -> UniversalPlayerViewModel {
        let source = MediaSource(id: "hd", container: "mkv", duration: 100, bitrate: nil, fileSize: nil,
                                 fileName: nil, videoResolution: "1080", videoTracks: [], audioTracks: [],
                                 subtitleTracks: [], streamKind: .directPlay,
                                 streamURL: URL(string: "http://media.local/Videos/m1/stream"))
        let item = JellyfinFixtures.mediaItem("m1")
        let detail = MediaItemDetail(
            item: item, tagline: nil, genres: [], studios: [], cast: [], directors: [], writers: [],
            chapters: [], mediaSources: [source], trailerURL: nil, contentRating: nil,
            nextEpisode: nil, collections: [])
        let playback = ProviderPlayback(
            provider: StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin), item: item, detail: detail,
            stream: StreamInfo(source: source, playSessionID: nil, trackInfoAvailable: true),
            extras: PlaybackExtras())
        return UniversalPlayerViewModel(providerPlayback: playback, startOffset: nil, preferredMediaID: picked)
    }

    func test_upNext_provider_followsThePickOnly() {
        XCTAssertEqual(providerViewModel(picked: nil).upNextVersionChoice(), .best)
        XCTAssertEqual(providerViewModel(picked: "hd").upNextVersionChoice(), .matchingTier(1080))
    }
}
