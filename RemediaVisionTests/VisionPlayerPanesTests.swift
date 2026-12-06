// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import UIKit
import XCTest
@testable import Remedia_Vision

/// Answers what the panes ask of a server: the title a queue pick asks for is recorded.
@MainActor
private final class PanesBackend: PlayerBackend {
    var askedFor: [String?] = []

    func upNextPlayback(for item: TitleMetadata, quality: StreamingQuality?,
                        previous: PlaybackRequest?) async throws -> PlaybackRequest {
        askedFor.append(item.ratingKey)
        throw MediaProviderError.notFound
    }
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
final class VisionPlayerPanesTests: XCTestCase {
    private func request(_ item: TitleMetadata = TitleMetadata(ratingKey: "m1", title: "Film"),
                         plan: StreamPlan = .original, startTime: TimeInterval? = nil) -> PlaybackRequest {
        var request = PlaybackRequest(item: item, url: URL(string: "http://127.0.0.1:9/film.mkv")!, headers: [:],
                                      markers: [], serverURL: "", token: "", quality: .original, plan: plan, sourceKbps: nil,
                                      mediaIndex: 0, transcodeSessionID: nil)
        request.startTime = startTime
        return request
    }

    private func film(_ id: String, kind: MediaKind = .movie, season: Int? = nil, episode: Int? = nil) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: "jellyfin:srv", itemID: id),
            kind: kind, title: id, sortTitle: nil, overview: nil, year: nil, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: episode, seasonNumber: season, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    private func waitUntil(_ condition: () -> Bool, timeout: TimeInterval = 10,
                           file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), "timed out", file: file, line: line)
    }

    // MARK: - Info

    func test_fromBeginning_playsATitleFromZero_resumedOrNot() async {
        for start in [nil, 1200] as [TimeInterval?] {
            let title = VisionPlayback(request: request(startTime: start), backend: PanesBackend())
            // The engine has no file here and turns the seek down at once, so the target is read as it is set.
            var targets: [TimeInterval?] = []
            let watch = title.player.$pendingSeekTarget.sink { targets.append($0) }
            title.playFromBeginning()
            await waitUntil({ targets.contains(0) })
            watch.cancel()
            title.end()
        }
    }

    // MARK: - Queue

    /// A controller that starts `items` as its queue, each as `PlaybackStart` lists it.
    private func controller(_ backend: PanesBackend, items: [MediaItem]) -> VisionPlaybackController {
        let queue = PlayQueue(entries: items.map(ProviderPlaybackMetadata.listing(item:)), startingAt: 0)
        let request = request()
        return VisionPlaybackController(
            prepare: { _, _ in PreparedPlayback(request: request, backend: backend, queue: queue) },
            makeSession: { VisionPlayback(request: $0.request, backend: $0.backend, queue: $0.queue) },
            makeSurface: { UIView() })
    }

    func test_theQueue_isTitledPlaylist_orCollection_forACollectionsFilms() async throws {
        let films = [film("f1"), film("f2"), film("f3")]

        let playlist = controller(PanesBackend(), items: films)
        let chosen = try XCTUnwrap(PlayQueue(entries: films, startingAt: 0)).playlistQueue
        await playlist.play(films[0], queue: chosen)?.value
        XCTAssertEqual(playlist.title?.queueTitle, "Playlist")
        XCTAssertEqual(playlist.title?.showsQueue, true)
        playlist.close()

        let collection = controller(PanesBackend(), items: films)
        let rows = try XCTUnwrap(PlayQueue(entries: RemediaCollectionQueue.rows(of: films), startingAt: 0))
        await collection.play(films[0], queue: rows)?.value
        XCTAssertEqual(collection.title?.queueTitle, "Collection")
        collection.close()
    }

    func test_theQueueList_marksWhatPlays_andAPickPlaysThatEntry() async throws {
        let backend = PanesBackend()
        let items = [film("f1"), film("e2", kind: .episode, season: 1, episode: 4), film("f3")]
        let player = controller(backend, items: items)
        await player.play(items[0], queue: try XCTUnwrap(PlayQueue(entries: items, startingAt: 0)).playlistQueue)?.value
        let title = try XCTUnwrap(player.title)
        XCTAssertEqual(title.queueEntries.map(\.isCurrent), [true, false, false])
        XCTAssertEqual(title.queueEntries.map(\.eyebrow), ["Watching", "S1 E4", "Movie"])
        XCTAssertEqual(title.queueEntries.map(\.title), ["f1", "e2", "f3"])

        title.playEntry(at: 2)
        await waitUntil({ backend.askedFor == ["f3"] })
        player.close()
    }

    // MARK: - A collection's films, for a film played from anywhere

    private func countdownOn() {
        let key = AutoplayCountdown.storageKey
        let before = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.set(AutoplayCountdown.tenSeconds.rawValue, forKey: key)
        addTeardownBlock {
            if let before { UserDefaults.standard.set(before, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
    }

    func test_aFilmOfACollection_playedFromATile_startsWithItsCollection_andUpNextAsks() async throws {
        countdownOn()
        let films = [film("f1"), film("f2"), film("f3")]
        let provider = StubMediaProvider(id: "jellyfin:srv")
        let set = film("set", kind: .collection)
        provider.collectionsHolding["f1"] = [set]
        provider.childrenByParent["set"] = films
        let start = request()
        let player = VisionPlaybackController(
            prepare: { _, _ in PreparedPlayback(request: start, backend: PanesBackend(), queue: nil) },
            makeSession: { VisionPlayback(request: $0.request, backend: $0.backend, queue: $0.queue) },
            makeSurface: { UIView() })
        player.collectionProvider = { _ in provider }
        await player.play(films[0])?.value
        let title = try XCTUnwrap(player.title)
        XCTAssertEqual(title.queueTitle, "Collection")
        XCTAssertTrue(title.showsQueue)
        XCTAssertEqual(title.queueEntries.map(\.title), ["f1", "f2", "f3"])

        title.lookUpNextEpisode()
        try? await Task.sleep(for: .milliseconds(100))
        title.stateChanged(.ended)
        XCTAssertEqual(title.endCard, .upNext(title: "f2", countdown: nil), "Up Next asks and waits, with the countdown on")
        player.close()
    }

    func test_aListTheViewerChose_countsDown_asItDid() async throws {
        countdownOn()
        let films = [film("f1"), film("f2")]
        let player = controller(PanesBackend(), items: films)
        await player.play(films[0], queue: try XCTUnwrap(PlayQueue(entries: films, startingAt: 0)).playlistQueue)?.value
        let title = try XCTUnwrap(player.title)
        title.lookUpNextEpisode()
        try? await Task.sleep(for: .milliseconds(100))
        title.stateChanged(.ended)
        XCTAssertEqual(title.endCard, .upNext(title: "f2", countdown: 10))
        player.close()
    }

    // MARK: - The season's episodes

    func test_anEpisodesSeason_isListedWithItsStates_andAPickPlaysThatEpisode() async throws {
        func episode(_ number: Int, played: Bool = false) -> MediaItem {
            var item = film("e\(number)", kind: .episode, season: 1, episode: number)
            item = MediaItem(ref: item.ref, kind: .episode, title: "Episode title \(number)", sortTitle: nil, overview: nil,
                             year: nil, runtime: nil, parentRef: MediaItemRef(providerID: "jellyfin:srv", itemID: "s1"),
                             grandparentRef: nil, episodeNumber: number, seasonNumber: 1, childProgress: nil,
                             userState: MediaUserState(isPlayed: played, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                             artwork: item.artwork, parentArtwork: nil, grandparentArtwork: nil)
            return item
        }
        let season = [episode(1, played: true), episode(2), episode(3), episode(4)]
        let provider = StubMediaProvider(id: "jellyfin:srv")
        provider.childrenByParent["s1"] = season
        let source = MediaSource(
            id: "src", container: "mkv", duration: 1500, bitrate: nil, fileSize: nil, fileName: nil,
            videoResolution: "1080", videoTracks: [], audioTracks: [], subtitleTracks: [],
            streamKind: .directPlay, streamURL: URL(string: "http://127.0.0.1:9/e2.mkv"))
        let detail = MediaItemDetail(
            item: season[1], tagline: nil, genres: [], studios: [], cast: [], directors: [], writers: [],
            chapters: [], mediaSources: [source], trailerURL: nil, contentRating: nil, nextEpisode: nil, collections: [])
        var item = TitleMetadata(ratingKey: "e2", title: "Episode title 2")
        item.type = "episode"
        var playing = request(item)
        playing.providerPlayback = ProviderPlayback(provider: provider, item: season[1], detail: detail,
                                                    stream: StreamInfo(source: source, playSessionID: "ps", trackInfoAvailable: true),
                                                    extras: PlaybackExtras())
        let backend = PanesBackend()
        let title = VisionPlayback(request: playing, backend: backend)
        await title.begin()
        await waitUntil({ title.showsSeason })
        XCTAssertEqual(title.seasonEntries.map(\.eyebrow), ["Watched", "Watching", "Up Next", "Episode 4"])
        XCTAssertEqual(title.seasonEntries.map(\.isCurrent), [false, true, false, false])

        title.playEpisode(season[2])
        await waitUntil({ backend.askedFor == ["e3"] })
        title.end()
    }

    func test_aFilm_orAnEpisodeInAList_hasNoSeasonList() async {
        let film = VisionPlayback(request: request(), backend: PanesBackend())
        await film.begin()
        XCTAssertFalse(film.showsSeason)
        film.end()
    }

    func test_aTitleWithNoQueue_orAQueueOfOne_offersNoQueueList() {
        let alone = VisionPlayback(request: request(), backend: PanesBackend())
        XCTAssertFalse(alone.showsQueue)
        alone.end()
        let one = VisionPlayback(request: request(), backend: PanesBackend(),
                                 queue: PlayQueue(entries: [TitleMetadata(ratingKey: "f1", title: "One")], startingAt: 0))
        XCTAssertFalse(one.showsQueue)
        one.end()
    }

    // MARK: - Details

    private func movie(videoCodec: String, audio: String) throws -> TitleMetadata {
        var movie = TitleMetadata(ratingKey: "m1", title: "Film")
        movie.type = "movie"
        let part = try JSONDecoder().decode(TitlePart.self, from: Data("""
        {"id": 1, "container": "mkv", "file": "/films/Film.mkv", "Stream": [
          {"streamType": 1, "codec": "\(videoCodec)", "DOVIPresent": true, "DOVIProfile": 7, "displayTitle": "4K DoVi"},
          {"streamType": 2, "codec": "\(audio)", "channels": 8, "language": "English"}
        ]}
        """.utf8))
        movie.Media = [TitleMedia(id: 1, duration: 7_200_000, bitrate: 40_000, width: 3840, height: 2160,
                                  aspectRatio: 1.78, audioChannels: 8, audioCodec: audio, videoCodec: videoCodec,
                                  videoResolution: "4k", container: "mkv", videoFrameRate: "24p", Part: [part])]
        return movie
    }

    private func row(_ label: String, in section: String, of sections: [PlayerMediaFacts.Section]) -> String? {
        sections.first { $0.title == section }?.rows.first { $0.label == label }?.value
    }

    func test_details_sayHowTheTitlePlaysNow_fromTheRequestAndTheEngine() throws {
        // The file through the engine: the picture as it is, TrueHD made again on the device.
        let direct = VisionPlayback(request: request(try movie(videoCodec: "hevc", audio: "truehd")), backend: PanesBackend())
        let sections = direct.detailSections(dolbyVision: .convertedTo81)
        XCTAssertEqual(sections.map(\.title), ["VIDEO", "AUDIO", "FILE"])
        XCTAssertEqual(row("Mode", in: "VIDEO", of: sections), "Direct Play")
        XCTAssertEqual(row("Dolby Vision", in: "VIDEO", of: sections), "Profile 7")
        XCTAssertEqual(row("Playing As", in: "VIDEO", of: sections), "Profile 8.1 (converted)", "the engine's word")
        XCTAssertEqual(row("Mode", in: "AUDIO", of: sections), "Direct Stream")
        XCTAssertEqual(row("Container", in: "FILE", of: sections), "MKV")
        direct.end()

        // The server's conversion of a picture it has to make again.
        let converted = VisionPlayback(request: request(try movie(videoCodec: "av1", audio: "ac3"),
                                                        plan: .transcode(QualityStep(kbps: 8000, videoResolution: "1920x1080"))),
                                       backend: PanesBackend())
        let conversion = converted.detailSections(dolbyVision: nil)
        XCTAssertEqual(row("Mode", in: "VIDEO", of: conversion), "Transcode")
        XCTAssertEqual(row("Mode", in: "AUDIO", of: conversion), "Direct Stream")
        XCTAssertNil(row("Playing As", in: "VIDEO", of: conversion))
        converted.end()
    }
}
