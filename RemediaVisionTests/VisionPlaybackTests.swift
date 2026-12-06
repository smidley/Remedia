// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import UIKit
import XCTest
@testable import Remedia_Vision

/// A session the controller drives in place of a real title: it counts loads and keeps a clock.
@MainActor
private final class StandInSession: VisionPlaybackSession {
    var route: VisionPlaybackRoute
    var endCard: VisionEndCard?
    var onFinished: (() -> Void)?
    var changes: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
    private(set) var loads = 0
    private(set) var bound: [UIView] = []
    private(set) var ended = false
    var time: TimeInterval = 0
    var isPaused = false

    init(route: VisionPlaybackRoute = .aether) { self.route = route }

    func bind(surface: UIView) { bound.append(surface) }
    func unbind(surface: UIView) { bound.removeAll { $0 === surface } }
    func begin() async { loads += 1 }
    func pause() { isPaused = true }
    func reloadAtCurrentPosition() { loads += 1 }
    func end() { ended = true }
}

/// What the player asks of a server, answered by the test: a fallback's reload is counted.
@MainActor
private final class StandInBackend: PlayerBackend {
    var reloaded: [StreamPlan?] = []
    /// Every progress report, in order: where the title was and what it was doing.
    var reports: [(time: TimeInterval, state: String)] = []
    /// Reports and watched marks, in the order they reached the server ("watched" for a mark).
    var events: [String] = []
    /// The next episode the server names, after `nextDelay`.
    var next: TitleMetadata?
    var nextDelay: Duration = .zero
    var reloadAnswer: (PlaybackRequest) -> PlaybackRequest = { $0 }

    func upNextPlayback(for item: TitleMetadata, quality: StreamingQuality?,
                        previous: PlaybackRequest?) async throws -> PlaybackRequest { throw MediaProviderError.notFound }
    func reloadedPlayback(of request: PlaybackRequest, quality: StreamingQuality, plan: StreamPlan?,
                          at time: TimeInterval, streams: TrackPicks?) async throws -> PlaybackRequest {
        reloaded.append(plan)
        return reloadAnswer(request)
    }
    func requestWithNewSubtitle(_ request: PlaybackRequest, known: Set<Int>,
                                at time: TimeInterval) async throws -> (request: PlaybackRequest, trackID: Int)? { nil }
    func reportProgress(for request: PlaybackRequest, time: TimeInterval, state: String) async -> String? {
        reports.append((time, state))
        events.append(state)
        return nil
    }
    func markWatched(_ request: PlaybackRequest) async { events.append("watched") }
    func nextEpisode(after episode: TitleMetadata, in request: PlaybackRequest) async -> TitleMetadata? {
        try? await Task.sleep(for: nextDelay)
        return next
    }
    func stopTranscode(_ request: PlaybackRequest) async {}
    func openPlaySession(_ request: PlaybackRequest) async {}
    func selectStream(_ picks: TrackPicks, in request: PlaybackRequest) async {}
    func artworkURL(for item: TitleMetadata, kind: AppSession.ArtworkKind, width: Int, height: Int) -> URL? { nil }
    func imageURL(path: String?, width: Int, height: Int, serverID: String?) -> URL? { nil }
    func watchStateDidChange() async {}
}

@MainActor
final class VisionPlaybackTests: XCTestCase {
    private func item(_ id: String = "m1") -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: "jellyfin:srv", itemID: id),
            kind: .movie, title: id, sortTitle: nil, overview: nil, year: nil, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    private func request(_ url: String, plan: StreamPlan = .original) -> PlaybackRequest {
        PlaybackRequest(item: TitleMetadata(ratingKey: "m1", title: "Film"), url: URL(string: url)!, headers: [:],
                        markers: [], serverURL: "", token: "", quality: .original, plan: plan, sourceKbps: nil,
                        mediaIndex: 0, transcodeSessionID: nil)
    }

    /// A controller whose title is `session`, with plain views for surfaces: no engine, no server.
    private func controller(_ session: StandInSession) -> VisionPlaybackController {
        let backend = StandInBackend()
        let request = request("http://127.0.0.1:9/film.mkv")
        return VisionPlaybackController(
            prepare: { _, _ in PreparedPlayback(request: request, backend: backend, queue: nil) },
            makeSession: { _ in session },
            makeSurface: { UIView() })
    }

    private func waitUntil(_ condition: () -> Bool, timeout: TimeInterval = 20,
                           file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), "timed out", file: file, line: line)
    }

    private func playing(_ session: StandInSession) async -> VisionPlaybackController {
        let controller = controller(session)
        await controller.play(item(), fromBeginning: false)?.value
        await waitUntil { session.loads == 1 }
        return controller
    }

    func test_switchingMode_keepsTimeAndPausedState_withNoNewLoad() async {
        let session = StandInSession()
        let controller = await playing(session)
        session.time = 42
        session.isPaused = true
        XCTAssertEqual(controller.mode, .window, "a title opens in the window")
        let windowSurface = session.bound.last

        controller.switchMode()
        XCTAssertEqual(controller.mode, .cinema)
        XCTAssertFalse(session.bound.last === windowSurface, "the cinema binds a surface of its own")
        controller.switchMode()
        XCTAssertEqual(controller.mode, .window)
        XCTAssertTrue(session.bound.last === windowSurface, "back in the window, the window's surface again")
        try? await Task.sleep(for: .milliseconds(200))

        XCTAssertEqual(session.loads, 1, "a switch never loads the title again")
        XCTAssertEqual(session.time, 42, accuracy: 0.5)
        XCTAssertTrue(session.isPaused)
        XCTAssertFalse(session.ended)

        controller.cinemaFallback = .windowInDarkSpace
        let boundBefore = session.bound.count
        controller.switchMode()
        XCTAssertEqual(session.bound.count, boundBefore, "a window kept in the dark space keeps its surface")
        XCTAssertEqual(session.loads, 1)
    }

    func test_leavingTheCinema_bringsTheBrowseWindowBack() async {
        // The close button.
        let first = StandInSession()
        let controller = await playing(first)
        XCTAssertEqual(controller.claimSceneSteps().open, [.player])
        controller.switchMode()
        XCTAssertEqual(controller.wantedScenes, [.cinema], "Away: the browse and player windows go")
        let away = controller.claimSceneSteps()
        XCTAssertEqual(away.open, [.cinema])
        XCTAssertEqual(Set(away.dismiss), [.player, .browse])
        controller.close()
        XCTAssertTrue(first.ended)
        XCTAssertNil(controller.session)
        XCTAssertEqual(controller.mode, .window, "the next title opens in the window")
        let back = controller.claimSceneSteps()
        XCTAssertEqual(back.open, [.browse])
        XCTAssertEqual(back.dismiss, [.cinema])

        // The system dismisses the space: playback carries on in the window.
        let second = StandInSession()
        let other = await playing(second)
        _ = other.claimSceneSteps()
        other.switchMode()
        _ = other.claimSceneSteps()
        other.sceneDisappeared(.cinema)
        XCTAssertEqual(other.mode, .window)
        XCTAssertFalse(second.ended)
        XCTAssertEqual(other.wantedScenes, [.browse, .player])
        XCTAssertEqual(Set(other.claimSceneSteps().open), [.browse, .player])
        XCTAssertEqual(second.loads, 1)

        // A cinema that could not open leaves the title in the window.
        other.switchMode()
        other.cinemaFailedToOpen()
        XCTAssertEqual(other.mode, .window)
        XCTAssertEqual(other.wantedScenes, [.browse, .player])
    }

    func test_theCinemaGoneToTheBackground_withNoDisappear_pausesOnce_andTheSpaceIsDismissed() async {
        let session = StandInSession()
        let controller = await playing(session)
        controller.sceneAppeared(.browse)
        _ = controller.claimSceneSteps()
        controller.sceneAppeared(.player)
        controller.switchMode()
        XCTAssertEqual(controller.claimSceneSteps().open, [.cinema])
        controller.sceneAppeared(.cinema)
        let space = VisionSceneToken()
        controller.sceneShown(space.id)

        // The space went to the background (the system, the Digital Crown, the app left) and
        // SwiftUI sent no onDisappear: the backstop pauses and brings the title back to the window.
        XCTAssertTrue(controller.cinemaWentToBackground(space.id))
        XCTAssertTrue(session.isPaused, "nothing plays unseen")
        XCTAssertEqual(controller.mode, .window)
        let steps = controller.claimSceneSteps()
        XCTAssertEqual(Set(steps.open), [.browse, .player])
        XCTAssertEqual(steps.dismiss, [.cinema], "a space still up (the app only left) is dismissed too")

        // The same going told again, by onDisappear or the phase, acts no more.
        session.isPaused = false
        XCTAssertFalse(controller.sceneGone(.cinema, instance: space.id))
        XCTAssertFalse(controller.cinemaWentToBackground(space.id))
        XCTAssertFalse(session.isPaused, "paused once")
        XCTAssertEqual(controller.mode, .window)
    }

    func test_theCinemaLeftByItsOwnButton_thenGoneToTheBackground_changesNothing() async {
        let session = StandInSession()
        let controller = await playing(session)
        controller.switchMode()
        _ = controller.claimSceneSteps()
        controller.sceneAppeared(.cinema)
        let space = VisionSceneToken()
        controller.sceneShown(space.id)

        controller.switchMode()
        XCTAssertEqual(controller.claimSceneSteps().dismiss, [.cinema], "the director dismisses it")
        XCTAssertFalse(controller.cinemaWentToBackground(space.id), "the director's own close: nothing to do")
        XCTAssertFalse(controller.sceneGone(.cinema, instance: space.id))
        XCTAssertFalse(session.isPaused, "the title plays on in the window")
        XCTAssertEqual(controller.claimSceneSteps().dismiss, [], "nothing dismissed twice")
    }

    func test_aSystemDismissalOfTheCinema_pauses_andTheBrowseWindowReopensThePlayer() async {
        let session = StandInSession()
        let controller = await playing(session)
        controller.sceneAppeared(.browse)
        XCTAssertEqual(controller.claimSceneSteps().open, [.player])
        controller.sceneAppeared(.player)
        controller.switchMode()
        XCTAssertEqual(controller.claimSceneSteps().open, [.cinema])
        controller.sceneAppeared(.cinema)
        XCTAssertFalse(controller.sceneDisappeared(.player), "the director dismissed it: nothing to do")
        XCTAssertFalse(controller.sceneDisappeared(.browse))

        // The system takes the space away: the title pauses, and the windows are asked for.
        XCTAssertTrue(controller.sceneDisappeared(.cinema), "the last scene up brings back what is wanted")
        XCTAssertTrue(session.isPaused, "nothing plays unseen")
        XCTAssertFalse(session.ended)
        XCTAssertEqual(controller.mode, .window)
        XCTAssertEqual(Set(controller.claimSceneSteps().open), [.browse, .player])

        // Those opens never happened (the app went to the background). The browse window comes
        // back on a relaunch and reopens the player from what is really shown.
        XCTAssertTrue(controller.sceneAppeared(.browse))
        XCTAssertEqual(controller.claimSceneSteps().open, [.player])
        controller.sceneAppeared(.player)
        XCTAssertEqual(controller.claimSceneSteps().open, [], "nothing is opened twice")
        XCTAssertEqual(session.loads, 1)
    }

    func test_closingTheBrowseWindow_doesNotReopenIt() async {
        let session = StandInSession()
        let controller = await playing(session)
        controller.sceneAppeared(.browse)
        _ = controller.claimSceneSteps()
        controller.sceneAppeared(.player)
        XCTAssertFalse(controller.sceneDisappeared(.browse), "the director does not act on a closed browse window")
        XCTAssertFalse(session.ended, "the title plays on in its window")
        XCTAssertEqual(controller.mode, .window)
        // Closing the player window ends playback; what comes back is the browse window.
        XCTAssertFalse(controller.sceneDisappeared(.player))
        XCTAssertTrue(session.ended)
        XCTAssertEqual(controller.claimSceneSteps().open, [.browse])
    }

    func test_anASSTrack_isShownAsPlainCaptions_keepingItsPosition() {
        XCTAssertFalse(AetherPlayer.preservesASSMarkup, "no libass: the engine hands ASS over as plain text")
        // `{\pos(100,100)}Hello` on a 1000x500 script, as the engine hands it over: text and a placement.
        let cue = AetherPlayer.SubtitleCue(
            id: 1, startTime: 0, endTime: 2,
            body: .styledText([.init(text: "Hel", color: nil, isBold: false, isItalic: false, isUnderlined: false,
                                     isStruckThrough: false, fontName: nil, fontSize: nil),
                               .init(text: "lo", color: nil, isBold: true, isItalic: false, isUnderlined: false,
                                     isStruckThrough: false, fontName: nil, fontSize: nil)]),
            placement: .init(alignment: 7, position: CGPoint(x: 0.1, y: 0.2)))
        XCTAssertEqual(VisionCaptions.plainText(of: cue.body), "Hello")
        let picture = CGRect(x: 0, y: 0, width: 1000, height: 500)
        let frame = VisionCaptions.frame(for: cue.placement!, fitted: CGSize(width: 200, height: 40), in: picture)
        XCTAssertEqual(frame.minX, 100, accuracy: 0.5, "the cue's own x")
        XCTAssertEqual(frame.minY, 100, accuracy: 0.5, "the cue's own y")
        XCTAssertNil(VisionCaptions.plainText(of: .text("")))
    }

    func test_noDirectPlayURL_takesTheHLSRoute_inBothModes() async throws {
        // The server offers only its conversion: the shared plan reads it as a transcode.
        let stub = StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin)
        let conversion = MediaSource(
            id: "src", container: "ts", duration: 100, bitrate: 8_000_000, fileSize: nil, fileName: nil,
            videoResolution: "1080", videoTracks: [], audioTracks: [], subtitleTracks: [],
            streamKind: .hlsTranscode, streamURL: URL(string: "http://127.0.0.1:9/master.m3u8"))
        stub.detailResult = MediaItemDetail(
            item: item(), tagline: nil, genres: [], studios: [], cast: [], directors: [], writers: [], chapters: [],
            mediaSources: [conversion], trailerURL: nil, contentRating: nil, nextEpisode: nil, collections: [])
        stub.streamResult = StreamInfo(source: conversion, playSessionID: "ps", trackInfoAvailable: true)
        let backend = ProviderBackend(provider: stub)

        var routes: [VisionPlaybackRoute] = []
        let controller = VisionPlaybackController(
            prepare: { item, _ in
                let request = try await backend.firstPlayback(of: item, fromBeginning: false, quality: .original)
                return PreparedPlayback(request: request, backend: backend, queue: nil)
            },
            makeSession: { prepared in
                let route = VisionPlaybackRoute(plan: prepared.request.plan)
                routes.append(route)
                return StandInSession(route: route)
            },
            makeSurface: { UIView() })
        await controller.play(item(), fromBeginning: false)?.value

        XCTAssertNil(controller.playbackError)
        XCTAssertEqual(routes, [.hls])
        XCTAssertEqual(controller.route, .hls)
        controller.switchMode()
        XCTAssertEqual(controller.mode, .cinema)
        XCTAssertEqual(controller.route, .hls, "the cinema plays the same conversion")
        controller.cinemaFallback = .windowInDarkSpace
        controller.switchMode()
        controller.switchMode()
        XCTAssertEqual(controller.route, .hls)
        XCTAssertEqual(routes.count, 1, "no mode prepares the title again")
        XCTAssertEqual(VisionPlaybackRoute(plan: .original), .aether)
    }

    func test_anAetherStartupFailure_fallsBackToHLSOnce() async {
        // Nothing listens on port 9: the engine fails the file at once, and the conversion after it.
        let backend = StandInBackend()
        let conversion = request("http://127.0.0.1:9/conversion.ts",
                                 plan: .transcode(QualityDecision.highestStep(atMost: 8000)))
        backend.reloadAnswer = { _ in conversion }
        let session = VisionPlayback(request: request("http://127.0.0.1:9/film.mkv"), backend: backend)
        XCTAssertEqual(session.route, .aether)
        let begin = Task { await session.begin() }

        await waitUntil { session.route == .hls }
        XCTAssertEqual(backend.reloaded.count, 1)
        if case .transcode = backend.reloaded.first ?? nil {} else { XCTFail("the fallback asks for a conversion") }
        // The conversion fails too, and nothing falls back a second time.
        await waitUntil { if case .failed = session.player.state { true } else { false } }
        try? await Task.sleep(for: .seconds(1))
        XCTAssertEqual(backend.reloaded.count, 1, "one fallback, never a second")
        begin.cancel()
        session.end()

        // A server that will not convert answers with the file again: still one fallback, not a loop.
        let refusing = StandInBackend()
        refusing.reloadAnswer = { $0 }
        let again = VisionPlayback(request: request("http://127.0.0.1:9/film.mkv"), backend: refusing)
        let second = Task { await again.begin() }
        await waitUntil { refusing.reloaded.count == 1 }
        try? await Task.sleep(for: .seconds(2))
        XCTAssertEqual(refusing.reloaded.count, 1)
        second.cancel()
        again.end()
    }

    func test_theContentFilter_mutesALineOnScreen_withNoSpeechSource() {
        let keys = [ContentFilterManager.Keys.enabled, ContentFilterManager.Keys.profanityStrength]
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        defer { keys.forEach { UserDefaults.standard.removeObject(forKey: $0) } }
        UserDefaults.standard.set(true, forKey: ContentFilterManager.Keys.enabled)
        let session = VisionPlayback(request: request("http://127.0.0.1:9/film.mkv"), backend: StandInBackend())
        session.contentFilter.refreshSettings()
        session.filterCuesChanged([AetherPlayer.SubtitleCue(id: 1, startTime: 0.5, endTime: 3, body: .text("What the fuck"),
                                                            placement: nil)], at: 1)
        XCTAssertTrue(session.contentFilter.isFilterMuting)
        XCTAssertTrue(session.player.isMuted, "the filter silences the player")
        session.filterCuesChanged([], at: 3.5)
        XCTAssertFalse(session.player.isMuted)
        session.end()
    }

    func test_upNext_andYouMayAlsoLike_showInTheCinema() async {
        // The card's rule.
        let next = TitleMetadata(ratingKey: "e2", title: "Pilot")
        XCTAssertEqual(VisionEndCard.card(next: next, countdown: 5, dismissed: false, nearEnd: true, alsoLike: nil),
                       .upNext(title: "Pilot", countdown: 5))
        XCTAssertNil(VisionEndCard.card(next: next, countdown: nil, dismissed: false, nearEnd: false, alsoLike: nil),
                     "Up Next waits for the end")
        XCTAssertNil(VisionEndCard.card(next: next, countdown: nil, dismissed: true, nearEnd: true, alsoLike: nil))
        let pick = RemediaAlsoLike.Pick(title: item("other"), plays: item("other"), why: "Genre: Drama")
        XCTAssertEqual(VisionEndCard.card(next: nil, countdown: nil, dismissed: false, nearEnd: true, alsoLike: pick),
                       .alsoLike(title: "other", why: "Genre: Drama"))

        // The cinema shows the session's card, whichever way the cinema holds the picture.
        let session = StandInSession()
        let controller = await playing(session)
        for fallback in [VisionCinemaFallback.attachment, .windowInDarkSpace] {
            controller.cinemaFallback = fallback
            controller.switchMode()
            XCTAssertEqual(controller.mode, .cinema)
            session.endCard = .upNext(title: "Pilot", countdown: 5)
            XCTAssertEqual(controller.endCard, .upNext(title: "Pilot", countdown: 5))
            session.endCard = .alsoLike(title: "other", why: nil)
            XCTAssertEqual(controller.endCard, .alsoLike(title: "other", why: nil))
            XCTAssertTrue(controller.wantedScenes.contains(.cinema))
            XCTAssertEqual(controller.wantedScenes.contains(.player), fallback == .windowInDarkSpace,
                           "the card shows where the picture is: the attachment, or the window kept in the dark")
            controller.switchMode()
        }
    }

    func test_nothingIsOffered_afterAChosenListsLastTitle_butAFilmAloneStillOffers() {
        XCTAssertFalse(VisionPlayback.offersAlsoLike(hasQueue: true))
        XCTAssertTrue(VisionPlayback.offersAlsoLike(hasQueue: false))
    }

    func test_aPlayStillPreparing_neverStarts_onceThePlayerIsClosed() async {
        let session = StandInSession()
        let backend = StandInBackend()
        let request = request("http://127.0.0.1:9/film.mkv")
        // A preparation that does not stop when it is cancelled.
        let controller = VisionPlaybackController(
            prepare: { _, _ in
                try? await Task.sleep(for: .milliseconds(300))
                return PreparedPlayback(request: request, backend: backend, queue: nil)
            },
            makeSession: { _ in session },
            makeSurface: { UIView() })
        let task = controller.play(item())
        XCTAssertTrue(controller.isPreparing)
        // A profile switch, the time away or a sign-out closes the player.
        controller.close()
        XCTAssertFalse(controller.isPreparing, "the next play is not held up by the one that was dropped")
        await task?.value
        XCTAssertNil(controller.session, "the dropped play never starts under whoever is watching now")
        XCTAssertEqual(session.loads, 0)
    }

    /// A title with a next one in its list, and the Countdown setting off, so Up Next waits for a press.
    private func titleWithANextOne() -> VisionPlayback {
        let queue = PlayQueue(entries: [TitleMetadata(ratingKey: "e1", title: "One"), TitleMetadata(ratingKey: "e2", title: "Two")],
                              startingAt: 0)
        let session = VisionPlayback(request: request("http://127.0.0.1:9/film.mkv"), backend: StandInBackend(), queue: queue)
        session.lookUpNextEpisode()
        return session
    }

    /// The idle state a new player publishes reaches the title a turn of the main queue later.
    private func playerStateHeard() async {
        try? await Task.sleep(for: .milliseconds(100))
    }

    private func countdownOff() {
        let key = AutoplayCountdown.storageKey
        let before = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.set(AutoplayCountdown.off.rawValue, forKey: key)
        addTeardownBlock {
            if let before { UserDefaults.standard.set(before, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
    }

    func test_dismissingUpNext_overATitleThatIsOver_closesThePlayer() async {
        countdownOff()
        let playing = titleWithANextOne()
        var closed = 0
        playing.onFinished = { closed += 1 }
        playing.cancelUpNext()
        XCTAssertEqual(closed, 0, "while the title plays, Dismiss only puts the card away")
        playing.end()

        let over = titleWithANextOne()
        over.onFinished = { closed += 1 }
        await playerStateHeard()
        over.stateChanged(.ended)
        XCTAssertEqual(over.endCard, .upNext(title: "Two", countdown: nil))
        XCTAssertEqual(closed, 0)
        over.cancelUpNext()
        XCTAssertEqual(closed, 1, "Dismiss over the last frame closes the player")
        over.end()
    }

    func test_aCardThatDoesNotCountDown_overATitleThatIsOver_closesAfterItsWait() async {
        countdownOff()
        let wait = VisionPlayback.endWait
        VisionPlayback.endWait = .milliseconds(200)
        defer { VisionPlayback.endWait = wait }
        let over = titleWithANextOne()
        var closed = 0
        over.onFinished = { closed += 1 }
        await playerStateHeard()
        over.stateChanged(.ended)
        XCTAssertEqual(closed, 0)
        await waitUntil({ closed == 1 }, timeout: 5)
        over.end()
    }

    func test_aTitleClosedBeforeItsFirstFrame_keepsItsResumePoint() async {
        let backend = StandInBackend()
        var resuming = request("http://127.0.0.1:9/film.mkv")
        resuming.startTime = 1200
        let session = VisionPlayback(request: resuming, backend: backend)
        session.end()
        await waitUntil({ backend.reports.contains { $0.state == "stopped" } }, timeout: 5)
        XCTAssertEqual(backend.reports.first { $0.state == "stopped" }?.time, 1200,
                       "a title that never played is left where it was to start, not at 0")
    }

    func test_aNextTitleThatCannotBeHad_leavesThisOnePlayingAndReported() async {
        countdownOff()
        let backend = StandInBackend()   // its Up Next answer throws
        let queue = PlayQueue(entries: [TitleMetadata(ratingKey: "e1", title: "One"), TitleMetadata(ratingKey: "e2", title: "Two")],
                              startingAt: 0)
        let session = VisionPlayback(request: request("http://127.0.0.1:9/film.mkv"), backend: backend, queue: queue)
        session.lookUpNextEpisode()
        await playerStateHeard()
        session.stateChanged(.playing)
        session.playNext()
        try? await Task.sleep(for: .milliseconds(300))
        session.stateChanged(.paused)
        await waitUntil({ backend.reports.last?.state == "paused" }, timeout: 5)
        XCTAssertFalse(backend.reports.contains { $0.state == "stopped" },
                       "the title still plays: it was not reported stopped")
        session.end()
    }

    func test_aTitleThatEndsWhileItsNextEpisodeIsAskedFor_waitsForTheAnswer() async {
        countdownOff()
        let backend = StandInBackend()
        backend.next = TitleMetadata(ratingKey: "e2", title: "Two")
        backend.nextDelay = .milliseconds(400)
        let session = VisionPlayback(request: request("http://127.0.0.1:9/film.mkv"), backend: backend)
        var closed = 0
        session.onFinished = { closed += 1 }
        session.lookUpNextEpisode()
        await playerStateHeard()
        session.stateChanged(.ended)
        XCTAssertEqual(closed, 0, "the player does not close while the next episode is asked for")
        await waitUntil({ session.endCard == .upNext(title: "Two", countdown: nil) }, timeout: 5)
        XCTAssertEqual(closed, 0)
        session.end()
    }

    func test_aChannelStartedWhileATitlePrepares_isNotReplacedByIt() async {
        let session = StandInSession()
        let backend = StandInBackend()
        let request = request("http://127.0.0.1:9/film.mkv")
        let controller = VisionPlaybackController(
            prepare: { _, _ in
                try? await Task.sleep(for: .milliseconds(300))
                return PreparedPlayback(request: request, backend: backend, queue: nil)
            },
            makeSession: { _ in session },
            makeSurface: { UIView() })
        let task = controller.play(item())
        controller.playLive(UnifiedChannel(id: "c1", sourceType: .genericM3U, sourceId: "src", name: "c1"))
        XCTAssertFalse(controller.isPreparing)
        await task?.value
        XCTAssertNotNil(controller.channel, "the channel stays on")
        XCTAssertEqual(session.loads, 0, "the title that was preparing never starts")
        controller.close()
    }
    // MARK: - Watched at the credits

    private func marker(_ type: String, _ start: Int, _ end: Int) -> TitleMarker {
        TitleMarker(id: start, type: type, startTimeOffset: start * 1000, endTimeOffset: end * 1000)
    }

    private func chapter(_ title: String, at seconds: Int) -> TitleChapter {
        TitleChapter(id: nil, tag: title, index: nil, startTimeOffset: seconds * 1000, endTimeOffset: nil, thumb: nil)
    }

    /// A 100-minute film whose credits marker starts at 5000 s, before the 90% a stop is marked watched by.
    private func filmWithCredits(startingAt start: TimeInterval?, backend: StandInBackend) -> VisionPlayback {
        var item = TitleMetadata(ratingKey: "m1", title: "Film")
        item.type = "movie"
        item.duration = 6_000_000
        var request = PlaybackRequest(item: item, url: URL(string: "http://127.0.0.1:9/film.mkv")!, headers: [:],
                                      markers: [marker("credits", 5000, 5900)], serverURL: "", token: "",
                                      quality: .original, plan: .original, sourceKbps: nil, mediaIndex: 0,
                                      transcodeSessionID: nil)
        request.startTime = start
        return VisionPlayback(request: request, backend: backend)
    }

    func test_crossingTheCredits_marksTheTitleWatchedOnce() async {
        let backend = StandInBackend()
        let session = filmWithCredits(startingAt: nil, backend: backend)
        session.tick(4990)
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(backend.events.contains("watched"), "not before the credits")
        session.tick(5001)
        session.tick(5010)
        session.tick(5400)
        await waitUntil({ backend.events.contains("watched") }, timeout: 5)
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(backend.events.filter { $0 == "watched" }.count, 1, "marked once, at the credits")
        session.end()
    }

    func test_aTitleLeftPastItsCredits_isMarkedAgain_afterTheStop() async {
        let backend = StandInBackend()
        // Left at 5200 s: 87%, under the 90% a stop alone is marked watched by.
        let session = filmWithCredits(startingAt: 5200, backend: backend)
        session.tick(5001)
        await waitUntil({ backend.events.contains("watched") }, timeout: 5)
        session.end()
        await waitUntil({ backend.events.filter { $0 == "watched" }.count == 2 }, timeout: 5)
        let stop = backend.events.firstIndex(of: "stopped")
        XCTAssertNotNil(stop)
        XCTAssertEqual(backend.events.last, "watched", "the mark after the stop clears the stop's resume point")
        XCTAssertLessThan(stop ?? .max, backend.events.lastIndex(of: "watched") ?? -1)
    }

    func test_aTitleScrubbedBackBeforeItsCredits_andLeftThere_isNotMarkedAgain() async {
        let backend = StandInBackend()
        let session = filmWithCredits(startingAt: 3000, backend: backend)
        session.tick(5001)
        await waitUntil({ backend.events.contains("watched") }, timeout: 5)
        session.end()
        await waitUntil({ backend.events.contains("stopped") }, timeout: 5)
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(backend.events.filter { $0 == "watched" }.count, 1, "left before the credits: the stop is the resume point")
    }

    func test_whereTheCreditsStart_marker_thenChapter_thenAGuessForAFilm() {
        let chapters = [chapter("Chapter 1", at: 0), chapter("End Credits", at: 5500)]
        // The server's marker wins.
        XCTAssertEqual(RemediaMarkers.creditsPoint(markers: [marker("intro", 10, 60), marker("credits", 5000, 5900)],
                                                   chapters: chapters, duration: 6000, guessesAFilm: true), 5000)
        // A credits marker that reads as no end credits is the server's word: no chapter, no guess.
        XCTAssertNil(RemediaMarkers.creditsPoint(markers: [marker("credits", 100, 200)], chapters: chapters,
                                                 duration: 6000, guessesAFilm: true))
        // No marker: a chapter named for the credits.
        XCTAssertEqual(RemediaMarkers.creditsPoint(markers: [marker("intro", 10, 60)], chapters: chapters,
                                                   duration: 6000, guessesAFilm: false), 5500)
        // Nothing to go by: a film whose Up Next asks is guessed three minutes from its end.
        XCTAssertEqual(RemediaMarkers.creditsPoint(markers: [], chapters: [], duration: 6000, guessesAFilm: true), 5820)
        XCTAssertNil(RemediaMarkers.creditsPoint(markers: [], chapters: [], duration: 6000, guessesAFilm: false))
        XCTAssertNil(RemediaMarkers.creditsPoint(markers: [], chapters: [], duration: 0, guessesAFilm: true), "length unknown")
    }

    func test_aFilmWithNothingToGoBy_isMarkedThreeMinutesFromItsEnd_butAnEpisodeIsNot() async {
        func session(type: String, backend: StandInBackend) -> VisionPlayback {
            var item = TitleMetadata(ratingKey: "m1", title: "Title")
            item.type = type
            item.duration = 6_000_000
            let request = PlaybackRequest(item: item, url: URL(string: "http://127.0.0.1:9/film.mkv")!, headers: [:],
                                          markers: [], serverURL: "", token: "", quality: .original, plan: .original,
                                          sourceKbps: nil, mediaIndex: 0, transcodeSessionID: nil)
            return VisionPlayback(request: request, backend: backend)
        }
        let filmBackend = StandInBackend()
        let film = session(type: "movie", backend: filmBackend)
        film.tick(5810)
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(filmBackend.events.contains("watched"))
        film.tick(5821)
        await waitUntil({ filmBackend.events.contains("watched") }, timeout: 5)
        film.end()

        let episodeBackend = StandInBackend()
        let episode = session(type: "episode", backend: episodeBackend)
        episode.tick(5900)
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(episodeBackend.events.contains("watched"), "an episode is not guessed")
        episode.end()
    }

    func test_aCreditsChapter_marksTheTitleWatchedThere() async {
        let backend = StandInBackend()
        var item = TitleMetadata(ratingKey: "e1", title: "Episode")
        item.type = "episode"
        item.duration = 3_000_000
        item.Chapter = [chapter("Act One", at: 0), chapter("Credits", at: 2800)]
        let request = PlaybackRequest(item: item, url: URL(string: "http://127.0.0.1:9/film.mkv")!, headers: [:],
                                      markers: [], serverURL: "", token: "", quality: .original, plan: .original,
                                      sourceKbps: nil, mediaIndex: 0, transcodeSessionID: nil)
        let session = VisionPlayback(request: request, backend: backend)
        session.tick(2790)
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(backend.events.contains("watched"))
        session.tick(2801)
        await waitUntil({ backend.events.contains("watched") }, timeout: 5)
        session.end()
    }
}
