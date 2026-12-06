// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import CoreGraphics
import XCTest
@testable import Remedia_Vision

/// The server's trickplay for a test: every picture asked for is held until `release`, and each is
/// as wide as the second it was asked for, so a test can tell which one it got.
@MainActor
private final class HeldSheets: ScrubPreviewSource {
    private(set) var asked: [Double] = []
    private var held = true
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func image(at seconds: Double) async -> CGImage? {
        asked.append(seconds)
        if held { await withCheckedContinuation { waiting.append($0) } }
        return picture(width: Int(seconds))
    }

    func release() {
        held = false
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

private func picture(width: Int) -> CGImage? {
    CGContext(data: nil, width: max(width, 1), height: 1, bitsPerComponent: 8, bytesPerRow: 0,
              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
}

@MainActor
final class VisionPlayerTimelineTests: XCTestCase {
    private func waitUntil(_ condition: () -> Bool, timeout: TimeInterval = 5,
                           file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), "timed out", file: file, line: line)
    }

    private func mediaItem() -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: "jellyfin:srv", itemID: "m1"),
            kind: .movie, title: "m1", sortTitle: nil, overview: nil, year: nil, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    /// The playback of a Jellyfin title on `provider`, with `chapters` in its details.
    private func playback(_ provider: StubMediaProvider, chapters: [MediaChapter] = []) -> ProviderPlayback {
        let source = MediaSource(
            id: "src", container: "mkv", duration: 6000, bitrate: nil, fileSize: nil, fileName: nil,
            videoResolution: "1080", videoTracks: [], audioTracks: [], subtitleTracks: [],
            streamKind: .directPlay, streamURL: URL(string: "http://127.0.0.1:9/film.mkv"))
        let detail = MediaItemDetail(
            item: mediaItem(), tagline: nil, genres: [], studios: [], cast: [], directors: [], writers: [],
            chapters: chapters, mediaSources: [source], trailerURL: nil, contentRating: nil, nextEpisode: nil,
            collections: [])
        return ProviderPlayback(provider: provider, item: mediaItem(), detail: detail,
                                stream: StreamInfo(source: source, playSessionID: "ps", trackInfoAvailable: true),
                                extras: PlaybackExtras())
    }

    private func session(chapters: [TitleChapter]?, playback: ProviderPlayback? = nil) -> VisionPlayback {
        var item = TitleMetadata(ratingKey: "m1", title: "Film")
        item.type = "movie"
        item.duration = 6_000_000
        item.Chapter = chapters
        var request = PlaybackRequest(item: item, url: URL(string: "http://127.0.0.1:9/film.mkv")!, headers: [:],
                                      markers: [], serverURL: "", token: "", quality: .original, plan: .original,
                                      sourceKbps: nil, mediaIndex: 0, transcodeSessionID: nil)
        request.providerPlayback = playback
        return VisionPlayback(request: request, backend: NoBackend())
    }

    /// A chapter as the server's details make one: it ends where the next starts, the last with the title.
    private func chapter(_ name: String?, at seconds: Int, to end: Int?, index: Int) -> TitleChapter {
        TitleChapter(id: nil, tag: name, index: index, startTimeOffset: seconds * 1000,
                     endTimeOffset: end.map { $0 * 1000 }, thumb: nil)
    }

    // MARK: - Chapters

    func test_chapters_areListedFromTheTitlesMetadata_withTheServersImages_andAPickSeeksThere() async {
        let image = URL(string: "http://127.0.0.1:9/chapter2.jpg")!
        let provider = StubMediaProvider(id: "jellyfin:srv")
        let playback = playback(provider, chapters: [
            MediaChapter(id: "1", title: "Opening", start: 0, end: nil, thumbnailURL: nil),
            MediaChapter(id: "2", title: nil, start: 600, end: nil, thumbnailURL: image),
            MediaChapter(id: "3", title: "Finale", start: 5000, end: nil, thumbnailURL: nil),
        ])
        let session = session(chapters: [chapter("Opening", at: 0, to: 600, index: 1), chapter(nil, at: 600, to: 5000, index: 2),
                                         chapter("Finale", at: 5000, to: nil, index: 3)], playback: playback)
        XCTAssertEqual(session.chapters.map(\.name), ["Opening", "Chapter 2", "Finale"], "a chapter with no name is numbered")
        XCTAssertEqual(session.chapters.map(\.start), [0, 600, 5000])
        XCTAssertEqual(session.chapters.map(\.imageURL), [nil, image, nil], "the server's image, where it gives one")
        XCTAssertTrue(session.showsChapters)
        XCTAssertEqual(session.playingChapter(at: 700), 1)
        XCTAssertEqual(session.playingChapter(at: 5999), 2)

        // The engine has no file here and turns the seek down at once, so the target is read as it is set.
        var targets: [TimeInterval?] = []
        let watch = session.player.$pendingSeekTarget.sink { targets.append($0) }
        session.playChapter(session.chapters[2])
        await waitUntil({ targets.contains(5000) })
        watch.cancel()
        session.end()
    }

    func test_aTitleWithNoChapters_offersNoChapterList() {
        let none = session(chapters: nil)
        XCTAssertFalse(none.showsChapters)
        XCTAssertNil(none.playingChapter(at: 10))
        none.end()
        let empty = session(chapters: [])
        XCTAssertFalse(empty.showsChapters)
        empty.end()
    }

    // MARK: - Scrub pictures

    func test_whileAPictureIsOnItsWay_onlyTheNewestStepIsAskedForNext() async {
        let sheets = HeldSheets()
        let provider = StubMediaProvider(id: "jellyfin:srv")
        provider.scrubSource = sheets
        var engineAsked: [TimeInterval] = []
        let scrub = VisionScrubPicture(engineFrame: { engineAsked.append($0); return nil })
        let playback = playback(provider)
        scrub.want(10, for: playback, engine: true)
        await waitUntil({ sheets.asked == [10] })
        scrub.want(20, for: playback, engine: true)
        scrub.want(30, for: playback, engine: true)
        sheets.release()
        await waitUntil({ scrub.picture?.width == 30 })
        XCTAssertEqual(sheets.asked, [10, 30], "the step passed over is never asked for")
        XCTAssertTrue(engineAsked.isEmpty, "the server's trickplay, not the engine's frame")
        scrub.stop()
        XCTAssertNil(scrub.picture, "a scrub that is over shows no picture")
    }

    func test_aPictureThatLandsAfterTheScrubIsOver_isNotShown() async {
        let sheets = HeldSheets()
        let provider = StubMediaProvider(id: "jellyfin:srv")
        provider.scrubSource = sheets
        let scrub = VisionScrubPicture(engineFrame: { _ in nil })
        scrub.want(10, for: playback(provider), engine: true)
        await waitUntil({ sheets.asked == [10] })
        scrub.stop()
        sheets.release()
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(scrub.picture)
    }

    func test_withNoTrickplay_theEnginesFrameIsShown() async {
        let provider = StubMediaProvider(id: "jellyfin:srv")
        var engineAsked: [TimeInterval] = []
        let scrub = VisionScrubPicture(engineFrame: { engineAsked.append($0); return picture(width: Int($0)) })
        scrub.want(42, for: playback(provider), engine: true)
        await waitUntil({ scrub.picture?.width == 42 })
        XCTAssertEqual(engineAsked, [42])
        scrub.stop()
        // A title with no server playback goes straight to the engine.
        scrub.want(7, for: nil, engine: true)
        await waitUntil({ scrub.picture?.width == 7 })
        scrub.stop()
    }

    func test_thePicturesBoxShows_fromTheFirstStep_untilTheDragIsLetGo() {
        let scrub = VisionScrubPicture(engineFrame: { _ in nil })
        XCTAssertFalse(scrub.isShowing)
        scrub.want(10, for: nil, engine: true)
        XCTAssertTrue(scrub.isShowing)
        scrub.want(25, for: nil, engine: true)
        XCTAssertEqual(scrub.time, 25, "the picture stands over the time dragged to")
        scrub.stop()
        XCTAssertFalse(scrub.isShowing, "let go: gone at once, before the seek lands")
    }

    func test_onAServerConversion_theEngineIsNotAskedForAFrame() async {
        let provider = StubMediaProvider(id: "jellyfin:srv")
        var engineAsked: [TimeInterval] = []
        let scrub = VisionScrubPicture(engineFrame: { engineAsked.append($0); return picture(width: 1) })
        scrub.want(42, for: playback(provider), engine: false)
        scrub.want(43, for: nil, engine: false)
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(engineAsked.isEmpty, "a conversion has no frames of the engine's")
        XCTAssertNil(scrub.picture)
        scrub.stop()
    }

    func test_anEngineFrameThatLandsAfterTheScrubIsOver_isNotShown() async {
        var gate: CheckedContinuation<Void, Never>?
        let scrub = VisionScrubPicture(engineFrame: { seconds in
            await withCheckedContinuation { gate = $0 }
            return picture(width: Int(seconds))
        })
        scrub.want(5, for: nil, engine: true)
        await waitUntil({ gate != nil })
        scrub.stop()
        gate?.resume()
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(scrub.picture)
    }
}

/// A backend that answers nothing: the chapter tests never reach the server.
@MainActor
private final class NoBackend: PlayerBackend {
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
