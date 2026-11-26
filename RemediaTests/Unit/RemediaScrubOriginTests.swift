// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaScrubOriginTests.swift
//  Remedia
//
//  While a title is scrubbed, a small hollow tick on the seek bar says where the film is: the place
//  Back returns to. It stays put while the scrub moves, either way, and goes when the scrub is over,
//  however it ends. Select in a scrub plays from the scrubbed time, also when the scrub began on a
//  paused title. Back puts the scrub away and leaves the film as it is: paused where it was paused,
//  or playing on.
//
//  The first tests are of the rule. The next draw the player's own bar, 1,760 pt wide as both players
//  lay it out, in no window: off screen the bar lays itself out at once, with no motion. The last two
//  play the 40-second fixture in the engine, in the app's own player, with its sound off.
//  Nothing here signs in to anything.
//

import UIKit
import XCTest
@testable import Remedia

/// A button of the remote, as a page is handed one.
private final class RemotePress: UIPress {
    private let pressed: UIPress.PressType
    init(_ type: UIPress.PressType) {
        pressed = type
        super.init()
    }
    override var type: UIPress.PressType { pressed }
}

/// A page that says when UIKit has told it that it appeared: only then can it present another.
private final class Host: UIViewController {
    private(set) var appeared = false
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        appeared = true
    }
}

@MainActor
final class RemediaScrubOriginTests: XCTestCase {

    /// A film's length here, in seconds, and the bar's width, in points.
    private let length: TimeInterval = 6000
    private let width: CGFloat = 1760

    // MARK: The rule

    func test_theTick_standsWhereTheFilmIs_whileTheScrubIsElsewhere() {
        let ahead = RemediaScrubOrigin.frame(filmAt: 700, scrubAt: 1000, centerY: 10, in: width, scrubbing: true, ring: false)
        XCTAssertEqual(ahead, CGRect(x: 697, y: -2, width: 6, height: 24))

        // The scrub the other way: the tick is where it was.
        let behind = RemediaScrubOrigin.frame(filmAt: 700, scrubAt: 80, centerY: 10, in: width, scrubbing: true, ring: false)
        XCTAssertEqual(behind, ahead)
    }

    func test_noTick_withNoScrub_andNoneWhereTheRingMarksTheFilmItself() {
        XCTAssertNil(RemediaScrubOrigin.frame(filmAt: 700, scrubAt: 1000, centerY: 10, in: width, scrubbing: false, ring: false))
        // A jog on the clickpad's ring draws a hollow circle where the film is, and wants no second mark.
        XCTAssertNil(RemediaScrubOrigin.frame(filmAt: 700, scrubAt: 1000, centerY: 10, in: width, scrubbing: true, ring: true))
        XCTAssertNil(RemediaScrubOrigin.frame(filmAt: 0, scrubAt: 0, centerY: 10, in: 0, scrubbing: true, ring: false))
    }

    func test_noTick_whileTheNeedleStandsOnIt() {
        // A scrub begins where the film is. Until it is clear of that place the needle alone marks it.
        for scrub in [700, 703, 705.9, 694.1] as [CGFloat] {
            XCTAssertNil(RemediaScrubOrigin.frame(filmAt: 700, scrubAt: scrub, centerY: 10, in: width, scrubbing: true, ring: false),
                         "a tick under a needle at \(scrub)")
        }
        for scrub in [706, 694] as [CGFloat] {
            XCTAssertNotNil(RemediaScrubOrigin.frame(filmAt: 700, scrubAt: scrub, centerY: 10, in: width, scrubbing: true, ring: false),
                            "no tick with the needle at \(scrub)")
        }
    }

    func test_atEitherEnd_theTickStaysOnTheBar() {
        let first = RemediaScrubOrigin.frame(filmAt: 0, scrubAt: 400, centerY: 10, in: width, scrubbing: true, ring: false)
        XCTAssertEqual(first?.minX, 0)
        let last = RemediaScrubOrigin.frame(filmAt: width, scrubAt: 400, centerY: 10, in: width, scrubbing: true, ring: false)
        XCTAssertEqual(last?.maxX, width)
    }

    // MARK: The bar

    /// The player's bar as both players lay it out, in no window.
    private func bar() -> PlayerProgressBarView {
        let bar = PlayerProgressBarView(frame: CGRect(x: 0, y: 0, width: width, height: 72))
        bar.layoutIfNeeded()
        return bar
    }

    private func draw(_ bar: PlayerProgressBarView, filmAt film: TimeInterval, scrubAt scrub: TimeInterval? = nil, ring: Bool = false) {
        bar.update(currentTime: film, duration: length, isScrubbing: scrub != nil, scrubTime: scrub ?? 0,
                   scrubThumbnail: nil, markers: [], chapters: [], isWheelScrubbing: ring)
    }

    /// Where a time of the film is on the bar.
    private func place(of time: TimeInterval) -> CGFloat { width * CGFloat(time / length) }

    func test_aScrub_putsAHollowTickWhereTheFilmIs_andItStaysWhileTheScrubMovesEitherWay() {
        let bar = bar(), tick = bar.remediaOrigin
        draw(bar, filmAt: 2538)
        XCTAssertTrue(tick.isHidden, "a tick with no scrub")

        draw(bar, filmAt: 2538, scrubAt: 3300)
        XCTAssertFalse(tick.isHidden, "no tick while the scrub is ahead of the film")
        XCTAssertTrue(tick.superview === bar)
        XCTAssertEqual(tick.frame.midX, place(of: 2538), accuracy: 0.01)
        XCTAssertEqual(tick.frame.size, CGSize(width: 6, height: 24))
        // Hollow: a white line round nothing.
        XCTAssertEqual(tick.layer.borderWidth, 2)
        XCTAssertEqual(tick.layer.borderColor, UIColor.white.cgColor)
        XCTAssertTrue(tick.backgroundColor == nil || tick.backgroundColor == .clear, "the tick is filled")
        // It takes no press and no focus, and stands on the track, over the row of times.
        XCTAssertFalse(tick.isUserInteractionEnabled)
        XCTAssertFalse(tick.canBecomeFocused)
        XCTAssertTrue(tick.isAccessibilityElement == false)
        XCTAssertLessThan(tick.frame.maxY, 27, "the tick reaches into the times under the track")

        let stood = tick.frame
        draw(bar, filmAt: 2538, scrubAt: 5400)
        XCTAssertEqual(tick.frame, stood, "the tick moved with a scrub further on")
        draw(bar, filmAt: 2538, scrubAt: 600)
        XCTAssertEqual(tick.frame, stood, "the tick moved with a scrub back past it")
        XCTAssertFalse(tick.isHidden, "no tick while the scrub is behind the film")
    }

    func test_theTick_followsAFilmThatPlaysOnUnderItsScrub() {
        let bar = bar(), tick = bar.remediaOrigin
        draw(bar, filmAt: 2538, scrubAt: 3300)
        draw(bar, filmAt: 2598, scrubAt: 3300)   // a minute on, and the scrub where it was
        XCTAssertEqual(tick.frame.midX, place(of: 2598), accuracy: 0.01, "the tick is not where the film is, which is where Back returns to")
    }

    func test_theTick_goesWithItsScrub_andTheNextScrubHasItsOwn() {
        let bar = bar(), tick = bar.remediaOrigin
        draw(bar, filmAt: 2538, scrubAt: 3300)
        XCTAssertFalse(tick.isHidden)

        draw(bar, filmAt: 3300)   // confirmed: the film is where the scrub was
        XCTAssertTrue(tick.isHidden, "the tick stayed after its scrub was confirmed")
        draw(bar, filmAt: 3300, scrubAt: 900)
        XCTAssertFalse(tick.isHidden)
        XCTAssertEqual(tick.frame.midX, place(of: 3300), accuracy: 0.01, "the next scrub's tick is the last one's")

        draw(bar, filmAt: 3300)   // put away: the film is where it was
        XCTAssertTrue(tick.isHidden, "the tick stayed after its scrub was put away")
    }

    func test_noTick_onTheRing_norOnABarThatIsReset() {
        let bar = bar(), tick = bar.remediaOrigin
        draw(bar, filmAt: 2538, scrubAt: 3300, ring: true)
        XCTAssertTrue(tick.isHidden, "a tick beside the ring's own hollow circle")

        draw(bar, filmAt: 2538, scrubAt: 3300)
        XCTAssertFalse(tick.isHidden)
        bar.resetFilmstrip()   // the next title
        XCTAssertTrue(tick.isHidden, "the tick of the title before")

        draw(bar, filmAt: 2538, scrubAt: 3300)
        XCTAssertFalse(tick.isHidden)
        bar.setSkeleton(true)   // a title that loads
        XCTAssertTrue(tick.isHidden, "a tick on a bar with no title yet")
    }

    /// Live TV's player draws on the same bar. A channel is scrubbed only while it is paused, so its tick is
    /// where the paused picture is.
    func test_onLiveTV_theTickIsWhereThePausedPictureIs() {
        let bar = bar(), tick = bar.remediaOrigin
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func drawLive(scrubAt scrub: TimeInterval?) {
            bar.updateLiveTimeline(startTime: start, currentTime: start.addingTimeInterval(600), endTime: start.addingTimeInterval(1800),
                                   liveEdgeTime: start.addingTimeInterval(900), scrubTime: scrub.map(start.addingTimeInterval))
        }
        drawLive(scrubAt: nil)
        XCTAssertTrue(tick.isHidden)
        drawLive(scrubAt: 300)
        XCTAssertFalse(tick.isHidden, "no tick on a scrubbed channel")
        XCTAssertEqual(tick.frame.midX, width / 3, accuracy: 0.01)
        drawLive(scrubAt: nil)
        XCTAssertTrue(tick.isHidden)
    }

    // MARK: The player

    private typealias StartedTitle = (window: UIWindow, page: PlayerContainerViewController, player: UniversalPlayerViewModel,
                                      bar: PlayerProgressBarView)

    /// Waits until `arrived`, `seconds` at most, and keeps `window` key meanwhile: the app's own window takes
    /// key back now and then, and focus goes with it.
    private func eventually(in window: UIWindow, within seconds: TimeInterval = 3, _ arrived: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !arrived(), Date() < end {
            if !window.isKeyWindow { window.makeKey() }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private func views<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        ((root as? T).map { [$0] } ?? []) + root.subviews.flatMap { views(type, in: $0) }
    }

    /// The app's own player, on screen and key, playing the 40-second fixture.
    private func startedTitle() async throws -> StartedTitle {
        let bundle = Bundle(for: RemediaScrubOriginTests.self)
        let clip = try XCTUnwrap(bundle.url(forResource: "muted-subtitles", withExtension: "mkv")
            ?? bundle.url(forResource: "muted-subtitles", withExtension: "mkv", subdirectory: "Fixtures"))
        let movie = JellyfinFixtures.mediaItem("movie")
        let file = MediaSource(id: "a", container: "mkv", duration: 40, bitrate: nil, fileSize: nil, fileName: nil,
                               versionName: nil, videoResolution: "sd", videoTracks: [], audioTracks: [],
                               subtitleTracks: [], streamKind: .directPlay, streamURL: clip)
        let detail = MediaItemDetail(item: movie, tagline: nil, genres: [], studios: [], cast: [], directors: [],
                                     writers: [], chapters: [], mediaSources: [file], trailerURL: nil,
                                     contentRating: nil, nextEpisode: nil, collections: [])
        let playback = ProviderPlayback(
            provider: StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin), item: movie, detail: detail,
            stream: StreamInfo(source: file, playSessionID: "session", trackInfoAvailable: true),
            extras: PlaybackExtras(markers: []))
        let player = UniversalPlayerViewModel(providerPlayback: playback, startOffset: nil)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let host = Host()
        window.rootViewController = host
        window.makeKeyAndVisible()
        let page = try XCTUnwrap(PlayerPresenter.makeViewController(viewModel: player) as? PlayerContainerViewController)
        addTeardownBlock { @MainActor in
            player.stopPlayback()
            host.dismiss(animated: false)
            window.isHidden = true
            appWindow?.makeKey()
        }
        await eventually(in: window) { host.appeared }
        XCTAssertTrue(host.appeared, "the page under the player was never told that it appeared")
        host.present(page, animated: false)
        await eventually(in: window, within: 12) { player.playbackState == .playing }
        XCTAssertEqual(player.playbackState, .playing, "the title did not start")
        return (window, page, player, try XCTUnwrap(views(PlayerProgressBarView.self, in: page.view).first, "the seek bar"))
    }

    /// A button of the remote, pressed and let go on the player's page.
    private func press(_ button: UIPress.PressType, on title: StartedTitle) {
        title.page.pressesBegan([RemotePress(button)], with: nil)
        title.page.pressesEnded([RemotePress(button)], with: nil)
    }

    /// Pauses the title a few seconds in, so that its place on the bar is not the bar's very start.
    private func paused(_ title: StartedTitle) async -> TimeInterval {
        await eventually(in: title.window, within: 8) { title.player.currentTime >= 3 }
        title.player.pause()
        await eventually(in: title.window) { title.player.playbackState == .paused }
        XCTAssertEqual(title.player.playbackState, .paused, "premise: the title is paused")
        return title.player.currentTime
    }

    /// A swipe on the remote's touch surface, as the page's pan hands it on.
    private func swipe(_ title: StartedTitle, by seconds: TimeInterval) {
        title.player.updateSwipeScrubPosition(by: 0)
        title.player.showControlsTemporarily()
        title.player.updateSwipeScrubPosition(by: seconds)
        title.player.showControlsTemporarily()
    }

    /// Somebody pauses to look ahead, and presses Select on what they find: the film plays from there. A scrub
    /// confirmed on a paused title moved the film and left it paused.
    func test_selectInAScrubOfAPausedTitle_playsFromTheScrubbedTime() async throws {
        let title = try await startedTitle()
        let was = await paused(title)
        swipe(title, by: 10)
        XCTAssertTrue(title.player.isScrubbing, "premise: a swipe begins a scrub")
        XCTAssertEqual(title.player.playbackState, .paused, "premise: a scrub leaves a paused title paused")

        press(.select, on: title)

        await eventually(in: title.window, within: 6) {
            title.player.playbackState == .playing && !title.player.isScrubbing && title.player.currentTime >= was + 9
        }
        XCTAssertFalse(title.player.isScrubbing, "the scrub is still open after Select")
        XCTAssertGreaterThanOrEqual(title.player.currentTime, was + 9, "Select did not take the film to the scrubbed time")
        XCTAssertEqual(title.player.playbackState, .playing, "the film does not play from the scrubbed time")
        await eventually(in: title.window) { title.bar.remediaOrigin.isHidden }
        XCTAssertTrue(title.bar.remediaOrigin.isHidden, "the tick stayed after Select")
    }

    /// Select on a paused title's scrub that stands on the title's very end: there is nothing left to play from
    /// there, so the title is finished, as it is when it plays to its end. Told to play at its end, the engine
    /// began the film anew.
    func test_selectInAPausedTitlesScrub_atTheTitlesEnd_finishesTheTitle() async throws {
        let title = try await startedTitle()
        _ = await paused(title)
        swipe(title, by: 100)
        XCTAssertEqual(title.player.scrubTime, title.player.duration, accuracy: 0.01, "premise: the scrub stands on the title's end")

        press(.select, on: title)

        await eventually(in: title.window, within: 8) { title.player.shouldDismiss }
        XCTAssertFalse(title.player.isScrubbing, "the scrub is still open after Select")
        XCTAssertTrue(title.player.shouldDismiss, "the title was not finished: it is \(title.player.playbackState) at \(title.player.currentTime) s")
    }

    /// Back puts a scrub away and leaves the film as it is. Paused, it is still paused at the same time. Playing,
    /// it has played on under the scrub and plays on, with no jump back to where the scrub began and none to
    /// where the scrub was. The tick is where the film is while the scrub is open, and goes with it. And the
    /// player stays: Back in a scrub is the scrub's.
    func test_backInAScrub_leavesTheFilmWhereItIs_pausedOrPlaying_andTheTickGoes() async throws {
        let title = try await startedTitle()
        let tick = title.bar.remediaOrigin

        let was = await paused(title)
        swipe(title, by: 10)
        await eventually(in: title.window) { !tick.isHidden }
        XCTAssertFalse(tick.isHidden, "no tick in a paused title's scrub")
        XCTAssertEqual(tick.frame.midX, title.bar.bounds.width * CGFloat(was / title.player.duration), accuracy: 5)
        press(.menu, on: title)
        await eventually(in: title.window) { tick.isHidden }
        XCTAssertFalse(title.player.isScrubbing, "the scrub is still open after Back")
        XCTAssertTrue(tick.isHidden, "the tick stayed after Back")
        XCTAssertEqual(title.player.playbackState, .paused, "Back in a paused title's scrub left it playing")
        XCTAssertEqual(title.player.currentTime, was, accuracy: 0.3, "Back moved a paused film")
        XCTAssertFalse(title.player.shouldDismiss, "Back in a scrub closed the player")

        title.player.resume()
        await eventually(in: title.window) { title.player.playbackState == .playing }
        XCTAssertEqual(title.player.playbackState, .playing, "premise: the title plays again")
        let began = title.player.currentTime
        swipe(title, by: 15)
        await eventually(in: title.window, within: 4) { title.player.currentTime >= began + 1.5 }
        XCTAssertFalse(tick.isHidden, "no tick in a playing title's scrub")
        // The bar hears of the film's time a few times a second, so the tick is held to where the film has been
        // since the scrub began: at least a second on from there, and no further than the film is now.
        func place(_ time: TimeInterval) -> CGFloat { title.bar.bounds.width * CGFloat(time / title.player.duration) }
        await eventually(in: title.window) { tick.frame.midX >= place(began + 1) }
        XCTAssertGreaterThanOrEqual(tick.frame.midX, place(began + 1), "the tick stayed where the scrub began while the film played on")
        XCTAssertLessThanOrEqual(tick.frame.midX, place(title.player.currentTime) + 3, "the tick is ahead of the film")
        press(.menu, on: title)
        await eventually(in: title.window) { tick.isHidden }
        XCTAssertFalse(title.player.isScrubbing, "the scrub is still open after Back")
        XCTAssertEqual(title.player.playbackState, .playing, "Back in a playing title's scrub stopped it")
        let now = title.player.currentTime
        XCTAssertGreaterThanOrEqual(now, began + 1.4, "Back took the film back to where its scrub began")
        XCTAssertLessThan(now, began + 10, "Back took the film to where the scrub was")
        XCTAssertFalse(title.player.shouldDismiss, "Back in a scrub closed the player")
    }
}
