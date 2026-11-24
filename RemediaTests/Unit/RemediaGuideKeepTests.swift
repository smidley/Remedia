// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideKeepTests.swift
//  Remedia
//
//  What a playlist's guide keeps once it is read.
//  A playlist's source read the whole feed and kept every day of it for as long as the app ran, though
//  until a Live TV screen is seen the store fills one day, and once it has filled eight days the store
//  holds them itself.
//
//  The tests ask no network: a playlist and its guide are files in a folder of the test's own, and the
//  store's source is a stand-in inside this file. A source that kept a programme answers with it; one
//  that let it go reads the feed again, and the test has written the feed anew meanwhile. A playlist's
//  source is called as the store calls it, through `LiveTVProvider`.
//

import XCTest
@testable import Remedia

@MainActor
final class RemediaGuideKeepTests: XCTestCase {

    private let hour: TimeInterval = 3600

    /// A playlist of one channel, and a guide of an hour-long programme for each hour from six hours ago to
    /// eight days on, each titled `version`. Written again with another version, the guide on disk changes.
    private struct Feed {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var playlist: URL { folder.appendingPathComponent("playlist.m3u") }
        var guide: URL { folder.appendingPathComponent("guide.xml") }

        init() throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try """
            #EXTM3U
            #EXTINF:-1 tvg-id="keep.1",Keep One
            http://example.invalid/1
            """.write(to: playlist, atomically: true, encoding: .utf8)
        }

        func write(_ version: String, around now: Date) throws {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.timeZone = TimeZone(identifier: "UTC")
            format.dateFormat = "yyyyMMddHHmmss Z"
            let programmes = Self.starts(around: now).map { start -> String in
                let stop = start.addingTimeInterval(3600)
                return "<programme start=\"\(format.string(from: start))\" stop=\"\(format.string(from: stop))\" "
                    + "channel=\"keep.1\"><title>\(version)</title></programme>"
            }
            try ("<tv><channel id=\"keep.1\"><display-name>Keep One</display-name></channel>"
                 + programmes.joined() + "</tv>").write(to: guide, atomically: true, encoding: .utf8)
        }

        /// When the guide's programmes begin, written around `now`.
        static func starts(around now: Date) -> [Date] {
            let first = (now.timeIntervalSince1970 / 3600).rounded(.down) - 6
            return (0...(6 + 192)).map { Date(timeIntervalSince1970: (first + Double($0)) * 3600) }
        }
    }

    /// A playlist's source for `feed`, as the store holds it.
    private func playlist(_ feed: Feed) -> any LiveTVProvider {
        IPTVProvider(m3uURL: feed.playlist, epgURL: feed.guide, sourceId: "m3u:keep", displayName: "Keep")
    }

    /// Which versions of the feed written around `now` `answer` came from, once it is seen to hold every programme of
    /// the feed that runs in `start..<end`. Which read an answer came from does not say whether a programme was let
    /// go too soon: in the store, a window answered without it leaves a hole in the guide.
    private func versions(_ answer: [String: [UnifiedProgram]], _ start: Date, _ end: Date, around now: Date,
                          file: StaticString = #filePath, line: UInt = #line) -> Set<String> {
        let held = Set(answer.values.joined().map(\.startTime))
        let missing = Feed.starts(around: now).filter { $0 < end && $0.addingTimeInterval(3600) > start && !held.contains($0) }
        XCTAssertEqual(missing, [], "the answer lacks programmes of the window it was asked for", file: file, line: line)
        return Set(answer.values.joined().map(\.title))
    }

    /// When the programmes `source` holds in memory begin.
    private func keptStarts(_ source: any LiveTVProvider) throws -> [Date] {
        let kept = try XCTUnwrap(Mirror(reflecting: source).descendant("cachedEPG") as? [String: [UnifiedProgram]],
                                 "the source keeps its guide under another name now: name it here")
        return kept.values.joined().map(\.startTime)
    }

    /// Read before a Live TV screen is seen, the guide was kept whole: every day of the feed, where the
    /// store fills one. It keeps the launch fill, with the hours the store asks for again while the read is
    /// fresh. A later day is read from the feed again.
    func test_aPlaylistsGuide_readBeforeLiveTVIsSeen_keepsNoDayPastTheLaunchFill() async throws {
        let feed = try Feed()
        defer { try? FileManager.default.removeItem(at: feed.folder) }
        let now = Date()
        try feed.write("first", around: now)
        let source = playlist(feed)
        let channels = try await source.refreshChannels()
        let aDay = now + 24 * hour
        _ = try await source.fetchEPG(for: channels, startDate: now - 4 * hour, endDate: now + 6 * hour, fillsThrough: aDay)
        let lastKept = try XCTUnwrap(keptStarts(source).max(), "premise: the guide was read")
        XCTAssertLessThan(lastKept, aDay + 8 * hour, "the source parsed and kept the feed's later days")
        try feed.write("second", around: now)

        let endOfTheFill = try await source.fetchEPG(for: channels, startDate: now + 18 * hour, endDate: aDay,
                                                     fillsThrough: aDay)
        XCTAssertEqual(versions(endOfTheFill, now + 18 * hour, aDay, around: now), ["first"], "the launch fill's last half day is kept")
        let twoDaysOn = try await source.fetchEPG(for: channels, startDate: now + 48 * hour, endDate: now + 60 * hour,
                                                  fillsThrough: now + 192 * hour)
        XCTAssertEqual(versions(twoDaysOn, now + 48 * hour, now + 60 * hour, around: now), ["second"], "a day the launch fill never asks for was kept, where it should be read again")
    }

    /// Once Live TV is seen, the store fills eight days and holds them, and the source kept a second copy.
    /// It keeps the hours the store asks for again while the read is fresh, and the hours the fill has
    /// still to ask for. What the store was handed in between, it lets go: it is no longer in memory.
    func test_daysHandedToTheStore_areLetGo_andTheNextHoursAndTheHoursStillToComeAreKept() async throws {
        let feed = try Feed()
        defer { try? FileManager.default.removeItem(at: feed.folder) }
        let now = Date()
        try feed.write("first", around: now)
        let source = playlist(feed)
        let channels = try await source.refreshChannels()
        let eightDays = now + 192 * hour
        _ = try await source.fetchEPG(for: channels, startDate: now - 4 * hour, endDate: now + 6 * hour, fillsThrough: eightDays)
        _ = try await source.fetchEPG(for: channels, startDate: now + 36 * hour, endDate: now + 48 * hour, fillsThrough: eightDays)
        let starts = try keptStarts(source)
        XCTAssertTrue(starts.contains { $0 >= now && $0 < now + 6 * hour }, "premise: the next hours are in memory")
        XCTAssertFalse(starts.contains { $0 >= now + 37 * hour && $0 <= now + 47 * hour },
                       "the half day handed to the store is still in memory")
        try feed.write("second", around: now)

        let nextHours = try await source.fetchEPG(for: channels, startDate: now, endDate: now + 6 * hour, fillsThrough: eightDays)
        XCTAssertEqual(versions(nextHours, now, now + 6 * hour, around: now), ["first"], "the next hours, read again every half hour, are kept")
        let stillToCome = try await source.fetchEPG(for: channels, startDate: now + 48 * hour, endDate: now + 60 * hour,
                                                    fillsThrough: eightDays)
        XCTAssertEqual(versions(stillToCome, now + 48 * hour, now + 60 * hour, around: now), ["first"], "the half day the fill asks for next is kept")
        let handed = try await source.fetchEPG(for: channels, startDate: now + 36 * hour, endDate: now + 48 * hour,
                                               fillsThrough: eightDays)
        XCTAssertEqual(versions(handed, now + 36 * hour, now + 48 * hour, around: now), ["second"], "a half day handed to the store was kept, where it should be let go")
    }

    /// The first visit to Live TV asks for the half day past the launch fill, which the source did not keep,
    /// so it reads the feed again. What that read hands the store past what is kept, it lets go as well.
    func test_aHalfDayHandedToTheStoreAsTheFeedIsRead_isLetGo_andTheNextHoursAreKept() async throws {
        let feed = try Feed()
        defer { try? FileManager.default.removeItem(at: feed.folder) }
        let now = Date()
        try feed.write("first", around: now)
        let source = playlist(feed)
        let channels = try await source.refreshChannels()
        let eightDays = now + 192 * hour
        _ = try await source.fetchEPG(for: channels, startDate: now + 24 * hour, endDate: now + 36 * hour, fillsThrough: eightDays)
        let starts = try keptStarts(source)
        XCTAssertTrue(starts.contains { $0 >= now && $0 < now + 6 * hour }, "premise: the next hours are in memory")
        XCTAssertFalse(starts.contains { $0 >= now + 31 * hour && $0 <= now + 35 * hour },
                       "the half day the read handed the store is still in memory")
        try feed.write("second", around: now)

        let nextHours = try await source.fetchEPG(for: channels, startDate: now, endDate: now + 6 * hour, fillsThrough: eightDays)
        XCTAssertEqual(versions(nextHours, now, now + 6 * hour, around: now), ["first"], "the next hours, read again every half hour, are kept")
        let handed = try await source.fetchEPG(for: channels, startDate: now + 24 * hour, endDate: now + 36 * hour,
                                               fillsThrough: eightDays)
        XCTAssertEqual(versions(handed, now + 24 * hour, now + 36 * hour, around: now), ["second"], "the half day the read handed the store was kept, where it should be let go")
    }

    /// A read made for the fill used to keep programmes from an hour back. A full load answered from it later
    /// asks for four hours back (the live player's rewind reaches that far), and wrote the store's guide without
    /// the hours in between. Every read keeps them.
    func test_aReadOfTheFeed_keepsTheHoursBehindAFullLoadAsksFor_whateverItWasReadFor() async throws {
        let feed = try Feed()
        defer { try? FileManager.default.removeItem(at: feed.folder) }
        let now = Date()
        try feed.write("first", around: now)
        let source = playlist(feed)
        let channels = try await source.refreshChannels()
        let eightDays = now + 192 * hour
        _ = try await source.fetchEPG(for: channels, startDate: now + 24 * hour, endDate: now + 36 * hour, fillsThrough: eightDays)
        try feed.write("second", around: now)

        let fullLoad = try await source.fetchEPG(for: channels, startDate: now - 4 * hour, endDate: now + 6 * hour,
                                                 fillsThrough: eightDays)
        XCTAssertEqual(versions(fullLoad, now - 4 * hour, now + 6 * hour, around: now), ["first"], "premise: the full load is answered from what the read kept")
        let earliest = now - LiveTVDataStore.epgLookback + 60
        XCTAssertTrue(fullLoad.values.joined().contains { $0.startTime <= earliest && $0.endTime > earliest },
                      "the programme on four hours ago was not kept, so a full load would write the guide without it")
    }

    /// A full load asks for a day again (at a switch of profile, at Refresh Channels), and an answer from what
    /// was kept spares a second read of the feed. Kept to the next six hours, a full load made once the fill had
    /// gone on read the feed again. While the read is fresh, the day ahead is kept.
    func test_aFullLoadOfADay_whileTheReadIsFresh_andAfterTheFillHasGoneOn_isAnsweredFromWhatIsKept() async throws {
        let feed = try Feed()
        defer { try? FileManager.default.removeItem(at: feed.folder) }
        let now = Date()
        try feed.write("first", around: now)
        let source = playlist(feed)
        let channels = try await source.refreshChannels()
        let eightDays = now + 192 * hour
        _ = try await source.fetchEPG(for: channels, startDate: now - 4 * hour, endDate: now + 6 * hour, fillsThrough: eightDays)
        for start in stride(from: 6.0, to: 192, by: 12) {
            _ = try await source.fetchEPG(for: channels, startDate: now + start * hour,
                                          endDate: now + min(start + 12, 192) * hour, fillsThrough: eightDays)
        }
        try feed.write("second", around: now)

        let fullLoad = try await source.fetchEPG(for: channels, startDate: now - 4 * hour, endDate: now + 24 * hour,
                                                 fillsThrough: eightDays)
        XCTAssertEqual(versions(fullLoad, now - 4 * hour, now + 24 * hour, around: now), ["first"], "a full load of a day read the feed again while its read was fresh")
        let asItsHoursEnd = try await source.fetchEPG(for: channels, startDate: now + 2 * hour, endDate: now + 30 * hour,
                                                      fillsThrough: eightDays)
        XCTAssertEqual(versions(asItsHoursEnd, now + 2 * hour, now + 30 * hour, around: now), ["first"],
                       "a full load of a day as the read's six hours end, to the edge of what is kept")
    }

    /// What is kept, by its own clock: a read that landed at `read`, for a store that fills eight days, fresh for
    /// six hours. Every full load and half-hourly read the store makes while the read is fresh is answered from
    /// it, to the read's last moment, and so is the fill where it goes on. Nothing past the store's ceiling, the
    /// read's six hours and an hour is.
    func test_whatIsKept_answersEveryFullLoadAndHalfHourlyReadWhileTheReadIsFresh_andNothingPastItsCut() {
        let read = Date(timeIntervalSince1970: 1_800_000_000)
        let life = 6 * hour
        var keep = RemediaGuideKeep(readAt: read, fillsThrough: read + 192 * hour, life: life)
        XCTAssertTrue(keep.handed(through: read + 192 * hour), "premise: the fill let something go")
        let lastFresh = read + life
        XCTAssertTrue(keep.answers(from: lastFresh - 4 * hour, to: lastFresh + 24 * hour),
                      "a full load of a day as the read's six hours end")
        XCTAssertTrue(keep.answers(from: lastFresh, to: lastFresh + 6 * hour), "the half-hourly read as the read's six hours end")
        XCTAssertTrue(keep.answers(from: read + 192 * hour, to: lastFresh + 192 * hour), "the fill where it goes on")
        XCTAssertFalse(keep.answers(from: read + 192 * hour, to: read + 199 * hour + 1),
                       "past the store's ceiling, the read's six hours and an hour")
    }

    /// The parse builds no programme past what the source keeps, so the feed's later days are never held
    /// while it is read. One that begins before the cut is built, wherever it ends.
    func test_aGuidesParse_buildsNoProgrammeThatStartsAtOrPastItsCut() async throws {
        let xml = """
        <tv>
          <programme start="20260101100000 +0000" stop="20260101110000 +0000" channel="a"><title>Ten</title></programme>
          <programme start="20260101110000 +0000" stop="20260101120000 +0000" channel="a"><title>Eleven</title></programme>
          <programme start="20260101113000 +0000" stop="20260101123000 +0000" channel="a"><title>Half Eleven</title></programme>
          <programme start="20260101120000 +0000" stop="20260101130000 +0000" channel="a"><title>Noon</title></programme>
          <programme start="20260101130000 +0000" stop="20260101140000 +0000" channel="a"><title>One</title></programme>
        </tv>
        """
        let filter = XMLTVParser.GuideFilter(candidates: ["u": ["a"]], notBefore: .distantPast,
                                             notAfter: try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-01-01T12:00:00Z")))
        let result = try await XMLTVParser().parse(data: Data(xml.utf8), filter: filter)
        XCTAssertEqual(result.programs["a"]?.map(\.title), ["Ten", "Eleven", "Half Eleven"])
    }

    /// `stop` is optional in XMLTV, and a programme without one ends where the next on its channel starts. The last
    /// before the cut ends where the first past the cut starts, which is not built. Dropped, it left a hole where the
    /// store's guide ends.
    func test_aGuidesParse_endsTheLastProgrammeBeforeItsCut_whereTheFirstPastItStarts_whenTheFeedGivesNoStop() async throws {
        let xml = """
        <tv>
          <programme start="20260101100000 +0000" channel="a"><title>Ten</title></programme>
          <programme start="20260101110000 +0000" channel="a"><title>Eleven</title></programme>
          <programme start="20260101140000 +0000" channel="a"><title>Two</title></programme>
          <programme start="20260101130000 +0000" channel="a"><title>One</title></programme>
          <programme start="20260101150000 +0000" channel="a"><title>Three</title></programme>
        </tv>
        """
        let date = ISO8601DateFormatter()
        let filter = XMLTVParser.GuideFilter(candidates: ["u": ["a"]], notBefore: .distantPast,
                                             notAfter: try XCTUnwrap(date.date(from: "2026-01-01T12:00:00Z")))
        let result = try await XMLTVParser().parse(data: Data(xml.utf8), filter: filter)
        XCTAssertEqual(result.programs["a"]?.map(\.title), ["Ten", "Eleven"])
        XCTAssertEqual(result.programs["a"]?.last?.stop, date.date(from: "2026-01-01T13:00:00Z"),
                       "the last before the cut ends where the earliest past it starts, not the first or the last the feed lists")
    }

    /// A server's own Live TV, as a stand-in: one channel, and an hour-long programme for each hour it is
    /// asked for. It notes each request, with when it came and how far the store said it fills.
    private final class CeilingSource: LiveTVProvider, @unchecked Sendable {
        struct Ask { let at = Date(); let start: Date; let end: Date; let fillsThrough: Date? }
        let sourceType: LiveTVSourceType = .jellyfin
        let sourceId = "jellyfin:keep-\(UUID().uuidString.prefix(8))"
        let displayName = "Keep Live TV"
        let channels: [UnifiedChannel]
        private let lock = NSLock()
        private var noted: [Ask] = []
        var asks: [Ask] { lock.withLock { noted } }

        init() {
            let source = sourceId
            channels = [UnifiedChannel(id: "\(source):0", sourceType: .jellyfin, sourceId: source, channelNumber: nil, name: "Keep 0")]
        }
        var isConnected: Bool { true }
        func fetchChannels() async throws -> [UnifiedChannel] { channels }
        func refreshChannels() async throws -> [UnifiedChannel] { channels }
        func fetchEPG(for channels: [UnifiedChannel], startDate: Date,
                      endDate: Date) async throws -> [String: [UnifiedProgram]] {
            guide(for: channels, from: startDate, to: endDate, fillsThrough: nil)
        }
        func fetchEPG(for channels: [UnifiedChannel], startDate: Date, endDate: Date,
                      fillsThrough ceiling: Date) async throws -> [String: [UnifiedProgram]] {
            guide(for: channels, from: startDate, to: endDate, fillsThrough: ceiling)
        }
        private func guide(for channels: [UnifiedChannel], from start: Date, to end: Date,
                           fillsThrough: Date?) -> [String: [UnifiedProgram]] {
            lock.withLock { noted.append(Ask(start: start, end: end, fillsThrough: fillsThrough)) }
            let first = (start.timeIntervalSince1970 / 3600).rounded(.down)
            let hours = max(Int((end.timeIntervalSince1970 / 3600).rounded(.up) - first), 1)
            return Dictionary(uniqueKeysWithValues: channels.map { channel in
                (channel.id, (0..<hours).map { index in
                    let begins = Date(timeIntervalSince1970: (first + Double(index)) * 3600)
                    return UnifiedProgram(id: "\(channel.id):\(Int(begins.timeIntervalSince1970))", channelId: channel.id,
                                          title: "An hour", startTime: begins, endTime: begins.addingTimeInterval(3600))
                })
            })
        }
        func getCurrentProgram(for channel: UnifiedChannel) async -> UnifiedProgram? { nil }
        func buildStreamURL(for channel: UnifiedChannel) -> URL? { nil }
    }

    /// Until a Live TV screen is seen the store fills one day, and says so in every request: a source told eight
    /// days would keep seven the store never asks for.
    func test_theStore_beforeALiveTVScreenIsSeen_tellsEachSourceItFillsADay() async throws {
        let slots = UserDefaults.standard.object(forKey: "liveTVEventSlotChannelIds")
        let store = LiveTVDataStore.shared
        // The store never forgets a Live TV screen another test showed: this test forgets it, and puts it back.
        let seen = store.liveTVScreenSeen
        store.liveTVScreenSeen = false
        let source = CeilingSource()
        store.setServerSource(source, of: .jellyfin)
        addTeardownBlock { @MainActor in
            LiveTVDataStore.shared.setServerSource(nil, of: .jellyfin)
            LiveTVDataStore.shared.liveTVScreenSeen = seen
            UserDefaults.standard.set(slots, forKey: "liveTVEventSlotChannelIds")
        }
        await store.loadChannels()
        await store.loadEPG(startDate: Date(), hours: 6)
        let deadline = Date() + 10
        while (store.epgLoadedThrough ?? .distantPast) < Date() + 23 * hour, Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertGreaterThan(store.epgLoadedThrough ?? .distantPast, Date() + 23 * hour, "premise: the launch fill was made")
        // A full load of a day is the whole launch fill: the store's other request is the half-hourly read.
        await store.refreshIfStale(maxAge: 0)

        let asks = source.asks
        XCTAssertTrue(asks.contains { $0.start < $0.at - 3 * hour }, "premise: a full load reached back four hours")
        XCTAssertTrue(asks.contains { $0.start > $0.at - 60 && $0.end < $0.at + 7 * hour },
                      "premise: the half-hourly read asked for the next hours")
        for ask in asks {
            let aDay = ask.at + Double(LiveTVDataStore.epgLaunchHoursAhead) * hour
            XCTAssertEqual(ask.fillsThrough?.timeIntervalSince(aDay) ?? .infinity, 0, accuracy: 60,
                           "a request through \(Int(ask.end.timeIntervalSince(ask.at) / hour)) hours did not say the store fills a day on")
        }
    }

    /// The store tells each source how far it fills (eight days on, once a Live TV screen is seen) in every
    /// request: its full loads, and each half day of the fill. Not how far the request reaches, which only the
    /// fill's last half day has in common with it.
    func test_theStore_tellsEachSourceHowFarItFillsItsGuide_inEveryRequest() async throws {
        let slots = UserDefaults.standard.object(forKey: "liveTVEventSlotChannelIds")
        let store = LiveTVDataStore.shared
        // Eight days on from here. Nothing puts the store back: `RemediaScopeTests`'s fill of the guide does the same.
        await store.elevatePreloadPriority()
        let source = CeilingSource()
        store.setServerSource(source, of: .jellyfin)
        addTeardownBlock { @MainActor in
            LiveTVDataStore.shared.setServerSource(nil, of: .jellyfin)
            UserDefaults.standard.set(slots, forKey: "liveTVEventSlotChannelIds")
        }
        await store.loadChannels()
        await store.loadEPG(startDate: Date(), hours: 6)
        let deadline = Date() + 10
        while (store.epgLoadedThrough ?? .distantPast) < Date() + 190 * hour, Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertGreaterThan(store.epgLoadedThrough ?? .distantPast, Date() + 190 * hour, "premise: the guide was filled out")

        let asks = source.asks
        XCTAssertTrue(asks.contains { $0.start < $0.at - 3 * hour }, "premise: a full load reached back four hours")
        XCTAssertTrue(asks.contains { $0.end < $0.at + 180 * hour }, "premise: a request reached short of eight days")
        for ask in asks {
            let eightDays = ask.at + Double(LiveTVDataStore.epgMaxHoursAhead) * hour
            XCTAssertEqual(ask.fillsThrough?.timeIntervalSince(eightDays) ?? .infinity, 0, accuracy: 60,
                           "a request through \(Int(ask.end.timeIntervalSince(ask.at) / hour)) hours did not say the store fills eight days on")
        }
    }
}
