// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import AVFoundation
import UIKit
import XCTest
@testable import Remedia_Vision

/// A title's clips in a top picture and behind its own page: when they are asked for, how a clip holds
/// the picture and lets it move on, the player being open, and the sound button.
@MainActor
final class VisionClipPreviewTests: XCTestCase {
    private let title = MediaItemRef(providerID: "jellyfin:srv", itemID: "film")
    private var asked = 0

    override func setUp() async throws {
        let was = (VisionClipPreview.rest, VisionClipPreview.clips, VisionClipPreview.address,
                   VisionClipPreview.playerIsOpen, VisionClipPreview.shuffled)
        let switches = UserDefaults.standard.dictionaryRepresentation()
            .filter { [RemediaTeasers.heroRotationKey, RemediaTeasers.backdropKey].contains($0.key) }
        let allows = HostPlatform.allowsVideoPreviews
        addTeardownBlock { @MainActor in
            VisionClipPreview.following = nil
            (VisionClipPreview.rest, VisionClipPreview.clips, VisionClipPreview.address,
             VisionClipPreview.playerIsOpen, VisionClipPreview.shuffled) = was
            HostPlatform.allowsVideoPreviews = allows
            for key in [RemediaTeasers.heroRotationKey, RemediaTeasers.backdropKey] {
                UserDefaults.standard.set(switches[key], forKey: key)
            }
        }
        HostPlatform.allowsVideoPreviews = { true }
        RemediaTeasers.inHeroRotation = true
        RemediaTeasers.inBackdrop = true
        VisionClipPreview.rest = .zero
        VisionClipPreview.playerIsOpen = { false }
        VisionClipPreview.shuffled = { $0 }
    }

    // MARK: - Helpers

    private func clip(_ id: String, _ kind: RemediaHeroClip.Kind) -> RemediaHeroClip {
        .init(ref: .init(providerID: title.providerID, itemID: id), kind: kind)
    }

    /// The title's clips are `clips`, each playing from a copy of the Apple TV tests' silent fixture
    /// (two seconds of test bars, a sound track of silence).
    private func handing(_ clips: [RemediaHeroClip]) throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RemediaTests/Fixtures/hero-theme-silent.mp4")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        var files: [String: URL] = [:]
        for clip in clips {
            let copy = folder.appendingPathComponent("\(clip.ref.itemID).mp4")
            try FileManager.default.copyItem(at: fixture, to: copy)
            files[clip.ref.itemID] = copy
        }
        // The test host's own pages have top pictures too, which ask the same seam: only the test's
        // title counts.
        VisionClipPreview.clips = { [weak self] asked, _ in
            guard let self, asked == self.title else { return [] }
            self.asked += 1
            return clips
        }
        VisionClipPreview.address = { files[$0.ref.itemID] }
    }

    /// The preview's clip view in a window on the simulator's screen, as on a page.
    private func onScreen(_ preview: VisionClipPreview) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let page = UIViewController()
        window.rootViewController = page
        window.isHidden = false
        let host = VisionClipView.Host(preview.backdrop)
        host.frame = CGRect(x: 0, y: 0, width: 640, height: 360)
        page.view.addSubview(host)
        addTeardownBlock { @MainActor in
            preview.show(nil, onScreen: false)
            window.isHidden = true
        }
    }

    private func until(_ what: String, timeout: TimeInterval = 10, _ arrived: () -> Bool,
                       file: StaticString = #filePath, line: UInt = #line) async {
        let end = Date().addingTimeInterval(timeout)
        while !arrived(), Date() < end { try? await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(arrived(), what, file: file, line: line)
    }

    private func settle(_ seconds: Double = 1) async { try? await Task.sleep(for: .seconds(seconds)) }

    // MARK: - When clips are asked for

    func test_withHeroRotationSwitchedOff_aTopPictureAsksForNoClips() async throws {
        try handing([clip("theme", .theme)])
        RemediaTeasers.inHeroRotation = false
        let preview = VisionClipPreview(place: .topPicture)
        try onScreen(preview)
        preview.show(title, onScreen: true)
        await settle()
        XCTAssertEqual(asked, 0, "switched off, the server is asked for no clips")
        XCTAssertNil(preview.backdrop.layer.player, "and nothing plays")
    }

    func test_withBackdropSwitchedOff_aTitlesPageAsksForNoClips() async throws {
        try handing([clip("theme", .theme)])
        RemediaTeasers.inBackdrop = false
        let preview = VisionClipPreview(place: .titlePage)
        try onScreen(preview)
        preview.show(title, onScreen: true)
        await settle()
        XCTAssertEqual(asked, 0, "switched off, a title's page asks for no clips")
    }

    func test_whileThePlayerIsOpen_noClipIsAskedFor_andOnceItHasClosedOneIs() async throws {
        try handing([clip("theme", .theme)])
        var open = true
        VisionClipPreview.playerIsOpen = { open }
        let preview = VisionClipPreview(place: .topPicture)
        try onScreen(preview)
        preview.show(title, onScreen: true)
        await settle()
        XCTAssertEqual(asked, 0, "no clip under a title, the cinema or a grid")
        open = false
        preview.refresh()
        await until("the player closed, the title's clips are asked for") { asked == 1 }
    }

    func test_pressingPlay_quietsAPlayingClipAtOnce_withoutWaitingForTheBackdropsPoll() async throws {
        try handing([clip("theme", .theme)])
        let preview = VisionClipPreview(place: .topPicture)
        try onScreen(preview)
        preview.soundPressed()
        preview.show(title, onScreen: true)
        await until("a clip plays, with its sound") { preview.holds }
        let player = try XCTUnwrap(preview.backdrop.layer.player)
        XCTAssertFalse(player.isMuted, "premise: sound is on")
        // A title that is still being made ready: preparing is enough for a clip to stop.
        let playback = VisionPlaybackController(prepare: { _, _ in
            try await Task.sleep(for: .seconds(30))
            throw CancellationError()
        }, makeSurface: { UIView() })
        VisionClipPreview.follow(playback, VisionMultiview())
        let item = MediaItem(
            ref: MediaItemRef(providerID: "jellyfin:srv", itemID: "other"),
            kind: .movie, title: "other", sortTitle: nil, overview: nil, year: nil, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
        let task = playback.play(item)
        addTeardownBlock { @MainActor in task?.cancel() }
        // Well under the backdrop's 300 ms poll, and the poll alone never mutes: it fades.
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertTrue(player.isMuted, "the clip goes quiet the moment Play is pressed")
    }

    /// Who's Watching, up as at a start (`asking(canClose: false)`), followed by the previews.
    private func whosWatchingFollowed() -> VisionProfileGate {
        let gate = VisionProfileGate(rules: { _, _, _, _ in .entered })
        gate.asksAtAStart = { true }
        gate.startUserID = { nil }
        let playback = VisionPlaybackController(prepare: { _, _ in throw CancellationError() }, makeSurface: { UIView() })
        VisionClipPreview.follow(playback, VisionMultiview(), gate)
        return gate
    }

    func test_whosWatchingComingUp_quietsAPlayingClipAtOnce_andSwitchesItsSoundOff() async throws {
        try handing([clip("theme", .theme)])
        let preview = VisionClipPreview(place: .topPicture)
        try onScreen(preview)
        preview.soundPressed()
        preview.show(title, onScreen: true)
        await until("a clip plays, with its sound") { preview.holds }
        let player = try XCTUnwrap(preview.backdrop.layer.player)
        XCTAssertFalse(player.isMuted, "premise: sound is on")
        let gate = whosWatchingFollowed()
        gate.arm(testRun: false)
        XCTAssertTrue(gate.isUp, "premise: Who's Watching is up")
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertTrue(player.isMuted, "the clip under Who's Watching goes quiet at once")
        XCTAssertFalse(preview.sound, "Who's Watching is moving away: sound is off for the next clip too")
    }

    func test_whileWhosWatchingIsUp_noClipIsAskedOfTheServer() async throws {
        try handing([clip("theme", .theme)])
        let gate = whosWatchingFollowed()
        gate.arm(testRun: false)
        let preview = VisionClipPreview(place: .topPicture)
        try onScreen(preview)
        preview.show(title, onScreen: true)
        await settle()
        XCTAssertEqual(asked, 0, "the user before's clips are not asked for under Who's Watching")
        XCTAssertNil(preview.backdrop.layer.player)
    }

    func test_aTopPictureOffScreen_asksForNoClips() async throws {
        try handing([clip("theme", .theme)])
        let preview = VisionClipPreview(place: .topPicture)
        try onScreen(preview)
        preview.show(title, onScreen: false)
        await settle()
        XCTAssertEqual(asked, 0, "a top picture off screen is not rested on")
    }

    func test_aTitleWithNoClips_staysOnItsPicture_andTheRotationRuns() async throws {
        try handing([])
        let preview = VisionClipPreview(place: .topPicture)
        try onScreen(preview)
        preview.show(title, onScreen: true)
        await until("the title's clips are asked for") { asked == 1 }
        await settle()
        XCTAssertNil(preview.backdrop.layer.player, "no clip, only the picture")
        XCTAssertFalse(preview.holds, "nothing holds the picture")
        XCTAssertFalse(preview.showsSoundButton, "and there is no sound button")
        XCTAssertTrue(VisionHomeHero.rotates(count: 3, active: true, holding: preview.holds))
    }

    // MARK: - A clip holds the picture

    func test_aTopPicturesClip_holdsThePictureWhileItShows_andThenMovesItOn() async throws {
        try handing([clip("theme", .theme)])
        let preview = VisionClipPreview(place: .topPicture)
        try onScreen(preview)
        preview.show(title, onScreen: true)
        await until("the clip's picture shows and holds the picture") { preview.holds }
        XCTAssertFalse(VisionHomeHero.rotates(count: 3, active: true, holding: preview.holds), "held, the picture stays")
        XCTAssertTrue(preview.showsSoundButton, "a clip that shows has its sound button")
        await until("the clip has played once, and the picture is told to move on") { preview.finished == 1 }
        XCTAssertFalse(preview.holds, "nothing holds the picture once its clips are over")
        XCTAssertTrue(VisionHomeHero.rotates(count: 3, active: true, holding: preview.holds))
    }

    func test_theRotationRule() {
        XCTAssertFalse(VisionHomeHero.rotates(count: 1, active: true, holding: false), "one title has nowhere to go")
        XCTAssertFalse(VisionHomeHero.rotates(count: 3, active: false, holding: false), "a window not in front stays")
        XCTAssertFalse(VisionHomeHero.rotates(count: 3, active: true, holding: true), "a clip holds the picture")
        XCTAssertTrue(VisionHomeHero.rotates(count: 3, active: true, holding: false))
    }

    func test_aTitlesPage_playsItsTrailerFirst_andNeverMovesOn() async throws {
        try handing([clip("theme", .theme), clip("trailer", .trailer)])
        let preview = VisionClipPreview(place: .titlePage)
        try onScreen(preview)
        preview.show(title, onScreen: true)
        await until("a clip shows behind the page") { preview.holds }
        let playing = (preview.backdrop.layer.player?.currentItem?.asset as? AVURLAsset)?.url.lastPathComponent
        XCTAssertEqual(playing, "trailer.mp4", "the trailer plays first")
        await until("the page's clips are over", timeout: 15) { !preview.holds && preview.backdrop.layer.player == nil }
        XCTAssertEqual(preview.finished, 0, "a title's page is back on its picture, with nothing to move on")
    }

    func test_aSeasonsOrAnEpisodesPage_loopsItsThemeVideo_andAnyOtherPagePlaysItsClips() {
        XCTAssertEqual(VisionClipPreview.place(for: .season), .themeLoop)
        XCTAssertEqual(VisionClipPreview.place(for: .episode), .themeLoop)
        XCTAssertEqual(VisionClipPreview.place(for: .movie), .titlePage)
        XCTAssertEqual(VisionClipPreview.place(for: .show), .titlePage)
        XCTAssertFalse(VisionClipPreview(place: .themeLoop).showsSoundButton, "a looping theme video has no button")
    }

    // MARK: - Sound

    func test_aTopPicturesSound_isOffAtStart_onByAPress_andOffOnceThePictureLeavesTheScreen() {
        let preview = VisionClipPreview(place: .topPicture)
        XCTAssertFalse(preview.sound, "every clip starts muted")
        XCTAssertFalse(preview.showsSoundButton, "no clip, no button")
        preview.soundPressed()
        XCTAssertTrue(preview.sound, "a press holds for the clip that comes")
        XCTAssertTrue(preview.showsSoundButton, "the button stays while sound is on")
        XCTAssertTrue(preview.backdrop.remediaSound, "a clip that starts has its sound")
        preview.show(title, onScreen: false)
        XCTAssertFalse(preview.sound, "moving away switches sound back off")
        XCTAssertFalse(preview.backdrop.remediaSound)
    }

    func test_aTitlesPageSound_aPressWithNoClipSwitchesNothing() {
        let preview = VisionClipPreview(place: .titlePage)
        preview.soundPressed()
        XCTAssertFalse(preview.sound, "nothing plays behind the page, so there is nothing to hear")
    }

    func test_aTitlesPageSound_switchesTheClipThatPlays_andMovingAwayMutesIt() async throws {
        try handing([clip("theme", .theme)])
        let preview = VisionClipPreview(place: .titlePage)
        try onScreen(preview)
        preview.show(title, onScreen: true)
        await until("a clip plays behind the page") { preview.holds }
        let player = try XCTUnwrap(preview.backdrop.layer.player)
        XCTAssertTrue(player.isMuted, "every clip starts muted")
        preview.soundPressed()
        XCTAssertTrue(preview.sound)
        XCTAssertFalse(player.isMuted, "a press switches the clip that plays at once")
        preview.movedAway()
        XCTAssertFalse(preview.sound, "the page's title has left the screen")
        XCTAssertTrue(player.isMuted, "and the clip is muted there and then")
    }
}
