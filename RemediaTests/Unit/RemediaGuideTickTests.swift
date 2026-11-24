// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideTickTests.swift
//  RemediaTests
//
//  The time the Guide goes by when focus moves between channels, marked at the foot of its ruler.
//  Up and Down in the Guide land on the programme that is on at a time the grid keeps, whatever
//  its width, and nothing on screen said which time that is. While focus moves Up or Down between
//  channels a fine tick stands at that time at the foot of the ruler. A move along a row, which
//  changes the time, puts the tick away, and it fades once focus has rested.
//
//  The tests sign in to nothing and ask no network: the Guide here is the grid itself, handed
//  channels and programmes made in this file. A unit test has none of tvOS's own moves, so a move
//  Up, Down or along a row is told to the grid's coordinator as tvOS tells it, in a focus context
//  made here. Where a test needs tvOS's own focus (a move the Guide makes itself), the Guide puts
//  it there, as it does in the app.
//

import SwiftUI
import XCTest
@testable import Remedia

@MainActor
final class RemediaGuideTickTests: XCTestCase {

    private var wasReduced: (() -> Bool)!
    private var wasRest: TimeInterval = 0

    override func setUp() async throws {
        wasReduced = RemediaMotion.isReduced
        RemediaMotion.isReduced = { false }
        wasRest = RemediaGuideTick.rest
        RemediaGuideTick.rest = 30   // a tick that is up stays up, but where a test is about its rest
    }

    override func tearDown() async throws {
        RemediaMotion.isReduced = wasReduced
        RemediaGuideTick.rest = wasRest
    }

    // MARK: - Times and places

    /// Thursday 5 November 2026, eight in the evening where the simulator is: where the timeline starts.
    private var eight: Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 5, hour: 20, minute: 0)) ?? .distantPast
    }

    /// The time so many minutes after eight.
    private func clock(_ minutes: Double) -> Date { eight.addingTimeInterval(minutes * 60) }

    /// Where a time so many minutes into the timeline lies along the ruler and the grid: the Guide's
    /// own measure, 7.5 points to a minute.
    private func x(_ minutes: CGFloat) -> CGFloat { minutes * EPGTheme.pointsPerMinute }

    private func at(_ channel: Int, _ programme: Int) -> IndexPath { IndexPath(item: programme, section: channel) }

    // MARK: - A Guide's data

    /// Four channels whose programmes are of four widths: half hours, a 15-minute news
    /// slot, a two-hour film, and hours.
    private let widths: [(name: String, minutes: Int)] = [("Harbor News", 30), ("Northfield", 15), ("Cinema One", 120), ("Late Desk", 60)]

    private func lineup() -> [UnifiedChannel] {
        widths.enumerated().map { index, channel in
            UnifiedChannel(id: "guide-tick:\(index)", sourceType: .genericM3U, sourceId: "guide-tick", channelNumber: nil, name: channel.name)
        }
    }

    /// Each channel's programmes, one after the other from eight o'clock across `span` minutes.
    private func programmes(of lineup: [UnifiedChannel], across span: Int = 360) -> [String: [UnifiedProgram]] {
        Dictionary(uniqueKeysWithValues: zip(lineup, widths).map { channel, width in
            (channel.id, stride(from: 0, to: span, by: width.minutes).map { from in
                UnifiedProgram(id: "\(channel.id):\(from)", channelId: channel.id, title: "\(width.minutes) minutes from \(from)",
                               startTime: clock(Double(from)), endTime: clock(Double(from + width.minutes)))
            })
        })
    }

    /// The grid as the Guide's page hands it over: see-through, under the header and the pills, its
    /// timeline from eight o'clock and its clock at ten past.
    private func guide(of lineup: [UnifiedChannel], _ programmes: [String: [UnifiedProgram]], minutes: Int = 360, written: Int) -> EPGGuide {
        EPGGuide(channels: lineup, programsByChannel: programmes, timelineStart: eight, totalMinutes: minutes, now: clock(10),
                 categoryTitles: [], selectedCategory: nil, onCategorySelect: { _ in }, onFocus: { _, _ in }, onSelect: { _, _ in },
                 topInset: EPGTheme.infoBarHeight + EPGTheme.categoryBarHeight, remediaGuideWritten: written)
    }

    // MARK: - Focus moves

    /// A focus move in the grid, as tvOS tells the grid's coordinator of it. tvOS makes these itself
    /// and refuses `init()`, so this one is made without it and answers for itself.
    private final class Move: UICollectionViewFocusUpdateContext {
        private var heading: UInt = 0
        private var from: NSIndexPath?
        private var to: NSIndexPath?

        static func make(_ heading: UIFocusHeading, from: IndexPath?, to: IndexPath?) -> Move {
            let move = class_createInstance(Move.self, 0) as! Move
            move.heading = heading.rawValue
            move.from = from.map { $0 as NSIndexPath }
            move.to = to.map { $0 as NSIndexPath }
            return move
        }

        override var focusHeading: UIFocusHeading { UIFocusHeading(rawValue: heading) }
        override var previouslyFocusedIndexPath: IndexPath? { from as IndexPath? }
        override var nextFocusedIndexPath: IndexPath? { to as IndexPath? }
        override var previouslyFocusedView: UIView? { nil }
        override var previouslyFocusedItem: UIFocusItem? { nil }
        override var nextFocusedView: UIView? { nil }
        override var nextFocusedItem: UIFocusItem? { nil }
    }

    /// Tells the grid that focus has moved, as tvOS does once a move is made. With no `to`, focus
    /// has gone to something outside the grid.
    private func tell(_ shown: OnScreen, _ heading: UIFocusHeading, from: IndexPath?, to: IndexPath?) {
        shown.rows.collectionView(shown.grid, didUpdateFocusIn: Move.make(heading, from: from, to: to), with: UIFocusAnimationCoordinator())
    }

    // MARK: - The Guide on screen

    private struct OnScreen {
        let page: UIHostingController<EPGGuide>
        let grid: UICollectionView
        let rows: EPGGuide.Coordinator
        let container: EPGContainerView
        /// The Guide's one tick.
        @MainActor var tick: UIView { rows.remediaTick.mark }
    }

    /// Waits for `condition` by the clock, `seconds` at most.
    private func eventually(_ seconds: Double = 5, _ condition: @MainActor () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !condition(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func views(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views) }

    private func labels(in view: UIView) -> [UILabel] {
        ((view as? UILabel).map { [$0] } ?? []) + view.subviews.flatMap { labels(in: $0) }
    }

    private func ruler(in grid: UICollectionView) -> TimeRulerView? {
        grid.supplementaryView(forElementKind: EPGLayout.kindTime, at: IndexPath(item: 0, section: 0)) as? TimeRulerView
    }

    private func focusedPath(in grid: UICollectionView) -> IndexPath? {
        (UIFocusSystem.focusSystem(for: grid)?.focusedItem as? ProgramCellView).flatMap { grid.indexPath(for: $0) }
    }

    /// Whether the tick is up: whole, in the ruler the grid has now.
    private func shows(_ shown: OnScreen) -> Bool {
        let tick = shown.tick
        return tick.superview != nil && tick.superview === ruler(in: shown.grid) && !tick.isHidden && tick.alpha == 1
    }

    /// How long each animation on `view` takes: none where nothing moves.
    private func motion(on view: UIView) -> [CFTimeInterval] {
        (view.layer.animationKeys() ?? []).compactMap { view.layer.animation(forKey: $0)?.duration }
    }

    /// The Guide's grid on screen, as the Guide's page hands it over: the four channels, across six
    /// hours from eight o'clock, with the Guide's clock at ten past. Its guide arrives after its
    /// channels, as in the app, which is when the Guide puts its grid at rest.
    private func guideOnScreen() async throws -> OnScreen {
        let lineup = lineup()
        let page = UIHostingController(rootView: guide(of: lineup, [:], written: 1))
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
        await eventually { found()?.numberOfSections == 4 }
        let grid = try XCTUnwrap(found(), "premise: the Guide's grid is on screen")
        let rows = try XCTUnwrap(grid.delegate as? EPGGuide.Coordinator)
        let container = try XCTUnwrap(grid.superview as? EPGContainerView)

        page.rootView = guide(of: lineup, programmes(of: lineup), written: 2)
        await eventually { grid.numberOfSections == 4 && grid.numberOfItems(inSection: 1) == 24 && self.ruler(in: grid) != nil }
        grid.layoutIfNeeded()
        XCTAssertEqual((0..<4).map { grid.numberOfItems(inSection: $0) }, [12, 24, 3, 6], "premise: the Guide lists the four channels' programmes")
        XCTAssertNotNil(ruler(in: grid), "premise: the ruler is on screen")
        // The Guide notes where it holds its grid sideways at the grid's first scroll. A nudge down and
        // back makes sure it has, so that a move between channels tells the grid to go nowhere.
        grid.contentOffset.y += 1
        grid.contentOffset.y -= 1
        XCTAssertEqual(grid.contentOffset.x, -EPGTheme.channelColumnWidth, accuracy: 0.01,
                       "premise: the grid is at rest, with eight o'clock beside the channel column")
        return OnScreen(page: page, grid: grid, rows: rows, container: container)
    }

    /// tvOS's own focus put on the programme at `path`, by the Guide itself, as it puts focus on
    /// the channel that played after Back from the player.
    private func focus(_ shown: OnScreen, on path: IndexPath) async throws {
        let end = Date().addingTimeInterval(4)
        var asked = Date.distantPast
        while focusedPath(in: shown.grid) != path, Date() < end {
            if Date().timeIntervalSince(asked) > 0.5 {   // asked again where the window had lost key, and the request with it
                shown.grid.window?.makeKey()
                shown.container.focusGridCell(at: path, in: shown.grid)
                asked = Date()
            }
            try? await Task.sleep(for: .milliseconds(2))
        }
        let landed = focusedPath(in: shown.grid) == path
        XCTAssertTrue(landed, "premise: tvOS's focus is on the programme at \(path)")
        if !landed { throw XCTSkip("the test cannot go on without tvOS's focus") }
    }

    // MARK: - The rule

    /// The tick stands where its time lies along the ruler: at the timeline's start when that is its
    /// time, and 7.5 points on for each minute, which is where the Guide's layout puts a programme
    /// that starts then and the ruler its half hour. It is a fine mark at the ruler's foot: under the
    /// line the ruler's words stand on, down past its boxes, and inside the ruler, so the ruler's own
    /// cut under the channel column cuts the tick too.
    func test_theTickStandsAtItsTimeAlongTheRuler_atTheRulersFoot_underItsWords() throws {
        func place(_ minutes: Double) -> CGRect { RemediaGuideTick.frame(at: clock(minutes), from: eight) }

        XCTAssertEqual(place(0).minX, 0, "the timeline's start is the ruler's left end")
        XCTAssertEqual(place(30).minX, 225, "half an hour on: 7.5 points to a minute")
        XCTAssertEqual(place(150).minX, 1125)
        XCTAssertEqual(place(10).minX, 75, "ten past, which is no half hour's start")
        XCTAssertEqual(place(15).minX, x(15), accuracy: 0.5, "a quarter past")
        XCTAssertEqual(place(15).minX, place(15).minX.rounded(), "on a whole point, so its edges are sharp")
        XCTAssertEqual(place(30).size, RemediaGuideTick.size)
        XCTAssertLessThanOrEqual(RemediaGuideTick.size.width, 4, "a fine tick")
        XCTAssertGreaterThanOrEqual(RemediaGuideTick.size.height, 8, "tall enough to be seen from a sofa")

        // The Guide's own layout: a programme's cell starts a gap after its time's place.
        let lineup = lineup()
        let asked = guide(of: lineup, programmes(of: lineup), written: 1)
        let (rows, layout) = (EPGGuide.Coordinator(asked), EPGLayout())
        rows.apply(asked, to: layout)
        for (path, minutes) in [(at(0, 1), 30.0), (at(1, 3), 45.0), (at(2, 1), 120.0), (at(3, 2), 120.0)] {
            let cell = try XCTUnwrap(layout.layoutAttributesForItem(at: path), "premise: the layout places the programme at \(path)").frame
            XCTAssertEqual(place(minutes).minX, cell.minX - EPGTheme.cellSpacing, accuracy: 0.5,
                           "the programme at \(path), which starts \(minutes) minutes in")
        }

        // The ruler's own boxes and words.
        let times = TimeRulerView(frame: CGRect(x: 0, y: 0, width: x(360), height: EPGTheme.timelineHeight))
        times.configure(start: eight, totalMinutes: 360, transparent: true)
        let boxes = times.subviews.sorted { $0.frame.minX < $1.frame.minX }
        XCTAssertEqual(boxes.count, 12, "premise: a box for each half hour")
        guard boxes.count == 12 else { return }
        XCTAssertEqual(place(30).minX, boxes[1].frame.minX - EPGTheme.cellSpacing, accuracy: 0.5, "where the ruler's half past eight begins")
        boxes[0].layoutIfNeeded()
        let words = try XCTUnwrap(labels(in: boxes[0]).first, "premise: the first half hour says its time")
        let said = boxes[0].convert(words.frame, to: times)
        let under = place(5)   // five past eight
        XCTAssertGreaterThan(under.minX, said.minX, "premise: five past eight is right under the half hour's words")
        XCTAssertLessThan(under.maxX, said.maxX, "premise: five past eight is right under the half hour's words")
        XCTAssertGreaterThanOrEqual(under.minY, said.minY + words.font.ascender, "under the line the ruler's words stand on")
        XCTAssertEqual(under.maxY, EPGTheme.timelineHeight, "down to the ruler's foot")
        XCTAssertGreaterThan(under.maxY, boxes[0].frame.maxY, "which is under its boxes")
        XCTAssertTrue(times.bounds.contains(under), "and inside the ruler")
    }

    // MARK: - The Guide on screen

    /// At 8:30 the tick stays on 8:30 as focus crosses a 15-minute news slot and
    /// a two-hour film. Then a move along a row to another time, which puts the tick away at once,
    /// and Down again: the tick is at the new time. A programme that is on is gone by at the Guide's
    /// clock, and so is its tick. The tick is one view inside the ruler, over no programme, and
    /// showing it moves nothing else of the Guide.
    func test_theTickStaysOnItsTime_acrossProgrammesOfAnyWidth_andIsAtTheNewTime_afterAMoveAlongARow() async throws {
        let shown = try await guideOnScreen()
        let (grid, rows, tick) = (shown.grid, shown.rows, shown.tick)
        let times = try XCTUnwrap(ruler(in: grid))
        func cell(_ path: IndexPath) throws -> CGRect {
            try XCTUnwrap(grid.layoutAttributesForItem(at: path), "premise: the grid places the programme at \(path)").frame
        }
        XCTAssertFalse(shows(shown), "with nothing moved, there is no tick")

        // Half past eight: focus moved along the first channel's row to the programme that starts then.
        tell(shown, .right, from: at(0, 0), to: at(0, 1))
        XCTAssertFalse(shows(shown), "a move along a row shows no tick")
        let before = (offset: grid.contentOffset, handed: rows.remediaRows.made + rows.remediaRows.kept)

        // Down onto the 15-minute slot that is on at half past eight.
        tell(shown, .down, from: at(0, 1), to: at(1, 2))
        XCTAssertTrue(shows(shown), "a move Down to another channel shows the tick")
        XCTAssertEqual(tick.frame.minX, x(30), "at half past eight")
        XCTAssertEqual(tick.frame, RemediaGuideTick.frame(at: clock(30), from: eight), "where the rule puts it")
        let halfPast = try XCTUnwrap(times.subviews.first { box in
            labels(in: box).first?.text == self.clock(30).formatted(.dateTime.hour().minute())
        }, "premise: the ruler's half hour at half past eight")
        XCTAssertEqual(tick.frame.minX, halfPast.frame.minX - EPGTheme.cellSpacing, accuracy: 0.5, "where the ruler's half past eight begins")

        // Down onto the two-hour film, and back Up: the tick has not moved, whatever is in focus.
        let (slot, film) = (try cell(at(1, 2)), try cell(at(2, 0)))
        XCTAssertEqual(slot.width, x(15) - 2 * EPGTheme.cellSpacing, accuracy: 0.5, "premise: the slot is a quarter of an hour wide")
        XCTAssertEqual(film.width, x(120) - 2 * EPGTheme.cellSpacing, accuracy: 0.5, "premise: the film is two hours wide")
        tell(shown, .down, from: at(1, 2), to: at(2, 0))
        XCTAssertTrue(shows(shown), "on the film's channel the tick is still up")
        XCTAssertEqual(tick.frame.minX, x(30), "still at half past eight")
        XCTAssertGreaterThan(abs(film.midX - tick.frame.midX), 200, "which is not the film's middle: that is at nine")
        XCTAssertGreaterThan(abs(slot.midX - tick.frame.midX), 40, "nor the slot's")
        tell(shown, .up, from: at(2, 0), to: at(1, 2))
        XCTAssertTrue(shows(shown), "a move Up shows it too")
        XCTAssertEqual(tick.frame.minX, x(30))

        // In the ruler's band, over no programme: a view over a programme's frame would keep focus from it.
        let onGrid = times.convert(tick.frame, to: grid)
        XCTAssertTrue(times.frame.contains(onGrid), "inside the ruler: \(onGrid) in \(times.frame)")
        for path in grid.indexPathsForVisibleItems {
            XCTAssertFalse(try cell(path).intersects(onGrid), "over no programme: \(path)")
        }

        // Along the film's row to ten o'clock: that is another time, and the tick is gone at once.
        tell(shown, .down, from: at(1, 2), to: at(2, 0))
        tell(shown, .right, from: at(2, 0), to: at(2, 1))
        XCTAssertEqual(tick.alpha, 0, "a move along a row puts the tick away")
        XCTAssertEqual(motion(on: tick), [], "at once: the time it stood on is no longer the grid's")
        tell(shown, .down, from: at(2, 1), to: at(3, 2))
        XCTAssertTrue(shows(shown), "Down again shows it")
        XCTAssertEqual(tick.frame.minX, x(120), "at ten o'clock, the new time")

        // Back along the row onto the film that is on: the grid goes by its clock there, ten past eight.
        tell(shown, .left, from: at(2, 1), to: at(2, 0))
        XCTAssertEqual(tick.alpha, 0)
        tell(shown, .down, from: at(2, 0), to: at(3, 0))
        XCTAssertTrue(shows(shown))
        XCTAssertEqual(tick.frame.minX, x(10), "a programme that is on is gone by at the Guide's clock: ten past eight")

        // One view, and nothing else of the Guide moved for it.
        XCTAssertTrue(tick === rows.remediaTick.mark, "the one tick")
        XCTAssertEqual(views(grid).filter { $0 === tick }.count, 1, "in the grid once")
        XCTAssertFalse(tick.isUserInteractionEnabled, "it takes no press")
        XCTAssertEqual(rows.remediaRows.made + rows.remediaRows.kept, before.handed, "the grid was not handed its data again")
        XCTAssertTrue(ruler(in: grid) === times, "nor was its ruler made again")
        // The Guide moves its grid with an animation, so where the grid ends is read once that has had its time.
        // Along its hours it is where it was. Up and down the Guide follows focus with its rows, as it always did.
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(grid.contentOffset.x, before.offset.x, accuracy: 0.01, "nor was the grid moved along its hours")
    }

    /// The time the grid keeps can lie left of the hours on screen: focus on a programme that began
    /// before the hours the grid has been moved to. Down then lands by the time at the grid's left
    /// edge, and that is where the tick stands: whole, beside the channel column, where the ruler's
    /// own cut ends.
    func test_whereTheGridsTimeLiesLeftOfTheHoursOnScreen_theTickStandsAtTheGridsLeftEdge_wholeBesideTheChannelColumn() async throws {
        let shown = try await guideOnScreen()
        let (grid, tick) = (shown.grid, shown.tick)
        let moved = x(30) - EPGTheme.channelColumnWidth   // the grid's offset with half past eight at its left edge

        // Along the film's row onto the film that is on: the grid goes by its clock, ten past eight. For a
        // moment after a move along a row the Guide lets its grid be moved sideways.
        tell(shown, .left, from: at(2, 1), to: at(2, 0))
        grid.contentOffset.x = moved
        grid.layoutIfNeeded()
        XCTAssertEqual(grid.contentOffset.x, moved, accuracy: 0.01, "premise: the grid took the move, and half past eight is at its left edge")

        tell(shown, .down, from: at(2, 0), to: at(3, 0))
        XCTAssertTrue(shows(shown), "the tick is up")
        XCTAssertEqual(tick.frame.minX, x(30), "at half past eight: the time at the grid's left edge, which Down lands by, and not ten past")
        let times = try XCTUnwrap(ruler(in: grid), "premise: the grid has its ruler")
        let cut = try XCTUnwrap(times.layer.mask, "premise: the ruler is cut off under the channel column").frame
        XCTAssertEqual(cut.minX, x(30), accuracy: 0.01, "premise: the ruler's cut ends at the grid's left edge")
        XCTAssertGreaterThanOrEqual(tick.frame.minX, cut.minX, "the tick is whole beside the channel column")
        XCTAssertLessThanOrEqual(tick.frame.maxY, cut.maxY, "and inside what the ruler shows")
        // The Guide moves its grid with an animation, so where the grid ends is read once that has had its time.
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(grid.contentOffset.x, moved, accuracy: 0.01, "the grid was not moved for it: half past eight is still at its left edge")
    }

    /// Up or Down on a remote does not always land where tvOS first offers: the Guide turns an
    /// offer down that is not the programme at its time and puts focus there itself, a turn of the
    /// run loop later, and such a landing comes with no heading. The tick is shown where the move
    /// is steered, and the landing leaves it there.
    func test_aMoveTheGuideSteers_showsTheTickAtTheTimeItIsSteeredBy_andItsLandingLeavesTheTickThere() async throws {
        let shown = try await guideOnScreen()
        let (grid, rows, tick) = (shown.grid, shown.rows, shown.tick)
        try await focus(shown, on: at(0, 0))
        try await focus(shown, on: at(0, 1))   // along the row: the grid goes by half past eight
        XCTAssertFalse(shows(shown), "premise: no tick yet")

        // Down: tvOS offers the second channel's first programme, eight to a quarter past, which is not on at half past.
        let allowed = rows.collectionView(grid, shouldUpdateFocusIn: Move.make(.down, from: at(0, 1), to: at(1, 0)))
        XCTAssertFalse(allowed, "premise: the Guide turns the offer down, and steers")
        XCTAssertTrue(shows(shown), "the tick is up as the move is steered")
        XCTAssertEqual(tick.frame.minX, x(30), "at half past eight, the time it is steered by")

        await eventually { self.focusedPath(in: grid) == self.at(1, 2) }
        XCTAssertEqual(focusedPath(in: grid), at(1, 2), "premise: focus landed on the slot that is on at half past eight")
        XCTAssertTrue(shows(shown), "the landing leaves the tick up")
        XCTAssertEqual(tick.frame.minX, x(30))
    }

    /// The Guide moves focus to another channel itself too: back from the player it lands on the
    /// channel that played. That is no move Up or Down, and shows no tick. And focus that comes
    /// into the grid from outside it (the pills, the corner picture) takes its time from where it
    /// lands: a tick still up from before is put away.
    func test_aJumpOfTheGuidesOwn_showsNoTick_andFocusThatComesIntoTheGrid_putsTheTickAway() async throws {
        let shown = try await guideOnScreen()
        let tick = shown.tick
        try await focus(shown, on: at(0, 0))
        try await focus(shown, on: at(0, 1))
        try await focus(shown, on: at(2, 0))   // to another channel, by no arrow
        try await Task.sleep(for: .milliseconds(500))   // a tick would be up by now
        XCTAssertFalse(shows(shown), "a jump of the Guide's own is no move Up or Down")
        XCTAssertEqual(tick.alpha, 0)

        tell(shown, .down, from: at(2, 0), to: at(3, 0))
        XCTAssertTrue(shows(shown), "premise: a move Down from there shows the tick")
        tell(shown, [], from: at(3, 0), to: at(1, 2))
        XCTAssertTrue(shows(shown), "and a landing on another channel with no heading, as a steered move's is, leaves it up")

        tell(shown, [], from: nil, to: at(0, 0))
        XCTAssertEqual(tick.alpha, 0, "focus that comes into the grid from outside puts it away")
        XCTAssertEqual(motion(on: tick), [], "at once")
    }

    /// Focus that leaves the grid (Up to the pills, to the corner picture, to the sidebar) takes the
    /// tick with it at once. tvOS tells the grid of such a move with no next programme, and the grid
    /// returns there before the tick's own line. Left to its rest, the tick stood lit for about a
    /// second under a pill in focus, and faded there.
    func test_focusThatLeavesTheGrid_putsTheTickAwayAtOnce_andLeavesNoFadeWaiting() async throws {
        let shown = try await guideOnScreen()
        let (rows, tick) = (shown.rows, shown.tick)
        tell(shown, .right, from: at(1, 1), to: at(1, 2))   // along the second channel's row: the grid goes by half past eight
        tell(shown, .up, from: at(1, 2), to: at(0, 1))
        XCTAssertTrue(shows(shown), "premise: a move Up onto the first channel shows the tick")
        XCTAssertEqual(motion(on: tick), [RemediaMotion.quick], "premise: it is still coming in")
        XCTAssertNotNil(rows.remediaTick.resting, "premise: and its fade waits for focus to rest")

        // Up again, to the pills: what has focus next is no programme of the grid.
        tell(shown, .up, from: at(0, 1), to: nil)
        XCTAssertEqual(tick.alpha, 0, "focus that leaves the grid takes the tick with it")
        XCTAssertEqual(motion(on: tick), [], "at once, with no fade")
        XCTAssertNil(rows.remediaTick.resting, "and no fade is left waiting")
    }

    /// The same with tvOS's own focus, which the Guide itself moves from a programme to the pills,
    /// as an Up swipe on the first channel's row has it moved: tvOS tells the grid that focus has
    /// left it, and the tick is gone by the time the pill has focus.
    func test_tvOSsFocus_movedFromAProgrammeToThePills_takesTheTickWithIt() async throws {
        let shown = try await guideOnScreen()
        let (grid, tick) = (shown.grid, shown.tick)
        try await focus(shown, on: at(0, 0))
        try await focus(shown, on: at(0, 1))   // along the row: the grid goes by half past eight
        tell(shown, .up, from: at(1, 2), to: at(0, 1))
        XCTAssertTrue(shows(shown), "premise: the tick is up, with tvOS's focus on the first channel")

        let focusSystem = try XCTUnwrap(UIFocusSystem.focusSystem(for: grid))
        let end = Date().addingTimeInterval(4)
        var asked = Date.distantPast
        while !(focusSystem.focusedItem is GuideCategoryPillCell), Date() < end {
            if Date().timeIntervalSince(asked) > 0.5 {   // asked again where the window had lost key, and the request with it
                grid.window?.makeKey()
                shown.container.moveFocusToCategories()
                asked = Date()
            }
            try? await Task.sleep(for: .milliseconds(2))
        }
        guard focusSystem.focusedItem is GuideCategoryPillCell else { return XCTFail("premise: tvOS's focus is on a pill") }
        XCTAssertEqual(tick.alpha, 0, "tvOS told the grid that focus had left it, and the tick went with it")
        XCTAssertEqual(motion(on: tick), [], "at once, with no fade")
    }

    /// The tick fades once focus has rested. It comes in the app's quick length and stays
    /// while focus goes on moving between channels: each such move begins its rest again. Once no
    /// move has followed for the rest, it fades in the app's settle length.
    func test_theTickStaysWhileFocusGoesOnMovingBetweenChannels_andFadesOnceFocusHasRested() async throws {
        XCTAssertEqual(wasRest, RemediaMotion.settle * 3, "the rest as shipped: three of the app's settle lengths, about a second")
        // A long rest, so that a Mac that is slow to come back from a wait here is still well inside it.
        // `tearDown` puts the app's own rest back.
        let rest = 2.0
        RemediaGuideTick.rest = rest
        let shown = try await guideOnScreen()
        let tick = shown.tick
        tell(shown, .right, from: at(0, 0), to: at(0, 1))

        let first = Date()
        tell(shown, .down, from: at(0, 1), to: at(1, 2))
        XCTAssertTrue(shows(shown), "premise: the tick is up")
        XCTAssertEqual(motion(on: tick), [RemediaMotion.quick], "it comes in the app's quick length")

        try await Task.sleep(for: .milliseconds(1200))
        let second = Date()
        if second.timeIntervalSince(first) < rest - 0.2 { XCTAssertTrue(shows(shown), "it is up until its rest is over") }
        tell(shown, .down, from: at(1, 2), to: at(2, 0))

        // The fade is on the tick for a settle and no longer, and a busy Mac can hand this test the main
        // thread back later than that. So the window's clock is stopped here, as other tests of a motion
        // stop theirs: what is put on the tick from now on is held at its start, to be read whenever.
        await eventually { self.motion(on: tick).isEmpty }
        XCTAssertEqual(motion(on: tick), [], "premise: nothing moves on the tick, long after it came in")
        let glass = try XCTUnwrap(tick.window, "premise: the tick is on screen").layer
        glass.timeOffset = glass.convertTime(CACurrentMediaTime(), from: nil)
        glass.speed = 0

        // Past the end of the first move's rest, and short of the second's.
        try await Task.sleep(for: .seconds(max(0, rest + 0.3 - Date().timeIntervalSince(first))))
        if Date().timeIntervalSince(second) < rest - 0.2 {
            XCTAssertTrue(shows(shown), "a move between channels made while it is up begins its rest again")
        }

        await eventually(rest + 20) { tick.alpha == 0 }
        XCTAssertEqual(tick.alpha, 0, "once focus has rested, the tick goes")
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(second), rest - 0.05, "and not before the rest is over")
        XCTAssertEqual(motion(on: tick), [RemediaMotion.settle], "it fades, in the app's settle length")

        // A move Down while it fades brings it back, where it was.
        tell(shown, .down, from: at(2, 0), to: at(3, 0))
        XCTAssertTrue(shows(shown), "a move made while it fades shows it again")
        XCTAssertEqual(tick.frame.minX, x(30))
    }

    /// With Reduce Motion on there is no fade: the tick is simply there, and simply gone.
    func test_withReduceMotion_theTickIsSimplyThere_andSimplyGone() async throws {
        RemediaMotion.isReduced = { true }
        RemediaGuideTick.rest = 0.3
        let shown = try await guideOnScreen()
        let tick = shown.tick
        tell(shown, .right, from: at(0, 0), to: at(0, 1))

        tell(shown, .down, from: at(0, 1), to: at(1, 2))
        XCTAssertTrue(shows(shown), "there at once")
        XCTAssertEqual(tick.frame.minX, x(30))
        XCTAssertEqual(motion(on: tick), [], "with no motion")

        await eventually { tick.alpha == 0 }
        XCTAssertEqual(tick.alpha, 0, "gone once focus has rested")
        XCTAssertEqual(motion(on: tick), [], "with no motion")
    }

    /// A guide that is written again draws the grid again, and the ruler adds a box for each half
    /// hour the timeline has grown by. The tick stands in the ruler the grid has now, at its time,
    /// and over the ruler's boxes, also those made after it.
    func test_afterTheGuideIsWrittenAgain_theTickStandsInTheRulerTheGridHasNow_overItsBoxes() async throws {
        let shown = try await guideOnScreen()
        let (grid, tick) = (shown.grid, shown.tick)
        tell(shown, .right, from: at(0, 0), to: at(0, 1))
        tell(shown, .down, from: at(0, 1), to: at(1, 2))
        XCTAssertTrue(shows(shown), "premise: the tick is up")

        // The guide fills out: two hours more for each channel, and the store's count of its writes moves on.
        let lineup = shown.rows.sections
        shown.page.rootView = guide(of: lineup, programmes(of: lineup, across: 480), minutes: 480, written: 3)
        await eventually { grid.numberOfItems(inSection: 0) == 16 }
        grid.layoutIfNeeded()
        XCTAssertEqual(grid.numberOfItems(inSection: 0), 16, "premise: the grid was drawn again")

        tell(shown, .right, from: at(1, 1), to: at(1, 2))
        tell(shown, .down, from: at(1, 2), to: at(2, 0))
        let times = try XCTUnwrap(ruler(in: grid), "premise: the grid has its ruler")
        XCTAssertTrue(tick.superview === times, "in the ruler the grid has now")
        XCTAssertTrue(shows(shown))
        XCTAssertEqual(tick.frame.minX, x(30), "at half past eight")
        XCTAssertEqual(views(grid).filter { $0 === tick }.count, 1, "the one tick, in the grid once")

        // The timeline grows once more, with the tick in the ruler: the ruler makes its new boxes after it.
        times.configure(start: eight, totalMinutes: 540, transparent: true)
        let boxes = times.subviews.filter { $0 !== tick }
        XCTAssertEqual(boxes.count, 18, "premise: the ruler has a box for each half hour of nine hours")
        XCTAssertFalse(times.subviews.last === tick, "premise: the ruler made boxes after the tick was put in it")
        XCTAssertTrue(boxes.allSatisfy { $0.layer.zPosition < tick.layer.zPosition }, "the tick is drawn over every box")
    }
}
