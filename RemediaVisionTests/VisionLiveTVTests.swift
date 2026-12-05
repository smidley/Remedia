// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

@MainActor
final class VisionLiveTVTests: XCTestCase {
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
}
