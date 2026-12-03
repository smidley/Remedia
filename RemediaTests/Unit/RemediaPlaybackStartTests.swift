// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
import UIKit
import Network
import Combine
@testable import Remedia

/// From pressing Play to a title's first frame, and what its server is told at its end: Play does
/// not wait for artwork, a server's link is measured once in ten minutes, and a title watched at
/// its credits stays watched.
///
/// No test here asks anything of a server outside the test. A picture comes from a listener on
/// the Mac's loopback address, a link is measured against a stand-in for the shared session, and
/// a server is `StubMediaProvider`. The clip is the 40 silent seconds the player's other tests play.
@MainActor
final class RemediaPlaybackStartTests: XCTestCase {
    private var animationsWereOn = true
    private var awayQuality: String?

    override func setUp() async throws {
        try await super.setUp()
        animationsWereOn = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)   // a player a test presents is there at once
        // A server reached by a name is "away", and away plays on Auto unless the user chose otherwise.
        awayQuality = UserDefaults.standard.string(forKey: StreamingQuality.awayKey)
        UserDefaults.standard.removeObject(forKey: StreamingQuality.awayKey)
    }

    override func tearDown() async throws {
        UIView.setAnimationsEnabled(animationsWereOn)
        UserDefaults.standard.set(awayQuality, forKey: StreamingQuality.awayKey)
        try await super.tearDown()
    }

    // MARK: - What the tests play

    private func clip() throws -> URL {
        let bundle = Bundle(for: RemediaPlaybackStartTests.self)
        return try XCTUnwrap(bundle.url(forResource: "muted-subtitles", withExtension: "mkv")
            ?? bundle.url(forResource: "muted-subtitles", withExtension: "mkv", subdirectory: "Fixtures"))
    }

    private func file(_ url: URL?, seconds: TimeInterval = 40) -> MediaSource {
        MediaSource(id: "src", container: "mkv", duration: seconds, bitrate: nil, fileSize: nil, fileName: "x.mkv",
                    videoResolution: "sd", videoTracks: [], audioTracks: [], subtitleTracks: [],
                    streamKind: .directPlay, streamURL: url)
    }

    private func detail(_ item: MediaItem, _ file: MediaSource) -> MediaItemDetail {
        MediaItemDetail(item: item, tagline: nil, genres: [], studios: [], cast: [], directors: [], writers: [],
                        chapters: [], mediaSources: [file], trailerURL: nil, contentRating: nil, nextEpisode: nil,
                        collections: [])
    }

    /// A film or an episode on `server`. `backdrop` is its own wide picture and `seasonPoster` its season's poster.
    private func title(_ id: String, _ kind: MediaKind = .movie, on server: String = "jellyfin:srv", episode: Int = 1,
                       backdrop: URL? = nil, seasonPoster: URL? = nil) -> MediaItem {
        let isEpisode = kind == .episode
        return MediaItem(
            ref: MediaItemRef(providerID: server, itemID: id), kind: kind, title: id, sortTitle: nil, overview: nil,
            year: nil, runtime: 40,
            parentRef: isEpisode ? MediaItemRef(providerID: server, itemID: "season1") : nil,
            grandparentRef: isEpisode ? MediaItemRef(providerID: server, itemID: "show") : nil,
            episodeNumber: isEpisode ? episode : nil, seasonNumber: isEpisode ? 1 : nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: backdrop, thumbnail: nil, logo: nil),
            parentArtwork: seasonPoster.map { MediaArtwork(poster: $0, backdrop: nil, thumbnail: nil, logo: nil) },
            grandparentArtwork: nil)
    }

    private func eventually(within seconds: Double = 3, _ arrived: () -> Bool) async {
        for _ in 0..<Int(seconds * 50) where !arrived() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// A page in a window on the app's scene, once UIKit has told it that it appeared: a page
    /// presents nothing cleanly before that. With `opening`, what the page is asked to present
    /// is handed to `opening` and not presented: a player that never comes on screen never starts.
    private func pageOnScreen(opening: ((UIViewController) -> Void)? = nil) async throws -> UIViewController {
        final class Page: UIViewController {
            var appeared = false
            var opening: ((UIViewController) -> Void)?
            override func viewDidAppear(_ animated: Bool) {
                super.viewDidAppear(animated)
                appeared = true
            }
            override func present(_ presented: UIViewController, animated: Bool, completion: (() -> Void)? = nil) {
                guard let opening else { return super.present(presented, animated: animated, completion: completion) }
                opening(presented)
            }
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let page = Page()
        page.opening = opening
        window.rootViewController = page
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }
        await eventually { page.appeared }
        return page
    }

    private func picture() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 36), format: format).pngData { context in
            UIColor.brown.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        }
    }

    // MARK: - Play does not wait for artwork

    /// Pressing Play fetched the loading screen's backdrop beside the stream and then waited for
    /// it before the player was presented: on a server slow to send a picture, nothing was on
    /// screen for that long. The player opens while the picture is still on its way, and the
    /// picture joins its loading screen when it comes.
    func test_pressingPlay_opensThePlayer_whileItsLoadingPictureIsOnItsWay_andThePictureJoinsItWhenItComes() async throws {
        let pictures = try HeldPictures(picture: picture())
        let address = try await pictures.address()
        let wide = try XCTUnwrap(URL(string: "\(address)/Items/\(UUID().uuidString)/Images/Backdrop"))
        let server = StubMediaProvider(id: "jellyfin:play-start-\(UUID().uuidString)", kind: .jellyfin)
        MediaProviderRegistry.shared.register(server)
        let film = title("film", on: server.id, backdrop: wide)
        server.detailResult = detail(film, file(nil))
        server.streamResult = StreamInfo(source: file(nil), playSessionID: "ps", trackInfoAvailable: true)
        let page = try await pageOnScreen()
        addTeardownBlock { @MainActor in
            pictures.release()   // a start that is still waiting ends, and gives the next test its turn
            for _ in 0..<500 where ProviderPlayer.isStarting { try? await Task.sleep(for: .milliseconds(20)) }
            (page.presentedViewController as? PlayerContainerViewController)?.viewModel?.stopPlayback()
            page.dismiss(animated: false)
            MediaProviderRegistry.shared.unregister(providerID: server.id)
        }

        ProviderPlayer.play(film, fromBeginning: false, from: page, onDismiss: nil)
        await eventually(within: 2) { page.presentedViewController is PlayerContainerViewController }

        let player = try XCTUnwrap(page.presentedViewController as? PlayerContainerViewController,
                                   "Play waited for a picture its server had not sent")
        XCTAssertEqual(pictures.asked, 1, "the backdrop is asked for beside the stream, once")
        XCTAssertEqual(pictures.sent, 0, "premise: the server has not answered")
        let viewModel = try XCTUnwrap(player.viewModel)
        XCTAssertNil(viewModel.loadingArtImage, "premise: the loading screen has no picture yet")

        var told = 0   // the loading screen is SwiftUI: it draws the picture when the player publishes it
        let watching = viewModel.$loadingArtImage.dropFirst().sink { _ in told += 1 }
        pictures.release()
        await eventually { viewModel.loadingArtImage != nil }
        watching.cancel()

        XCTAssertEqual(viewModel.loadingArtImage?.cgImage?.width, 64, "the picture never joined the loading screen")
        XCTAssertEqual(told, 1, "the loading screen is told of its picture once")
        XCTAssertEqual(pictures.asked, 1, "and it was not asked for twice")
    }

    /// A backdrop the image cache already holds is on the loading screen as the player comes up,
    /// as it was: it is in hand by the time the stream is ready, and is not handed over a moment
    /// later, which would fade it in. On a real server the stream's requests take longer than the
    /// cache does, and in a test they take no time. So the film's server is reached by a name
    /// here, which has its link measured before the stream is ready, and that read is held until
    /// the picture is in hand. The page presents nothing, so the player never starts.
    func test_pressingPlay_opensThePlayerWithItsLoadingPicture_whenTheImageCacheHoldsIt() async throws {
        let pictures = try HeldPictures(picture: picture())
        pictures.release()
        let address = try await pictures.address()
        let wide = try XCTUnwrap(URL(string: "\(address)/Items/\(UUID().uuidString)/Images/Backdrop"))
        _ = await ImageCacheManager.shared.imageFullSize(for: wide)   // as a title's page leaves it
        let host = "tv-\(UUID().uuidString.lowercased()).invalid"
        let stream = try XCTUnwrap(URL(string: "http://\(host)/Videos/film/stream?static=true"))
        ProbeAnswers.serve(host, held: true)
        URLProtocol.registerClass(ProbeAnswers.self)
        let server = StubMediaProvider(id: "jellyfin:play-start-\(UUID().uuidString)", kind: .jellyfin)
        MediaProviderRegistry.shared.register(server)
        let film = title("film", on: server.id, backdrop: wide)
        server.detailResult = detail(film, file(stream))
        server.streamResult = StreamInfo(source: file(stream), playSessionID: "ps", trackInfoAvailable: true)
        var opened: [UIImage?] = []   // the loading picture of each player the page is asked to present, as it is asked
        let page = try await pageOnScreen { opened.append(($0 as? PlayerContainerViewController)?.viewModel?.loadingArtImage) }
        addTeardownBlock { @MainActor in
            ProbeAnswers.release(host)   // a start that is still waiting ends, and gives the next test its turn
            for _ in 0..<500 where ProviderPlayer.isStarting { try? await Task.sleep(for: .milliseconds(20)) }
            URLProtocol.unregisterClass(ProbeAnswers.self)
            MediaProviderRegistry.shared.unregister(providerID: server.id)
        }

        ProviderPlayer.play(film, fromBeginning: false, from: page, onDismiss: nil)
        await eventually { ProbeAnswers.requests(to: host) == 1 }
        XCTAssertEqual(ProbeAnswers.requests(to: host), 1, "premise: the stream is waiting for its link to be measured")
        // The same pictures, fetched again from here on, are behind the player's own at every step:
        // once these are in hand, the player's are.
        let later = RemediaLoadingArt(for: film.heroBackdropRequest())
        await eventually { later.inHand.0 != nil }
        XCTAssertNotNil(later.inHand.0, "premise: the cache has answered")
        XCTAssertTrue(opened.isEmpty, "premise: no player while the stream waits")
        ProbeAnswers.release(host)
        await eventually(within: 5) { !opened.isEmpty }

        XCTAssertEqual(opened.count, 1, "no player")
        XCTAssertEqual(opened.first??.cgImage?.width, 64, "a picture the cache held was not on the loading screen as the player came up")
        XCTAssertEqual(pictures.asked, 1, "the picture in the cache is not asked for again")
    }

    /// A player is made a moment after its pictures are read, since a collection's list is waited
    /// for in between, and is joined after that. A backdrop that comes in that moment is in hand
    /// by then, and it still reaches the loading screen.
    func test_aLoadingPictureThatComesAfterItWasReadForThePlayer_andBeforeThePlayerIsJoined_stillReachesIt() async throws {
        let pictures = try HeldPictures(picture: picture())
        let address = try await pictures.address()
        let wide = try XCTUnwrap(URL(string: "\(address)/Items/\(UUID().uuidString)/Images/Backdrop"))
        let film = title("film", backdrop: wide)
        let playing = file(nil)
        let playback = ProviderPlayback(
            provider: StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin), item: film, detail: detail(film, playing),
            stream: StreamInfo(source: playing, playSessionID: "ps", trackInfoAvailable: true), extras: PlaybackExtras())
        addTeardownBlock { pictures.release() }

        let art = RemediaLoadingArt(for: film.heroBackdropRequest())
        let (read, _) = art.inHand
        let player = UniversalPlayerViewModel(providerPlayback: playback, startOffset: nil, loadingArtImage: read)
        XCTAssertNil(player.loadingArtImage, "premise: the picture had not come when it was read for the player")
        pictures.release()
        await eventually { art.inHand.0 != nil }
        XCTAssertEqual(art.inHand.0?.cgImage?.width, 64, "a picture that has come is in hand, for a player made from then on")

        art.join(player)
        await eventually { player.loadingArtImage != nil }

        XCTAssertEqual(player.loadingArtImage?.cgImage?.width, 64, "a picture that came before the player was joined never reached it")
        XCTAssertEqual(pictures.asked, 1)
    }

    /// An episode's start then waited for its season's poster before it handed the stream to the
    /// engine. The poster only feeds the artwork of the item's external metadata, which nothing on
    /// the Apple TV shows: Now Playing loads its own. The episode is handed to the engine while
    /// the poster is on its way.
    ///
    /// What is waited for is that hand-over and not the first frame. This is the first title a
    /// whole run of the suite starts, and on a busy Mac the first start of a run can wait a
    /// minute and more at the engine's display step for the simulator's own system app (seen on
    /// 2026-11-15, in this test and in another branch's run). The teardown waits that out, so the
    /// tests after this one start at once.
    func test_anEpisodeStarts_whileItsSeasonsPosterIsOnItsWay() async throws {
        let pictures = try HeldPictures(picture: picture())
        let address = try await pictures.address()
        let poster = try XCTUnwrap(URL(string: "\(address)/Items/\(UUID().uuidString)/Images/Primary"))
        let episode = title("episode", .episode, seasonPoster: poster)
        let playing = file(try clip())
        let playback = ProviderPlayback(
            provider: StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin), item: episode, detail: detail(episode, playing),
            stream: StreamInfo(source: playing, playSessionID: "ps", trackInfoAvailable: true), extras: PlaybackExtras())
        let player = UniversalPlayerViewModel(providerPlayback: playback, startOffset: nil)
        XCTAssertNil(player.aetherPlayer, "premise: nothing is with the engine before the start")
        let start = Task { @MainActor in await player.startPlayback() }
        addTeardownBlock { @MainActor in
            pictures.release()   // a start that waited for the poster goes on, and is then stopped
            await start.value
            player.stopPlayback()
        }

        await eventually(within: 10) { player.aetherPlayer != nil && pictures.asked > 0 }

        XCTAssertNotNil(player.aetherPlayer, "the episode waited for its season's poster")
        XCTAssertEqual(pictures.asked, 1, "premise: the poster was asked for")
        XCTAssertEqual(pictures.sent, 0, "premise: and has not been sent")
    }

    // MARK: - One measurement of a server's link, for ten minutes

    /// With quality on Auto, which is how a server reached by a name plays unless the user chose
    /// otherwise, a title's start measures the link first: a read of the file for up to two
    /// seconds. The measurement was meant to be reused for ten minutes, but only the player's own
    /// Up Next handed one on, so every title pressed Play into a new measurement.
    func test_aServerMeasuredForOneTitle_isNotMeasuredAgainForTheNext() async throws {
        let host = "tv-\(UUID().uuidString.lowercased()).invalid"   // a name: no local address, so "away"
        let stream = try XCTUnwrap(URL(string: "http://\(host)/Videos/film/stream?static=true"))
        ProbeAnswers.serve(host)
        URLProtocol.registerClass(ProbeAnswers.self)
        addTeardownBlock { URLProtocol.unregisterClass(ProbeAnswers.self) }
        let server = StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin)
        let first = title("film1"), second = title("film2")
        server.streamResult = StreamInfo(source: file(stream), playSessionID: "ps", trackInfoAvailable: true)

        server.detailResult = detail(first, file(stream))
        let one = try await ProviderPlayback.prepare(item: first, provider: server, awaitingExtras: false)
        server.detailResult = detail(second, file(stream))
        let two = try await ProviderPlayback.prepare(item: second, provider: server, awaitingExtras: false)

        XCTAssertEqual(one.quality.choice, .auto, "premise: a server reached by a name plays on Auto")
        XCTAssertNotNil(one.quality.throughput, "premise: the first title measured the link")
        XCTAssertEqual(ProbeAnswers.requests(to: host), 1, "the second title measured the same server again")
        XCTAssertEqual(two.quality.throughput?.kbps, one.quality.throughput?.kbps, "it goes by the first title's measurement")
        XCTAssertEqual(two.quality.throughput?.at, one.quality.throughput?.at)
    }

    /// What a measurement is kept by, and for how long. The address's path and query, which hold
    /// the title and the token, are no part of it.
    func test_aMeasurement_isKeptTenMinutes_forItsOwnServer_onTheKindOfNetworkItWasTakenOn() throws {
        let host = "tv-\(UUID().uuidString.lowercased()).invalid"
        let film = try XCTUnwrap(URL(string: "https://\(host)/Videos/a/stream?ApiKey=secret"))
        let other = try XCTUnwrap(URL(string: "https://\(host)/Videos/b/stream?ApiKey=another"))
        let elsewhere = try XCTUnwrap(URL(string: "https://else-\(host)/Videos/a/stream"))
        let taken = Date()

        RemediaThroughput.keep((kbps: 20_000, at: taken), for: film)

        XCTAssertEqual(RemediaThroughput.fresh(for: other, now: taken.addingTimeInterval(599))?.kbps, 20_000,
                       "another title of the server goes by it")
        XCTAssertNil(RemediaThroughput.fresh(for: other, now: taken.addingTimeInterval(600)), "ten minutes on, the link is measured again")
        XCTAssertNil(RemediaThroughput.fresh(for: elsewhere, now: taken), "another server has a link of its own")
        XCTAssertNil(RemediaThroughput.fresh(for: nil, now: taken))
        XCTAssertEqual(RemediaThroughput.link(to: film, over: "wifi"), RemediaThroughput.link(to: other, over: "wifi"))
        XCTAssertNotEqual(RemediaThroughput.link(to: film, over: "wifi"), RemediaThroughput.link(to: film, over: "cellular"),
                          "the same server over another kind of network is another link")
        XCTAssertEqual(RemediaThroughput.link(to: film, over: "wifi"), "wifi|https://\(host):", "no path, and no token")
    }

    // MARK: - Watched at the credits stays watched

    /// A film of 40 seconds on a Jellyfin server whose credits begin `credits` seconds in, in a
    /// player. `log` holds what the server is told, in order: each report of the play session and
    /// each "watched".
    private func film(creditsAt credits: TimeInterval) throws -> (player: UniversalPlayerViewModel, log: ServerLog) {
        let log = ServerLog()
        let server = StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin)
        server.reporter = log
        log.watched = { server.markedPlayed.count }
        let film = title("film")
        let playing = file(try clip())
        let playback = ProviderPlayback(
            provider: server, item: film, detail: detail(film, playing),
            stream: StreamInfo(source: playing, playSessionID: "ps", trackInfoAvailable: true),
            extras: PlaybackExtras(markers: [PlaybackMarker(kind: .credits, start: credits, end: 39)]))
        return (UniversalPlayerViewModel(providerPlayback: playback, startOffset: nil), log)
    }

    /// `player` plays until it has marked its title watched, which it does where the credits begin.
    private func playToTheCredits(_ player: UniversalPlayerViewModel, _ log: ServerLog) async {
        let start = Task { @MainActor in await player.startPlayback() }
        addTeardownBlock { @MainActor in
            await start.value
            player.stopPlayback()
        }
        await eventually(within: 15) { log.watched() > 0 }
        player.reportPlaybackState(.playing)   // as the player's view tells the server once a title plays
    }

    /// At its credits the player marks a title watched and plays on. A Jellyfin server keeps the
    /// position of a later report as the title's resume point, on a watched title too (measured on
    /// 12.4.0: watched, a resume point at the stop's position, and listed in Continue Watching).
    /// It marks a title watched by itself only past 90%. So a title left during credits that
    /// begin before 90% is marked watched once more after its stop, which clears the position.
    func test_aTitleMarkedWatchedAtItsCredits_andLeftDuringThem_isMarkedWatchedAgainAfterItsStop() async throws {
        let (player, log) = try film(creditsAt: 3)
        await playToTheCredits(player, log)
        XCTAssertEqual(log.watched(), 1, "premise: marked watched where the credits begin")

        await player.reportFinalProgress(time: 8, duration: 40)   // left at 20%, five seconds into the credits

        XCTAssertEqual(log.events.last, "stopped(8.0) watched=1", "the stop carries the position, after the credits' mark")
        XCTAssertEqual(log.watched(), 2, "left as the stop left it: watched, with a resume point at 8 s")
    }

    /// Someone who went back into the title from its credits and left there is watching it again:
    /// the stop's position stays.
    func test_aTitleLeftBeforeThePointItWasMarkedWatchedAt_keepsItsResumePoint() async throws {
        let (player, log) = try film(creditsAt: 3)
        await playToTheCredits(player, log)

        await player.reportFinalProgress(time: 1, duration: 40)   // back before the credits

        XCTAssertEqual(log.events.last, "stopped(1.0) watched=1")
        XCTAssertEqual(log.watched(), 1, "marked watched again, which clears the place they went back to")
    }

    /// A title nobody marked watched is left as its stop leaves it.
    func test_aTitleSimplyLeftBeforeNinetyPercent_isNotMarkedWatched() async throws {
        let (player, log) = try film(creditsAt: 30)

        player.reportPlaybackState(.playing)
        await player.reportFinalProgress(time: 8, duration: 40)

        XCTAssertEqual(log.events, ["start", "stopped(8.0) watched=0"])
        XCTAssertEqual(log.watched(), 0)
    }

    /// Up Next going on to the next episode marks the one that was playing watched and then ends
    /// its play session at the playhead. That stop is a resume point again on a Jellyfin server,
    /// so the episode is marked once more after it. What is pinned is that a mark follows the
    /// stop, not how many marks there are: it holds also with the two turned round (the stop,
    /// then one mark).
    func test_theEpisodeUpNextLeaves_isMarkedWatchedAgainAfterItsStop() async throws {
        let log = ServerLog()
        let server = StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin)
        server.reporter = log
        log.watched = { server.markedPlayed.count }
        let one = title("e1", .episode, episode: 1), two = title("e2", .episode, episode: 2)
        server.childrenByParent["season1"] = [one, two]
        let player = UniversalPlayerViewModel(
            providerPlayback: ProviderPlayback(provider: server, item: one, detail: detail(one, file(nil, seconds: 1800)),
                                               stream: StreamInfo(source: file(nil), playSessionID: "ps1", trackInfoAvailable: true),
                                               extras: PlaybackExtras()),
            startOffset: nil)
        player.reportPlaybackState(.playing)
        // The next episode's stream has no address, so its start fails fast and opens no connection.
        server.detailResult = detail(two, file(nil, seconds: 1800))
        server.streamResult = StreamInfo(source: file(nil), playSessionID: "ps2", trackInfoAvailable: true)
        server.reporter = StubReporter()

        let fetched = await player.fetchNextEpisode()
        let next = try XCTUnwrap(fetched)
        await player.playEpisode(next)

        XCTAssertEqual(player.metadata.ratingKey, "e2", "premise: the next episode took over")
        let stop = try XCTUnwrap(log.events.last, "the episode's play session was never ended")
        XCTAssertTrue(stop.hasPrefix("stopped(0.0) watched="), "premise: its play session ended at the playhead (\(stop))")
        let markedByTheStop = Int(stop.split(separator: "=").last ?? "") ?? -1
        XCTAssertEqual(Set(server.markedPlayed), [one.ref], "only the episode Up Next left is marked watched")
        XCTAssertGreaterThan(server.markedPlayed.count, markedByTheStop,
                             "the stop was the last the server heard of the episode: its resume point again")
    }
}

// MARK: - Stand-ins

/// What a server is told about one title, in order: the play session's reports, each `stopped`
/// with how often the title had been marked watched by then.
private final class ServerLog: Remedia.ProgressReporter, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    /// How often the server has been told the title is watched.
    var watched: @Sendable () -> Int = { 0 }
    var events: [String] { lock.withLock { recorded } }
    private func record(_ event: String) { lock.withLock { recorded.append(event) } }
    func start(position: TimeInterval) async { record("start") }
    func progress(position: TimeInterval) async { record("progress(\(position))") }
    func paused(at position: TimeInterval) async { record("paused(\(position))") }
    func stopped(at position: TimeInterval) async { record("stopped(\(position)) watched=\(watched())") }
}

/// A server on the Mac's loopback address that keeps every request for a picture waiting until
/// `release()`, then sends the picture. It counts what it was asked and what it has sent.
nonisolated final class HeldPictures: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "remedia.tests.held-pictures")
    private let lock = NSLock()
    private var waiting: [NWConnection] = []
    private var isOpen = false
    private var askedCount = 0
    private var sentCount = 0
    private var targets: [String] = []
    private let picture: Data
    private let path = UUID().uuidString

    init(picture: Data) throws {
        self.picture = picture
        let loopback = NWParameters.tcp
        // Bound to 127.0.0.1 itself, as the speech model's stand-in is. On the wildcard socket a loopback rule
        // gives, another process on the Mac can bind 127.0.0.1 on the same port and take every connection: the
        // likeliest reading of a run in which a test's every picture request was lost before it reached here.
        loopback.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: loopback)
        listener.newConnectionHandler = { [weak self] connection in self?.take(connection) }
        listener.start(queue: queue)
    }

    deinit { listener.cancel() }

    var asked: Int { lock.withLock { askedCount } }
    var sent: Int { lock.withLock { sentCount } }
    /// What each request asked for, its path and query, in the order they came.
    var requested: [String] { lock.withLock { targets } }

    /// Where it listens, once it does, under a path of its own. The system hands a port out again, and the image
    /// cache keeps a picture by its address, on disk too, from one run to the next: in one run a test's Home had
    /// its picture though the test's server had never been asked.
    func address() async throws -> String {
        for _ in 0..<300 {
            if let port = listener.port?.rawValue, port != 0 { return "http://127.0.0.1:\(port)/\(path)" }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw URLError(.cannotConnectToHost)
    }

    /// Answers what is waiting, and everything asked from now on.
    func release() {
        let held = lock.withLock { () -> [NWConnection] in
            isOpen = true
            defer { waiting = [] }
            return waiting
        }
        held.forEach(answer)
    }

    private func take(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] request, _, _, _ in
            guard let self, request?.isEmpty == false else { return connection.cancel() }
            let goes = self.lock.withLock { () -> Bool in
                self.askedCount += 1
                if let line = String(decoding: request ?? Data(), as: UTF8.self).split(separator: "\r\n").first {
                    self.targets.append(line.split(separator: " ").dropFirst().first.map(String.init) ?? "")
                }
                if !self.isOpen { self.waiting.append(connection) }
                return self.isOpen
            }
            if goes { self.answer(connection) }
        }
    }

    private func answer(_ connection: NWConnection) {
        var reply = Data("HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nContent-Length: \(picture.count)\r\nConnection: close\r\n\r\n".utf8)
        reply.append(picture)
        lock.withLock { sentCount += 1 }
        connection.send(content: reply, completion: .contentProcessed { _ in connection.cancel() })
    }
}

/// Stands in for a server's file on the shared session, which is what measures a link: 400 KB,
/// a piece every millisecond, so the read lasts long enough to be timed. Counts the reads by host.
private final class ProbeAnswers: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var asked: [String: Int] = [:]
    private static var held: Set<String> = []
    private static var waiting: [String: [(read: ProbeAnswers, loop: CFRunLoop)]] = [:]
    private var dropped = false

    /// With `held`, a read of `host` is answered only once `release(host)` lets it go.
    static func serve(_ host: String, held holds: Bool = false) {
        lock.withLock {
            asked[host] = 0
            if holds { held.insert(host) }
        }
    }
    static func requests(to host: String) -> Int { lock.withLock { asked[host] ?? 0 } }

    /// Answers the reads of `host` that are waiting, and every later one at once.
    static func release(_ host: String) {
        let reads = lock.withLock { () -> [(read: ProbeAnswers, loop: CFRunLoop)] in
            held.remove(host)
            return waiting.removeValue(forKey: host) ?? []
        }
        for (read, loop) in reads {
            CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { read.answer(on: loop) }
            CFRunLoopWakeUp(loop)
        }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host else { return false }
        return lock.withLock { asked[host] != nil }
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host ?? ""
        let loop: CFRunLoop = CFRunLoopGetCurrent()
        let waits = Self.lock.withLock { () -> Bool in
            Self.asked[host, default: 0] += 1
            guard Self.held.contains(host) else { return false }
            Self.waiting[host, default: []].append((self, loop))
            return true
        }
        if !waits { answer(on: loop) }
    }

    /// The loading system is answered on the thread it called from, whose run loop is `loop`.
    private func answer(on loop: CFRunLoop) {
        if Self.lock.withLock({ dropped }) { return }   // a read that was given up while it waited
        let response = HTTPURLResponse(url: request.url!, statusCode: 206, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "video/x-matroska"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        send(100, on: loop)
    }

    private func send(_ pieces: Int, on loop: CFRunLoop) {
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { [self] in
            if Self.lock.withLock({ dropped }) { return }
            guard pieces > 0 else {
                client?.urlProtocolDidFinishLoading(self)
                return
            }
            client?.urlProtocol(self, didLoad: Data(repeating: 0x1A, count: 4096))
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(1)) { self.send(pieces - 1, on: loop) }
        }
        CFRunLoopWakeUp(loop)
    }

    override func stopLoading() { Self.lock.withLock { dropped = true } }
}
