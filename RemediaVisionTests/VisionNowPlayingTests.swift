// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import MediaPlayer
import UIKit
import XCTest
@testable import Remedia_Vision

/// A session that keeps a Now Playing state the test sets, and records the commands it is given.
@MainActor
private final class RemoteSession: VisionPlaybackSession {
    var route: VisionPlaybackRoute { .aether }
    var endCard: VisionEndCard? { nil }
    var onFinished: (() -> Void)?
    var changes: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
    var nowPlaying: VisionNowPlaying.State?
    let changed = PassthroughSubject<Void, Never>()
    var nowPlayingChanges: AnyPublisher<Void, Never> { changed.eraseToAnyPublisher() }
    private(set) var commands: [String] = []

    init(_ state: VisionNowPlaying.State) { nowPlaying = state }

    func bind(surface: UIView) {}
    func unbind(surface: UIView) {}
    func begin() async {}
    func end() {}
    func play() { commands.append("play") }
    func pause() { commands.append("pause") }
    func togglePlayPause() { commands.append("toggle") }
    func skip(by seconds: Double) { commands.append("skip \(Int(seconds))") }
    func seekPosition(to seconds: Double) { commands.append("seek \(Int(seconds))") }
    func zapChannel(by offset: Int) { commands.append("zap \(offset)") }
}

@MainActor
final class VisionNowPlayingTests: XCTestCase {
    private let film = VisionNowPlaying.Item(title: "Film", artist: "2024", album: nil, artworkURL: nil, isLive: false)
    private let live = VisionNowPlaying.Item(title: "News", artist: "Channel 4", album: nil, artworkURL: nil, isLive: true)

    override func tearDown() async throws {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try await super.tearDown()
    }

    private func controller(_ session: RemoteSession) -> VisionPlaybackController {
        let controller = VisionPlaybackController(makeSurface: { UIView() })
        controller.start(session)
        return controller
    }

    /// Lets the controller's main-queue hop run.
    private func settle() async { try? await Task.sleep(for: .milliseconds(100)) }

    private var info: [String: Any] { MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:] }

    // MARK: - The info dictionary

    func test_aFilmsInfo_holdsItsTitleYearDurationElapsedAndRate() {
        let title = TitleMetadata(type: "movie", title: "Arrival", year: 2016)
        let item = VisionNowPlaying.item(title, artworkURL: nil)
        let info = VisionNowPlaying.info(.init(item: item, elapsed: 42, duration: 6960, isPlaying: true))
        XCTAssertEqual(info[MPMediaItemPropertyTitle] as? String, "Arrival")
        XCTAssertEqual(info[MPMediaItemPropertyArtist] as? String, "2016")
        XCTAssertNil(info[MPMediaItemPropertyAlbumTitle])
        XCTAssertEqual(info[MPMediaItemPropertyPlaybackDuration] as? Double, 6960)
        XCTAssertEqual(info[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double, 42)
        XCTAssertEqual(info[MPNowPlayingInfoPropertyPlaybackRate] as? Double, 1)
        XCTAssertEqual(info[MPNowPlayingInfoPropertyIsLiveStream] as? Bool, false)
    }

    func test_anEpisodesInfo_namesItsShowAndItsSeasonAndEpisode() {
        let title = TitleMetadata(type: "episode", title: "Pilot", parentIndex: 2, grandparentTitle: "The Show", index: 5)
        let info = VisionNowPlaying.info(.init(item: VisionNowPlaying.item(title, artworkURL: nil),
                                               elapsed: 0, duration: 1800, isPlaying: false))
        XCTAssertEqual(info[MPMediaItemPropertyTitle] as? String, "Pilot")
        XCTAssertEqual(info[MPMediaItemPropertyArtist] as? String, "The Show")
        XCTAssertEqual(info[MPMediaItemPropertyAlbumTitle] as? String, "S2, E5")
        XCTAssertEqual(info[MPNowPlayingInfoPropertyPlaybackRate] as? Double, 0, "paused is rate 0")
    }

    func test_aChannelsInfo_isLive_withItsProgrammeAndNoClock() {
        let channel = UnifiedChannel(id: "c1", sourceType: .genericM3U, sourceId: "src", name: "Channel 4")
        let programme = UnifiedProgram(id: "p1", channelId: "c1", title: "News",
                                       startTime: .now, endTime: .now.addingTimeInterval(1800))
        let item = VisionNowPlaying.item(channel: channel, programme: programme)
        let info = VisionNowPlaying.info(.init(item: item, elapsed: 30, duration: 3600, isPlaying: true))
        XCTAssertEqual(info[MPMediaItemPropertyTitle] as? String, "News")
        XCTAssertEqual(info[MPMediaItemPropertyArtist] as? String, "Channel 4")
        XCTAssertEqual(info[MPNowPlayingInfoPropertyIsLiveStream] as? Bool, true)
        XCTAssertNil(info[MPMediaItemPropertyPlaybackDuration], "a live stream draws a live mark, not a scrubber")
        XCTAssertNil(info[MPNowPlayingInfoPropertyElapsedPlaybackTime])
        XCTAssertEqual(VisionNowPlaying.item(channel: channel, programme: nil).title, "Channel 4")
    }

    // MARK: - The controller publishes the session

    func test_theCard_followsPauseAndSeek_andIsClearedOnClose() async {
        let session = RemoteSession(.init(item: film, elapsed: 10, duration: 100, isPlaying: true))
        let controller = controller(session)
        await settle()
        XCTAssertEqual(info[MPMediaItemPropertyTitle] as? String, "Film")
        XCTAssertEqual(info[MPNowPlayingInfoPropertyPlaybackRate] as? Double, 1)

        session.nowPlaying?.isPlaying = false
        session.nowPlaying?.elapsed = 25
        session.changed.send()
        await settle()
        XCTAssertEqual(info[MPNowPlayingInfoPropertyPlaybackRate] as? Double, 0, "a pause is rate 0")
        XCTAssertEqual(info[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double, 25)

        session.nowPlaying?.elapsed = 70
        session.changed.send()
        await settle()
        XCTAssertEqual(info[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double, 70, "a seek moves the elapsed time")

        controller.close()
        XCTAssertNil(MPNowPlayingInfoCenter.default().nowPlayingInfo)
        let center = MPRemoteCommandCenter.shared()
        XCTAssertFalse(center.playCommand.isEnabled)
        XCTAssertFalse(center.togglePlayPauseCommand.isEnabled)
        XCTAssertFalse(center.skipForwardCommand.isEnabled)
        XCTAssertFalse(center.changePlaybackPositionCommand.isEnabled)
        session.changed.send()
        await settle()
        XCTAssertNil(MPNowPlayingInfoCenter.default().nowPlayingInfo, "a closed session writes nothing")
    }

    func test_remoteCommands_reachTheSession() async {
        let session = RemoteSession(.init(item: film, elapsed: 0, duration: 100, isPlaying: true))
        let controller = controller(session)
        XCTAssertTrue(MPRemoteCommandCenter.shared().changePlaybackPositionCommand.isEnabled)
        controller.handle(.play)
        controller.handle(.pause)
        controller.handle(.togglePlayPause)
        controller.handle(.skip(-10))
        controller.handle(.seek(55))
        XCTAssertEqual(session.commands, ["play", "pause", "toggle", "skip -10", "seek 55"])
        controller.close()
        controller.handle(.play)
        XCTAssertEqual(session.commands.count, 5, "nothing reaches a closed session")
    }

    func test_liveTV_hasNoPositionCommand_andRefusesASeek() async {
        let session = RemoteSession(.init(item: live, elapsed: 0, duration: 0, isPlaying: true))
        let controller = controller(session)
        XCTAssertFalse(MPRemoteCommandCenter.shared().changePlaybackPositionCommand.isEnabled)
        XCTAssertTrue(MPRemoteCommandCenter.shared().skipBackwardCommand.isEnabled)
        controller.handle(.seek(55))
        controller.handle(.skip(30))
        XCTAssertEqual(session.commands, ["skip 30"])
        controller.close()
    }

    func test_nextAndPreviousTrack_areChannelUpAndDown_forLiveTVOnly() async {
        let channels = controller(RemoteSession(.init(item: live, elapsed: 0, duration: 0, isPlaying: true)))
        XCTAssertTrue(MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled)
        XCTAssertTrue(MPRemoteCommandCenter.shared().previousTrackCommand.isEnabled)
        channels.close()
        let filmSession = RemoteSession(.init(item: film, elapsed: 0, duration: 100, isPlaying: true))
        let controller = controller(filmSession)
        XCTAssertFalse(MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled)
        controller.handle(.channel(1))
        XCTAssertEqual(filmSession.commands, ["zap 1"], "the controller hands the step to the session")
        controller.close()
    }

    // MARK: - Off the main thread

    /// MediaPlayer asks for the picture on a queue of its own: the handler must not be the main actor's.
    func test_theArtworkHandler_runsOffTheMainThread() async {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in }
        let artwork = VisionNowPlaying.artwork(image)
        let size = await Task.detached { artwork.image(at: CGSize(width: 4, height: 4))?.size }.value
        XCTAssertEqual(size, CGSize(width: 4, height: 4))
    }

    /// A command handler MediaPlayer calls off the main thread hops there instead of trapping.
    func test_aCommandArrivingOffTheMainThread_reachesTheMainActor() async {
        let reached = expectation(description: "reached")
        await Task.detached {
            VisionNowPlaying.onMain {
                XCTAssertTrue(Thread.isMainThread)
                reached.fulfill()
            }
        }.value
        await fulfillment(of: [reached], timeout: 2)
    }
}
