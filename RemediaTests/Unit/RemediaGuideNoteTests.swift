// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideNoteTests.swift
//  Remedia
//
//  What the Guide says of a source whose guide it did not read. The Guide used to put a banner across
//  its top, "Guide data unavailable", over the channel's name and the programme's title, for a
//  guide link that had failed and equally for a source that simply has no guide link, for as long as
//  that source was there. Now a source with no guide link is named nowhere on the Guide,
//  the banner is not drawn, and a guide link that fails is said in a small note at the foot of the
//  header.
//
//  The tests sign in to nothing and ask no network: their sources are stand-ins inside this file.
//

import SwiftUI
import XCTest
@testable import Remedia

@MainActor
final class RemediaGuideNoteTests: XCTestCase {

    /// A Live TV source of the user's own, a playlist link: two channels, each on a programme with a
    /// description of more than three lines. Reading its guide answers, or throws what it is told to.
    private final class NoteSource: LiveTVProvider, @unchecked Sendable {
        let sourceType: LiveTVSourceType = .genericM3U
        let sourceId: String
        let displayName: String
        let channels: [UnifiedChannel]
        /// When the programme that is on now began. One stamp for the source: a guide read twice
        /// answers with the same programme, to the minute.
        private let began = Date().addingTimeInterval(-1800)
        private let lock = NSLock()
        private var thrown: Error?
        private var times: Int
        private var held = false
        private var asks: [Date] = []
        private var wait: TimeInterval?
        private var opening: Date?

        /// `guide`: what reading the guide throws, the first `times` it is read. Nil for a guide that answers.
        init(_ name: String, guide thrown: Error? = nil, times: Int = .max) {
            let id = "m3u:note-\(name)-\(UUID().uuidString.prefix(8))"
            sourceId = id
            displayName = name
            self.thrown = thrown
            self.times = times
            channels = (0..<2).map { index in
                UnifiedChannel(id: UnifiedChannel.makeId(sourceType: .genericM3U, sourceId: id, channelId: "\(index)"),
                               sourceType: .genericM3U, sourceId: id, channelNumber: nil, name: "\(name) \(index)")
            }
        }

        var guideError: Error? {
            get { lock.withLock { thrown } }
            set { lock.withLock { thrown = newValue; times = .max } }
        }
        /// While true, a read of the guide waits for its answer.
        var holdsItsAnswer: Bool {
            get { lock.withLock { held } }
            set { lock.withLock { held = newValue } }
        }
        /// From when each read of the guide asked.
        var asked: [Date] { lock.withLock { asks } }
        /// A guide whose first programme has not begun: a read of what is on now answers with a
        /// programme that begins this long after the first such read. One stamp, so read again it
        /// is the same programme.
        var opensIn: TimeInterval? {
            get { lock.withLock { wait } }
            set { lock.withLock { wait = newValue } }
        }
        /// When that programme begins, once a read was answered with it.
        var opens: Date? { lock.withLock { opening } }

        var isConnected: Bool { true }
        func fetchChannels() async throws -> [UnifiedChannel] { channels }
        func refreshChannels() async throws -> [UnifiedChannel] { channels }
        func fetchEPG(for channels: [UnifiedChannel], startDate: Date,
                      endDate: Date) async throws -> [String: [UnifiedProgram]] {
            let error: Error? = lock.withLock {
                asks.append(startDate)
                guard let thrown, times > 0 else { return nil }
                times -= 1
                return thrown
            }
            while holdsItsAnswer, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
            if let error { throw error }
            // A read of later hours answers with a programme then, as a guide does: nothing that is on now.
            let later = startDate > Date()
            let start: Date = lock.withLock {
                if later { return startDate }
                guard let wait else { return began }
                if opening == nil { opening = Date().addingTimeInterval(wait) }
                return opening ?? began
            }
            let words = String(repeating: "A slow afternoon by the water turns into the longest night the town can remember. ", count: 6)
            return Dictionary(uniqueKeysWithValues: channels.map { channel in
                (channel.id, [UnifiedProgram(id: "\(channel.id):\(later ? "\(Int(start.timeIntervalSince1970))" : "now")", channelId: channel.id,
                                             title: "\(later ? "Later on" : "On") \(channel.name)",
                                             description: words, startTime: start, endTime: start.addingTimeInterval(7200))])
            })
        }
        func getCurrentProgram(for channel: UnifiedChannel) async -> UnifiedProgram? { nil }
        func buildStreamURL(for channel: UnifiedChannel) -> URL? { nil }
    }

    /// A playlist that names no guide, added with no guide link: there is no guide to read.
    private func withNoGuideLink(_ name: String) -> NoteSource { NoteSource(name, guide: LiveTVProviderError.epgNotAvailable) }
    /// A guide link that answers "not found".
    private func withAGuideLinkThatFails(_ name: String) -> NoteSource { NoteSource(name, guide: XMLTVParseError.httpError(404)) }

    /// The store given these sources for the test, their channels loaded and their guides read for
    /// the next `hours`. They are taken away when the test ends.
    private func install(_ sources: NoteSource..., hours: Int = 24) async {
        let store = LiveTVDataStore.shared
        XCTAssertTrue(store.channels.isEmpty, "premise: the store holds no channel a test before left")
        sources.forEach(store.debugAddTransientSource)
        addTeardownBlock { @MainActor in
            for source in sources {
                await LiveTVDataStore.shared.removeSourceLocally(id: source.sourceId)
                LiveTVDataStore.shared.epgIssues.removeAll { $0.sourceId == source.sourceId }
            }
        }
        await store.refreshChannels()
        await store.loadEPG(hours: hours)
        await eventually { !store.isLoadingEPG }
        XCTAssertEqual(store.channels.count, sources.count * 2, "premise: every source's channels are loaded")
    }

    /// Waits for `condition` by the clock, `seconds` at most.
    private func eventually(_ seconds: Double = 5, _ condition: @MainActor () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !condition(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func views(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views) }

    /// Every word a view shows.
    private func words(in view: UIView) -> [String] {
        ((view as? UILabel)?.text.map { [$0] } ?? []) + view.subviews.flatMap(words(in:))
    }

    /// The Guide's notes of a guide that was not read, on `page`.
    private func notes(on page: UIViewController) -> [RemediaGuideNote.Lines] {
        views(page.view).compactMap { $0 as? RemediaGuideNote.Lines }.filter { $0.window != nil && !$0.isHidden }
    }

    /// Live TV's page as the app's sidebar opens it, in a window of its own, once its Guide lists
    /// `rows` channels. `source`: the one source's own page, as the sidebar has one for each source
    /// with Combine Sources off.
    private func guideOnScreen(listing rows: Int, of source: String? = nil) async throws -> UIViewController {
        let page = UIHostingController(rootView: LiveTVContainerView(sourceIdFilter: source))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            page.dismiss(animated: false)
            window.isHidden = true
            appWindow?.makeKey()
        }
        page.view.layoutIfNeeded()
        await eventually { window.layer.presentation() != nil }
        XCTAssertNotNil(window.layer.presentation(), "premise: the screen has shown the Guide's window")
        func grid() -> UICollectionView? {
            views(page.view).compactMap { $0 as? UICollectionView }.first { $0.delegate is EPGGuide.Coordinator }
        }
        await eventually(10) { grid()?.numberOfSections == rows }
        XCTAssertEqual(grid()?.numberOfSections, rows, "premise: the Guide lists its channels")
        let store = LiveTVDataStore.shared
        await eventually { !store.isLoadingEPG && !store.isLoadingChannels }
        return page
    }

    /// The pixels of `part` of `page`'s window, as the screen shows it: red, green, blue.
    private func drawn(_ page: UIViewController, _ part: CGRect) throws -> [(r: UInt8, g: UInt8, b: UInt8)] {
        let window = try XCTUnwrap(page.view.window, "the page is in no window")
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: part, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let picture = try XCTUnwrap(image.cgImage)
        let (width, height) = (picture.width, picture.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        return stride(from: 0, to: bytes.count, by: 4).map { (bytes[$0], bytes[$0 + 1], bytes[$0 + 2]) }
    }

    /// How many pixels of `part` are the yellow of a warning mark. Nothing else in the Guide's header
    /// is yellow: its words are white and grey, and these sources' programmes have no artwork.
    private func yellow(on page: UIViewController, in part: CGRect) throws -> Int {
        try drawn(page, part).filter { $0.r > 170 && $0.g > 130 && $0.b < 110 && Int($0.r) - Int($0.b) > 100 }.count
    }

    /// A picture of `part` of `page`'s window, to hold against another.
    private func picture(of page: UIViewController, _ part: CGRect) throws -> [UInt8] {
        try drawn(page, part).flatMap { [$0.r, $0.g, $0.b] }
    }

    /// A picture of `part` once it has stopped changing: two in a row alike, a tenth of a second
    /// apart, so a busy Mac is waited for and a quiet one is not.
    private func pictureAtRest(of page: UIViewController, _ part: CGRect) async throws -> [UInt8] {
        var last = try picture(of: page, part)
        for _ in 0..<50 {
            try await Task.sleep(for: .milliseconds(100))
            let next = try picture(of: page, part)
            if next == last { return next }
            last = next
        }
        XCTFail("the picture never stopped changing")
        return last
    }

    /// The lowest row of `part` where something is drawn on the page's ground, in the window's points.
    /// The ground is what the part's first pixel shows: nothing is drawn in the page's corner.
    private func lowestDrawnRow(on page: UIViewController, in part: CGRect) throws -> CGFloat? {
        let pixels = try drawn(page, part)
        guard let ground = pixels.first else { return nil }
        func far(_ one: UInt8, _ other: UInt8) -> Int { abs(Int(one) - Int(other)) }
        let last = pixels.lastIndex { far($0.r, ground.r) + far($0.g, ground.g) + far($0.b, ground.b) > 90 }
        return last.map { part.minY + CGFloat($0 / Int(part.width)) }
    }

    /// Focus on `channel`'s programme that is on now, where the remote would put it: the header then
    /// shows that programme, with its description.
    private func focus(on channel: UnifiedChannel, in page: UIViewController) async throws {
        let grid = try XCTUnwrap(views(page.view).compactMap { $0 as? UICollectionView }.first { $0.delegate is EPGGuide.Coordinator })
        let rows = try XCTUnwrap(grid.delegate as? EPGGuide.Coordinator)
        let row = try XCTUnwrap(rows.sections.firstIndex { $0.id == channel.id }, "\(channel.name) is in the grid")
        func focused() -> IndexPath? {
            (UIFocusSystem.focusSystem(for: grid)?.focusedItem as? ProgramCellView).flatMap { grid.indexPath(for: $0) }
        }
        page.view.window?.makeKey()
        rows.focusLiveProgramme(channelId: channel.id)
        await eventually {
            // The app's own window can take key back a moment after this one took it, and what is asked
            // of focus in a window that is not key is dropped: take key and ask again.
            if page.view.window?.isKeyWindow == false {
                page.view.window?.makeKey()
                rows.focusLiveProgramme(channelId: channel.id)
            }
            return focused() == IndexPath(item: 0, section: row)
        }
        XCTAssertEqual(focused(), IndexPath(item: 0, section: row), "premise: focus is on \(channel.name)'s programme")
    }

    /// The whole band over the pills, the corner where a channel plays on included.
    private var overThePills: CGRect { CGRect(x: 0, y: 0, width: 1920, height: EPGTheme.infoBarHeight) }
    /// The Guide's header: the band over the pills, short of the corner where a channel plays on.
    private var header: CGRect { CGRect(x: 0, y: 0, width: 1300, height: EPGTheme.infoBarHeight) }
    /// Where the old banner lay: across the top of the Guide, over the header's first lines.
    private var acrossTheTop: CGRect { CGRect(x: 0, y: 0, width: 1920, height: 150) }

    // MARK: - What counts as a guide that failed

    /// A playlist that names no guide, added with no guide link, has no guide to read. That is how the
    /// source is, not a fault, and nothing lists it as one. A guide link that answers with an error is
    /// a fault, listed with the source's name and the reason.
    func test_aSourceWithNoGuideLink_isNotListedAsAGuideThatFailed_andAGuideLinkThatFailsIs() async {
        let store = LiveTVDataStore.shared
        await install(withNoGuideLink("Attic Aerial"), withAGuideLinkThatFails("Loft Box"))

        XCTAssertEqual(store.epgIssues.map(\.sourceName), ["Loft Box"],
                       "the guide link that failed is listed, and the source that has no guide link is not")
        XCTAssertEqual(store.epgIssues.map(\.reason), ["EPG server returned HTTP 404"])
    }

    // MARK: - The Guide

    /// A source with no guide link is named nowhere on the Guide: no banner across the top, and no
    /// note. Its rows say "No guide data available.", as they did.
    func test_theGuide_saysNothingOfASourceThatHasNoGuideLink_andItsRowsStillSayTheyHaveNoGuide() async throws {
        await install(NoteSource("Den TV"), withNoGuideLink("Attic Aerial"))

        let page = try await guideOnScreen(listing: 4)

        XCTAssertGreaterThan(Set(try picture(of: page, header)).count, 1, "premise: the picture shows the header's words")
        XCTAssertEqual(try yellow(on: page, in: overThePills), 0,
                       "a warning mark is drawn over the Guide, for a source that only has no guide link")
        XCTAssertEqual(notes(on: page).flatMap(words(in:)), [], "and a note names it")
        XCTAssertTrue(words(in: page.view).contains("No guide data available."),
                      "its rows no longer say they have no guide: \(words(in: page.view))")
    }

    /// A guide link that fails is said at the foot of the Guide's header, under the header's words:
    /// "Guide data unavailable", and under it the source's name and the reason.
    func test_theGuide_saysAGuideLinkThatFailed_inANoteAtTheFootOfItsHeader() async throws {
        await install(NoteSource("Den TV"), withAGuideLinkThatFails("Loft Box"))

        let page = try await guideOnScreen(listing: 4)
        await eventually { !self.notes(on: page).isEmpty }

        let note = try XCTUnwrap(notes(on: page).first, "the Guide's header has no note of the guide link that failed")
        XCTAssertEqual(notes(on: page).count, 1)
        XCTAssertEqual(words(in: note), ["Guide data unavailable", "Loft Box: EPG server returned HTTP 404"])
        let frame = note.convert(note.bounds, to: nil)
        XCTAssertEqual(frame.minX, EPGTheme.pageMargin, accuracy: 1, "it starts where the header's words start: \(frame)")
        XCTAssertLessThanOrEqual(frame.maxY, EPGTheme.infoBarHeight - 9, "it is inside the header, over the pills: \(frame)")
        XCTAssertGreaterThanOrEqual(frame.maxY, EPGTheme.infoBarHeight - 30, "at the header's foot: \(frame)")
        XCTAssertLessThanOrEqual(frame.height, 60, "two lines, no more: \(frame)")
        for label in views(note).compactMap({ $0 as? UILabel }) {
            let (has, needs) = (label.bounds.size, label.intrinsicContentSize)
            XCTAssertTrue(has.width >= needs.width - 0.5 && has.height >= needs.height - 0.5,
                          "its words are cut: \(label.text ?? "") has \(has) and needs \(needs)")
        }
        XCTAssertLessThanOrEqual(frame.maxX, 1920 - EPGTheme.pageMargin - EPGTheme.miniPlayerSize.width - 40,
                                 "short of the corner where a channel plays on: \(frame)")
        XCTAssertGreaterThan(try yellow(on: page, in: frame), 0, "its warning mark is drawn")
    }

    /// The old banner across the top of the Guide is not drawn. It lay over the channel's name and
    /// the programme's title, and over the top of the picture of a channel playing in the corner.
    func test_theBannerAcrossTheTopOfTheGuide_isNotDrawn_whenAGuideLinkFailed() async throws {
        await install(NoteSource("Den TV"), withAGuideLinkThatFails("Loft Box"))

        let page = try await guideOnScreen(listing: 4)
        await eventually { !self.notes(on: page).isEmpty }

        XCTAssertEqual(try yellow(on: page, in: acrossTheTop), 0, "the banner's warning mark is drawn across the top of the Guide")
        let note = try XCTUnwrap(notes(on: page).first, "premise: the failure is said in the header's note")
        XCTAssertGreaterThan(try yellow(on: page, in: note.convert(note.bounds, to: nil)), 0,
                             "premise: the picture shows a warning mark where one is drawn")
    }

    /// The note takes none of the header's room: a description of three lines keeps its three lines.
    func test_theNote_leavesADescriptionOfThreeLinesItsThreeLines() async throws {
        let store = LiveTVDataStore.shared
        let den = NoteSource("Den TV")
        await install(den, withAGuideLinkThatFails("Loft Box"))
        let page = try await guideOnScreen(listing: 4)
        try await focus(on: den.channels[0], in: page)
        await eventually { !self.notes(on: page).isEmpty }
        let note = try XCTUnwrap(notes(on: page).first, "the Guide's header has no note of the guide link that failed")
        let top = note.convert(note.bounds, to: nil).minY
        let itsWords = CGRect(x: 0, y: 0, width: 1300, height: (top - 2).rounded(.down))
        // The header's lines: the channel, the title, the times, the description. Two lines of a
        // description end near 240 pt down the page, and three near 266.
        func lowest() -> CGFloat { (try? self.lowestDrawnRow(on: page, in: itsWords)) ?? 0 }
        await eventually { lowest() > 250 }
        XCTAssertGreaterThan(lowest(), 250, "premise: the header shows the programme in focus, with three lines of its description")
        let withTheNote = try await pictureAtRest(of: page, itsWords)

        store.epgIssues = []    // as the store says once every guide was read
        await eventually { self.notes(on: page).isEmpty }
        XCTAssertEqual(notes(on: page).count, 0, "premise: the note goes with the store's list")
        let withoutIt = try await pictureAtRest(of: page, itsWords)
        XCTAssertTrue(withoutIt == withTheNote, "the header's words stand differently with the note than without it")
    }

    /// The note stands while the guide is read again, and what that read finds takes its place: when
    /// the link answers, the note goes. The list used to be emptied as a read began, so with no guide at
    /// all, when every visit to Live TV reads the guide again, the note went and came back each time.
    func test_theNote_standsWhileTheGuideIsReadAgain_andGoesWhenTheGuideLinkAnswers() async throws {
        let store = LiveTVDataStore.shared
        let broken = withAGuideLinkThatFails("Loft Box")
        await install(NoteSource("Den TV"), broken)
        let page = try await guideOnScreen(listing: 4)
        await eventually { !self.notes(on: page).isEmpty }
        let said = ["Guide data unavailable", "Loft Box: EPG server returned HTTP 404"]
        XCTAssertEqual(notes(on: page).flatMap(words(in:)), said, "premise: the note is on screen")

        broken.guideError = nil
        broken.holdsItsAnswer = true
        let read = Task { await store.loadEPG() }
        await eventually { store.isLoadingEPG }
        XCTAssertTrue(store.isLoadingEPG, "premise: the guide is being read again")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(store.isLoadingEPG, "premise: and the read is still out")
        XCTAssertEqual(store.epgIssues.map(\.sourceName), ["Loft Box"], "the list was emptied as the read began")
        XCTAssertEqual(notes(on: page).flatMap(words(in:)), said, "the note went while the guide was being read again")

        broken.holdsItsAnswer = false
        await read.value
        await eventually { self.notes(on: page).isEmpty }
        XCTAssertEqual(store.epgIssues.map(\.sourceName), [], "the guide link answered, and it is still listed")
        XCTAssertEqual(notes(on: page).count, 0, "the guide link answers again, the guide was read, and the note is still there")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(try yellow(on: page, in: overThePills), 0, "and no warning mark is left on the Guide")
    }

    // MARK: - A guide link that answers again

    /// A guide link that failed when the guide was read, and answers afterwards. The store fills in
    /// the later hours next, which are no guide for now: the source's rows still have none, and it
    /// stays listed. Every half hour the store reads the next hours anew, with no full load: when
    /// that brings what is on now, the source's rows have a guide and it is listed no longer.
    /// The list used to change only at a full load, six hours apart.
    func test_aGuideLinkThatAnswersAgain_isListedUntilItsRowsHaveAGuide_whichTheReadOfTheNextHoursBrings() async throws {
        let store = LiveTVDataStore.shared
        let broken = NoteSource("Loft Box", guide: XMLTVParseError.httpError(404), times: 1)
        await install(NoteSource("Den TV"), broken, withAGuideLinkThatFails("Shed Dish"), hours: 6)
        func listed() -> [String] { store.epgIssues.map(\.sourceName).sorted() }
        XCTAssertEqual(listed(), ["Loft Box", "Shed Dish"], "premise: the guide's first read listed both links that failed")
        let its = broken.channels[0].id
        func onNow() -> Bool { store.epg[its]?.contains { $0.startTime <= Date() && $0.endTime > Date() } ?? false }

        await eventually { store.epg[its]?.contains { $0.startTime > Date() } ?? false }
        XCTAssertTrue(store.epg[its]?.contains { $0.startTime > Date() } ?? false, "premise: the store filled in its later hours")
        XCTAssertFalse(onNow(), "premise: and nothing that is on now")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(listed(), ["Loft Box", "Shed Dish"],
                       "its rows have no guide for now, and it is no longer listed as a guide that failed")

        await store.refreshIfStale(maxAge: 0)

        XCTAssertTrue(onNow(), "premise: the read of the next hours brought what is on now")
        XCTAssertEqual(broken.asked.filter { $0 < Date().addingTimeInterval(-3600) }.count, 1,
                       "premise: by a read of the next hours, not a second full load, which asks four hours back")
        XCTAssertEqual(listed(), ["Shed Dish"],
                       "its rows have a guide again, and it is still listed as a guide that failed; or the link that still fails is not")
    }

    /// A guide link that answers again with a programme that has not begun: its rows have no guide
    /// yet, and it stays listed. Once that programme is on, its rows have a guide. The next read of
    /// the next hours then brings nothing the guide lacks, and the store writes nothing for a read
    /// that leaves the guide as it was: the source is listed no longer all the same, from that read on.
    func test_aGuideLinkThatAnswersAgain_withAProgrammeNotYetBegun_isListedUntilAReadFindsItOn_thoughThatReadWritesNothing() async throws {
        let store = LiveTVDataStore.shared
        // No fill of the later hours: the reads of the next hours are then the only writes of the guide.
        store.beginPlaybackGuideHold()
        addTeardownBlock { @MainActor in LiveTVDataStore.shared.endPlaybackGuideHold() }
        let broken = NoteSource("Loft Box", guide: XMLTVParseError.httpError(404), times: 1)
        // The programme begins this long after the read that first brings it. That read has to be
        // over by then, on a Mac that can be very busy during a whole run of the suite.
        let wait: TimeInterval = 6
        broken.opensIn = wait
        await install(NoteSource("Den TV"), broken, withAGuideLinkThatFails("Shed Dish"))
        func listed() -> [String] { store.epgIssues.map(\.sourceName).sorted() }
        XCTAssertEqual(listed(), ["Loft Box", "Shed Dish"], "premise: the guide's first read listed both links that failed")
        let its = broken.channels[0].id
        func onNow() -> Bool { store.epg[its]?.contains { $0.startTime <= Date() && $0.endTime > Date() } ?? false }

        await store.refreshIfStale(maxAge: 0)
        let opens = try XCTUnwrap(broken.opens, "premise: the link answered the read of the next hours")
        XCTAssertEqual(store.epg[its]?.map(\.startTime), [opens], "premise: with one programme, which the guide now holds")
        // A read that outlasted the wait is a Mac too busy for this test, and nothing of the app's:
        // it stops here, before what follows would say something else of it.
        guard Date() < opens else {
            return XCTFail("premise: and which has not begun (the read of the next hours took longer than the \(Int(wait)) s this test gives it)")
        }
        XCTAssertEqual(listed(), ["Loft Box", "Shed Dish"],
                       "its rows have no guide for now, and it is no longer listed as a guide that failed")

        await eventually(10) { Date() > opens }
        XCTAssertTrue(onNow(), "premise: that programme is on now, so its rows have a guide")
        let written = store.remediaEPGWrites
        await store.refreshIfStale(maxAge: 0)
        XCTAssertEqual(store.remediaEPGWrites, written, "premise: the next read left the guide as it was, and nothing was written")
        XCTAssertEqual(broken.asked.filter { $0 < Date().addingTimeInterval(-3600) }.count, 1,
                       "premise: by reads of the next hours, not a second full load, which asks four hours back")
        XCTAssertEqual(listed(), ["Shed Dish"],
                       "its rows have a guide, and it is still listed as a guide that failed; or the link that still fails is not")
    }

    // MARK: - A source's own Guide

    /// With Combine Sources off each source has a Guide of its own in the sidebar. A Guide speaks for
    /// the source it lists: another source's guide link that failed is not said there, and is said
    /// on that source's own Guide.
    func test_aSourcesOwnGuide_saysItsOwnGuideLinkThatFailed_andNoOtherSources() async throws {
        let (den, broken) = (NoteSource("Den TV"), withAGuideLinkThatFails("Loft Box"))
        await install(den, broken)
        XCTAssertEqual(LiveTVDataStore.shared.epgIssues.map(\.sourceName), ["Loft Box"], "premise: its guide link failed")

        let dens = try await guideOnScreen(listing: 2, of: den.sourceId)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(notes(on: dens).flatMap(words(in:)), [], "Den TV's own Guide says another source's guide link failed")
        XCTAssertEqual(try yellow(on: dens, in: overThePills), 0, "and draws a warning mark")
        dens.view.window?.isHidden = true

        let lofts = try await guideOnScreen(listing: 2, of: broken.sourceId)
        await eventually { !self.notes(on: lofts).isEmpty }
        XCTAssertEqual(notes(on: lofts).flatMap(words(in:)), ["Guide data unavailable", "Loft Box: EPG server returned HTTP 404"],
                       "Loft Box's own Guide does not say its guide link failed")
    }

    // MARK: - What the note says

    private func issue(_ source: String, _ reason: String) -> LiveTVDataStore.EPGFetchIssue {
        LiveTVDataStore.EPGFetchIssue(sourceId: "m3u:\(source)", sourceName: source, reason: reason)
    }

    /// One source: its name and the reason. Two or more: how many, and their names in the order of the
    /// alphabet, with the reason when they share one, since the header has one line for it under a
    /// description of three lines. None: no note.
    func test_theNote_saysOneSourceWithItsReason_andSeveralByTheirNames_withTheReasonTheyShare() {
        XCTAssertNil(RemediaGuideNote.said(of: []))
        XCTAssertEqual(RemediaGuideNote.said(of: [issue("Loft Box", "EPG server returned HTTP 404")]),
                       RemediaGuideNote.Said(lead: "Guide data unavailable", why: "Loft Box: EPG server returned HTTP 404"))
        let several = [issue("Loft Box", "EPG server returned HTTP 404"), issue("Cellar Dish", "Could not connect to EPG server"),
                       issue("attic aerial", "EPG data could not be parsed")]
        let names = ListFormatter.localizedString(byJoining: ["attic aerial", "Cellar Dish", "Loft Box"])
        XCTAssertEqual(RemediaGuideNote.said(of: several),
                       RemediaGuideNote.Said(lead: "Guide data unavailable (3 sources)", why: names))
        let oneCause = several.map { issue($0.sourceName, "Not connected to the internet") }
        XCTAssertEqual(RemediaGuideNote.said(of: oneCause),
                       RemediaGuideNote.Said(lead: "Guide data unavailable (3 sources)", why: "\(names): Not connected to the internet"))

        // Two are several too. And a reason is shared only when every source has it: here the first
        // and the last do, and the one between them does not.
        let both = ListFormatter.localizedString(byJoining: ["Cellar Dish", "Loft Box"])
        XCTAssertEqual(RemediaGuideNote.said(of: [issue("Loft Box", "EPG server returned HTTP 404"),
                                                  issue("Cellar Dish", "EPG server returned HTTP 404")]),
                       RemediaGuideNote.Said(lead: "Guide data unavailable (2 sources)", why: "\(both): EPG server returned HTTP 404"))
        XCTAssertEqual(RemediaGuideNote.said(of: [issue("Loft Box", "EPG server returned HTTP 404"),
                                                  issue("Cellar Dish", "EPG data could not be parsed")]),
                       RemediaGuideNote.Said(lead: "Guide data unavailable (2 sources)", why: both))
        XCTAssertEqual(RemediaGuideNote.said(of: [issue("Loft Box", "EPG server returned HTTP 404"),
                                                  issue("Cellar Dish", "EPG data could not be parsed"),
                                                  issue("attic aerial", "EPG server returned HTTP 404")]),
                       RemediaGuideNote.Said(lead: "Guide data unavailable (3 sources)", why: names),
                       "the first and the last source share a reason, and the one between them has another")
    }

    /// A line too long for the note is cut in its middle, so its end, where the reason is, stays on
    /// screen. UIKit does the cutting: what the note decides is where, and that is what this reads.
    func test_aLineOfTheNoteTooLongForTheHeader_isCutInItsMiddle_soItsEndStays() throws {
        let note = RemediaGuideNote.Lines()
        let names = (1...8).map { "Source number \($0)" }.joined(separator: ", ")
        note.say(RemediaGuideNote.Said(lead: "Guide data unavailable (8 sources)", why: "\(names): EPG server returned HTTP 404"))
        note.frame = CGRect(x: 0, y: 0, width: RemediaGuideNote.Lines.widest, height: 60)
        note.layoutIfNeeded()

        let why = try XCTUnwrap(views(note).compactMap { $0 as? UILabel }.first { $0.text?.hasSuffix("HTTP 404") == true },
                                "the note's second line")
        XCTAssertGreaterThan(why.intrinsicContentSize.width, why.bounds.width + 1,
                             "premise: the line is too long for a note as wide as a note may be: \(why.bounds)")
        XCTAssertGreaterThan(why.bounds.width, 600, "premise: the line has the note's width, but for the warning mark: \(why.bounds)")
        XCTAssertEqual(why.numberOfLines, 1)
        XCTAssertEqual(why.lineBreakMode, .byTruncatingMiddle, "a line too long is cut at its end, where the reason is")
    }
}
