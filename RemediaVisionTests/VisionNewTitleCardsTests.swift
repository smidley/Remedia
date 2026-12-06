// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import XCTest
@testable import Remedia_Vision

@MainActor
private final class StandInSession: VisionPlaybackSession {
    var route: VisionPlaybackRoute = .aether
    var endCard: VisionEndCard?
    var onFinished: (() -> Void)?
    var changes: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
    private(set) var loads = 0
    func bind(surface: UIView) {}
    func unbind(surface: UIView) {}
    func begin() async { loads += 1 }
    func pause() {}
    func reloadAtCurrentPosition() {}
    func end() {}
}

@MainActor
final class VisionNewTitleCardsTests: XCTestCase {
    private func card(_ name: String) -> RemediaNewTitleCard {
        RemediaNewTitleCard(kind: .film, name: name, line: "Movie · 2026", picture: nil)
    }

    private func until(_ what: String, timeout: TimeInterval = 10, _ condition: () -> Bool,
                       file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), what, file: file, line: line)
    }

    private func presenter(_ may: @escaping () -> Bool) -> VisionNewTitleCardPresenter {
        let presenter = VisionNewTitleCardPresenter()
        presenter.mayShow = may
        presenter.stay = .milliseconds(300)
        addTeardownBlock { @MainActor in presenter.clear() }
        return presenter
    }

    func test_withReduceMotion_aCardIsSimplyThere_andGone() {
        XCTAssertNil(VisionNewTitleCardPresenter.animation(reduced: true), "no fade or slide with Reduce Motion")
        XCTAssertNotNil(VisionNewTitleCardPresenter.animation(reduced: false))
    }

    func test_aCard_isShownForItsStay_andGoes_andTheNextHasItsTurn() async {
        let presenter = presenter { true }
        presenter.show([card("Low Tide"), card("Old Harbor")])
        await until("the first card comes") { presenter.shown?.card.name == "Low Tide" }
        await until("then the next") { presenter.shown?.card.name == "Old Harbor" }
        await until("and it goes") { presenter.shown == nil }
        XCTAssertEqual(presenter.waiting, [])
    }

    func test_whileAPlayerHasTheScreen_cardsWait_andComeWhenToldAgain() async throws {
        var may = false
        let presenter = presenter { may }
        presenter.show([card("Low Tide")])
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(presenter.shown, "nothing over a player")
        XCTAssertEqual(presenter.waiting.map(\.name), ["Low Tide"], "the card waits")
        may = true
        presenter.show([])
        await until("its turn comes with a page back") { presenter.shown?.card.name == "Low Tide" }
    }

    func test_aCardOnScreen_goesAtOnce_whenAPlayerTakesTheScreen_andTheOnesBehindWait() async throws {
        var may = true
        let presenter = presenter { may }
        presenter.stay = .seconds(30)
        presenter.show([card("Low Tide"), card("Old Harbor")])
        await until("a card is up") { presenter.shown?.card.name == "Low Tide" }
        may = false
        await until("it goes at once", timeout: 1) { presenter.shown == nil }
        XCTAssertEqual(presenter.waiting.map(\.name), ["Old Harbor"])
    }

    func test_noMoreThanThreeWait_theOldestGiveWay() {
        let presenter = presenter { false }
        presenter.show(["a", "b", "c", "d"].map(card))
        XCTAssertEqual(presenter.waiting.map(\.name), ["b", "c", "d"])
        presenter.clear()
        XCTAssertEqual(presenter.waiting, [])
    }

    func test_aPictureThatIsSlow_isNotWaitedFor() async {
        let presenter = presenter { true }
        presenter.patience = .milliseconds(100)
        presenter.picture = { _ in try? await Task.sleep(for: .seconds(30)); return nil }
        presenter.show([RemediaNewTitleCard(kind: .film, name: "Low Tide", line: "", picture: URL(string: "https://p.invalid/a.jpg"))])
        await until("the card comes without it", timeout: 2) { presenter.shown?.card.name == "Low Tide" }
    }

    func test_theWiredLook_takesNoLook_whileWhosWatchingIsUp_orAPlayerHasTheScreen_andCardsShowOnlyWhenSwitchedOn() {
        let look = RemediaNewTitlesLook(), cards = RemediaNewTitleCards(center: NotificationCenter())
        let presenter = VisionNewTitleCardPresenter()
        var asking = false, playing = false
        VisionNewTitles.wire(look: look, cards: cards, presenter: presenter, browse: BrowseStore(), refresh: {},
                             asking: { asking }, playing: { playing })
        look.server = {
            JellyfinProvider(serverID: "srv", displayName: "NAS", userID: "u1",
                             client: JellyfinClient(baseURL: URL(string: "https://jellyfin.invalid")!, token: "tok",
                                                    transport: { _ in throw URLError(.notConnectedToInternet) }))
        }
        let inFront = HostPlatform.isForeground()
        XCTAssertEqual(look.mayLook(), inFront, "a page on screen: a look as the app is in front")
        asking = true
        XCTAssertFalse(look.mayLook(), "Who's Watching is up")
        XCTAssertFalse(cards.mayShow())
        XCTAssertFalse(presenter.mayShow())
        asking = false
        playing = true
        XCTAssertFalse(look.mayLook(), "a player has the screen")
        XCTAssertFalse(presenter.mayShow())
        playing = false
        let saved = RemediaNewTitleCards.isSwitchedOn
        defer { RemediaNewTitleCards.isSwitchedOn = saved }
        RemediaNewTitleCards.isSwitchedOn = false
        XCTAssertFalse(presenter.mayShow(), "switched off")
        RemediaNewTitleCards.isSwitchedOn = true
        XCTAssertEqual(presenter.mayShow(), inFront)
    }

    func test_theWiredCards_showOnThePresenter_andForgettingTakesThemOff() {
        let look = RemediaNewTitlesLook(), cards = RemediaNewTitleCards(center: NotificationCenter())
        let presenter = VisionNewTitleCardPresenter()
        VisionNewTitles.wire(look: look, cards: cards, presenter: presenter, browse: BrowseStore(), refresh: {},
                             asking: { false }, playing: { false })
        cards.present([card("Low Tide")])
        XCTAssertEqual(presenter.waiting.map(\.name), ["Low Tide"], "a card goes to the window's presenter")
        look.forget()
        XCTAssertEqual(presenter.waiting, [], "a switch of profile takes it off")
    }

    func test_thePlayerWindowOrTheCinema_isAPlayerOnScreen() async {
        let session = StandInSession()
        let request = PlaybackRequest(item: TitleMetadata(ratingKey: "m1", title: "Film"), url: URL(string: "http://127.0.0.1:9/f.mkv")!,
                                      headers: [:], markers: [], serverURL: "", token: "", quality: .original, plan: .original,
                                      sourceKbps: nil, mediaIndex: 0, transcodeSessionID: nil)
        let playback = VisionPlaybackController(prepare: { _, _ in PreparedPlayback(request: request, backend: NoBackend(), queue: nil) },
                                                makeSession: { _ in session }, makeSurface: { UIView() })
        playback.collectionProvider = { _ in nil }
        let multiview = VisionMultiview()
        XCTAssertFalse(VisionNewTitles.isPlaying(playback, multiview))
        let item = MediaItem(
            ref: MediaItemRef(providerID: "jellyfin:srv", itemID: "m1"),
            kind: .movie, title: "m1", sortTitle: nil, overview: nil, year: nil, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
        await playback.play(item)?.value
        await until("the title plays") { session.loads == 1 }
        XCTAssertTrue(VisionNewTitles.isPlaying(playback, multiview), "a title has the screen")
        playback.close()
        XCTAssertFalse(VisionNewTitles.isPlaying(playback, multiview), "a page is back")
    }
}

/// A server that is never asked anything in these tests.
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
