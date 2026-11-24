// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideDayTests.swift
//  RemediaTests
//
//  The day the Guide says when its grid is moved across midnight. Over the Guide's channel column a box says
//  which day the grid shows. It was written from the day the timeline starts in each time the grid
//  was drawn again, so with the grid moved into tomorrow it said "TODAY" beside tomorrow's
//  programmes until the grid was next moved, and the half hours of the ruler said a time and no
//  day. The box says the day at the grid's left edge, and is written once as midnight passes the
//  channel column; a day's first half hour says its weekday beside its time.
//
//  The tests sign in to nothing and ask no network: the Guide here is the grid itself, handed
//  channels and programmes made in this file.
//

import SwiftUI
import XCTest
@testable import Remedia

@MainActor
final class RemediaGuideDayTests: XCTestCase {

    // MARK: - Times and words

    private let us = Locale(identifier: "en_US")
    /// The box's word for the day the clock is in, as the app's String Catalog has it.
    private let today = String(localized: "TODAY")

    private func calendar(in zone: String) throws -> Calendar {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = try XCTUnwrap(TimeZone(identifier: zone), "premise: the simulator knows the zone \(zone)")
        return gregorian
    }

    private func moment(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, in zone: Calendar) throws -> Date {
        try XCTUnwrap(zone.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }

    /// `said` without its repeats: each word once for each stretch it lasts.
    private func stretches(_ said: [String]) -> [String] {
        said.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
    }

    /// The grid's horizontal offset with its left edge so many minutes into the timeline: the
    /// Guide's own measures. At rest that is minus the channel column's width.
    private func offset(_ minutes: CGFloat) -> CGFloat {
        minutes * EPGTheme.pointsPerMinute - EPGTheme.channelColumnWidth
    }

    // MARK: - A Guide's data

    private func channels() -> [UnifiedChannel] {
        ["Harbor News", "Northfield"].enumerated().map { index, name in
            UnifiedChannel(id: "guide-day:\(index)", sourceType: .genericM3U, sourceId: "guide-day", channelNumber: nil, name: name)
        }
    }

    /// A programme for each half hour from `start`, on each channel.
    private func halfHours(of lineup: [UnifiedChannel], from start: Date, count: Int) -> [String: [UnifiedProgram]] {
        Dictionary(uniqueKeysWithValues: lineup.map { channel in
            (channel.id, (0..<count).map { half in
                UnifiedProgram(id: "\(channel.id):\(half)", channelId: channel.id, title: "Half hour \(half)",
                               startTime: start.addingTimeInterval(Double(half) * 1800),
                               endTime: start.addingTimeInterval(Double(half + 1) * 1800))
            })
        })
    }

    /// The grid as the Guide's page hands it over: see-through, under the header and the pills.
    private func guide(of lineup: [UnifiedChannel], _ programmes: [String: [UnifiedProgram]], from start: Date, now: Date,
                       minutes: Int = 720, written: Int? = 1,
                       onFocus: @escaping (UnifiedChannel?, UnifiedProgram?) -> Void = { _, _ in }) -> EPGGuide {
        EPGGuide(channels: lineup, programsByChannel: programmes, timelineStart: start, totalMinutes: minutes, now: now,
                 categoryTitles: [], selectedCategory: nil, onCategorySelect: { _ in }, onFocus: onFocus, onSelect: { _, _ in },
                 topInset: EPGTheme.infoBarHeight + EPGTheme.categoryBarHeight, remediaGuideWritten: written)
    }

    // MARK: - The rule

    /// The grid's left edge, where the channel column ends, is at the timeline's start while the
    /// grid rests, and a minute on for each 7.5 points the grid is moved. Held here against known
    /// offsets, against the Guide's own rule for where a move along a row comes to rest, and
    /// against the place the Guide's layout gives a programme.
    func test_theTimeAtTheGridsLeftEdge_isTheTimelinesStart_andAMinuteOnForEach7Point5PointsTheGridIsMoved() throws {
        let start = Date(timeIntervalSince1970: 1_794_000_600)
        func edge(at x: CGFloat) -> Date { RemediaGuideDay.time(atLeftEdge: x, from: start) }
        func minutes(_ count: Double) -> Date { start.addingTimeInterval(count * 60) }

        XCTAssertEqual(edge(at: -129), start, "at rest the grid is inset by the channel column, 129 pt, and its edge is the timeline's start")
        XCTAssertEqual(edge(at: 96), minutes(30), "half an hour on: 225 pt, less the column")
        XCTAssertEqual(edge(at: 321), minutes(60))
        XCTAssertEqual(edge(at: -129 + 7.5), minutes(1), "a minute is 7.5 pt")
        XCTAssertEqual(edge(at: offset(90)), minutes(90), "by the Guide's own measures")
        XCTAssertEqual(edge(at: EPGGuide.Coordinator.snappedX(for: 300)), minutes(60), "a move along a row comes to rest on a half hour")

        // The layout itself: a programme's cell starts a gap after its time's place. With that place at
        // the channel column's edge, the time at the edge is when the programme starts.
        let lineup = Array(channels().prefix(1))
        let asked = guide(of: lineup, halfHours(of: lineup, from: start, count: 8), from: start, now: start)
        let (rows, layout) = (EPGGuide.Coordinator(asked), EPGLayout())
        rows.apply(asked, to: layout)
        for item in [0, 3, 7] {
            let cell = try XCTUnwrap(layout.layoutAttributesForItem(at: IndexPath(item: item, section: 0)),
                                     "premise: the layout places programme \(item)").frame
            XCTAssertEqual(edge(at: cell.minX - EPGTheme.cellSpacing - EPGTheme.channelColumnWidth), minutes(Double(item) * 30),
                           "programme \(item), which the layout puts at \(cell.minX)")
        }
    }

    /// Across midnight, by the rule alone: a timeline that starts at 11:30 p.m. The box says
    /// "TODAY" until midnight is at the channel column, the weekday from there on, past 12:30 a.m.,
    /// and "TODAY" again on the way back: one change each way, at midnight to the point.
    func test_theBoxSaysToday_untilMidnightIsAtTheChannelColumn_theWeekdayFromThereOn_andTodayAgainOnTheWayBack() throws {
        let la = try calendar(in: "America/Los_Angeles")
        let start = try moment(2026, 11, 5, 23, 30, in: la)   // a Thursday
        let now = start.addingTimeInterval(600)
        func says(_ x: CGFloat) -> String {
            RemediaGuideDay.pinned(RemediaGuideDay.time(atLeftEdge: x, from: start), now: now, calendar: la, locale: us)
        }

        XCTAssertEqual(says(offset(0)), today, "at rest: half past eleven is beside the column")
        XCTAssertEqual(says(offset(30) - 1), today, "a point short of midnight")
        XCTAssertEqual(says(offset(30)), "FRI", "midnight is at the channel column")
        XCTAssertEqual(says(offset(60)), "FRI", "12:30 a.m.")
        XCTAssertEqual(says(offset(90)), "FRI", "past it")

        let there = stride(from: offset(0), through: offset(90), by: 1).map(says)
        XCTAssertEqual(stretches(there), [today, "FRI"], "every point of the way there: one change")
        XCTAssertEqual(there.firstIndex(of: "FRI"), 225, "at midnight: 225 pt on")
        XCTAssertEqual(stretches(there.reversed()), ["FRI", today], "and one on the way back")
    }

    /// Which half hour is a day's first goes by the calendar, never by counting minutes from the
    /// timeline's start: a day is 23 or 25 hours long when the clocks change, and where they change
    /// at midnight a day begins at one o'clock.
    func test_aDaysFirstHalfHour_isFoundByTheCalendar_whenADayIs23Or25HoursLong_orBeginsAtOneOClock() throws {
        let la = try calendar(in: "America/Los_Angeles")
        /// The half hours of two days from `start` that say a weekday: which, and what.
        func days(from start: Date, in zone: Calendar) -> [String] {
            (0..<96).compactMap { half in
                RemediaGuideDay.weekday(ofSlotAt: start.addingTimeInterval(Double(half) * 1800), calendar: zone, locale: us)
                    .map { "\(half) \($0)" }
            }
        }
        let ordinary = try moment(2026, 11, 5, 23, 30, in: la)
        XCTAssertEqual(days(from: ordinary, in: la), ["1 FRI", "49 SAT"], "an ordinary Thursday night: midnight, and midnight a day on")
        let spring = try moment(2027, 3, 13, 23, 30, in: la)
        XCTAssertEqual(days(from: spring, in: la), ["1 SUN", "47 MON", "95 TUE"],
                       "Sunday 14 March 2027 is 23 hours long: the next midnight is 46 half hours on, and the one after it 48")
        let autumn = try moment(2026, 10, 31, 23, 30, in: la)
        XCTAssertEqual(days(from: autumn, in: la), ["1 SUN", "51 MON"], "Sunday 1 November 2026 is 25 hours long")

        // São Paulo, 4 November 2018: the clocks went from midnight to one o'clock, so the day has no midnight.
        let saoPaulo = try calendar(in: "America/Sao_Paulo")
        let saturday = try moment(2018, 11, 3, 23, 30, in: saoPaulo)
        XCTAssertEqual(saoPaulo.component(.hour, from: saturday.addingTimeInterval(1800)), 1, "premise: half an hour after 23:30 it is one o'clock")
        XCTAssertEqual(days(from: saturday, in: saoPaulo), ["1 SUN", "47 MON", "95 TUE"],
                       "the half hour at one o'clock is that Sunday's first, and the Sunday is 23 hours long")

        // The pinned box turns with the same days.
        func says(_ minutes: Double) -> String {
            RemediaGuideDay.pinned(spring.addingTimeInterval(minutes * 60), now: spring, calendar: la, locale: us)
        }
        XCTAssertEqual([says(0), says(29), says(30), says(47 * 30 - 1), says(47 * 30)], [today, today, "SUN", "SUN", "MON"])
    }

    /// "TODAY" goes by the clock the rule is handed, which in the Guide is the Guide's own. A Guide
    /// left open past midnight has yesterday evening at its left edge, and a timeline that starts
    /// tomorrow is not today at its very start.
    func test_theBoxSaysToday_byTheClockItIsHanded_andTheWeekdayOfAnyOtherDay() throws {
        let la = try calendar(in: "America/Los_Angeles")
        let thursdayEvening = try moment(2026, 11, 5, 23, 30, in: la)
        func says(_ time: Date, at now: Date) -> String { RemediaGuideDay.pinned(time, now: now, calendar: la, locale: us) }

        let pastMidnight = thursdayEvening.addingTimeInterval(40 * 60)
        XCTAssertEqual(says(thursdayEvening, at: thursdayEvening), today)
        XCTAssertEqual(says(thursdayEvening, at: pastMidnight), "THU", "the evening before, by a clock that has passed midnight")
        XCTAssertEqual(says(thursdayEvening.addingTimeInterval(1800), at: pastMidnight), today, "and from midnight on it is today")

        let fridayMorning = try moment(2026, 11, 6, 6, 0, in: la)
        XCTAssertEqual(says(fridayMorning, at: thursdayEvening), "FRI", "a timeline that starts tomorrow")
        XCTAssertEqual(says(fridayMorning.addingTimeInterval(18 * 3600), at: thursdayEvening), "SAT", "and its own midnight")
    }

    /// With a 24-hour clock midnight reads 00:00 and the rule is the same: the day's first half
    /// hour is found by the calendar, not by its words, and the weekday is that language's.
    func test_inA24HourLocale_theDayTurnsAtMidnightAllTheSame_andTheWeekdayIsThatLanguages() throws {
        let berlin = try calendar(in: "Europe/Berlin")
        let german = Locale(identifier: "de_DE")
        let start = try moment(2026, 11, 5, 23, 30, in: berlin)
        let midnight = start.addingTimeInterval(1800)
        let clock = Date.FormatStyle(locale: german, calendar: berlin, timeZone: berlin.timeZone).hour().minute()
        XCTAssertTrue(["00:00", "0:00"].contains(midnight.formatted(clock)), "premise: this locale's clock has 24 hours: \(midnight.formatted(clock))")

        let friday = RemediaGuideDay.pinned(midnight, now: start, calendar: berlin, locale: german)
        XCTAssertTrue(friday.hasPrefix("FR"), "Freitag, short and in capitals: \(friday)")
        XCTAssertNotEqual(friday, "FRI", "not the English")
        XCTAssertEqual(RemediaGuideDay.pinned(start, now: start, calendar: berlin, locale: german), today)
        XCTAssertEqual(RemediaGuideDay.pinned(midnight.addingTimeInterval(-60), now: start, calendar: berlin, locale: german), today, "23:59")
        XCTAssertNil(RemediaGuideDay.weekday(ofSlotAt: start, calendar: berlin, locale: german), "23:30 says no day")
        XCTAssertEqual(RemediaGuideDay.weekday(ofSlotAt: midnight, calendar: berlin, locale: german), friday,
                       "00:00 says the word the pinned box takes when it reaches the column")
        XCTAssertNil(RemediaGuideDay.weekday(ofSlotAt: midnight.addingTimeInterval(1800), calendar: berlin, locale: german), "00:30 says no day")
    }

    // MARK: - The ruler

    private func labels(in view: UIView) -> [UILabel] {
        ((view as? UILabel).map { [$0] } ?? []) + view.subviews.flatMap { labels(in: $0) }
    }

    /// What each half hour of a ruler says: its words, in order.
    private func words(of times: TimeRulerView) -> [[String]] {
        times.subviews.map { box in labels(in: box).compactMap(\.text) }
    }

    /// Thursday 5 November 2026, half past eleven at night where the simulator is.
    private var evening: Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 5, hour: 23, minute: 30)) ?? .distantPast
    }

    private func made(_ minutes: Int, from start: Date) -> TimeRulerView {
        let times = TimeRulerView(frame: CGRect(x: 0, y: 0, width: 12_000, height: EPGTheme.timelineHeight))
        times.configure(start: start, totalMinutes: minutes, transparent: true)
        return times
    }

    /// The half hour at midnight says its weekday beside its time, in the form the pinned box
    /// says a day, and no other half hour says a day. Each still says its time first, as it did,
    /// from the formatter it had: a 12-hour or a 24-hour clock is the system's.
    func test_theRulersFirstHalfHourOfADay_saysItsWeekdayBesideItsTime_andNoOtherHalfHourSaysADay() throws {
        let start = evening
        let times = made(25 * 60, from: start)
        let said = words(of: times)
        func half(_ index: Int) -> Date { start.addingTimeInterval(Double(index) * 1800) }
        func clock(_ index: Int) -> String { half(index).formatted(.dateTime.hour().minute()) }
        func day(_ index: Int) -> String { half(index).formatted(.dateTime.weekday(.abbreviated)).uppercased() }
        XCTAssertEqual(said.count, 50, "premise: a box for each half hour of twenty-five hours")
        XCTAssertNotEqual(day(1), day(49), "premise: two days begin in them")
        guard said.count == 50 else { return }

        XCTAssertEqual(said[0], [clock(0)], "half past eleven says its time alone")
        XCTAssertEqual(said[1], [clock(1), day(1)], "midnight says the day that begins")
        XCTAssertEqual(said[2], [clock(2)], "half past midnight says its time alone")
        XCTAssertEqual(said[49], [clock(49), day(49)], "the next midnight says the next day")
        XCTAssertEqual(said.indices.filter { said[$0].count > 1 }, [1, 49], "no other half hour says a day")
        XCTAssertEqual(said.compactMap(\.first), (0..<50).map { clock($0) }, "each says its time first, as it did")

        // Small, after the time, and whole inside its box.
        let box = times.subviews[1]
        box.layoutIfNeeded()
        let both = labels(in: box)
        guard both.count == 2 else { return XCTFail("midnight's box has \(both.count) labels, not a time and a day") }
        let (time, weekday) = (both[0], both[1])
        XCTAssertGreaterThan(weekday.frame.minX, time.frame.maxX, "after the time: \(weekday.frame), \(time.frame)")
        XCTAssertLessThanOrEqual(weekday.frame.maxX, box.bounds.width - 8, "inside its box: \(weekday.frame) in \(box.bounds)")
        XCTAssertGreaterThanOrEqual(weekday.bounds.width, weekday.intrinsicContentSize.width - 0.5, "its word is whole")
        XCTAssertLessThan(weekday.font.pointSize, time.font.pointSize, "smaller than the time")
    }

    /// The ruler keeps the boxes it has when its timeline grows, which is right only while a box
    /// depends on nothing but its own half hour, the timeline's start and the look. The weekday
    /// does: kept boxes still say their days, new ones say theirs, and a timeline that starts at
    /// another time is made anew, with the day on the half hour that is midnight now.
    func test_theRulersKeptBoxes_stillSayTheirDays_whenItsTimelineGrows_andAreMadeAnewWhenItsStartMoves() {
        let start = evening
        let times = made(360, from: start)
        let had = times.subviews
        XCTAssertEqual(words(of: times).map(\.count), [1, 2] + Array(repeating: 1, count: 10), "twelve half hours, midnight the second")

        times.configure(start: start, totalMinutes: 25 * 60, transparent: true)
        XCTAssertEqual(times.subviews.count, 50)
        XCTAssertTrue(zip(had, times.subviews).allSatisfy { $0 === $1 }, "premise: the boxes it had are the first of the boxes it has")
        XCTAssertEqual(words(of: times), words(of: made(25 * 60, from: start)), "kept and new, it reads as a ruler made for that timeline")
        XCTAssertEqual(words(of: times).enumerated().filter { $0.element.count > 1 }.map(\.offset), [1, 49], "both midnights say their days")

        let later = start.addingTimeInterval(1800)
        times.configure(start: later, totalMinutes: 360, transparent: true)
        XCTAssertFalse(times.subviews.contains { box in had.contains { $0 === box } }, "premise: a timeline that starts at another time is made anew")
        XCTAssertEqual(words(of: times).map(\.count), [2] + Array(repeating: 1, count: 11), "midnight is the first half hour now, and says its day")
        XCTAssertEqual(words(of: times), words(of: made(360, from: later)))
    }

    // MARK: - The Guide on screen

    private struct OnScreen {
        let page: UIHostingController<EPGGuide>
        let grid: UICollectionView
        let rows: EPGGuide.Coordinator
        let container: EPGContainerView
    }

    /// Waits for `condition` by the clock, `seconds` at most.
    private func eventually(_ seconds: Double = 5, _ condition: @MainActor () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !condition(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func views(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views) }

    /// The box pinned over the channel column of `grid`.
    private func pinnedBox(in grid: UICollectionView) -> CornerView? {
        grid.supplementaryView(forElementKind: EPGLayout.kindCorner, at: IndexPath(item: 0, section: 0)) as? CornerView
    }

    /// What that box says.
    private func pinned(in grid: UICollectionView) -> String? {
        pinnedBox(in: grid).flatMap { labels(in: $0).first?.text }
    }

    private func ruler(in grid: UICollectionView) -> TimeRulerView? {
        grid.supplementaryView(forElementKind: EPGLayout.kindTime, at: IndexPath(item: 0, section: 0)) as? TimeRulerView
    }

    private func focusedCell(in grid: UICollectionView) -> ProgramCellView? {
        UIFocusSystem.focusSystem(for: grid)?.focusedItem as? ProgramCellView
    }

    private func focusedPath(in grid: UICollectionView) -> IndexPath? {
        focusedCell(in: grid).flatMap { grid.indexPath(for: $0) }
    }

    /// The Guide's grid on screen, as the Guide's page hands it over: two channels with a programme
    /// for each half hour from half past eleven on a Thursday evening, across twelve hours, and the
    /// Guide's clock at `now`, ten minutes on unless said. Its guide arrives after its channels, as
    /// in the app, which is when the Guide puts its grid at rest.
    private func guideOnScreen(now: Date? = nil,
                               onFocus: @escaping (UnifiedChannel?, UnifiedProgram?) -> Void = { _, _ in }) async throws -> OnScreen {
        let start = evening
        let clock = now ?? start.addingTimeInterval(600)
        let lineup = channels()
        let page = UIHostingController(rootView: guide(of: lineup, [:], from: start, now: clock, written: 1, onFocus: onFocus))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.rootViewController = page
        window.makeKeyAndVisible()
        // UIKit hands key back to the app's own window now and then, a few milliseconds after this one
        // took it, and what is asked of focus in a window that is not key is dropped: this one takes it again.
        if let appWindow {
            let watching = NotificationCenter.default.addObserver(forName: UIWindow.didBecomeKeyNotification, object: appWindow, queue: nil) { _ in
                DispatchQueue.main.async { if !window.isHidden { window.makeKey() } }
            }
            addTeardownBlock { NotificationCenter.default.removeObserver(watching) }
        }
        addTeardownBlock { @MainActor in
            window.isHidden = true
            appWindow?.makeKey()
        }
        await eventually { window.layer.presentation() != nil }
        XCTAssertNotNil(window.layer.presentation(), "premise: the screen has shown the Guide's window")
        func found() -> UICollectionView? {
            views(page.view).compactMap { $0 as? UICollectionView }.first { $0.delegate is EPGGuide.Coordinator }
        }
        await eventually { found()?.numberOfSections == 2 }
        let grid = try XCTUnwrap(found(), "premise: the Guide's grid is on screen")
        let rows = try XCTUnwrap(grid.delegate as? EPGGuide.Coordinator)
        let container = try XCTUnwrap(grid.superview as? EPGContainerView)

        page.rootView = guide(of: lineup, halfHours(of: lineup, from: start, count: 24), from: start, now: clock, written: 2, onFocus: onFocus)
        await eventually { grid.numberOfSections == 2 && grid.numberOfItems(inSection: 0) == 24 && self.pinnedBox(in: grid) != nil }
        grid.layoutIfNeeded()
        XCTAssertEqual(grid.numberOfSections, 2, "premise: the Guide lists its two channels")
        XCTAssertEqual(grid.contentOffset.x, offset(0), accuracy: 0.01, "premise: the grid is at rest, its left edge at the timeline's start")
        XCTAssertNotNil(pinnedBox(in: grid), "premise: the box over the channel column is on screen")
        return OnScreen(page: page, grid: grid, rows: rows, container: container)
    }

    /// Focus on the first channel's programme that is on by the Guide's clock, where the remote
    /// would have put it.
    private func focusOnNow(_ shown: OnScreen) async throws {
        let channel = try XCTUnwrap(shown.rows.sections.first, "premise: the grid has a channel")
        let now = shown.rows.parent.now
        let on = try XCTUnwrap(shown.rows.programs.first?.firstIndex { $0.startTime <= now && $0.endTime > now }, "premise: a programme is on")
        shown.grid.window?.makeKey()
        shown.rows.focusLiveProgramme(channelId: channel.id)
        await eventually {
            if shown.grid.window?.isKeyWindow == false {
                shown.grid.window?.makeKey()
                shown.rows.focusLiveProgramme(channelId: channel.id)
            }
            return self.focusedPath(in: shown.grid) == IndexPath(item: on, section: 0)
        }
        XCTAssertEqual(focusedPath(in: shown.grid), IndexPath(item: on, section: 0), "premise: focus is on the programme that is on")
    }

    /// Focus moved along the first channel's row, to the other of two of its programmes, as Right
    /// or Left moves it. For 0.6 s after such a move the Guide lets its grid be moved sideways; at
    /// any other time it puts the grid back where it was held. So what follows a hop is done at
    /// once, with no wait in between. The two programmes are in view wherever these tests put the
    /// grid, so the move itself scrolls nothing.
    @discardableResult
    private func hop(_ shown: OnScreen) async throws -> ProgramCellView {
        let to = IndexPath(item: focusedPath(in: shown.grid)?.item == 4 ? 5 : 4, section: 0)
        let end = Date().addingTimeInterval(4)
        var asked = Date.distantPast
        while focusedPath(in: shown.grid) != to, Date() < end {
            if Date().timeIntervalSince(asked) > 0.5 {   // asked again where the window had lost key, and the request with it
                shown.grid.window?.makeKey()
                shown.container.focusGridCell(at: to, in: shown.grid)
                asked = Date()
            }
            try? await Task.sleep(for: .milliseconds(2))
        }
        XCTAssertEqual(focusedPath(in: shown.grid), to, "premise: focus moved along the row")
        return try XCTUnwrap(focusedCell(in: shown.grid), "premise: a programme has focus")
    }

    /// Across midnight, on screen: from an 11:30 p.m. slot past 12:30 a.m., and back.
    /// The box is written once as midnight passes the channel column, each way, and
    /// writing it touches nothing else: focus, where the grid is, the grid's own views, and what
    /// the Guide tells its page of focus, which is what the header shows.
    func test_thePinnedBox_isWrittenOnce_asMidnightPassesTheChannelColumn_eachWay_andNothingElseOfTheGuideIsTouched() async throws {
        var reports = 0
        let shown = try await guideOnScreen { _, _ in reports += 1 }
        let (grid, rows) = (shown.grid, shown.rows)
        let friday = evening.addingTimeInterval(1800).formatted(.dateTime.weekday(.abbreviated)).uppercased()
        XCTAssertEqual(pinned(in: grid), today, "at rest, with half past eleven beside the channel column")
        XCTAssertEqual(ruler(in: grid).map { Array(words(of: $0).prefix(3).map(\.count)) }, [1, 2, 1], "midnight, the second half hour, says its day")
        XCTAssertEqual(ruler(in: grid).flatMap { words(of: $0).dropFirst().first?.last }, friday, "which is the word the box takes")
        try await focusOnNow(shown)

        // There: past midnight, past 12:30 a.m., to one o'clock.
        let cell = try await hop(shown)
        let box = try XCTUnwrap(pinnedBox(in: grid))
        let times = try XCTUnwrap(ruler(in: grid))
        let (told, y) = (rows.remediaDay.told, grid.contentOffset.y)
        reports = 0
        grid.contentOffset.x = offset(30) - 1
        XCTAssertEqual(grid.contentOffset.x, offset(30) - 1, accuracy: 0.01, "premise: the grid takes a move sideways after a move along a row")
        XCTAssertEqual(pinned(in: grid), today, "a point short of midnight")
        XCTAssertEqual(rows.remediaDay.told, told, "and the box was not written")
        grid.contentOffset.x = offset(30)
        XCTAssertEqual(pinned(in: grid), friday, "midnight is at the channel column")
        XCTAssertEqual(rows.remediaDay.told, told + 1, "written once")
        XCTAssertEqual(grid.contentOffset.x, offset(30), accuracy: 0.01, "the grid is where it was moved to")
        XCTAssertEqual(grid.contentOffset.y, y, accuracy: 0.01)
        XCTAssertTrue(focusedCell(in: grid) === cell, "and focus is where it was")
        for minutes in [45, 60, 61, 90] as [CGFloat] { grid.contentOffset.x = offset(minutes) }
        XCTAssertEqual(pinned(in: grid), friday, "on, past 12:30 a.m.")
        XCTAssertEqual(rows.remediaDay.told, told + 1, "and not written again on the way")

        // And back.
        grid.contentOffset.x = offset(30)
        XCTAssertEqual(pinned(in: grid), friday, "midnight at the column is still Friday")
        grid.contentOffset.x = offset(30) - 1
        XCTAssertEqual(pinned(in: grid), today, "the half hour before midnight shows beside the column again")
        XCTAssertEqual(rows.remediaDay.told, told + 2, "written once on the way back")
        grid.contentOffset.x = offset(0)
        XCTAssertEqual(pinned(in: grid), today)
        XCTAssertEqual(rows.remediaDay.told, told + 2)

        try await Task.sleep(for: .milliseconds(700))   // whatever a written box had set off would have happened by now
        XCTAssertEqual(grid.contentOffset.x, offset(0), accuracy: 0.01, "the grid stays where it was moved to")
        XCTAssertEqual(grid.contentOffset.y, y, accuracy: 0.01)
        XCTAssertTrue(focusedCell(in: grid) === cell, "focus stays on its programme")
        XCTAssertTrue(pinnedBox(in: grid) === box, "the box is the view it was: it was written, not made again")
        XCTAssertTrue(ruler(in: grid) === times, "and so is the ruler")
        XCTAssertEqual(reports, 0, "the Guide told its page nothing of focus, so the header is as it was")
        XCTAssertEqual(pinned(in: grid), today)

        // Resting past 12:30 a.m., and back from there.
        let resting = try await hop(shown)
        grid.contentOffset.x = offset(60)
        XCTAssertEqual(pinned(in: grid), friday)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(grid.contentOffset.x, offset(60), accuracy: 0.01, "the grid rests with half past midnight beside the column")
        XCTAssertEqual(pinned(in: grid), friday, "and the box says Friday there")
        XCTAssertTrue(focusedCell(in: grid) === resting)
        try await hop(shown)
        grid.contentOffset.x = offset(0)
        XCTAssertEqual(pinned(in: grid), today, "back at half past eleven")
        XCTAssertEqual(rows.remediaDay.told, told + 4, "four writes in all: there and back, twice")
    }

    /// A guide that fills out draws the grid again, and its views are
    /// made again with it: the box was then written from the day the timeline starts in, also with
    /// the grid moved into the next day. It is written from the grid's left edge.
    func test_aGuideWrittenAgain_withTheGridMovedIntoTheNextDay_leavesTheBoxOnThatDay() async throws {
        let shown = try await guideOnScreen()
        let (grid, rows) = (shown.grid, shown.rows)
        let friday = evening.addingTimeInterval(1800).formatted(.dateTime.weekday(.abbreviated)).uppercased()
        try await focusOnNow(shown)
        try await hop(shown)
        grid.contentOffset.x = offset(60)
        XCTAssertEqual(pinned(in: grid), friday, "premise: half past midnight is beside the column, and the box says Friday")
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(grid.contentOffset.x, offset(60), accuracy: 0.01, "premise: the grid rests there")

        // The guide fills out: half an hour more for each channel, and the store's count of its writes moves on.
        let lineup = rows.sections
        shown.page.rootView = guide(of: lineup, halfHours(of: lineup, from: evening, count: 25), from: evening,
                                    now: evening.addingTimeInterval(600), minutes: 750, written: 3)
        await eventually { grid.numberOfSections == 2 && grid.numberOfItems(inSection: 0) == 25 }
        grid.layoutIfNeeded()
        XCTAssertEqual(grid.numberOfItems(inSection: 0), 25, "premise: the grid was drawn again")
        XCTAssertEqual(grid.contentOffset.x, offset(60), accuracy: 0.01, "premise: and stays where it was moved to")
        XCTAssertEqual(pinned(in: grid), friday, "the box still says the day beside it")

        try await Task.sleep(for: .milliseconds(500))
        grid.layoutIfNeeded()
        XCTAssertEqual(grid.contentOffset.x, offset(60), accuracy: 0.01)
        XCTAssertEqual(pinned(in: grid), friday, "and goes on saying it")
    }

    /// A move of the grid made in code: Menu from the grid, the Live TV row chosen again and a
    /// timeline that starts later all put the grid back at now by one line, and Back from the
    /// player brings the Guide back on the channel that played, at now. The box is right after each.
    func test_aJumpBackToNow_putsTheBoxBackOnToday() async throws {
        let shown = try await guideOnScreen()
        let (grid, rows) = (shown.grid, shown.rows)
        let friday = evening.addingTimeInterval(1800).formatted(.dateTime.weekday(.abbreviated)).uppercased()
        let channel = try XCTUnwrap(rows.sections.first)
        try await focusOnNow(shown)

        try await hop(shown)
        grid.contentOffset.x = offset(90)
        XCTAssertEqual(pinned(in: grid), friday, "premise: one o'clock is beside the column, and the box says Friday")
        rows.resetHorizontalScroll()
        XCTAssertEqual(grid.contentOffset.x, offset(0), accuracy: 0.01, "premise: the grid is back at the timeline's start")
        XCTAssertEqual(pinned(in: grid), today, "back at now by the line Menu and a new timeline use")

        try await hop(shown)
        grid.contentOffset.x = offset(90)
        XCTAssertEqual(pinned(in: grid), friday, "premise: moved into Friday again")
        rows.focusLiveProgramme(channelId: channel.id)
        XCTAssertEqual(grid.contentOffset.x, offset(0), accuracy: 0.01, "premise: the grid is back at the timeline's start")
        XCTAssertEqual(pinned(in: grid), today, "back at now as after Back from the player")

        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(pinned(in: grid), today)
    }

    /// The Guide's clock passing midnight with the Guide open: its timeline still starts on the
    /// evening before, which is no longer today. The box follows the clock with no move of the grid.
    func test_theGuidesClockPassingMidnight_turnsTheBox_withNoMoveOfTheGrid() async throws {
        let shown = try await guideOnScreen()
        let (grid, rows) = (shown.grid, shown.rows)
        let thursday = evening.formatted(.dateTime.weekday(.abbreviated)).uppercased()
        XCTAssertEqual(pinned(in: grid), today, "premise: at rest on the evening, by a clock ten minutes on")
        let box = try XCTUnwrap(pinnedBox(in: grid))

        // Ten past midnight, by the Guide's clock, with the guide as it was.
        let tenPast = evening.addingTimeInterval(40 * 60)
        let lineup = rows.sections
        shown.page.rootView = guide(of: lineup, halfHours(of: lineup, from: evening, count: 24), from: evening, now: tenPast, written: 2)
        await eventually { rows.parent.now == tenPast }
        XCTAssertEqual(rows.parent.now, tenPast, "premise: the Guide was handed the later clock")
        XCTAssertEqual(grid.contentOffset.x, offset(0), accuracy: 0.01, "premise: the grid was not moved")
        XCTAssertTrue(pinnedBox(in: grid) === box, "premise: nor drawn again")
        XCTAssertEqual(pinned(in: grid), thursday, "the evening beside the column is yesterday's now")

        try await focusOnNow(shown)
        try await hop(shown)
        grid.contentOffset.x = offset(30)
        XCTAssertEqual(pinned(in: grid), today, "and from midnight on the grid shows today")
        grid.contentOffset.x = offset(0)
        XCTAssertEqual(pinned(in: grid), thursday)
    }
}
