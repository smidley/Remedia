// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit
import XCTest
@testable import Remedia_Vision

/// Answers nothing: the menus' tests read what a title keeps and what the player is handed.
@MainActor
private final class MenusBackend: PlayerBackend {
    func upNextPlayback(for item: TitleMetadata, quality: StreamingQuality?,
                        previous: PlaybackRequest?) async throws -> PlaybackRequest { throw MediaProviderError.notFound }
    func reloadedPlayback(of request: PlaybackRequest, quality: StreamingQuality, plan: StreamPlan?,
                          at time: TimeInterval, streams: TrackPicks?) async throws -> PlaybackRequest { request }
    func requestWithNewSubtitle(_ request: PlaybackRequest, known: Set<Int>,
                                at time: TimeInterval) async throws -> (request: PlaybackRequest, trackID: Int)? { nil }
    func reportProgress(for request: PlaybackRequest, time: TimeInterval, state: String) async -> String? { nil }
    func markWatched(_ request: PlaybackRequest) async {}
    func nextEpisode(after episode: TitleMetadata, in request: PlaybackRequest) async -> TitleMetadata? { nil }
    func stopTranscode(_ request: PlaybackRequest) async {}
    func openPlaySession(_ request: PlaybackRequest) async {}
    func selectStream(_ picks: TrackPicks, in request: PlaybackRequest) async {}
    func artworkURL(for item: TitleMetadata, kind: AppSession.ArtworkKind, width: Int, height: Int) -> URL? { nil }
    func imageURL(path: String?, width: Int, height: Int, serverID: String?) -> URL? { nil }
    func watchStateDidChange() async {}
}

@MainActor
final class VisionTrackMenusTests: XCTestCase {
    private func request(_ key: String) -> PlaybackRequest {
        PlaybackRequest(item: TitleMetadata(ratingKey: key, title: "Film"), url: URL(string: "http://127.0.0.1:9/film.mkv")!,
                        headers: [:], markers: [], serverURL: "", token: "", quality: .original, plan: .original,
                        sourceKbps: nil, mediaIndex: 0, transcodeSessionID: nil)
    }

    override func tearDown() {
        for key in ["vt-a", "vt-b"] { SubtitleDelay.setDelay(0, forKey: SubtitleDelay.key(forRatingKey: key)) }
        SubtitleDelay.setDelay(0, forKey: SubtitleDelay.key(forChannel: "vt-ch"))
        UserDefaults.standard.removeObject(forKey: AetherPlayer.AudioAdjustments.enhanceDialogueKey)
        UserDefaults.standard.removeObject(forKey: AetherPlayer.AudioAdjustments.reduceLoudSoundsKey)
        super.tearDown()
    }

    // MARK: - Subtitle Delay

    func test_theDelay_isKeptPerTitle_underTheAppleTVsKey_andEachTitleStartsWithItsOwn() async {
        SubtitleDelay.setDelay(-1.2, forKey: SubtitleDelay.key(forRatingKey: "vt-b"))
        let title = VisionPlayback(request: request("vt-a"), backend: MenusBackend())
        await title.begin()
        XCTAssertEqual(title.player.subtitleDelay, 0)

        title.stepSubtitleDelay(by: 3)
        XCTAssertEqual(title.player.subtitleDelay, 0.3, accuracy: 0.0001)
        // The Apple TV's own key: "plex:" and the rating key.
        XCTAssertEqual(SubtitleDelay.delay(forKey: "plex:vt-a"), 0.3, accuracy: 0.0001)
        title.end()

        let other = VisionPlayback(request: request("vt-b"), backend: MenusBackend())
        await other.begin()
        XCTAssertEqual(other.player.subtitleDelay, -1.2, accuracy: 0.0001)
        other.end()
    }

    func test_aDelayedLine_showsThatMuchLater() {
        let cue = AetherPlayer.SubtitleCue(id: 1, startTime: 10, endTime: 12, body: .text("Hello"), placement: nil)
        XCTAssertEqual(VisionCaptions.showing([cue], at: 10.5, delay: 0).count, 1)
        XCTAssertEqual(VisionCaptions.showing([cue], at: 10.5, delay: 1).count, 0)
        XCTAssertEqual(VisionCaptions.showing([cue], at: 12.5, delay: 1).count, 1)
        XCTAssertEqual(VisionCaptions.showing([cue], at: 9.5, delay: -1).count, 1)
    }

    // MARK: - Speed

    func test_speed_offersTheAppleTVsSet_andSetsThePlayersRate() {
        let title = VisionPlayback(request: request("vt-a"), backend: MenusBackend())
        XCTAssertEqual(VisionPlayback.speeds, [0.5, 1, 1.25, 1.5, 2])
        title.setSpeed(1.5)
        XCTAssertEqual(title.player.rate, 1.5)
        title.end()
    }

    // MARK: - Enhance Dialogue and Reduce Loud Sounds

    func test_audioAdjustments_areKept_andHandedToTheEngine() {
        let player = AetherPlayer()
        XCTAssertEqual(player.audioShapingSummary, "off")
        player.setAudioAdjustments(.init(enhanceDialogue: true, reduceLoudSounds: false))
        XCTAssertTrue(player.audioShapingSummary.contains("dialogue +6.0 dB"), player.audioShapingSummary)
        XCTAssertFalse(player.audioShapingSummary.contains("compressor"))
        player.setAudioAdjustments(.init(enhanceDialogue: false, reduceLoudSounds: true))
        XCTAssertTrue(player.audioShapingSummary.contains("compressor -30 dB 4.0:1"), player.audioShapingSummary)
        // A new player starts with them.
        XCTAssertEqual(AetherPlayer().audioAdjustments, .init(enhanceDialogue: false, reduceLoudSounds: true))
    }

    // MARK: - Track rows

    func test_trackRows_sayTheirTracksInThreeParts_asTheAppleTVs() {
        let tracks = [
            MediaTrack(id: 4, name: "English", language: "English", languageCode: "eng", codec: "eac3", channels: 6),
            MediaTrack(id: 7, name: "English", language: "English", languageCode: "eng", codec: "aac", isCommentary: true,
                       channels: 2),
        ]
        let choices = VisionTrackChoice.audio(tracks)
        XCTAssertEqual(choices.map(\.id), [4, 7])
        XCTAssertEqual(choices.map(\.row), RemediaTrackRow.audio(tracks))
        XCTAssertEqual(choices[0].row.format, ["Dolby Digital+", "5.1"])
    }
}
