// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit
import XCTest
@testable import Remedia

/// The Time Machine's shelf as the dial turns: a decade kept from this visit is simply there,
/// and one whose films have to be asked for never shows an emptied shelf, nor a case of the decade the
/// dial left that can be opened.
@MainActor
final class RemediaTimeShelfTests: XCTestCase {
    // MARK: A decade kept from this visit

    func test_aTurnToAKeptDecade_putsItsCasesOnTheShelfAtOnce_withNoWordOfFindingThem_andNoFade() async throws {
        let server = Decades()
        server.fake.respond("/Items/Filters", body: #"{"Years":[1980,1981,1982,1983,1990,1991,1992,1993,1994]}"#)
        server.answer(1990, films: 1990...1994)
        server.answer(1980, films: 1980...1983)
        let machine = try await machine(on: server, cases: 5)
        defer { machine.close() }
        try await focus(machine.dial, in: machine.page)
        machine.dial.accessibilityDecrement()
        try await wait("the 1980s' four films come from the server") {
            machine.shelf.numberOfItems(inSection: 0) == 4 && self.firstCase(of: machine.shelf)?.contains("film1980") == true
        }
        try await wait("the shelf is at rest") { (machine.shelf.layer.animationKeys() ?? []).isEmpty }
        try await focus(machine.dial, in: machine.page)
        let asked = server.fake.requests.count

        // Back to the 1990s, which this visit has kept: everything below is read before the page can wait for anything.
        machine.dial.accessibilityIncrement()
        XCTAssertEqual(machine.shelf.numberOfItems(inSection: 0), 5, "a kept decade's cases are on the shelf at once: the shelf is not emptied first")
        XCTAssertEqual(machine.dial.accessibilityValue, "1990s", "the dial answers at once")
        XCTAssertEqual(machine.ticker.text, String(localized: "Yearly picks"), "a kept decade is not said to be looked for")
        XCTAssertNil(machine.shelf.layer.animation(forKey: "opacity"), "a kept decade's cases fade in from nothing")
        XCTAssertTrue((machine.shelf.layer.animationKeys() ?? []).isEmpty, "a kept decade's cases are simply there, with no dissolve")
        XCTAssertEqual(firstCase(of: machine.shelf)?.contains("film1990"), true, "the cases on the shelf are the 1990s' own")
        XCTAssertTrue(canFocus(machine.shelf), "a kept decade's cases can be reached at once")
        XCTAssertTrue(try guide(of: machine).isEnabled, "with focus on the dial, Up leads to a kept decade's cases at once")

        machine.dial.accessibilityDecrement()
        XCTAssertEqual(machine.shelf.numberOfItems(inSection: 0), 4, "and so are the 1980s', kept by now")
        XCTAssertEqual(machine.ticker.text, String(localized: "Yearly picks"))
        XCTAssertEqual(firstCase(of: machine.shelf)?.contains("film1980"), true)
        XCTAssertEqual(server.fake.requests.count, asked, "a kept decade is not asked for again")
    }

    // MARK: A decade whose films have to be asked for

    /// From the moment the dial moves, the cases of the decade it left are still drawn, so the shelf is
    /// never empty while a quick answer is on its way, and none of them can be reached or opened.
    func test_fromTheMomentTheDialMoves_theCasesOfTheDecadeItLeft_stayDrawn_andCanBeNeitherReachedNorOpened() async throws {
        let server = Decades()
        server.fake.respond("/Items/Filters", body: #"{"Years":[1980,1981,1982,1983,1990,1991,1992,1993,1994]}"#)
        server.answer(1990, films: 1990...1994)
        server.answer(1980, films: 1980...1983)
        server.hold(1980)
        let machine = try await machine(on: server, cases: 5)
        defer { server.release(1980); machine.close() }
        try await focus(machine.dial, in: machine.page)

        machine.dial.accessibilityDecrement()
        XCTAssertEqual(machine.shelf.numberOfItems(inSection: 0), 5, "the shelf is emptied as the dial moves, before anything can take the cases' place")
        XCTAssertFalse(canFocus(machine.shelf), "a case of the decade the dial left can still take focus")
        XCTAssertFalse(machine.shelf.canBecomeFocused, "the shelf can take focus for a case of the decade the dial left")
        XCTAssertFalse(try guide(of: machine).isEnabled, "Up from the dial still leads to the cases of the decade it left")
        // Select on such a case, should a press ever reach one.
        machine.shelf.delegate?.collectionView?(machine.shelf, didSelectItemAt: IndexPath(item: 0, section: 0))
        let landed = try await handed(machine.shelf, from: machine.dial, in: machine.page)
        XCTAssertEqual(landed, "RemediaTimeDial", "focus asked for the shelf while it holds no case of the decade shown")
        try await wait("the dial and the readout answer while the films are still on their way") {
            machine.dial.accessibilityValue == "1980s" && machine.readout.accessibilityLabel == "1980s"
        }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(machine.page.presentedViewController, "Select opened the page of a film of the decade the dial left")
    }

    /// A decade that is slow to come: after a short wait, empty cases stand on the shelf, dim and with no
    /// word on them, one for each of the decade's years that has a film. Its films then take their place
    /// in one dissolve, with no fade from nothing.
    func test_aDecadeThatIsSlowToCome_hasEmptyCasesStandIn_dimAndUnlabelled_andItsFilmsTakeTheirPlaceInOneDissolve() async throws {
        let server = Decades()
        server.fake.respond("/Items/Filters", body: #"{"Years":[1980,1981,1982,1983,1990,1991,1992,1993,1994]}"#)
        server.answer(1990, films: 1990...1994)
        server.answer(1980, films: 1980...1983)
        server.hold(1980)
        let machine = try await machine(on: server, cases: 5)
        defer { server.release(1980); machine.close() }
        try await focus(machine.dial, in: machine.page)

        machine.dial.accessibilityDecrement()
        try await wait("an empty case stands in for each of the 1980s' four years") { self.standIns(on: machine.shelf) == 4 }
        XCTAssertEqual(machine.ticker.text, String(localized: "Finding titles…"), "with the empty cases, the readout says the films are looked for")
        XCTAssertFalse(canFocus(machine.shelf), "an empty case can take focus")
        XCTAssertFalse(machine.shelf.canBecomeFocused, "the shelf can take focus for an empty case")
        XCTAssertFalse(try guide(of: machine).isEnabled, "Up from the dial leads to the empty cases")
        let landed = try await handed(machine.shelf, from: machine.dial, in: machine.page)
        XCTAssertEqual(landed, "RemediaTimeDial", "focus asked for a shelf of empty cases")
        XCTAssertNil(machine.page.presentedViewController)

        // The empty cases' own dissolve is over before the films come, so that it is not taken for theirs.
        // And the films' is given a second and a half here, where the app's takes a fifth of one: a look
        // every 10 ms then finds it on the busiest Mac.
        try await wait("the empty cases have taken the shelf") { !self.dissolves(machine.shelf) }
        let real = RemediaMotion.timeMachineShelfSwap
        RemediaMotion.timeMachineShelfSwap = 1.5
        defer { RemediaMotion.timeMachineShelfSwap = real }
        var dissolved = false
        server.release(1980)
        try await wait("the 1980s' four films take the empty cases' place") {
            let there = machine.shelf.numberOfItems(inSection: 0) == 4 && self.standIns(on: machine.shelf) == 0
                && self.firstCase(of: machine.shelf)?.contains("film1980") == true
            if there, self.dissolves(machine.shelf) { dissolved = true }
            return there
        }
        XCTAssertEqual(dissolved, !UIAccessibility.isReduceMotionEnabled, "the films take the empty cases' place in one dissolve, and with Reduce Motion in none")
        XCTAssertNil(machine.shelf.layer.animation(forKey: "opacity"), "the films fade in from nothing")
        XCTAssertEqual(machine.ticker.text, String(localized: "Yearly picks"))
        XCTAssertTrue(canFocus(machine.shelf), "the decade's own cases can be reached")
        XCTAssertTrue(try guide(of: machine).isEnabled, "with focus on the dial, Up leads to the decade's own cases")
    }

    /// Several decades in a row, each slow to come: only the last one's empty cases stand in, an answer for
    /// a decade the dial has left puts nothing on the shelf, and only the last decade's films arrive.
    func test_turningOnThroughDecadesThatAreSlowToCome_showsOnlyTheLastOnesEmptyCases_andOnlyItsFilms() async throws {
        let server = Decades()
        server.fake.respond("/Items/Filters", body: #"{"Years":[1970,1971,1972,1980,1981,1982,1983,1990,1991,1992,1993,1994]}"#)
        server.answer(1990, films: 1990...1994)
        server.answer(1980, films: 1980...1983)
        server.answer(1970, films: 1970...1972)
        server.hold(1980)
        server.hold(1970)
        let machine = try await machine(on: server, cases: 5)
        defer { server.release(1980); server.release(1970); machine.close() }
        try await focus(machine.dial, in: machine.page)
        // The wait before empty cases stand in is a second here, where the app's is about a third of one: the
        // dial's second turn is then well inside it on the busiest Mac, and the empty cases of a wait that
        // was not ended would stand for long enough to be seen.
        let real = RemediaMotion.timeMachineShelfWait
        RemediaMotion.timeMachineShelfWait = 1
        defer { RemediaMotion.timeMachineShelfWait = real }

        // The 1980s are asked for and, well inside the wait for them, the dial moves on to the 1970s.
        machine.dial.accessibilityDecrement()
        try await wait("the 1980s' films are asked for") { server.isAsked(1980) }
        try await Task.sleep(for: .milliseconds(300))
        machine.dial.accessibilityDecrement()
        try await wait("the dial is on the 1970s") { machine.dial.accessibilityValue == "1970s" }
        var theEightiesStoodIn = false
        try await wait("the 1970s' three empty cases stand in") {
            if self.standIns(on: machine.shelf) == 4 { theEightiesStoodIn = true }
            return self.standIns(on: machine.shelf) == 3
        }
        XCTAssertFalse(theEightiesStoodIn, "the wait of an earlier turn put its decade's four empty cases on the shelf after the dial had moved on")
        XCTAssertEqual(machine.shelf.numberOfItems(inSection: 0), 3)
        server.release(1980)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(standIns(on: machine.shelf), 3, "the answer for a decade the dial has left changed what stands on the shelf")
        XCTAssertEqual(machine.shelf.numberOfItems(inSection: 0), 3)
        XCTAssertFalse(canFocus(machine.shelf))
        server.release(1970)
        try await wait("the 1970s' three films arrive") {
            machine.shelf.numberOfItems(inSection: 0) == 3 && self.standIns(on: machine.shelf) == 0
                && self.firstCase(of: machine.shelf)?.contains("film1970") == true
        }
        XCTAssertTrue(canFocus(machine.shelf))
    }

    /// With empty cases standing in for a decade, a turn back to a kept decade puts its cases on the shelf at once.
    func test_aTurnBackToAKeptDecade_whileEmptyCasesStandIn_putsItsCasesBackAtOnce() async throws {
        let server = Decades()
        server.fake.respond("/Items/Filters", body: #"{"Years":[1980,1981,1982,1983,1990,1991,1992,1993,1994]}"#)
        server.answer(1990, films: 1990...1994)
        server.answer(1980, films: 1980...1983)
        server.hold(1980)
        let machine = try await machine(on: server, cases: 5)
        defer { server.release(1980); machine.close() }
        try await focus(machine.dial, in: machine.page)

        machine.dial.accessibilityDecrement()
        try await wait("empty cases stand in for the 1980s") { self.standIns(on: machine.shelf) == 4 }
        machine.dial.accessibilityIncrement()
        XCTAssertEqual(machine.shelf.numberOfItems(inSection: 0), 5, "the kept 1990s are back at once")
        XCTAssertEqual(standIns(on: machine.shelf), 0, "an empty case is left among a kept decade's cases")
        XCTAssertEqual(machine.ticker.text, String(localized: "Yearly picks"))
        XCTAssertTrue(canFocus(machine.shelf))
        server.release(1980)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(machine.shelf.numberOfItems(inSection: 0), 5, "the answer for the decade the dial left landed on the kept one")
        XCTAssertEqual(firstCase(of: machine.shelf)?.contains("film1990"), true)
    }

    // MARK: None, failed, gone

    func test_aSlowDecadeWithNoFilms_saysSo_andLeavesNoEmptyCaseBehind() async throws {
        let server = Decades()
        server.fake.respond("/Items/Filters", body: #"{"Years":[1984,1990,1991,1992,1993,1994]}"#)
        server.answer(1990, films: 1990...1994)
        server.answer(1980, films: nil)
        server.hold(1980)
        let machine = try await machine(on: server, cases: 5)
        defer { server.release(1980); machine.close() }
        try await focus(machine.dial, in: machine.page)

        machine.dial.accessibilityDecrement()
        try await wait("an empty case stands in for the one year the 1980s are said to have") { self.standIns(on: machine.shelf) == 1 }
        server.release(1980)
        try await wait("the readout says the decade has no films") { machine.ticker.text == String(localized: "No movies in this decade.") }
        XCTAssertEqual(machine.shelf.numberOfItems(inSection: 0), 0, "an empty case is left behind on a decade with no films")
    }

    func test_aSlowDecadeThatCannotBeLoaded_leavesNothingBehindTryAgain_andTryAgainLoadsIt() async throws {
        let server = Decades()
        server.fake.respond("/Items/Filters", body: #"{"Years":[1980,1981,1982,1983,1990,1991,1992,1993,1994]}"#)
        server.answer(1990, films: 1990...1994)
        server.hold(1980)   // and the server has no answer for the 1980s: once let go, the request fails
        let machine = try await machine(on: server, cases: 5)
        defer { server.release(1980); machine.close() }
        let retry = try XCTUnwrap(machine.page.view.subviews.compactMap { $0 as? UIButton }.first { $0.currentTitle == String(localized: "Try Again") })
        try await focus(machine.dial, in: machine.page)

        machine.dial.accessibilityDecrement()
        try await wait("empty cases stand in for the 1980s") { self.standIns(on: machine.shelf) == 4 }
        server.release(1980)
        try await wait("Try Again shows") { !retry.isHidden }
        XCTAssertEqual(machine.shelf.numberOfItems(inSection: 0), 0, "an empty case, or a case of the decade the dial left, is behind Try Again")
        XCTAssertEqual(machine.ticker.text, String(localized: "Couldn’t load titles from Jellyfin."))

        server.answer(1980, films: 1980...1983)
        retry.sendActions(for: .primaryActionTriggered)
        try await wait("Try Again loads the 1980s") {
            machine.shelf.numberOfItems(inSection: 0) == 4 && self.standIns(on: machine.shelf) == 0
                && self.firstCase(of: machine.shelf)?.contains("film1980") == true
        }
        XCTAssertTrue(retry.isHidden)
        XCTAssertTrue(canFocus(machine.shelf))
    }

    /// The sign-in is no longer the app's while a decade's films are on their way: when the wait for them
    /// is over, the screen leaves, and no empty case is put on its shelf.
    func test_whenTheSignInIsNoLongerTheApps_theWaitForADecade_putsNoEmptyCaseOnTheShelf() async throws {
        let server = Decades()
        server.fake.respond("/Items/Filters", body: #"{"Years":[1980,1981,1982,1983,1990,1991,1992,1993,1994]}"#)
        server.answer(1990, films: 1990...1994)
        server.answer(1980, films: 1980...1983)
        server.hold(1980)
        var current = true
        let machine = try await machine(on: server, cases: 5, isCurrentUser: { current })
        defer { server.release(1980); machine.close() }
        try await focus(machine.dial, in: machine.page)

        machine.dial.accessibilityDecrement()
        try await wait("the 1980s' films are asked for") { server.isAsked(1980) }
        current = false
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertEqual(standIns(on: machine.shelf), 0, "an empty case stood in on a screen whose user had gone")
        XCTAssertNotEqual(machine.ticker.text, String(localized: "Finding titles…"), "the screen of a user who had gone said it was looking for films")
        XCTAssertEqual(machine.shelf.numberOfItems(inSection: 0), 0, "the shelf of a user who had gone still holds cases")
        server.release(1980)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(machine.shelf.numberOfItems(inSection: 0), 0, "films arrived on the shelf of a user who had gone")
    }

    // MARK: - What the tests read

    private typealias Machine = (page: RemediaTimeMachineViewController, shelf: UICollectionView, dial: RemediaTimeDial,
                                 ticker: RemediaTimeTicker, readout: RemediaTimeDisplay, close: () -> Void)

    /// The Time Machine on screen over what `server` answers, once its shelf holds `cases` cases.
    private func machine(on server: Decades, cases: Int, isCurrentUser: @escaping () -> Bool = { true }) async throws -> Machine {
        let provider = JellyfinProvider(serverID: "fixture", displayName: "Fixture", userID: "viewer",
                                        client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture", transport: server.transport))
        let visible = [MediaLibrary(id: "visible", providerID: provider.id, title: "Video", kind: .mixed)]
        let page = RemediaTimeMachineViewController(server: provider, visibleLibraries: { visible }, isCurrentUser: isCurrentUser)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.rootViewController = page
        window.makeKeyAndVisible()
        let close = { window.isHidden = true; window.rootViewController = nil; previous?.makeKey() }
        func views(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views(in:)) }
        let shelf: UICollectionView, dial: RemediaTimeDial, ticker: RemediaTimeTicker, readout: RemediaTimeDisplay
        do {
            shelf = try XCTUnwrap(views(in: page.view).compactMap { $0 as? UICollectionView }.first, "the Time Machine has no shelf")
            dial = try XCTUnwrap(page.view.subviews.compactMap { $0 as? RemediaTimeDial }.first, "the Time Machine has no dial")
            ticker = try XCTUnwrap(page.view.subviews.compactMap { $0 as? RemediaTimeTicker }.first, "the Time Machine has no title display")
            readout = try XCTUnwrap(page.view.subviews.compactMap { $0 as? RemediaTimeDisplay }.first, "the Time Machine has no year readout")
        } catch {
            close()
            throw error
        }
        try await wait("the shelf holds the opening decade's \(cases) cases") { shelf.numberOfItems(inSection: 0) == cases }
        page.view.layoutIfNeeded()
        return (page, shelf, dial, ticker, readout, close)
    }

    /// The cases the shelf shows now.
    private func shown(on shelf: UICollectionView) -> [RemediaTimeCaseCell] {
        shelf.layoutIfNeeded()
        return shelf.visibleCells.compactMap { $0 as? RemediaTimeCaseCell }
    }

    /// How many of the cases the shelf shows are empty ones that stand in: dim, with no word on them and
    /// nothing for VoiceOver. Zero unless every case it shows is one.
    private func standIns(on shelf: UICollectionView) -> Int {
        func labels(in view: UIView) -> [UILabel] { (view as? UILabel).map { [$0] } ?? view.subviews.flatMap(labels(in:)) }
        let cases = shown(on: shelf)
        let empty = cases.filter { cell in
            cell.contentView.alpha < 1 && !cell.isAccessibilityElement
                && labels(in: cell).allSatisfy { $0.isHidden || ($0.text ?? "").isEmpty }
        }
        return empty.count == cases.count ? empty.count : 0
    }

    /// What VoiceOver says of the shelf's first case: its film's name, its year and its kind.
    private func firstCase(of shelf: UICollectionView) -> String? {
        shelf.layoutIfNeeded()
        return shelf.cellForItem(at: IndexPath(item: 0, section: 0))?.accessibilityLabel
    }

    /// Whether the shelf lets its first case take focus.
    private func canFocus(_ shelf: UICollectionView) -> Bool {
        shelf.delegate?.collectionView?(shelf, canFocusItemAt: IndexPath(item: 0, section: 0)) ?? true
    }

    /// Whether what the shelf shows is giving way to something else in a dissolve.
    private func dissolves(_ shelf: UICollectionView) -> Bool {
        (shelf.layer.animationKeys() ?? []).contains { shelf.layer.animation(forKey: $0) is CATransition }
    }

    /// The focus guide over the dial, which hands Up on to the shelf.
    private func guide(of machine: Machine) throws -> UIFocusGuide {
        machine.page.view.layoutIfNeeded()
        return try XCTUnwrap(machine.page.view.layoutGuides.compactMap { $0 as? UIFocusGuide }
            .first { abs($0.layoutFrame.maxY - machine.dial.frame.minY) < 1 }, "no focus guide lies over the dial")
    }

    /// Focus on the dial or on a case, as a move of the remote leaves it there. The app's own window can
    /// take key back from a test's window a moment after that took it, and focus with it.
    private func focus(_ view: UIView, in page: RemediaTimeMachineViewController) async throws {
        try await wait("focus is on \(type(of: view))") {
            if !view.isFocused {
                if let window = page.view.window, !window.isKeyWindow { window.makeKey() }
                page.focus(view)
            }
            return view.isFocused
        }
    }

    /// Focus asked for `named` once, with focus on `before`, as one move of the remote hands it on: what
    /// holds focus then, a case by its place on the shelf and anything else by its type.
    private func handed(_ named: UIView, from before: UIView, in page: RemediaTimeMachineViewController) async throws -> String {
        page.view.layoutIfNeeded()
        try await focus(before, in: page)
        page.focus(named)
        let inFocus = UIFocusSystem.focusSystem(for: page.view)?.focusedItem
        if let cell = inFocus as? UICollectionViewCell, let shelf = cell.superview as? UICollectionView {
            return "case \(shelf.indexPath(for: cell).map { String($0.item) } ?? "?")"
        }
        return inFocus.map { "\(type(of: $0))" } ?? "nothing"
    }

    private func wait(_ what: String, _ condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), "never came about: \(what)")
    }
}

/// A stand-in server's answers, of which a decade's films can be kept back until a test lets them go:
/// a decade that is slow to come. A request that is kept back is answered when it is let go, whether or
/// not whoever asked still waits for it, as a real server answers.
private nonisolated final class Decades: @unchecked Sendable {
    let fake = FakeJellyfinServer()
    private let lock = NSLock()
    private var held: Set<Int> = []
    private var waiting: [Int: [CheckedContinuation<Void, Never>]] = [:]

    /// One film for each of `years` is what the server has of `decade`; with no years, none.
    func answer(_ decade: Int, films years: ClosedRange<Int>?) {
        let items = (years.map { Array($0) } ?? []).map { #"{"Id":"film\#($0)","Name":"Film film\#($0)","Type":"Movie","ProductionYear":\#($0)}"# }
        fake.respond("/Items", query: ["years": LibraryFilter(decade: decade).decadeYears.map(String.init).joined(separator: ",")],
                     body: #"{"Items":[\#(items.joined(separator: ","))],"TotalRecordCount":\#(items.count)}"#)
    }

    func hold(_ decade: Int) { lock.withLock { _ = held.insert(decade) } }

    /// Whether a request for `decade`'s films has come and is kept back.
    func isAsked(_ decade: Int) -> Bool { lock.withLock { waiting[decade]?.isEmpty == false } }

    func release(_ decade: Int) {
        let go = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            held.remove(decade)
            return waiting.removeValue(forKey: decade) ?? []
        }
        go.forEach { $0.resume() }
    }

    var transport: JellyfinClient.Transport {
        { [self] request in
            let years = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "years" }?.value
            if let decade = years?.split(separator: ",").first.flatMap({ Int($0) }) {
                await withCheckedContinuation { (asked: CheckedContinuation<Void, Never>) in
                    let kept = lock.withLock { () -> Bool in
                        guard held.contains(decade) else { return false }
                        waiting[decade, default: []].append(asked)
                        return true
                    }
                    if !kept { asked.resume() }
                }
            }
            return try await fake.transport(request)
        }
    }
}
