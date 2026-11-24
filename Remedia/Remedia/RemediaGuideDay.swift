// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideDay.swift
//  Remedia
//
//  The day the Guide says when its grid is moved across midnight.
//
//  Over the Guide's channel column a box says which day the grid shows: "TODAY", or a weekday. The
//  Guide wrote it at every step of a scroll, from the device's clock, and from the day the timeline
//  starts in each time the grid was drawn again. A guide that changes draws the grid again, which
//  it does about fourteen times in a row as the guide fills out after Live TV is first opened: with
//  the grid moved into tomorrow, the box then said "TODAY" beside tomorrow's programmes until the
//  grid was next moved. And the half hours of the ruler said a time and no day, so nothing on
//  screen said where midnight is.
//
//  - The box says the day of the time at the grid's left edge, where the channel column ends: the
//    first half hour to be seen beside the column. It is told that day when the grid makes it, and
//    from then on only when the day is another. A scroll asks with one comparison, and the box is
//    written once as midnight passes the column, in either direction. Nothing else is touched: no
//    layout, no other view of the grid, nothing the Guide's page keeps.
//  - "TODAY" goes by the Guide's own clock (`EPGGuide.now`, which the page moves on every 30
//    seconds), so the box follows the clock past midnight while the Guide stays open: the evening
//    at its left edge is then yesterday's, and says its weekday.
//  - A day's first half hour says its weekday beside its time, small, in the form the box says a
//    day: the word the box takes when that half hour reaches the column. Which half hour that is
//    goes by the calendar and never by counting minutes from the timeline's start: a day is 23 or
//    25 hours long when the clocks change, and where they change at midnight it begins at one
//    o'clock.
//
//  In `EPGGuideView.swift`, each marked `// Remedia:`: the coordinator's `remediaDay`; the box as
//  the grid makes it (`viewForSupplementaryElementOfKind`); the last line of `scrollViewDidScroll`,
//  where the inherited lines wrote the box; a line of `updateUIView`, for the clock;
//  `CornerView.configure`, which shows the words it is told; and a line of
//  `TimeRulerView.configure`, for the weekday.
//

import UIKit

/// The day the Guide's pinned box says, and what the box was last told.
@MainActor
final class RemediaGuideDay {
    // MARK: The rule

    /// How long a box of the Guide's ruler lasts: half an hour (`TimeRulerView.configure`).
    static let slot: TimeInterval = 30 * 60

    /// The time at the grid's left edge, where the channel column ends, with the grid at the
    /// horizontal offset `x`. The grid's content starts at the timeline's start and has
    /// `pointsPerMinute` points to a minute. The channel column lies over the grid's left side and
    /// the grid is inset by the column's width, so at rest the offset is minus that width and the
    /// edge is at the timeline's start (`EPGLayout`, and `EPGGuide.Coordinator.snappedX`).
    static func time(atLeftEdge x: CGFloat, from start: Date) -> Date {
        start.addingTimeInterval(Double((x + EPGTheme.channelColumnWidth) / EPGTheme.pointsPerMinute) * 60)
    }

    /// The day `time` is in: from its first moment up to the next day's, however long that is.
    static func day(of time: Date, calendar: Calendar) -> Range<Date> {
        let day = calendar.dateInterval(of: .day, for: time)
            ?? DateInterval(start: calendar.startOfDay(for: time), duration: 86_400)
        return day.start..<day.end
    }

    /// A day as the Guide names it: its weekday, short and in capitals, from the system's formatter.
    static func weekday(of time: Date, calendar: Calendar, locale: Locale) -> String {
        time.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated))
            .uppercased(with: locale)
    }

    /// What the pinned box says while `time` is at the grid's left edge: "TODAY" while that is in
    /// the day `now` is in, and otherwise its weekday.
    static func pinned(_ time: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        calendar.isDate(time, inSameDayAs: now) ? String(localized: "TODAY") : weekday(of: time, calendar: calendar, locale: locale)
    }

    /// What the half hour that starts at `start` says beside its time: its weekday when it is a
    /// day's first, and nothing otherwise. It is a day's first when the half hour before it started
    /// in another day, by the calendar.
    static func weekday(ofSlotAt start: Date, calendar: Calendar, locale: Locale) -> String? {
        calendar.isDate(start, inSameDayAs: start.addingTimeInterval(-slot)) ? nil : weekday(of: start, calendar: calendar, locale: locale)
    }

    // MARK: The pinned box

    /// The day the box was last told, and whether that was the day the Guide's clock was in.
    private var said: (day: Range<Date>, isToday: Bool)?
    /// How often the box was told a day. A test reads it.
    private(set) var told = 0

    /// Tells the pinned box of `grid` the day at the grid's left edge, when that is not what it says.
    ///
    /// Called at each step of a scroll and each time the Guide is drawn again, where it is one
    /// comparison while the day is the same; and with `box` where the grid makes its box, which it
    /// does at every reload: a box that is made says nothing yet, or what it said for a grid before,
    /// so it is told whatever was told last. `rows.parent` is the Guide as it now is.
    func follow(_ grid: UICollectionView, _ rows: EPGGuide.Coordinator, telling box: CornerView? = nil) {
        let time = Self.time(atLeftEdge: grid.contentOffset.x, from: rows.parent.timelineStart)
        let now = rows.parent.now
        if box == nil, let said, said.day.contains(time), said.day.contains(now) == said.isToday { return }
        let corner = IndexPath(item: 0, section: 0)
        guard let box = box ?? (grid.supplementaryView(forElementKind: EPGLayout.kindCorner, at: corner) as? CornerView) else { return }
        let day = Self.day(of: time, calendar: .current)
        said = (day, day.contains(now))
        told += 1
        box.configure(day: Self.pinned(time, now: now, calendar: .current, locale: .current), transparent: rows.parent.transparent)
    }

    // MARK: The ruler

    /// Puts its weekday on `box`, the ruler's half hour that starts at `start`, when that is a
    /// day's first: small and dim, after the half hour's `time` and on its line.
    static func mark(_ box: UIView, beside time: UILabel, at start: Date) {
        guard let name = weekday(ofSlotAt: start, calendar: .current, locale: .current) else { return }
        let label = UILabel()
        label.font = .systemFont(ofSize: 14, weight: .bold)
        label.textColor = UIColor(white: 1, alpha: 0.55)   // the Guide's second line (`EPGTheme.textSecondary`)
        label.text = name
        label.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: time.trailingAnchor, constant: 8),
            label.firstBaselineAnchor.constraint(equalTo: time.firstBaselineAnchor),
        ])
    }
}
