// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideKeep.swift
//  Remedia
//
//  How much of a playlist's guide its source keeps once it has read the feed. The source parsed every
//  day of the feed and kept all of it for as long as the app ran (39 MB for 300 channels' eight days,
//  100 MB for 1,000), though until a Live TV screen is seen the store fills one day of guide, and once
//  it has filled eight it holds them itself.
//
//  The store now says how far it fills (`fillsThrough`), and the source keeps:
//  - nothing that starts past that, with the six hours a read stays fresh and an hour more (`cut`): it is
//    not even parsed, and a request past it reads the feed again;
//  - the day ahead, which a full load asks for again while the read is fresh (a switch of profile, Refresh
//    Channels), and with it the next six hours, which the store reads again every half hour (`near`);
//  - nothing it has handed the store past that (`letGoThrough`): asked for again, it reads the feed again.
//  So the fill, the store's half-hourly reads and its full loads are answered from what is kept, as before.
//  The feed is read once more than before at the first visit to Live TV in each run of the app, for
//  the days past the launch fill (the store reads the feed every six hours, so a read is nearly always
//  fresh then), and at each full load in the middle of a read's six hours that is not the store's own
//  six-hourly one (Refresh Channels, a switch of profile, a source added or saved, a line-up whose number
//  of channels changed), whose fill crosses what was let go. A source that reads its guide a window at a
//  time (a server's own Live TV) keeps nothing of its own: the protocol's default forwards to the plain
//  fetch. Tvheadend's guide is kept as it was.
//
//  RemediaCore: the iPhone and Mac apps share it.
//

import Foundation

extension LiveTVProvider {
    /// Default: a source that keeps no guide of its own has no use for how far the store fills.
    nonisolated func fetchEPG(for channels: [UnifiedChannel], startDate: Date, endDate: Date,
                              fillsThrough ceiling: Date) async throws -> [String: [UnifiedProgram]] {
        try await fetchEPG(for: channels, startDate: startDate, endDate: endDate)
    }
}

/// What a source keeps of the guide it read.
nonisolated struct RemediaGuideKeep: Sendable {
    /// The most a full load asks for ahead: a day, `LiveTVDataStore.loadEPG`'s default. The store's half-hourly
    /// read asks for six hours.
    private static let fullLoadHours: TimeInterval = 24

    /// Nothing that starts at or past this is kept, or parsed.
    let cut: Date
    /// Everything before this is kept: the store asks for it again while the read is fresh.
    let near: Date
    /// What was handed to the store from `near` through this is let go.
    private(set) var letGoThrough: Date?

    /// Where a read for a store that fills through `ceiling`, fresh for `life`, stops: the ceiling, the read's
    /// life and an hour for the read itself.
    static func cut(fillsThrough ceiling: Date, life: TimeInterval) -> Date {
        ceiling.addingTimeInterval(life + 3600)
    }

    /// A read that landed at `read`, for a store that fills through `ceiling`, fresh for `life`.
    init(readAt read: Date, fillsThrough ceiling: Date, life: TimeInterval) {
        cut = Self.cut(fillsThrough: ceiling, life: life)
        // ponytail: a full load in the middle of a read's life replaces the store's guide and starts its fill again from
        // where that load ends, which crosses what was let go and reads the feed once more. If that shows, let a full
        // load keep the store's days past its own window, so the fill does not ask for them again.
        near = read.addingTimeInterval(life + Self.fullLoadHours * 3600)
    }

    /// Whether what is kept answers a request for `start..<end`.
    func answers(from start: Date, to end: Date) -> Bool {
        guard end <= cut else { return false }
        guard let letGoThrough else { return true }
        return end <= near || start >= letGoThrough
    }

    /// Notes that the store was handed the guide through `end`: true when that lets something go.
    mutating func handed(through end: Date) -> Bool {
        guard end > max(near, letGoThrough ?? near) else { return false }
        letGoThrough = end
        return true
    }

    /// `guide` without what was let go. A channel that loses nothing keeps its own array.
    func kept(_ guide: [String: [UnifiedProgram]]) -> [String: [UnifiedProgram]] {
        guard let letGoThrough else { return guide }
        let goes = { (program: UnifiedProgram) in program.startTime >= near && program.endTime <= letGoThrough }
        return guide.mapValues { programs in programs.contains(where: goes) ? programs.filter { !goes($0) } : programs }
    }
}
