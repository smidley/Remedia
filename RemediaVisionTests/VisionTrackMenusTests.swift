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

/// Answers a subtitle search's reload when the test lets it, and Up Next with the title asked for.
@MainActor
private final class SearchBackend: PlayerBackend {
    var subtitleAsked = false
    var answersSubtitle = true
    var stopped: [String] = []
    let newURL = URL(string: "http://127.0.0.1:9/film-with-subtitle.mkv")!

    func upNextPlayback(for item: TitleMetadata, quality: StreamingQuality?,
                        previous: PlaybackRequest?) async throws -> PlaybackRequest {
        PlaybackRequest(item: item, url: URL(string: "http://127.0.0.1:9/\(item.ratingKey ?? "").mkv")!, headers: [:],
                        markers: [], serverURL: "", token: "", quality: .original, plan: .original, sourceKbps: nil,
                        mediaIndex: 0, transcodeSessionID: nil)
    }
    func reloadedPlayback(of request: PlaybackRequest, quality: StreamingQuality, plan: StreamPlan?,
                          at time: TimeInterval, streams: TrackPicks?) async throws -> PlaybackRequest { request }
    func requestWithNewSubtitle(_ request: PlaybackRequest, known: Set<Int>,
                                at time: TimeInterval) async throws -> (request: PlaybackRequest, trackID: Int)? {
        subtitleAsked = true
        while !answersSubtitle { try await Task.sleep(for: .milliseconds(20)) }
        let next = PlaybackRequest(item: request.item, url: newURL, headers: [:], markers: [], serverURL: "", token: "",
                                   quality: .original, plan: .original, sourceKbps: nil, mediaIndex: 0,
                                   transcodeSessionID: nil)
        return (next, 9)
    }
    func reportProgress(for request: PlaybackRequest, time: TimeInterval, state: String) async -> String? { nil }
    func markWatched(_ request: PlaybackRequest) async {}
    func nextEpisode(after episode: TitleMetadata, in request: PlaybackRequest) async -> TitleMetadata? { nil }
    func stopTranscode(_ request: PlaybackRequest) async { stopped.append(request.url.lastPathComponent) }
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

    // MARK: - Search for Subtitles

    /// A film of a stand-in server, so its title has a subtitle search, in a list of two for Up Next.
    private func searchable(_ backend: SearchBackend, provider: StubMediaProvider) -> VisionPlayback {
        let film = MediaItem(
            ref: MediaItemRef(providerID: "jellyfin:srv", itemID: "vt-a"), kind: .movie, title: "Film", sortTitle: nil,
            overview: nil, year: nil, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil,
            seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
        let source = MediaSource(
            id: "src", container: "mkv", duration: 1500, bitrate: nil, fileSize: nil, fileName: nil,
            videoResolution: "1080", videoTracks: [], audioTracks: [], subtitleTracks: [],
            streamKind: .directPlay, streamURL: URL(string: "http://127.0.0.1:9/film.mkv"))
        let detail = MediaItemDetail(
            item: film, tagline: nil, genres: [], studios: [], cast: [], directors: [], writers: [],
            chapters: [], mediaSources: [source], trailerURL: nil, contentRating: nil, nextEpisode: nil, collections: [])
        var playing = request("vt-a")
        playing.providerPlayback = ProviderPlayback(provider: provider, item: film, detail: detail,
                                                    stream: StreamInfo(source: source, playSessionID: "ps", trackInfoAvailable: true),
                                                    extras: PlaybackExtras())
        let queue = PlayQueue(entries: [TitleMetadata(ratingKey: "vt-a", title: "Film"),
                                        TitleMetadata(ratingKey: "vt-b", title: "Next")], startingAt: 0)
        return VisionPlayback(request: playing, backend: backend, queue: queue)
    }

    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(10)
        while !condition(), Date() < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), "timed out", file: file, line: line)
    }

    private let result = SubtitleSearchResult(id: "r1", title: "English", language: "English", format: "srt",
                                              isHearingImpaired: false, isForced: false)

    func test_aSubtitleFromSearch_isDownloaded_andTheTitleReloadsWithIt() async throws {
        let backend = SearchBackend(), provider = StubMediaProvider(id: "jellyfin:srv")
        let title = searchable(backend, provider: provider)
        let search = try XCTUnwrap(title.makeSubtitleSearch())
        search.start()
        await waitUntil({ search.phase == .results([]) })
        var closed = false
        search.choose(result) { closed = true }
        await waitUntil({ closed })
        XCTAssertEqual(provider.downloadedSubtitles, ["r1"])
        XCTAssertEqual(title.request.url, backend.newURL, "reloaded with the server's new subtitle")
        title.end()
    }

    func test_aSubtitleThatLandsAfterUpNext_leavesTheNextTitlePlaying() async throws {
        let backend = SearchBackend(), provider = StubMediaProvider(id: "jellyfin:srv")
        backend.answersSubtitle = false
        let title = searchable(backend, provider: provider)
        let search = try XCTUnwrap(title.makeSubtitleSearch())
        search.start()
        await waitUntil({ search.phase == .results([]) })
        search.choose(result) {}
        await waitUntil({ backend.subtitleAsked })
        title.playEntry(at: 1)
        await waitUntil({ title.request.id == TitleMetadata(ratingKey: "vt-b", title: "Next").id })
        backend.answersSubtitle = true
        await waitUntil({ search.phase == .failed })
        XCTAssertEqual(title.request.item.ratingKey, "vt-b", "the title before is not brought back")
        XCTAssertTrue(backend.stopped.contains(backend.newURL.lastPathComponent), "the answer's stream is let go")
        title.end()
    }

    // MARK: - Speed

    func test_speed_offersTheAppleTVsSet_andSetsThePlayersRate() {
        let title = VisionPlayback(request: request("vt-a"), backend: MenusBackend())
        XCTAssertEqual(VisionPlayback.speeds, [0.5, 1, 1.25, 1.5, 2])
        title.setSpeed(1.5)
        XCTAssertEqual(title.player.rate, 1.5)
        title.end()
    }

    func test_theSpeed_carriesOnToTheNextTitle_asOnTheAppleTV() async {
        let backend = SearchBackend()
        let title = searchable(backend, provider: StubMediaProvider(id: "jellyfin:srv"))
        title.setSpeed(1.5)
        title.playEntry(at: 1)
        await waitUntil({ title.request.item.ratingKey == "vt-b" })
        try? await Task.sleep(for: .milliseconds(200))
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
