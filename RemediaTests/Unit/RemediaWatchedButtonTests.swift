// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaWatchedButtonTests.swift
//  RemediaTests
//
//  The Watched button under a title: what it says a press will do, what a press does
//  before and after the server has answered, and what it tells VoiceOver. On the page's own row
//  (`MediaDetailChromeView`), with a stand-in server that takes a mark, refuses it, takes it and
//  loses its answer, or holds its answer until a test lets it go.
//

import UIKit
import XCTest
@testable import Remedia

/// A server for the Watched button. It takes a mark, refuses it, takes it and loses its answer, or
/// holds its answer until a test lets it go. Of a title a test says it knows, it says whether it is
/// watched; whatever else a page asks of it, it has nothing for.
private final class WatchServer: MediaProvider, @unchecked Sendable {
    nonisolated let id = "jellyfin:srv"
    nonisolated let kind = MediaProviderKind.jellyfin
    nonisolated let displayName = "Stub"
    let connectionState = ConnectionState.connected

    /// What a write is answered with: nil takes it.
    var refuses: Error?
    /// The server takes a mark it answers with `refuses`: the answer is what was lost.
    var takesItAnyway = false
    /// While set, a write waits for `letGo()`.
    var holds = false
    /// Each write asked for, in order, as "played(film)" or "unplayed(film)".
    private(set) var writes: [String] = []
    private var waiting: [CheckedContinuation<Void, Never>] = []
    /// The titles of the Related row under a title.
    var tiles: [MediaItem] = []
    /// The titles the server answers for when a page reads one again, each with whether it is
    /// watched there. A write the server takes changes it. A title not named is not found.
    var knows: [String: Bool] = [:]

    /// Answers every write that waits, and holds no more.
    func letGo() {
        holds = false
        waiting.forEach { $0.resume() }
        waiting = []
    }

    private func write(_ title: String, watched: Bool) async throws {
        writes.append("\(watched ? "played" : "unplayed")(\(title))")
        if holds { await withCheckedContinuation { waiting.append($0) } }
        if refuses == nil || takesItAnyway, knows[title] != nil { knows[title] = watched }
        if let refuses { throw refuses }
    }
    func markPlayed(_ itemRef: MediaItemRef) async throws { try await write(itemRef.itemID, watched: true) }
    func markUnplayed(_ itemRef: MediaItemRef) async throws { try await write(itemRef.itemID, watched: false) }

    func libraries() async throws -> [MediaLibrary] { [] }
    func items(in library: MediaLibrary, sort: SortOption, page: Page) async throws -> PagedResult<MediaItem> {
        PagedResult(items: [], total: 0, nextPage: nil)
    }
    func children(of itemRef: MediaItemRef) async throws -> [MediaItem] { [] }
    func search(_ query: String) async throws -> [MediaItem] { [] }
    func related(for ref: MediaItemRef, kind: MediaKind) async throws -> RelatedContent {
        RelatedContent(items: tiles, collection: nil)
    }
    func allEpisodes(of showRef: MediaItemRef) async throws -> [MediaItem] { [] }
    func fullDetail(for itemRef: MediaItemRef) async throws -> MediaItemDetail {
        guard let watched = knows[itemRef.itemID] else { throw MediaProviderError.notFound }
        return MediaItemDetail(item: JellyfinFixtures.mediaItem(itemRef.itemID, played: watched), tagline: nil, genres: [],
                               studios: [], cast: [], directors: [], writers: [], chapters: [], mediaSources: [],
                               trailerURL: nil, contentRating: nil, nextEpisode: nil, collections: [])
    }
    func continueWatching(limit: Int) async throws -> [MediaItem] { [] }
    func recentlyAdded(limit: Int) async throws -> [MediaItem] { [] }
    func hubs(in library: MediaLibrary) async throws -> [MediaHub] { [] }
    func resolveStream(for itemRef: MediaItemRef, sourceID: String?, maxBitrate: Int?) async throws -> StreamInfo {
        throw MediaProviderError.notFound
    }
    func progressReporter(for itemRef: MediaItemRef, sourceID: String?, playSessionID: String?) -> any Remedia.ProgressReporter {
        StubReporter()
    }
    func setSelectedAudioTrack(_ trackID: String, source sourceID: String, of itemRef: MediaItemRef) async throws {}
    func setSelectedSubtitleTrack(_ trackID: String?, source sourceID: String, of itemRef: MediaItemRef) async throws {}
    func updateProgress(_ itemRef: MediaItemRef, position: TimeInterval) async throws {}
}

/// Counts the word every surface that shows watch state repaints on.
@MainActor
private final class Heard {
    private(set) var times = 0
    private var hearing: NSObjectProtocol?

    init() {
        hearing = NotificationCenter.default.addObserver(forName: .watchStateChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.times += 1 }
        }
    }

    func stop() {
        if let hearing { NotificationCenter.default.removeObserver(hearing) }
        hearing = nil
    }
}

@MainActor
final class RemediaWatchedButtonTests: XCTestCase {

    // MARK: - Stand-ins

    /// The server the titles of these tests are on, signed in for as long as the test runs.
    private func server() -> WatchServer {
        let server = WatchServer()
        MediaProviderRegistry.shared.register(server)
        addTeardownBlock { @MainActor in
            server.letGo()
            MediaProviderRegistry.shared.unregister(providerID: server.id)
        }
        return server
    }

    private func heard() -> Heard {
        let heard = Heard()
        addTeardownBlock { @MainActor in heard.stop() }
        return heard
    }

    private func film(played: Bool = false) -> MediaItem { JellyfinFixtures.mediaItem("film", played: played) }

    /// A refused write is said for `time`, where the app says it for three seconds: a second in a
    /// test that waits for the line to go, and long in one that asks whether it still stands.
    private func refusalsAreSaid(for time: Duration) {
        let was = RemediaWatchedButton.failureStays
        RemediaWatchedButton.failureStays = time
        addTeardownBlock { @MainActor in RemediaWatchedButton.failureStays = was }
    }

    /// A title's own page on screen (the carousel's card, opened out), once its row of buttons
    /// takes presses: the page, its window and its Watched button.
    private func openPage(of item: MediaItem) async throws
        -> (page: PreviewCarouselViewController, window: UIWindow, watched: FocusableActionButton) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene), host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in window.isHidden = true; appWindow?.makeKey() }
        let page = PreviewCarouselViewController(items: [item], selectedIndex: 0, sourceFrame: .zero,
                                                 sourceTarget: nil, standaloneDetail: true, onDismiss: { _ in })
        host.present(page, animated: false)
        addTeardownBlock { @MainActor in host.dismiss(animated: false) }
        await until("the title's page is open: its row of buttons takes presses") {
            guard let row = page.remediaRow, self.found(on: row) != nil else { return false }
            return row.superview?.isUserInteractionEnabled == true
        }
        return (page, window, try watched(on: XCTUnwrap(page.remediaRow)))
    }

    /// A page that sends focus where it is told.
    private final class FocusHost: UIViewController {
        var wanted: UIView?
        override var preferredFocusEnvironments: [UIFocusEnvironment] { wanted.map { [$0] } ?? super.preferredFocusEnvironments }
    }

    /// A title's page on screen, in a key window, its row of buttons taking focus as on an opened
    /// card: the page's chrome, its Watched button, its Play button, and the page that holds them.
    private func page(of item: MediaItem) throws
        -> (chrome: MediaDetailChromeView, watched: FocusableActionButton, play: FocusableActionButton, host: FocusHost) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene), host = FocusHost()
        window.rootViewController = host
        let chrome = MediaDetailChromeView()
        chrome.translatesAutoresizingMaskIntoConstraints = false
        host.view.addSubview(chrome)
        NSLayoutConstraint.activate([chrome.leadingAnchor.constraint(equalTo: host.view.leadingAnchor, constant: 80),
                                     chrome.topAnchor.constraint(equalTo: host.view.topAnchor, constant: 300),
                                     chrome.widthAnchor.constraint(equalToConstant: 1200)])
        chrome.mode = .expandedDetail
        chrome.item = item
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in window.isHidden = true; appWindow?.makeKey() }
        host.view.layoutIfNeeded()
        let play = try XCTUnwrap(chrome.playFocusable as? FocusableActionButton, "the row has a Play button")
        return (chrome, try watched(on: chrome.remediaRow), play, host)
    }

    /// The row's Watched button, if it has one: the button that shows either of the two ticks.
    private func found(on row: UIStackView) -> FocusableActionButton? {
        row.arrangedSubviews.compactMap { $0 as? FocusableActionButton }.first { glyph(of: $0) != nil }
    }

    private func watched(on row: UIStackView) throws -> FocusableActionButton {
        try XCTUnwrap(found(on: row), "the row has a Watched button")
    }

    /// Which tick a button shows, by the symbol's name: two system symbols of one name are equal images.
    private func glyph(of button: UIView) -> String? {
        let image = button.subviews.lazy.compactMap { ($0 as? UIImageView)?.image }.first
        return ["checkmark", "checkmark.circle.fill"].first { UIImage(systemName: $0) == image }
    }

    /// Every view under `view`, itself first.
    private func everything(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap { everything(in: $0) } }

    /// The line that says what `button` will do, once it stands on the button's page.
    private func line(by button: UIView) -> RemediaWatchedCaption? {
        let top = sequence(first: button, next: \.superview).reduce(button) { $1 }
        return everything(in: top).lazy.compactMap { $0 as? RemediaWatchedCaption }.first
    }

    /// What the line by `button` says now: nil while it shows nothing.
    private func caption(by button: UIView) -> String? {
        guard let line = line(by: button), line.alpha > 0 else { return nil }
        return line.text
    }

    /// A press of Select that reaches the page. The button itself drops a second press within 0.3
    /// seconds of the first, so a test's press is the button's own handler: a press later than that.
    private func press(_ button: FocusableActionButton) { button.onPrimaryAction?() }

    /// Moves tvOS's own focus to `target`, on a page of `page(of:)`. The app's own window takes key
    /// back now and then, a moment after the test's took it, so key is taken again until focus is there.
    private func focus(_ target: UIView) async throws {
        let host = try XCTUnwrap(target.window?.rootViewController as? FocusHost, "the view is on a page of page(of:)")
        host.wanted = target
        for _ in 0..<150 where !target.isFocused {
            if target.window?.isKeyWindow == false { target.window?.makeKey() }
            host.setNeedsFocusUpdate()
            host.updateFocusIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
        host.wanted = nil
        XCTAssertTrue(target.isFocused, "premise: tvOS's focus is where the test sent it")
    }

    /// Waits, six seconds at most, until `arrived`, and says `what` when it never does.
    private func until(_ what: String, _ arrived: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(6))
        while !arrived(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(arrived(), what, file: file, line: line)
    }

    // MARK: - The caption

    /// What the caption says is one rule: a refused write for as long as it is said, wherever focus
    /// is, and otherwise what a press will do, only while the button holds focus. Fails when a button
    /// out of focus says its action, when a refusal waits for focus, or when either action is the other's.
    func test_theCaption_isARefusalWhileItIsSaid_elseWhatAPressWillDo_andThatOnlyInFocus() {
        typealias Rule = RemediaWatchedButton
        XCTAssertEqual(Rule.caption(watched: false, focused: true, failure: nil), "Mark as Watched")
        XCTAssertEqual(Rule.caption(watched: true, focused: true, failure: nil), "Mark as Unwatched")
        XCTAssertNil(Rule.caption(watched: false, focused: false, failure: nil), "out of focus the button says nothing")
        XCTAssertNil(Rule.caption(watched: true, focused: false, failure: nil))
        XCTAssertEqual(Rule.caption(watched: false, focused: false, failure: "The server said no."), "The server said no.",
                       "a refusal is said wherever focus is")
        XCTAssertEqual(Rule.caption(watched: true, focused: true, failure: "The server said no."), "The server said no.",
                       "and in the action's place while the button holds focus")
    }

    /// When Watched takes focus, a small caption says the action in the viewer's language, and the row
    /// keeps its geometry. With tvOS's own focus, in a key window. The caption is there only while
    /// the Watched button holds focus. It is as large as its words, stands after the row's last
    /// button, level with the row, inside the page's own bounds and over no button, and after the
    /// page's sound button when the row has one; and nothing on the row moves or changes size when
    /// it comes or goes. Fails when the button says nothing in focus, when it goes on saying it out
    /// of focus, when showing it moves a button, or when it lies over one.
    func test_theCaption_isThereOnlyWhileTheWatchedButtonHoldsFocus_andMovesNothingOnTheRow() async throws {
        _ = server()
        let (chrome, watched, play, host) = try page(of: film())
        let row = chrome.remediaRow
        /// Where everything on the row stands. A button in focus is drawn larger, which its centre
        /// and its bounds do not show.
        func places() -> [[CGFloat]] {
            host.view.layoutIfNeeded()
            let standing: [UIView] = [chrome, row] + row.arrangedSubviews
            return standing.map { [$0.center.x, $0.center.y, $0.bounds.width, $0.bounds.height] }
        }

        try await focus(play)
        let before = places()
        XCTAssertNil(caption(by: watched), "with focus on Play the Watched button says nothing")

        try await focus(watched)
        await until("in focus, the Watched button says what a press will do") { self.caption(by: watched) == "Mark as Watched" }
        XCTAssertEqual(places(), before, "and nothing on the row has moved or changed size for it")
        let line = try XCTUnwrap(line(by: watched))
        XCTAssertEqual(line.bounds.width, line.intrinsicContentSize.width, accuracy: 1, "the caption is as wide as its words")
        XCTAssertEqual(line.bounds.height, line.intrinsicContentSize.height, accuracy: 1, "and as tall")
        XCTAssertFalse(line.isAccessibilityElement, "VoiceOver hears the action from the button itself, once")
        XCTAssertFalse(line.isUserInteractionEnabled, "and the line takes no press")
        /// Where the line stands, as the row measures.
        func footprint() -> CGRect {
            host.view.layoutIfNeeded()
            return row.convert(line.bounds, from: line)
        }
        let alone = footprint()
        XCTAssertGreaterThan(RemediaWatchedCaption.gap, 0, "premise: the line stands clear of the row's last button")
        XCTAssertEqual(alone.minX, row.bounds.maxX + RemediaWatchedCaption.gap, accuracy: 0.5, "it stands after the row's last button")
        XCTAssertEqual(alone.midY, row.bounds.midY, accuracy: 0.5, "level with the row")
        XCTAssertTrue(chrome.bounds.contains(chrome.convert(line.bounds, from: line)), "inside the page's own bounds, so nothing cuts it")
        for button in row.arrangedSubviews where !button.isHidden {
            XCTAssertFalse(button.frame.intersects(alone), "the caption lies over no button of the row")
        }

        // The page's sound button joins the row, last, while a clip plays behind the page.
        RemediaPageSound.offer(false, in: row) {}
        let sound = try XCTUnwrap(RemediaPageSound.button(in: row), "premise: the row has its sound button")
        let afterSound = footprint()
        XCTAssertGreaterThan(afterSound.minX, alone.minX, "premise: the row is longer by its sound button")
        XCTAssertEqual(afterSound.minX, row.bounds.maxX + RemediaWatchedCaption.gap, accuracy: 0.5, "with the sound button on the row, it stands after that")
        XCTAssertFalse(sound.frame.intersects(afterSound), "and not over it")

        try await focus(play)
        await until("focus gone to Play, the caption goes") { self.caption(by: watched) == nil }
    }

    // MARK: - A press

    /// A press is confirmed by a short change of the symbol. Both ways on a film. A press changes
    /// the glyph and the caption at once, before the server has answered, the mark is written once,
    /// and every surface that shows watch state is told once the server took it. Fails when the
    /// caption lags the glyph, when nothing is written, or when the surfaces are told early or not at all.
    func test_aPress_changesTheGlyphAndTheCaptionAtOnce_thenWritesTheMark_bothWays() async throws {
        let server = server(), heard = heard()
        let (_, watched, _, _) = try page(of: film())
        try await focus(watched)
        await until("premise: in focus the button says its action") { self.caption(by: watched) == "Mark as Watched" }
        XCTAssertEqual(glyph(of: watched), "checkmark", "premise: an unwatched film shows the plain tick")

        server.holds = true
        press(watched)
        XCTAssertEqual(glyph(of: watched), "checkmark.circle.fill", "the glyph changes at the press, before the server has answered")
        XCTAssertEqual(caption(by: watched), "Mark as Unwatched", "and the caption with it")
        XCTAssertEqual(watched.accessibilityValue, "Watched")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(heard.times, 0, "no surface is told while the write is out")
        server.letGo()
        await until("the server took the mark, and every surface that shows watch state is told") { heard.times == 1 }
        XCTAssertEqual(server.writes, ["played(film)"])
        XCTAssertEqual(glyph(of: watched), "checkmark.circle.fill", "the glyph agrees with what the server took")

        press(watched)
        XCTAssertEqual(glyph(of: watched), "checkmark", "the other way: the plain tick at the press")
        XCTAssertEqual(caption(by: watched), "Mark as Watched")
        XCTAssertEqual(watched.accessibilityValue, "Unwatched")
        await until("and the server is asked to take the mark off") { server.writes == ["played(film)", "unplayed(film)"] }
        await until("which every surface is told of too") { heard.times == 2 }
    }

    /// A write that fails puts the state before back and says so in a brief, readable
    /// message. The glyph, the page's own mark and the caption go back, and the caption's place says
    /// why for a while, also when focus has moved along the row by then. Every surface is told to
    /// read the server again, as after any attempt, and what this page reads there leaves the
    /// refusal said for its while. Fails when the changed glyph stands, when nothing is said, when
    /// the page's own reading takes the line away, when the line never goes, when the next press
    /// asks for the opposite, or when a refused write tells nobody.
    func test_aRefusedWrite_putsTheGlyphTheMarkAndTheCaptionBack_andSaysWhy_forAWhile() async throws {
        refusalsAreSaid(for: .seconds(1))
        let server = server(), heard = heard()
        let (chrome, watched, play, _) = try page(of: film())
        try await focus(watched)
        server.holds = true
        server.refuses = MediaProviderError.unreachable
        press(watched)
        XCTAssertEqual(glyph(of: watched), "checkmark.circle.fill", "premise: the press changes the glyph before the server has answered")

        server.letGo()
        await until("the refused mark is put back") { self.glyph(of: watched) == "checkmark" }
        XCTAssertEqual(watched.accessibilityValue, "Unwatched", "to VoiceOver too")
        XCTAssertEqual(caption(by: watched), "Couldn't reach the server.", "and the caption's place says why")
        // Told to, the page reads the server again while the refusal is said, and finds the old mark.
        chrome.refreshWatchState(from: film())
        XCTAssertEqual(glyph(of: watched), "checkmark")
        XCTAssertEqual(caption(by: watched), "Couldn't reach the server.", "the server's word of the title, read again, leaves the refusal said")
        await until("every surface is told to read the server again, as after any attempt") { heard.times == 1 }
        await until("then the caption says what a press will do again") { self.caption(by: watched) == "Mark as Watched" }

        // The page's own mark is back too: the next press asks for the same thing again.
        server.refuses = nil
        press(watched)
        await until("the next press asks to mark it watched again") { server.writes == ["played(film)", "played(film)"] }
        await until("which the server takes") { heard.times == 2 }
        XCTAssertEqual(glyph(of: watched), "checkmark.circle.fill")

        // Refused once focus has moved along the row: the line is said all the same.
        server.holds = true
        server.refuses = MediaProviderError.unauthorized
        press(watched)
        XCTAssertEqual(glyph(of: watched), "checkmark", "premise: the press takes the mark off before the server has answered")
        try await focus(play)
        await until("premise: focus on Play, the Watched button says nothing") { self.caption(by: watched) == nil }
        server.letGo()
        await until("the refusal is said, though focus is on Play") {
            self.caption(by: watched) == "The server didn't accept the sign-in."
        }
        XCTAssertEqual(glyph(of: watched), "checkmark.circle.fill", "and the mark is put back")
        await until("and once said, nothing stands in its place") { self.caption(by: watched) == nil }
        await until("and every surface was told once more") { heard.times == 3 }
    }

    /// A fast double press. While a write is out, a press is not a second write
    /// on top of it: it is ignored, and the glyph still shows what was asked. Once the answer is in, a
    /// press is a write again. Fails when the second press writes, or flips the glyph back while the
    /// first is out, or when presses stay dead after the answer.
    func test_aSecondPressWhileAWriteIsOut_isNotASecondWrite_andTheNextOneAfterTheAnswerIs() async throws {
        let server = server(), heard = heard()
        let (_, watched, _, _) = try page(of: film())
        server.holds = true
        press(watched)
        await until("premise: the write is out") { server.writes == ["played(film)"] }

        press(watched)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(server.writes, ["played(film)"], "no second write on top of the one that is out")
        XCTAssertEqual(glyph(of: watched), "checkmark.circle.fill", "and the glyph still shows what was asked")

        server.letGo()
        await until("the server took the one write") { heard.times == 1 }
        XCTAssertEqual(glyph(of: watched), "checkmark.circle.fill", "the glyph agrees with what the server took")
        press(watched)
        await until("with the answer in, a press is a write again") { server.writes == ["played(film)", "unplayed(film)"] }
        XCTAssertEqual(glyph(of: watched), "checkmark")
        await until("which the server takes too: no write is left out when the test ends") { heard.times == 2 }
    }

    /// Leaving the page before the reply. The page is let go with its write
    /// still out: the write ends all the same, and every surface is told when it does, whether the
    /// server took the mark or refused it. A refusal has no page left to say it on. Fails when a
    /// page that has gone takes its write's word with it.
    func test_aPageLetGoBeforeTheReply_isNotWaitedFor_andItsWriteStillTellsEverySurface() async throws {
        let server = server(), heard = heard()
        /// A page whose Watched button was pressed, let go while the server still holds its answer.
        func pressedAndGone() async throws {
            var page: MediaDetailChromeView? = MediaDetailChromeView()
            weak var kept = page
            page?.item = film()
            await until("premise: the page has asked its server about the title") { page?.isContentReady == true }
            server.holds = true
            let asked = server.writes.count
            try press(watched(on: XCTUnwrap(page).remediaRow))
            await until("premise: the write is out") { server.writes.count == asked + 1 }
            page = nil
            await until("premise: the page is let go, its write still out") { kept == nil }
        }

        try await pressedAndGone()
        server.letGo()
        await until("the server took the mark, and every surface is told, though the page has gone") { heard.times == 1 }

        try await pressedAndGone()
        server.refuses = MediaProviderError.unreachable
        server.letGo()
        await until("a write the server refuses after its page has gone tells every surface too") { heard.times == 2 }
        XCTAssertEqual(server.writes, ["played(film)", "played(film)"], "premise: both pages' writes reached the server")
    }

    /// The carousel hands a card another title while the first title's write is still out: the page
    /// builds its row again. A refusal that comes then is not the other title's: its glyph stays,
    /// nothing is said on its row, and its button takes a press though the first write never came
    /// back to this button. The surfaces are told to read the server again all the same. Fails when
    /// a late refusal puts the other title's mark "back", says so there, or leaves the new button dead.
    func test_aPageShownAnotherTitleBeforeTheReply_keepsThatTitlesMark_andItsButtonTakesAPress() async throws {
        let server = server(), heard = heard()
        let (chrome, watched, _, _) = try page(of: film())
        server.holds = true
        server.refuses = MediaProviderError.unreachable
        press(watched)
        await until("premise: the film's write is out") { server.writes == ["played(film)"] }

        chrome.item = JellyfinFixtures.mediaItem("other", played: true)
        let next = try self.watched(on: chrome.remediaRow)
        XCTAssertFalse(next === watched, "premise: the row is built again for the other title")
        XCTAssertEqual(glyph(of: next), "checkmark.circle.fill", "premise: the other title is watched")

        server.letGo()
        await until("the film's write has ended: every surface is told to read the server again") { heard.times == 1 }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(server.writes, ["played(film)"], "premise: nothing more was written meanwhile")
        XCTAssertEqual(glyph(of: next), "checkmark.circle.fill", "the other title's mark is not the film's refused write's to put back")
        XCTAssertNil(caption(by: next), "and nothing is said of it on this row")

        server.refuses = nil
        press(next)
        await until("the other title's button takes a press") { server.writes == ["played(film)", "unplayed(other)"] }
        XCTAssertEqual(glyph(of: next), "checkmark")
        await until("which the server takes: no write is left out when the test ends") { heard.times == 2 }
    }

    /// The same card, handed a title the library lacks, which has no Watched button, while a refused
    /// write is still said: the line goes with the row it was said on, at once. Fails when the film's
    /// refusal stands on the other title's row until its three seconds are over.
    func test_aRowBuiltAgainWithNoWatchedButton_saysNothingOfTheTitleBefore() async throws {
        let server = server()
        server.refuses = MediaProviderError.unreachable
        let (chrome, watched, _, _) = try page(of: film())
        press(watched)
        await until("premise: the refusal is said") { self.caption(by: watched) == "Couldn't reach the server." }
        let line = try XCTUnwrap(line(by: watched))

        chrome.item = JellyfinFixtures.mediaItem("asked", providerID: TMDBMediaMapper.providerID)

        XCTAssertNil(found(on: chrome.remediaRow), "premise: a title the library lacks has no Watched button")
        XCTAssertEqual(line.alpha, 0, "and its row says nothing of the film before")
    }

    // MARK: - A show

    /// The whole-show confirmation is kept. A show's Watched changes every
    /// episode at once, so a press still asks first, and nothing is written and no glyph changes
    /// before a choice. The button says its action as a film's does. Fails when a show is marked
    /// without the question, or when its button says nothing.
    func test_aShowsWatchedButton_saysItsAction_andAPressStillAsksFirst_writingNothing() async throws {
        let server = server()
        let (_, watched, _, host) = try page(of: JellyfinFixtures.mediaItem("show", kind: .show))
        XCTAssertEqual(watched.accessibilityLabel, "Mark as Watched", "a show's button says its action too")
        try await focus(watched)
        await until("and in focus, in its caption") { self.caption(by: watched) == "Mark as Watched" }

        press(watched)
        await until("a press on a show's Watched asks first") { host.presentedViewController is UIAlertController }
        let question = try XCTUnwrap(host.presentedViewController as? UIAlertController)
        addTeardownBlock { @MainActor in host.dismiss(animated: false) }
        XCTAssertEqual(question.title, "show")
        XCTAssertEqual(question.actions.map(\.title), ["Mark All Watched", "Mark All Unwatched", "Cancel"])
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(server.writes, [], "nothing is written before a choice")
        XCTAssertEqual(glyph(of: watched), "checkmark", "and the glyph waits for it")
    }

    // MARK: - VoiceOver, and the server's word

    /// VoiceOver is given the same action and state. The button's label is what a press will
    /// do and its value the title's mark, for a title that is watched as its page opens and for one
    /// that is not; and when the server's word of the title comes again (the page is back from a film
    /// played to its end), the glyph, the label and the value follow it. Fails when the button says
    /// nothing to VoiceOver, says the state as its action, or keeps the mark it opened with.
    func test_theWatchedButton_tellsVoiceOverTheActionAndTheMark_andFollowsTheServersWordOfTheTitle() throws {
        _ = server()
        let page = MediaDetailChromeView()
        page.item = film()
        let watched = try self.watched(on: page.remediaRow)
        XCTAssertEqual(watched.accessibilityLabel, "Mark as Watched")
        XCTAssertEqual(watched.accessibilityValue, "Unwatched")

        page.refreshWatchState(from: film(played: true))
        XCTAssertEqual(glyph(of: watched), "checkmark.circle.fill", "the glyph follows the server's word of the title")
        XCTAssertEqual(watched.accessibilityLabel, "Mark as Unwatched", "and so does what a press will do")
        XCTAssertEqual(watched.accessibilityValue, "Watched")

        let seen = MediaDetailChromeView()
        seen.item = film(played: true)
        let tick = try self.watched(on: seen.remediaRow)
        XCTAssertEqual(glyph(of: tick), "checkmark.circle.fill", "premise: a watched film opens on the filled tick")
        XCTAssertEqual(tick.accessibilityLabel, "Mark as Unwatched")
        XCTAssertEqual(tick.accessibilityValue, "Watched")
    }

    /// The glyph and the caption agree with the stored state on return. The
    /// server's word of the title comes while the button holds focus: the caption follows it with the
    /// glyph. Fails when the caption goes on offering what the title already is.
    func test_whenTheServersWordOfTheTitleComesAgain_theCaptionFollowsItWithTheGlyph() async throws {
        _ = server()
        let (chrome, watched, _, _) = try page(of: film())
        try await focus(watched)
        await until("premise: in focus the button says its action") { self.caption(by: watched) == "Mark as Watched" }

        chrome.refreshWatchState(from: film(played: true))

        XCTAssertEqual(glyph(of: watched), "checkmark.circle.fill")
        XCTAssertEqual(caption(by: watched), "Mark as Unwatched", "the caption agrees with the mark the page now has")
    }

    // MARK: - A film's open page

    /// On a film's own page (the carousel's card, opened out), the line by the Watched button is on
    /// the screen, is cut by none of the views it stands in, and lies over nothing that takes focus.
    /// The line is a refused write's, which is said without focus: a test has none of tvOS's own
    /// moves to bring focus to the button there. Fails when a view of the page cuts the line, or
    /// when the line lies over something that takes focus.
    func test_onAFilmsOpenPage_theLineByTheButton_isCutByNothing_andLiesOverNothingThatTakesFocus() async throws {
        let server = server()
        server.refuses = MediaProviderError.unreachable
        server.tiles = ["one", "two", "three"].map { JellyfinFixtures.mediaItem($0) }
        let (page, window, watched) = try await openPage(of: film())

        press(watched)
        await until("the refusal is said by the button") { self.caption(by: watched) == "Couldn't reach the server." }
        window.layoutIfNeeded()
        let line = try XCTUnwrap(line(by: watched))
        let spot = line.convert(line.bounds, to: nil)
        XCTAssertGreaterThan(spot.width, 0, "premise: the line has a size")
        XCTAssertTrue(window.bounds.contains(spot), "the line is on the screen: \(spot)")
        for above in sequence(first: line as UIView, next: \.superview).dropFirst() where above.clipsToBounds || above.layer.masksToBounds {
            XCTAssertTrue(above.convert(above.bounds, to: nil).contains(spot), "\(type(of: above)) cuts the line")
        }
        /// Whether a view can hold focus where it stands: it, and every view it is in, is shown and
        /// takes presses. The page keeps views that are neither (a card it morphs from, folded buttons).
        func standsToTakeFocus(_ view: UIView) -> Bool {
            sequence(first: view, next: \.superview).allSatisfy { !$0.isHidden && $0.alpha > 0 && $0.isUserInteractionEnabled }
        }
        let takesFocus = everything(in: window).filter {
            !($0 is UIScrollView) && ($0 is UIControl || $0 is UICollectionViewCell || $0.canBecomeFocused) && standsToTakeFocus($0)
        }
        XCTAssertTrue(takesFocus.contains(watched), "premise: the page's buttons are among what takes focus")
        /// Where the row and each of its buttons stand, for a failure's message.
        func rowAsItStands() -> String {
            guard let row = page.remediaRow else { return "no row" }
            let buttons = row.arrangedSubviews.map {
                "\(type(of: $0)) \($0.accessibilityLabel ?? "-") \($0.convert($0.bounds, to: nil)) hidden \($0.isHidden) alpha \($0.alpha)"
            }
            return "line \(spot), row \(row.convert(row.bounds, to: nil)), buttons \(buttons)"
        }
        for other in takesFocus where !line.isDescendant(of: other) {
            let place = other.convert(other.bounds, to: nil)
            XCTAssertFalse(place.intersects(spot), "the line lies over \(type(of: other)) at \(place): \(rowAsItStands())")
        }
    }

    /// The server took the mark and its answer was lost (a timeout: marking a whole show is the slow
    /// call), so the write throws all the same. The page says so and puts the old glyph back. Then
    /// every surface is told to read the server again, as after any attempt, this page too: it ends
    /// on the mark the server has, with the refusal still said for its while. Fails when a write
    /// that threw tells nobody, which leaves the page on the old mark until something else reads, or
    /// when the page's own reading takes the line away.
    func test_aMarkTheServerTookWhoseAnswerWasLost_isSaid_andThePageEndsOnTheServersMark() async throws {
        refusalsAreSaid(for: .seconds(30))
        let server = server(), heard = heard()
        server.knows = ["film": false]
        server.refuses = MediaProviderError.unreachable
        server.takesItAnyway = true
        let (_, _, watched) = try await openPage(of: film())
        XCTAssertEqual(glyph(of: watched), "checkmark", "premise: the film is not watched as its page opens")

        press(watched)
        await until("the write threw, and the page says so") { self.caption(by: watched) == "Couldn't reach the server." }
        await until("every surface is told to read the server again all the same") { heard.times == 1 }
        await until("this page reads it too, and ends on the mark the server has") {
            self.glyph(of: watched) == "checkmark.circle.fill" && watched.accessibilityValue == "Watched"
        }
        XCTAssertEqual(server.writes, ["played(film)"], "premise: one write, which the server took")
        XCTAssertEqual(caption(by: watched), "Couldn't reach the server.", "the refusal is still said for its while, whatever the page has read since")
    }
}
