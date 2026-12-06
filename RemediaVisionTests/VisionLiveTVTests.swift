// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI
import UIKit
import XCTest
@testable import Remedia_Vision

/// A session the player starts in place of a channel or a title.
@MainActor
private final class QuietSession: VisionPlaybackSession {
    var route: VisionPlaybackRoute { .aether }
    var endCard: VisionEndCard? { nil }
    var onFinished: (() -> Void)?
    var changes: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
    func bind(surface: UIView) {}
    func unbind(surface: UIView) {}
    func begin() async {}
    func pause() {}
    func end() {}
}

/// A channel the player plays in place of a real one: it counts its tunes and where it is drawn.
@MainActor
private final class StandInChannel: VisionPlaybackSession {
    let liveChannel: UnifiedChannel?
    var route: VisionPlaybackRoute { .aether }
    var endCard: VisionEndCard? { nil }
    var onFinished: (() -> Void)?
    var changes: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
    private(set) var tunes = 0
    private(set) var ended = false
    private(set) var bound: [UIView] = []
    init(_ channel: UnifiedChannel?) { liveChannel = channel }
    func bind(surface: UIView) { bound.append(surface) }
    func unbind(surface: UIView) { bound.removeAll { $0 === surface } }
    func begin() async { tunes += 1 }
    func pause() {}
    func end() { ended = true }
}

@MainActor
final class VisionLiveTVTests: XCTestCase {
    private func channel(_ id: String, group: String? = nil) -> UnifiedChannel {
        UnifiedChannel(id: id, sourceType: .genericM3U, sourceId: "s", name: id, groupTitle: group)
    }

    func test_theLineup_isTheGuidesFilteredList_withAFallbackToAll() {
        let all = [channel("a", group: "News"), channel("b", group: "Film"), channel("c", group: "News")]
        XCTAssertEqual(VisionLiveLineup.channels(all: all, favorites: [], filter: "News").map(\.id), ["a", "c"])
        XCTAssertEqual(VisionLiveLineup.channels(all: all, favorites: [], filter: "").map(\.id), ["a", "b", "c"])
        XCTAssertEqual(VisionLiveLineup.channels(all: all, favorites: [], filter: "Gone").map(\.id), ["a", "b", "c"])
        XCTAssertEqual(VisionLiveLineup.channels(all: all, favorites: [all[1]], filter: "Favorites").map(\.id), ["b"])
        XCTAssertEqual(VisionLiveLineup.channels(all: all, favorites: [], filter: "Favorites").map(\.id), ["a", "b", "c"])
    }

    func test_channelUpAndDown_stepTheWholeLineup_whateverTheGuideFilterIs() {
        let store = LiveTVDataStore.shared
        let saved = store.channels
        let all = [channel("a", group: "News"), channel("b", group: "Film"), channel("c", group: "News")]
        store.channels = all
        UserDefaults.standard.set("News", forKey: VisionLiveLineup.filterKey)
        defer {
            store.channels = saved
            UserDefaults.standard.removeObject(forKey: VisionLiveLineup.filterKey)
        }
        let playing = VisionLivePlayback(channel: all[0])
        XCTAssertEqual(playing.neighbour(1)?.id, "b", "a Guide filter does not skip channels")
        XCTAssertEqual(playing.neighbour(-1)?.id, "c")
        playing.end()
    }

    func test_channelUpAndDown_goAlongTheLineup_andWrapAtTheEnds() {
        let line = [channel("a"), channel("b"), channel("c")]
        XCTAssertEqual(VisionLiveLineup.neighbour(of: line[0], offset: 1, in: line)?.id, "b")
        XCTAssertEqual(VisionLiveLineup.neighbour(of: line[2], offset: 1, in: line)?.id, "a")
        XCTAssertEqual(VisionLiveLineup.neighbour(of: line[0], offset: -1, in: line)?.id, "c")
        XCTAssertNil(VisionLiveLineup.neighbour(of: line[0], offset: 1, in: [line[0]]), "a lineup of one has no other")
        XCTAssertNil(VisionLiveLineup.neighbour(of: channel("gone"), offset: 1, in: line), "a channel no longer in the lineup")
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private let locale = Locale(identifier: "en_US")

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func channel(_ id: String) -> UnifiedChannel {
        UnifiedChannel(id: id, sourceType: .genericM3U, sourceId: "src", name: id)
    }

    func test_guide_dayBoxSaysTheLeftEdgesDay() {
        let now = date(4, 22)   // a Friday evening
        XCTAssertEqual(VisionLiveGuide.dayBox(atLeftEdge: date(4, 23, 30), now: now, calendar: calendar, locale: locale), "Today")
        XCTAssertEqual(VisionLiveGuide.dayBox(atLeftEdge: date(5, 0, 30), now: now, calendar: calendar, locale: locale), "Sat",
                       "past midnight the box says the left edge's own day, not the clock's")
        // A day's first half hour names its weekday on the ruler; the others say nothing.
        XCTAssertEqual(VisionLiveGuide.weekday(ofSlotAt: date(5, 0), calendar: calendar, locale: locale), "Sat")
        XCTAssertNil(VisionLiveGuide.weekday(ofSlotAt: date(5, 0, 30), calendar: calendar, locale: locale))
    }

    func test_guide_marksThePlayingChannel() {
        let lineup = [channel("a"), channel("b"), channel("c")]
        XCTAssertEqual(VisionLiveGuide.playingRow(in: lineup, playing: channel("b")), 1)
        XCTAssertNil(VisionLiveGuide.playingRow(in: lineup, playing: nil), "nothing playing lights no row")
        XCTAssertNil(VisionLiveGuide.playingRow(in: lineup, playing: channel("z")), "a channel the filter left out lights none")
    }

    func test_guide_aFailedFirstLoad_saysUnableToLoad_andAnEmptyAnswerDoesNot() {
        XCTAssertEqual(VisionLiveGuide.state(hasSources: false, channels: 0, isLoading: false, error: nil), .noSource)
        XCTAssertEqual(VisionLiveGuide.state(hasSources: true, channels: 0, isLoading: false, error: "down"), .failed)
        XCTAssertEqual(VisionLiveGuide.state(hasSources: true, channels: 0, isLoading: true, error: "down"), .loading,
                       "a load that is out shows its spinner, not the card")
        XCTAssertEqual(VisionLiveGuide.state(hasSources: true, channels: 0, isLoading: false, error: nil), .noChannels)
        XCTAssertEqual(VisionLiveGuide.state(hasSources: true, channels: 3, isLoading: false, error: "down"), .guide,
                       "a source that answered before keeps its channels")
    }

    func test_guide_namesASourceOnlyForAGuideLinkThatFailed() {
        typealias Issue = LiveTVDataStore.EPGFetchIssue
        XCTAssertNil(VisionLiveGuide.note(of: []))
        XCTAssertEqual(VisionLiveGuide.note(of: [Issue(sourceId: "a", sourceName: "Loft", reason: "404")])?.why, "Loft: 404")
        let two = VisionLiveGuide.note(of: [Issue(sourceId: "a", sourceName: "Loft", reason: "404"),
                                            Issue(sourceId: "b", sourceName: "Attic", reason: "404")])
        XCTAssertEqual(two?.why, "Attic and Loft: 404", "sources that failed for one reason share one line")
    }

    func test_liveTVRow_followsSources() {
        let server = LiveTVDataStore.LiveTVSourceInfo(id: "jf", sourceType: .jellyfin, displayName: "Server",
                                                       channelCount: 4, isConnected: true, lastSync: nil)
        XCTAssertFalse(VisionSidebarItem.showsLiveTV(sources: []))
        XCTAssertTrue(VisionSidebarItem.showsLiveTV(sources: [server]), "a server's own Live TV counts")
    }

    func test_multiview_mutesAllButTheChosenTile() {
        let multiview = VisionMultiview()
        XCTAssertTrue(multiview.add(channel("a")))
        XCTAssertTrue(multiview.add(channel("b")))
        XCTAssertTrue(multiview.add(channel("c")))
        XCTAssertFalse(multiview.add(channel("b")), "a channel is in the grid once")
        XCTAssertEqual(multiview.tiles.filter { !$0.player.isMuted }.map(\.channel.id), ["a"], "the first tile is heard")
        multiview.hear("c")
        XCTAssertEqual(multiview.tiles.filter { !$0.player.isMuted }.map(\.channel.id), ["c"])
        multiview.remove("c")
        XCTAssertEqual(multiview.tiles.filter { !$0.player.isMuted }.map(\.channel.id), ["a"],
                       "the heard tile's leaving hands the sound to the first")
        XCTAssertTrue(multiview.add(channel("d")))
        XCTAssertTrue(multiview.add(channel("e")))
        XCTAssertFalse(multiview.add(channel("f")), "four at most")
        XCTAssertEqual(multiview.tiles.count, VisionMultiview.limit)
        multiview.closeAll()
        XCTAssertTrue(multiview.tiles.isEmpty)
    }

    func test_startingThePlayer_closesMultiview() {
        let multiview = VisionMultiview()
        let playback = VisionPlaybackController(makeSurface: { UIView() })
        playback.multiview = multiview
        multiview.add(channel("a"))
        multiview.add(channel("b"))
        playback.start(QuietSession())
        XCTAssertTrue(multiview.tiles.isEmpty, "the player has the sound: the grid and its window go")
        XCTAssertNil(multiview.heardID)
        playback.close()
    }

    func test_guide_aProgrammePastTheRightEdge_isCutSquareWithANotch() {
        XCTAssertEqual(VisionLiveGuide.rightCut(x: 1000, width: 600, windowRight: 1400), 200)
        XCTAssertEqual(VisionLiveGuide.rightCut(x: 1000, width: 300, windowRight: 1400), 0, "a card inside the window keeps its rounded end")
        let rect = CGRect(x: 0, y: 0, width: 600, height: 80)
        let cut = VisionGuideCardShape(rightCut: 200).path(in: rect)
        XCTAssertTrue(cut.contains(CGPoint(x: 399, y: 1)), "square at the window's edge")
        XCTAssertFalse(cut.contains(CGPoint(x: 401, y: 40)), "nothing past the edge")
        XCTAssertFalse(cut.contains(CGPoint(x: 400 - RemediaGuideNotch.depth / 2, y: 40)), "the notch bites into the cut")
        let whole = VisionGuideCardShape(rightCut: 0).path(in: rect)
        XCTAssertFalse(whole.contains(CGPoint(x: 599, y: 1)), "scrolled into view, its end is rounded again")
    }

    private func logo(ink: UIColor, filling: Bool) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 96, height: 72)).image { context in
            ink.setFill()
            context.fill(filling ? CGRect(x: 0, y: 0, width: 96, height: 72) : CGRect(x: 24, y: 18, width: 48, height: 36))
        }
    }

    func test_guide_aLogoStandsOnATileChosenFromIt() async {
        let dark = logo(ink: .black, filling: false)
        XCTAssertNil(VisionLiveGuide.keptTile(for: dark), "nothing is chosen for a picture nobody has read")
        let chosen = await VisionLiveGuide.tile(for: dark)
        XCTAssertEqual(chosen, .pearl, "dark ink on a clear ground stands on pearl")
        XCTAssertEqual(VisionLiveGuide.keptTile(for: dark), .pearl, "and the tile is kept with the picture")
        let light = await VisionLiveGuide.tile(for: logo(ink: .white, filling: false))
        XCTAssertEqual(light, .charcoal)
        let badge = await VisionLiveGuide.tile(for: logo(ink: .systemBlue, filling: true))
        XCTAssertEqual(badge, .own, "a badge is its own ground")
    }

    // MARK: Keep Playing in Guide

    /// A controller playing `session` in its window, with Keep Playing in Guide as `keep` (nil: never set).
    private func playing(_ session: StandInChannel, keep: Bool?, guideShowing: Bool = true) async -> VisionPlaybackController {
        let defaults = UserDefaults.standard
        let key = VisionPlaybackController.keepPlayingInGuideKey
        let before = defaults.object(forKey: key)
        if let keep { defaults.set(keep, forKey: key) } else { defaults.removeObject(forKey: key) }
        addTeardownBlock { @MainActor in
            if let before { defaults.set(before, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        let playback = VisionPlaybackController(makeSurface: { UIView() })
        playback.guide(showing: guideShowing)
        playback.start(session)
        playback.sceneAppeared(.browse)
        _ = playback.claimSceneSteps()
        playback.sceneAppeared(.player)
        await Task.yield()
        return playback
    }

    func test_closingAChannelsWindow_keepsItPlayingInTheGuidesCorner() async {
        let live = StandInChannel(channel("a"))
        let playback = await playing(live, keep: nil)
        XCTAssertFalse(playback.sceneDisappeared(.player))
        XCTAssertNil(playback.session, "the player window has gone")
        XCTAssertTrue(playback.corner === live, "the channel plays on in the Guide's corner")
        XCTAssertFalse(live.ended)
        XCTAssertTrue(live.bound.contains { $0 === playback.cornerSurface }, "drawn in the corner")
        XCTAssertEqual(playback.wantedScenes, [.browse])
        XCTAssertEqual(playback.playingChannel?.id, "a", "the Guide still marks it as playing")
        playback.close()
        XCTAssertTrue(live.ended, "closing ends the corner too")
        XCTAssertNil(playback.corner)
    }

    /// A window closed with no `onDisappear` (its scene's disconnect is the backstop) and with both:
    /// the close is applied once, and a later report of the same scene does nothing.
    func test_aClosedWindowsScene_isActedOnOnce_byWhicheverReportComesFirst() async {
        let window = NSObject()
        let scene = ObjectIdentifier(window)
        defer { withExtendedLifetime(window) {} }
        let live = StandInChannel(channel("a"))
        let playback = await playing(live, keep: true)
        playback.sceneShown(scene)
        XCTAssertFalse(playback.sceneGone(.player, instance: scene), "the disconnect alone moves the channel")
        XCTAssertTrue(playback.corner === live)
        let title = StandInChannel(nil)
        playback.start(title)
        XCTAssertFalse(playback.sceneGone(.player, instance: scene), "onDisappear coming after it does nothing")
        XCTAssertTrue(playback.session === title, "the next title is not closed by the old window's report")
        XCTAssertFalse(title.ended)
        playback.close()
    }

    func test_aTitlesWindowScene_disconnecting_endsTheTitle() async {
        let window = NSObject()
        let scene = ObjectIdentifier(window)
        defer { withExtendedLifetime(window) {} }
        let title = StandInChannel(nil)
        let playback = await playing(title, keep: true)
        playback.sceneShown(scene)
        playback.sceneGone(.player, instance: scene)
        XCTAssertTrue(title.ended, "a title whose window closed stops")
        XCTAssertNil(playback.session)
        XCTAssertNil(playback.corner)
    }

    func test_theDisconnectBackstop_tellsEachWatchedSceneOnce() {
        let one = NSObject(), two = NSObject()
        let scene = ObjectIdentifier(one), other = ObjectIdentifier(two)
        var told = 0
        VisionSceneGone.watch(scene) { _ in told += 1 }
        VisionSceneGone.disconnected(other)
        XCTAssertEqual(told, 0, "another scene's disconnect is not this one's")
        VisionSceneGone.disconnected(scene)
        VisionSceneGone.disconnected(scene)
        XCTAssertEqual(told, 1)
        withExtendedLifetime((one, two)) {}
    }

    func test_theCornersChannel_comesBackFull_withNoNewTune() async {
        let live = StandInChannel(channel("a"))
        let playback = await playing(live, keep: true)
        playback.sceneDisappeared(.player)
        let tunes = live.tunes
        playback.playLive(channel("a"))
        XCTAssertTrue(playback.session === live, "the corner's channel is the one that comes back")
        XCTAssertNil(playback.corner)
        XCTAssertEqual(live.tunes, tunes, "no new tune")
        XCTAssertFalse(live.bound.contains { $0 === playback.cornerSurface })
        XCTAssertTrue(live.bound.contains { $0 === playback.surface(for: .window) })
        XCTAssertEqual(playback.wantedScenes, [.browse, .player])
        playback.close()
    }

    func test_anotherChannel_orAnotherTitle_endsTheCorner() async {
        let live = StandInChannel(channel("a"))
        let playback = await playing(live, keep: true)
        playback.sceneDisappeared(.player)
        let other = StandInChannel(channel("b"))
        playback.start(other)
        XCTAssertTrue(live.ended, "one picture plays at a time")
        XCTAssertNil(playback.corner)
        XCTAssertTrue(playback.session === other)
        playback.close()
    }

    func test_withKeepPlayingOff_orForATitle_closingTheWindowEndsIt() async {
        let live = StandInChannel(channel("a"))
        let off = await playing(live, keep: false)
        off.sceneDisappeared(.player)
        XCTAssertTrue(live.ended)
        XCTAssertNil(off.corner)

        let title = StandInChannel(nil)
        let playback = await playing(title, keep: true)
        playback.sceneDisappeared(.player)
        XCTAssertTrue(title.ended, "a film or an episode is no channel to keep")
        XCTAssertNil(playback.corner)
    }

    func test_closingAChannelsWindow_whileTheGuideIsNotShowing_endsIt() async {
        let live = StandInChannel(channel("a"))
        let playback = await playing(live, keep: true, guideShowing: false)
        playback.sceneDisappeared(.player)
        XCTAssertTrue(live.ended, "no Guide on screen: nothing to keep it in, so it does not play on unseen")
        XCTAssertNil(playback.corner)
    }

    func test_leavingTheGuide_endsTheCorner() async {
        let live = StandInChannel(channel("a"))
        let playback = await playing(live, keep: true)
        playback.sceneDisappeared(.player)
        XCTAssertNotNil(playback.corner)
        playback.guide(showing: false)
        XCTAssertTrue(live.ended, "another tab, or a page over the Guide, ends the corner")
        XCTAssertNil(playback.corner)
    }

    func test_aSignOut_endsTheCorner() async {
        let live = StandInChannel(channel("a"))
        let playback = await playing(live, keep: true)
        playback.sceneDisappeared(.player)
        let gate = VisionProfileGate()
        gate.closesWhatIsOpen = { playback.close() }
        gate.serversLeft(signedIn: false, changed: { _ in })
        XCTAssertTrue(live.ended, "with no sign-in left, nothing plays on")
        XCTAssertNil(playback.corner)
    }

    // MARK: Confirm Exit Multiview

    func test_exitingMultiview_asksFirst_withTwoChannelsOrMore_unlessSwitchedOff() {
        let defaults = UserDefaults.standard
        let key = VisionMultiview.confirmExitKey
        let before = defaults.object(forKey: key)
        defer { if let before { defaults.set(before, forKey: key) } else { defaults.removeObject(forKey: key) } }
        defaults.removeObject(forKey: key)
        let multiview = VisionMultiview()
        defer { multiview.closeAll() }
        multiview.add(channel("a"))
        XCTAssertFalse(multiview.asksBeforeExit, "one channel: nothing to lose")
        multiview.add(channel("b"))
        XCTAssertTrue(multiview.asksBeforeExit, "on unless switched off, as on the Apple TV")
        defaults.set(false, forKey: key)
        XCTAssertFalse(multiview.asksBeforeExit)
    }

    // MARK: Edit Source

    func test_editSource_opensTheFormASourceWasAddedWith() {
        XCTAssertEqual(VisionLiveSourceEdit.form(for: "m3u"), .playlist, "a Threadfin server is saved as its playlist")
        XCTAssertEqual(VisionLiveSourceEdit.form(for: "xtream"), .xtream)
        XCTAssertEqual(VisionLiveSourceEdit.form(for: "dispatcharr"), .dispatcharr)
        XCTAssertEqual(VisionLiveSourceEdit.form(for: "tvheadend"), .tvheadend)
        XCTAssertNil(VisionLiveSourceEdit.form(for: "jellyfin"), "a server's own Live TV is changed on the server")
    }

    func test_aSaveThatFails_saysCouldntSaveSource_andAnAddStillSaysCouldntAdd() {
        let refused = LiveTVConnectError.source("Another source already uses this address.")
        XCTAssertEqual(VisionLiveSourceEdit.failure(refused, editing: true).title, String(localized: "Couldn't Save Source"))
        XCTAssertEqual(VisionLiveSourceEdit.failure(refused, editing: true).message, refused.message)
        XCTAssertEqual(VisionLiveSourceEdit.failure(refused, editing: false), refused)
    }
}
