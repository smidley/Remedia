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
}
