// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideChange.swift
//  Remedia
//
//  What a change of the guide costs while the Guide is on screen.
//
//  `RemediaGuideFocus.swift` keeps the page's programmes and the grid's rows while the guide is the
//  same, which made a focus move cheap. A guide that really changes still makes all of it again on
//  the main thread, and it changes about fourteen times in a row the first time Live TV is opened,
//  as the guide fills out half a day at a time. Measured on a Mac, with the Guide on screen through
//  that fill: 1.3 s of the main thread with 300 channels, and 10 s with 2,000 channels that have no
//  guide beside them, 4.4 s of it in one piece.
//
//  Profiles of the larger case said where it went, and each of four things answers one part:
//
//  - More than half of the fill was the String Catalog. A channel with no guide is given a block
//    for every four hours of the timeline, and the block's words were looked up for each block.
//    `RemediaGuidePlaceholders.noGuide` is those words, looked up once.
//  - A third of a plain write was SwiftUI going through those blocks, made again each time, to see
//    whether the grid is handed what it was handed before. `RemediaGuidePlaceholders` keeps a
//    channel's blocks, so they are the same arrays and nothing is gone through.
//  - A sixth of the fill was the grid's rows. The loop in `Coordinator.apply` copies each
//    programme three times on its way into a row, and frees the rows it had.
//    `RemediaGuideRows.lean` makes the same rows from each programme's two times, read where the
//    programme lies, and copies a programme once or not at all.
//  - A tenth of the fill was the time ruler, which made a box and a label for every half hour of
//    the timeline again each time the timeline grew. It keeps the boxes it has: four marked lines
//    in `TimeRulerView.configure`, and nothing in this file.
//
//  In other files, each marked `// Remedia:`. In `GuideLayoutView.swift`: the title in
//  `placeholderPrograms`, and its call in `programsByChannel`. In `EPGGuideView.swift`: two lines
//  of `Coordinator.apply`, the call of `lean` and the head of its loop, and the four in
//  `TimeRulerView.configure`.
//

import UIKit

/// The blocks a channel with no guide is given in the Guide, kept from one making of the page's
/// programmes to the next.
///
/// A block is one of the Guide's placeholder programmes, four hours long, and a channel has one for
/// every four hours of the timeline. The page made them all again each time it made its
/// programmes: the same blocks, in new arrays. SwiftUI then holds what the grid is handed against
/// what it was handed before, and where two arrays are not the very same array it goes through
/// them programme by programme. So the blocks a channel was given are handed over again as they
/// are, and a timeline that grew is given the blocks it adds, made by the page's own maker
/// (`placeholderPrograms`).
@MainActor
final class RemediaGuidePlaceholders {
    /// What each block says, looked up in the String Catalog the first time one is made and never
    /// again: the app is started anew when the Apple TV's language changes. A test sets it.
    static var noGuide = String(localized: "No guide data available.")
    /// How many blocks were made, by every page of this run of the app. A test reads it.
    private(set) static var made = 0

    private var start: Date?
    private var kept: [String: [UnifiedProgram]] = [:]

    /// The blocks of `channel` for a timeline from `start` across `spanMinutes`: the ones kept,
    /// with what a longer timeline adds, or without what a shorter one has no room for. `make`
    /// is the page's own maker, which lays blocks from a time across so many minutes; it is asked
    /// only for blocks past the last one kept, which begin where that one ends.
    func blocks(of channel: String, from start: Date, spanMinutes: Int,
                by make: (_ channel: String, _ from: Date, _ minutes: Int) -> [UnifiedProgram]) -> [UnifiedProgram] {
        if start != self.start {
            self.start = start
            kept = [:]
        }
        let end = start.addingTimeInterval(TimeInterval(spanMinutes * 60))
        var blocks = kept[channel] ?? []
        let made = blocks.last?.endTime ?? start
        if made < end {
            let more = make(channel, made, Int(end.timeIntervalSince(made) / 60))
            Self.made += more.count
            blocks += more
        } else if let last = blocks.last, last.startTime >= end {
            blocks = blocks.filter { $0.startTime < end }
        } else {
            return blocks
        }
        kept[channel] = blocks
        return blocks
    }
}

extension RemediaGuideRows {
    /// Makes the rows of `guide` and says so, or says that they are left to the loop in
    /// `EPGGuide.Coordinator.apply`, which a grid handed no count of the guide's writes still runs.
    ///
    /// The rows are the ones that loop makes: of each channel, the programmes that touch the
    /// timeline, by where they start, each as wide as its time and no wider than up to the next. A
    /// test holds the two against each other.
    ///
    /// That loop copies every programme into a pair with its place, copies the pairs to sort
    /// them, and copies each programme again into its row. A programme is eighteen fields, most of
    /// them counted references, so that is what a row costs. Here only a programme's two times are
    /// read, where it lies, and its place is kept beside its index. A row's programmes are then:
    /// - a stretch of the channel's own array, when the row is in its order with nothing cut from
    ///   its middle. A stretch that is all of the array is the array as it was handed over, with
    ///   nothing copied: Swift turns a slice of a whole array back into that array's own storage.
    ///   That is every channel with no guide, and a channel whose guide lies inside the timeline.
    ///   A shorter stretch is one copy: the programmes that ended before the timeline are cut.
    /// - picked out one at a time otherwise: a guide that is out of order, or has a stray in it.
    static func lean(_ guide: EPGGuide, into spans: inout [[EPGLayout.Span]], _ programmes: inout [[UnifiedProgram]],
                     _ channels: inout [UnifiedChannel]) -> Bool {
        guard guide.remediaGuideWritten != nil else { return false }
        let total = Double(guide.totalMinutes)
        let timelineStart = guide.timelineStart
        spans.reserveCapacity(guide.channels.count)
        programmes.reserveCapacity(guide.channels.count)
        var places: [Place] = []
        for channel in guide.channels {
            let handed = guide.programsByChannel[channel.id] ?? []
            let inOrder = handed.withUnsafeBufferPointer { place($0, from: timelineStart, total: total, into: &places) }
            spans.append(row(of: places))
            if inOrder, let first = places.first, let last = places.last, last.at - first.at + 1 == places.count {
                programmes.append(Array(handed[first.at...last.at]))
            } else {
                programmes.append(places.map { handed[$0.at] })
            }
        }
        channels.append(contentsOf: guide.channels)
        return true
    }

    /// Where a programme lies on the timeline, in minutes from its start, and which of its channel's
    /// programmes it is.
    private typealias Place = (cs: Double, ce: Double, at: Int)

    /// Fills `places` with the programmes of `stored` that touch the timeline, by where they start,
    /// and says whether that is the order they were stored in. Only a programme's two times are
    /// read, where it lies: the loop in `apply` reads them as `start` and `stop`, its own names in
    /// its own file for these two.
    private static func place(_ stored: UnsafeBufferPointer<UnifiedProgram>, from timelineStart: Date, total: Double,
                              into places: inout [Place]) -> Bool {
        let minStart = -Double(EPGTheme.channelColumnWidth) / Double(EPGTheme.pointsPerMinute)
        places.removeAll(keepingCapacity: true)
        places.reserveCapacity(stored.count)
        var inOrder = true
        for at in stored.indices {
            let startMin = stored[at].startTime.timeIntervalSince(timelineStart) / 60
            let endMin = stored[at].endTime.timeIntervalSince(timelineStart) / 60
            guard endMin > 0, startMin < total else { continue }
            let cs = max(minStart, startMin)
            if let before = places.last, cs < before.cs { inOrder = false }
            places.append((cs, min(total, endMin), at))
        }
        // The order the loop's `sorted` gives: places already in order are left as they are.
        if !inOrder { places.sort { $0.cs < $1.cs } }
        return inOrder
    }

    /// A row's programmes as the layout has them: each as wide as its time, and no wider than up to
    /// the next.
    private static func row(of places: [Place]) -> [EPGLayout.Span] {
        let ppm = EPGTheme.pointsPerMinute
        var row: [EPGLayout.Span] = []
        row.reserveCapacity(places.count)
        for (index, place) in places.enumerated() {
            let x = CGFloat(place.cs) * ppm
            var width = CGFloat(place.ce - place.cs) * ppm
            if index + 1 < places.count { width = min(width, CGFloat(places[index + 1].cs) * ppm - x) }
            row.append(EPGLayout.Span(x: x, width: max(width, 2)))
        }
        return row
    }
}
