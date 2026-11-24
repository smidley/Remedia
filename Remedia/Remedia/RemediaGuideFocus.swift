// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideFocus.swift
//  Remedia
//
//  A focus move in the Guide draws the info bar and the backdrop again, and nothing else.
//
//  The Guide's page (`GuideLayoutView`) kept the channel and the programme in focus as two
//  `@State` values, and the whole page read them. So every move between programmes ran
//  the page's body again: the guide was copied and every channel with no guide was given its
//  placeholder programmes, the tabs were worked out, and the grid was handed all of it, where
//  `Coordinator.apply` made every row of every channel again. Measured on a Mac with 300 channels
//  and eight days loaded: 37 ms of the main thread a move, where a frame lasts 17; with 2,000
//  channels that have no guide beside them, half a second a move.
//
//  Three things stop that, and each stands without the others:
//
//  - `RemediaGuideFocus` is where the channel and programme in focus are kept. The page holds it
//    without watching it, and the two things that show what is in focus, the info bar and the
//    backdrop, each read it from a small view of their own (`Follower`). A focus move draws those
//    again and does not run the page's body.
//  - `RemediaGuideProgrammes` keeps the programmes the page hands the grid, the guide with its
//    placeholders, for as long as what they are made of is the same. The page is still drawn
//    again for other reasons: the 30 second clock, the backdrop's own fade, a channel going to
//    the corner, the store saying anything at all.
//  - `RemediaGuideRows` is asked by the grid, each time it is handed the page's data, whether its
//    rows are still the rows of that data. While they are, the rows are kept and only the clock
//    is moved on: the now-line, and how much of a programme has aired.
//
//  What the programmes and the rows are made of is the guide, the channels listed, where the
//  timeline starts and how long it is. The guide is hundreds of channels of hundreds of
//  programmes, so it is not compared: the store counts each write of it
//  (`LiveTVDataStore.remediaEPGWrites`), and the same count is the same guide.
//
//  In other files, each marked `// Remedia:`. In `GuideLayoutView.swift`: where the focus and
//  the programmes are kept, the two lines in `programsByChannel`, the info bar's line, the
//  backdrop's task, and the argument that hands the grid the count. In `EPGGuideView.swift`: that
//  argument's property, the coordinator's `remediaRows`, the first line of `apply`, and
//  `EPGLayout.remediaSet(now:)`. In `LiveTVDataStore.swift`: the count of the guide's writes.
//

import Combine
import SwiftUI

/// The channel and the programme that have focus in the Guide.
@MainActor
final class RemediaGuideFocus: ObservableObject {
    @Published var channel: UnifiedChannel?
    @Published var program: UnifiedProgram?

    /// Draws `content` again each time focus moves, and only `content`.
    struct Follower<Content: View>: View {
        @ObservedObject var focus: RemediaGuideFocus
        @ViewBuilder let content: (RemediaGuideFocus) -> Content

        var body: some View { content(focus) }
    }
}

/// The programmes the Guide's page last handed its grid, kept while what they are made of is the
/// same.
@MainActor
final class RemediaGuideProgrammes {
    /// What the programmes are made of. The channels count by their ids: a channel with no guide
    /// gets placeholder programmes under its id.
    struct MadeOf {
        let written: Int
        let channels: [UnifiedChannel]
        let start: Date
        let minutes: Int

        func isSame(as other: MadeOf) -> Bool {
            written == other.written && start == other.start && minutes == other.minutes
                && channels.count == other.channels.count
                && zip(channels, other.channels).allSatisfy { $0.id == $1.id }
        }
    }

    /// How often programmes were made, by every page of this run of the app. A test reads it.
    private(set) static var made = 0
    /// The blocks of the channels with no guide, kept from one making to the next.
    let placeholders = RemediaGuidePlaceholders()
    private var last: (madeOf: MadeOf, programmes: [String: [UnifiedProgram]])?

    /// The programmes made of `madeOf`, when they are the ones kept.
    func kept(_ madeOf: MadeOf) -> [String: [UnifiedProgram]]? {
        guard let last, last.madeOf.isSame(as: madeOf) else { return nil }
        return last.programmes
    }

    func keep(_ programmes: [String: [UnifiedProgram]], _ madeOf: MadeOf) -> [String: [UnifiedProgram]] {
        Self.made += 1
        last = (madeOf, programmes)
        return programmes
    }
}

/// Whether the Guide's grid has to make its rows again.
///
/// A row is a channel's programmes laid along the timeline. A grid that is handed no count of the
/// guide's writes is not vouched for, and makes its rows each time, by the loop in
/// `Coordinator.apply`.
@MainActor
final class RemediaGuideRows {
    /// How often the rows were made, and how often they were kept as they were. A test reads these.
    private(set) var made = 0
    private(set) var kept = 0

    private var last: (written: Int, start: Date, minutes: Int)?

    /// Whether the grid's rows, made for `sections`, are the rows `guide` asks for.
    func has(_ guide: EPGGuide, for sections: [UnifiedChannel]) -> Bool {
        guard let written = guide.remediaGuideWritten else {
            last = nil
            made += 1
            return false
        }
        let asked = (written: written, start: guide.timelineStart, minutes: guide.totalMinutes)
        defer { last = asked }
        guard let last, last == asked, sections.count == guide.channels.count,
              // What the grid's own signature goes by: a channel's place, and its logo, which can arrive late.
              zip(sections, guide.channels).allSatisfy({ $0.id == $1.id && $0.logoURL == $1.logoURL })
        else {
            made += 1
            return false
        }
        kept += 1
        return true
    }
}
