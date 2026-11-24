// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit
import XCTest
@testable import Remedia

/// The way from a case on the Time Machine's shelf into its film's page, and back: a copy of
/// the case is carried between the shelf and the page while the page dissolves in or away, and Back
/// leaves the same case in focus with the shelf where it was.
@MainActor
final class RemediaTimeCarryTests: XCTestCase {
    private let first = IndexPath(item: 0, section: 0)

    // MARK: Into the page

    func test_selectOnACase_carriesACopyOfTheCaseAsItIsHeld_towardItsFilmsPage_whichDissolvesInOverTheCabin() async throws {
        let machine = try await machine(films: 1990...1994)
        defer { machine.close() }
        let path = IndexPath(item: 1, section: 0)
        let cell = try shownCase(at: path, in: machine)
        let atRest = drawn(cell)
        let held = try await hold(path, in: machine)
        XCTAssertNotEqual(held, atRest, "premise: a tape in focus is turned to face the viewer, out of its sleeve")

        select(path, in: machine)
        let page = try XCTUnwrap(machine.page.presentedViewController as? PreviewCarouselViewController, "Select on a case opens its film's page")
        try await wait("a copy of the case is carried toward the page") { self.carried(in: machine) != nil }
        if let copy = carried(in: machine) {
            XCTAssertEqual(drawn(copy), held, "what is carried is the case as it is held on the shelf: what is visible of it")
            XCTAssertEqual(place(of: copy).x, place(of: cell).x, accuracy: 0.5, "the copy sets out from the case's own place")
            XCTAssertEqual(place(of: copy).y, place(of: cell).y, accuracy: 0.5, "the copy sets out from the case's own place")
            XCTAssertEqual(copy.bounds.size, cell.bounds.size, "the copy sets out as large as the case")
            XCTAssertFalse(copy.isUserInteractionEnabled, "the copy can take the remote")
            XCTAssertTrue(names(under: copy).isEmpty, "the copy carries the film's name under it a second time")
            XCTAssertTrue(copy.superview === page.view.superview, "the copy flies beside the page, in the transition's own view")
            XCTAssertNotNil(page.view.layer.animation(forKey: "opacity"), "the page dissolves in over the cabin")
        }
        try await wait("the page is open") { self.isOpen(page, in: machine) }
        XCTAssertNil(carried(in: machine), "a copy of the case is left over the page")
        XCTAssertEqual(page.view.superview?.subviews.count, 1, "something of the way there is left beside the page, over or under its buttons")
        try await wait("focus is in the page, whose buttons take the remote as soon as it is open") { self.focusIsInside(page, in: machine) }
        XCTAssertFalse(machine.page.handleMenuBack(), "with focus inside the film's page, Back is the page's own: the Time Machine takes it")
    }

    func test_anOpenDiscCase_isCarriedOpen_asItStandsOnTheShelf() async throws {
        let machine = try await machine(films: 2000...2004)
        defer { machine.close() }
        let cell = try shownCase(at: first, in: machine)
        let shut = drawn(cell)
        let open = try await hold(first, in: machine)
        XCTAssertNotEqual(open, shut, "premise: a disc case in focus stands open")

        select(first, in: machine)
        let page = try XCTUnwrap(machine.page.presentedViewController as? PreviewCarouselViewController, "Select on a case opens its film's page")
        try await wait("a copy of the case is carried toward the page") { self.carried(in: machine) != nil }
        if let copy = carried(in: machine) {
            XCTAssertEqual(drawn(copy), open, "what is carried is the case as it stands open on the shelf, its disc showing")
        }
        try await wait("the page is open") { self.isOpen(page, in: machine) }
    }

    // MARK: Back to the shelf

    func test_backFromTheFilmsPage_bringsTheCaseBackToItsPlaceAtTheShelfsEnd_andLeavesItInFocus_withTheShelfWhereItWas() async throws {
        let appsOwn = RemediaTimeSound.play
        defer { RemediaTimeSound.play = appsOwn }
        var played = 0
        RemediaTimeSound.play = { played += 1 }
        let machine = try await machine(films: 1990...1999)
        defer { machine.close() }
        let last = IndexPath(item: 9, section: 0)
        machine.shelf.scrollToItem(at: last, at: .right, animated: false)
        try await hold(last, in: machine)
        let rested = machine.shelf.contentOffset
        XCTAssertGreaterThan(rested.x, 0, "premise: ten cases are more than the shelf shows, and it stands at its end")
        select(last, in: machine)
        let page = try XCTUnwrap(machine.page.presentedViewController as? PreviewCarouselViewController, "Select on a case opens its film's page")
        try await wait("the page is open") { self.isOpen(page, in: machine) }

        // What Back does on a film's page.
        page.dismiss(animated: true)
        try await wait("a copy of the case comes back toward its place") { self.carried(in: machine) != nil }
        if let copy = carried(in: machine), let cell = machine.shelf.cellForItem(at: last) as? RemediaTimeCaseCell {
            XCTAssertEqual(drawn(copy), drawn(cell), "what comes back is the case as it stands on the shelf")
            XCTAssertEqual(place(of: copy).x, place(of: cell).x, accuracy: 0.5, "the copy comes back to the case's own place")
            XCTAssertEqual(place(of: copy).y, place(of: cell).y, accuracy: 0.5, "the copy comes back to the case's own place")
            XCTAssertFalse(copy.isUserInteractionEnabled, "the copy can take the remote")
            XCTAssertNotNil(page.view.layer.animation(forKey: "opacity"), "the page dissolves away over the cabin")
        }
        try await wait("the page has gone") { machine.page.presentedViewController == nil }
        XCTAssertNil(carried(in: machine), "a copy of the case is left over the shelf")
        try await wait("focus is back on the case the page was opened from") { self.caseInFocus(in: machine) == last }
        try await rest(machine.shelf)
        XCTAssertEqual(machine.shelf.contentOffset, rested, "the shelf is where it was")
        XCTAssertEqual(played, 1, "the Time Machine's opening sound plays once, and not again when the screen comes back from a film's page")
    }

    /// The moment after the page's way in, before tvOS has moved focus into the page: some tens of
    /// milliseconds on tvOS 27.2, measured in a walk. A Back pressed then is offered to the app, the page
    /// cannot take it, and left alone tvOS takes it and leaves the app with the page open. (A Back pressed
    /// sooner, while the case is on its way, never comes to the app: UIKit hands it no press then.) How
    /// long tvOS takes to move focus is not a test's to set, so where focus is in that moment is said
    /// through the carry's own hook: still on the case.
    func test_backInTheMomentAfterThePagesWayIn_beforeFocusIsInsideThePage_isTaken_andClosesThePage_ontoTheSameCase() async throws {
        let appsOwn = RemediaTimeCarry.focused
        defer { RemediaTimeCarry.focused = appsOwn }
        let machine = try await machine(films: 1990...1999)
        defer { machine.close() }
        let last = IndexPath(item: 9, section: 0)
        machine.shelf.scrollToItem(at: last, at: .right, animated: false)
        try await hold(last, in: machine)
        let rested = machine.shelf.contentOffset
        let cell = try shownCase(at: last, in: machine)

        select(last, in: machine)
        let page = try XCTUnwrap(machine.page.presentedViewController as? PreviewCarouselViewController, "Select on a case opens its film's page")
        try await wait("the page is open") { self.isOpen(page, in: machine) }
        RemediaTimeCarry.focused = { _ in cell }
        if !machine.window.isKeyWindow { machine.window.makeKey() }
        let taken = machine.page.handleMenuBack()
        RemediaTimeCarry.focused = appsOwn
        XCTAssertTrue(taken, "Back, in the moment after the page's way in, is taken by nobody: tvOS takes it, and leaves the app with the film's page open")
        guard taken else { return }
        try await wait("the page closes by the way back: a copy of the case comes toward its place") { self.carried(in: machine) != nil }
        try await wait("the page has gone") { machine.page.presentedViewController == nil }
        XCTAssertNotNil(machine.page.view.window, "the Time Machine itself was left")
        XCTAssertNil(carried(in: machine), "a copy of the case is left over the shelf")
        try await wait("focus is on the case that was selected") { self.caseInFocus(in: machine) == last }
        try await rest(machine.shelf)
        XCTAssertEqual(machine.shelf.contentOffset, rested, "the shelf is where it was")
    }

    /// With a player, a menu or a card open over the film's page, focus is not inside the page either:
    /// Back is theirs all the same, and the Time Machine closes no page under them.
    func test_withSomethingOpenOverTheFilmsPage_backIsNotTheTimeMachinesToTake() async throws {
        let appsOwn = RemediaTimeCarry.focused
        defer { RemediaTimeCarry.focused = appsOwn }
        let machine = try await machine(films: 1990...1994)
        defer { machine.close() }
        try await hold(first, in: machine)
        select(first, in: machine)
        let page = try XCTUnwrap(machine.page.presentedViewController as? PreviewCarouselViewController, "Select on a case opens its film's page")
        try await wait("the page is open") { self.isOpen(page, in: machine) }
        let over = UIViewController()
        over.modalPresentationStyle = .overFullScreen
        page.present(over, animated: false)
        // Focus is said to be nowhere in the page, so that nothing but what is open over the page keeps
        // Back from the Time Machine.
        RemediaTimeCarry.focused = { _ in nil }
        if !machine.window.isKeyWindow { machine.window.makeKey() }
        XCTAssertFalse(machine.page.handleMenuBack(), "with something open over the film's page, the Time Machine takes Back, and closes the page under it")
    }

    // MARK: With no cover picture, and with nothing to move

    func test_aCaseWhoseCoverPictureHasNotCome_opensItsPageInAPlainDissolve_andThePageGoesInOne() async throws {
        let machine = try await machine(films: 1990...1994, coversHeld: true)
        defer { machine.close() }
        let cell = try shownCase(at: first, in: machine)
        try await hold(first, in: machine, covered: false)
        XCTAssertFalse(hasCover(cell), "premise: the case's cover picture has not come")
        let plain = { [self] (page: UIViewController) -> String? in
            if carried(in: machine) != nil { return "a case with no cover picture is carried all the same" }
            if !blurs(beside: page).isEmpty { return "the cabin is blurred as the page comes or goes: its own blur-fade, where a plain dissolve was to be" }
            return nil
        }

        select(first, in: machine)
        let page = try XCTUnwrap(machine.page.presentedViewController as? PreviewCarouselViewController, "Select on a case opens its film's page")
        try await wait("the page is on its way in") { page.view.window != nil }
        XCTAssertNotNil(page.view.layer.animation(forKey: "opacity"), "the page dissolves in over the cabin")
        try await watch(until: "the page is open", { self.isOpen(page, in: machine) }, wrong: { plain(page) })

        page.dismiss(animated: true)
        try await watch(until: "the page has gone", { machine.page.presentedViewController == nil }, wrong: { plain(page) })
        try await wait("focus is back on the case the page was opened from") { self.caseInFocus(in: machine) == self.first }
    }

    func test_withReduceMotionOn_thePageIsSimplyThere_andSimplyGone() async throws {
        let appsOwn = RemediaTimeCarry.isStill
        defer { RemediaTimeCarry.isStill = appsOwn }
        RemediaTimeCarry.isStill = { true }
        let machine = try await machine(films: 1990...1994)
        defer { machine.close() }
        try await hold(first, in: machine)
        let moves = { [self] (page: UIViewController) -> String? in
            if carried(in: machine) != nil { return "a copy of the case is carried, with Reduce Motion on" }
            if !blurs(beside: page).isEmpty { return "the cabin is blurred as the page comes or goes, with Reduce Motion on" }
            if page.view.layer.animation(forKey: "opacity") != nil { return "the page fades, with Reduce Motion on" }
            return nil
        }

        select(first, in: machine)
        let page = try XCTUnwrap(machine.page.presentedViewController as? PreviewCarouselViewController, "Select on a case opens its film's page")
        try await watch(until: "the page is there", { page.view.window != nil }, wrong: { moves(page) })
        XCTAssertEqual(page.view.alpha, 1, "the page is simply there")
        // Nothing begins late either.
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(moves(page))

        // Back, as a film's page itself asks to be closed.
        page.dismiss(animated: true)
        try await watch(until: "the page has gone", { machine.page.presentedViewController == nil }, wrong: { moves(page) })
        try await wait("focus is back on the case the page was opened from") { self.caseInFocus(in: machine) == self.first }
    }

    // MARK: A sign-in that has gone

    func test_whenTheSignInIsNoLongerTheApps_aFilmsPageOverTheTimeMachine_goesAtOnce_withNothingCarried() async throws {
        var current = true
        let machine = try await machine(films: 1990...1994, isCurrentUser: { current })
        defer { machine.close() }
        try await hold(first, in: machine)
        select(first, in: machine)
        let page = try XCTUnwrap(machine.page.presentedViewController as? PreviewCarouselViewController, "Select on a case opens its film's page")
        try await wait("the page is open") { self.isOpen(page, in: machine) }

        current = false
        // Whatever the Time Machine does next asks whose it is, and it leaves.
        machine.dial.accessibilityIncrement()
        try await watch(until: "the page has gone", { machine.page.presentedViewController == nil }, wrong: {
            self.carried(in: machine) != nil ? "a case is carried back to the shelf of a user who has gone" : nil
        })
        XCTAssertEqual(machine.shelf.numberOfItems(inSection: 0), 0, "the shelf still holds the films of the user before")
    }

    // MARK: - What the tests read

    private typealias Machine = (page: RemediaTimeMachineViewController, shelf: UICollectionView, dial: RemediaTimeDial,
                                 window: UIWindow, close: () -> Void)

    /// The Time Machine on screen over a made-up library of one film for each of `years`, all of one
    /// decade, once its shelf holds them. Each film has a cover picture, which a stand-in on this Mac's
    /// loopback address sends: as it is asked, or with `coversHeld` not before the test is over.
    private func machine(films years: ClosedRange<Int>, coversHeld: Bool = false,
                         isCurrentUser: @escaping () -> Bool = { true }) async throws -> Machine {
        // A case's way to its film's page, and back, is given a second and a half here, where the app takes
        // less than half a second: a look every 10 ms then finds what is on its way on the busiest Mac.
        let real = RemediaMotion.timeMachinePageOpen
        RemediaMotion.timeMachinePageOpen = 1.5
        addTeardownBlock { @MainActor in RemediaMotion.timeMachinePageOpen = real }
        let pictures = try HeldPictures(picture: cover())
        addTeardownBlock { pictures.release() }
        if !coversHeld { pictures.release() }
        let fake = FakeJellyfinServer()
        fake.respond("/Items/Filters", body: #"{"Years":[\#(years.map(String.init).joined(separator: ","))]}"#)
        let films = years.map { #"{"Id":"film\#($0)","Name":"Film \#($0)","Type":"Movie","ProductionYear":\#($0),"ImageTags":{"Primary":"cover"}}"# }
        fake.respond("/Items", query: ["years": LibraryFilter(decade: years.lowerBound / 10 * 10).decadeYears.map(String.init).joined(separator: ",")],
                     body: #"{"Items":[\#(films.joined(separator: ","))],"TotalRecordCount":\#(films.count)}"#)
        let listens = try await pictures.address()
        let address = try XCTUnwrap(URL(string: listens))
        let provider = JellyfinProvider(serverID: "fixture", displayName: "Fixture", userID: "viewer",
                                        client: JellyfinClient(baseURL: address, token: "fixture", transport: fake.transport))
        let visible = [MediaLibrary(id: "visible", providerID: provider.id, title: "Video", kind: .mixed)]
        let page = RemediaTimeMachineViewController(server: provider, visibleLibraries: { visible }, isCurrentUser: isCurrentUser)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.rootViewController = page
        window.makeKeyAndVisible()
        let close = { window.isHidden = true; window.rootViewController = nil; previous?.makeKey() }
        let shelf: UICollectionView, dial: RemediaTimeDial
        do {
            shelf = try XCTUnwrap(views(in: page.view).compactMap { $0 as? UICollectionView }.first, "the Time Machine has no shelf")
            dial = try XCTUnwrap(page.view.subviews.compactMap { $0 as? RemediaTimeDial }.first, "the Time Machine has no dial")
        } catch {
            close()
            throw error
        }
        try await wait("the shelf holds a case for each of the \(years.count) films") { shelf.numberOfItems(inSection: 0) == years.count }
        page.view.layoutIfNeeded()
        return (page, shelf, dial, window, close)
    }

    /// A small picture to stand for a film's cover.
    private func cover() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 36, height: 54), format: format).pngData { context in
            UIColor.systemOrange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 36, height: 54))
        }
    }

    private func views(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views(in:)) }

    /// The case the shelf shows at `path`.
    private func shownCase(at path: IndexPath, in machine: Machine) throws -> RemediaTimeCaseCell {
        machine.shelf.layoutIfNeeded()
        return try XCTUnwrap(machine.shelf.cellForItem(at: path) as? RemediaTimeCaseCell, "the shelf shows no case at place \(path.item)")
    }

    /// Whether the case shows its cover's picture: the one picture on a case that fills its place.
    private func hasCover(_ cell: RemediaTimeCaseCell) -> Bool {
        views(in: cell).contains { ($0 as? UIImageView).map { $0.contentMode == .scaleAspectFill && $0.image != nil } == true }
    }

    /// Focus on the case at `path`, as a move of the remote leaves it there, with its cover's picture on
    /// it and the shelf at rest: how the case is drawn then.
    @discardableResult
    private func hold(_ path: IndexPath, in machine: Machine, covered: Bool = true) async throws -> [String] {
        let cell = try shownCase(at: path, in: machine)
        if covered { try await wait("the case shows its cover's picture") { self.hasCover(cell) } }
        try await wait("focus is on the case") {
            if !cell.isFocused {
                if !machine.window.isKeyWindow { machine.window.makeKey() }
                machine.page.focus(cell)
            }
            return cell.isFocused
        }
        try await rest(machine.shelf)
        return drawn(cell)
    }

    /// Select on the case at `path`, as tvOS hands it to the shelf.
    private func select(_ path: IndexPath, in machine: Machine) {
        machine.shelf.delegate?.collectionView?(machine.shelf, didSelectItemAt: path)
    }

    /// A case as it is drawn, without the name under it: every layer of it, with whether it shows, how
    /// large it is and how it is turned.
    private func drawn(_ cell: RemediaTimeCaseCell) -> [String] {
        func lines(_ layer: CALayer, _ depth: Int) -> [String] {
            let t = layer.transform
            let turned = [t.m11, t.m13, t.m22, t.m31, t.m33, t.m41, t.m42].map { String(format: "%.2f", $0) }.joined(separator: " ")
            let line = "\(depth) \(type(of: layer)) \(layer.isHidden ? "hidden" : "shown") "
                + "\(Int(layer.bounds.width.rounded()))x\(Int(layer.bounds.height.rounded())) [\(turned)]"
            return [line] + (layer.sublayers ?? []).flatMap { lines($0, depth + 1) }
        }
        cell.layoutIfNeeded()
        return cell.contentView.subviews.first.map { lines($0.layer, 0) } ?? []
    }

    /// The names a case shows under it: its film's and its year.
    private func names(under cell: RemediaTimeCaseCell) -> [String] {
        cell.contentView.subviews.compactMap { $0 as? UILabel }.filter { !$0.isHidden }.compactMap(\.text).filter { !$0.isEmpty }
    }

    /// Where a view's middle is on the screen, whatever it is turned or grown by.
    private func place(of view: UIView) -> CGPoint {
        view.superview?.convert(view.center, to: nil) ?? view.center
    }

    /// The copy of a case that is on its way between the shelf and a film's page: a case that is not the shelf's.
    private func carried(in machine: Machine) -> RemediaTimeCaseCell? {
        views(in: machine.window).compactMap { $0 as? RemediaTimeCaseCell }.first { !$0.isDescendant(of: machine.shelf) }
    }

    /// The blurs laid beside a page in its transition's own view: the page's own blur-fade lays one.
    private func blurs(beside page: UIViewController) -> [UIView] {
        page.view.superview?.subviews.filter { $0 is UIVisualEffectView } ?? []
    }

    /// Whether the page is on screen with its way there over: nothing carried, and the page no longer dissolving.
    private func isOpen(_ page: UIViewController, in machine: Machine) -> Bool {
        page.view.window != nil && page.view.alpha == 1 && page.view.layer.animation(forKey: "opacity") == nil
            && carried(in: machine) == nil
    }

    /// Whether focus is inside `page`. The test's window is made key again first, as for `caseInFocus`.
    private func focusIsInside(_ page: UIViewController, in machine: Machine) -> Bool {
        if !machine.window.isKeyWindow { machine.window.makeKey() }
        return (UIFocusSystem.focusSystem(for: machine.window)?.focusedItem as? UIView)?.isDescendant(of: page.view) == true
    }

    /// The place on the shelf of the case in focus, if a case is. The app's own window can take key back
    /// from a test's window, and focus with it: the test's window is made key again, and asked for nothing.
    private func caseInFocus(in machine: Machine) -> IndexPath? {
        if !machine.window.isKeyWindow { machine.window.makeKey() }
        return (UIFocusSystem.focusSystem(for: machine.window)?.focusedItem as? UICollectionViewCell).flatMap { machine.shelf.indexPath(for: $0) }
    }

    /// Waits until the shelf has stood still for a quarter of a second: tvOS slides it as focus moves.
    private func rest(_ shelf: UICollectionView) async throws {
        let end = ContinuousClock.now + .seconds(5)
        var last = shelf.contentOffset, since = ContinuousClock.now
        while ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(20))
            if shelf.contentOffset != last {
                last = shelf.contentOffset
                since = .now
            } else if ContinuousClock.now - since > .milliseconds(250) { return }
        }
        XCTFail("the shelf never came to rest")
    }

    private func wait(_ what: String, _ condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), "never came about: \(what)")
    }

    /// Looks again and again until `done`, and fails once, with what `wrong` first says, if it says anything
    /// at any look.
    private func watch(until what: String, _ done: () -> Bool, wrong: () -> String?) async throws {
        let end = ContinuousClock.now + .seconds(5)
        var said = false
        while true {
            if !said, let complaint = wrong() {
                XCTFail(complaint)
                said = true
            }
            if done() { return }
            guard ContinuousClock.now < end else { return XCTFail("never came about: \(what)") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
