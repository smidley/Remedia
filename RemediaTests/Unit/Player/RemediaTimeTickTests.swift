//
//  RemediaTimeTickTests.swift
//  RemediaTests
//
//  The `hls` route's periodic time observer runs its work in the tick itself.
//

import AVFoundation
import XCTest
@testable import Remedia

@MainActor
final class RemediaTimeTickTests: XCTestCase {

    private func viewModel() -> UniversalPlayerViewModel {
        let file = MediaSource(id: "src", container: "mkv", duration: 100, bitrate: nil, fileSize: nil, fileName: nil,
                               videoResolution: "1080", videoTracks: [], audioTracks: [], subtitleTracks: [],
                               streamKind: .hlsTranscode, streamURL: URL(string: "http://127.0.0.1:1/master.m3u8"))
        let item = JellyfinFixtures.mediaItem("m1")
        let detail = MediaItemDetail(
            item: item, tagline: nil, genres: [], studios: [], cast: [], directors: [], writers: [], chapters: [],
            mediaSources: [file], trailerURL: nil, contentRating: nil, nextEpisode: nil, collections: [])
        let playback = ProviderPlayback(
            provider: StubMediaProvider(id: "jellyfin:tick", kind: .jellyfin), item: item, detail: detail,
            stream: StreamInfo(source: file, playSessionID: "ps1", trackInfoAvailable: true), extras: PlaybackExtras())
        return UniversalPlayerViewModel(providerPlayback: playback, startOffset: nil)
    }

    /// Before, the tick only started a Task, so the time it carried reached the player a turn of
    /// the main queue later: twice a second, for the whole of a conversion's playback.
    func test_aTick_setsTheTime_beforeItReturns() {
        let vm = viewModel()
        vm.timeTick()(CMTime(seconds: 42, preferredTimescale: 600))
        XCTAssertEqual(vm.currentTime, 42, "set in the tick, not a turn later")
    }
}
