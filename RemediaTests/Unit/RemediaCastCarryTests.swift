// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit
import XCTest
@testable import Remedia

/// The way from a person's photo in a film's Cast & Crew row into that person's page, and back (issue
/// 112): a copy of the photo is carried between its place in the row and the portrait's place in the
/// page's header while the page dissolves in or away, and Back leaves the same person in focus with
/// the row where it was.
///
/// Two stages. Most tests use a film's rows by themselves, on a page that sends focus where a test
/// says, so that the tenth person of a scrolled row holds focus as Right leaves it there: a unit test
/// has none of the remote's own moves. One test opens a film's own page, to see that Select there goes
/// through the carry. The way takes 0.35 s. A test that looks at what is on its way slows its own
/// window's clock first, so that a look every 10 ms finds it on the busiest Mac.
@MainActor
final class RemediaCastCarryTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private var appsOwnMotion: (() -> Bool)!
    private var appsOwnFocus: ((UIView) -> UIView?)!

    override func setUp() async throws {
        appsOwnMotion = RemediaMotion.isReduced
        appsOwnFocus = RemediaCastCarry.focused
        RemediaMotion.isReduced = { false }
    }

    override func tearDown() async throws {
        RemediaMotion.isReduced = appsOwnMotion
        RemediaCastCarry.focused = appsOwnFocus
    }

    // MARK: Into the page

    func test_selectOnAPerson_carriesTheirPhotoFromItsPlaceInTheRow_toThePortraitInTheirPage_whichDissolvesIn() async throws {
        let stage = try await castRow()
        let cell = try await hold(2, in: stage)
        let photo = try photoView(of: cell)

        pace(stage.window, 0.02)
        try await select(2, in: stage)
        let page = try XCTUnwrap(stage.presenter.presentedViewController as? PersonDetailViewController, "Select on a person opens their page")
        try await wait("a copy of the photo is carried toward the page") { self.carried(beside: page) != nil }
        if let copy = carried(beside: page), let transit = copy.superview {
            // Where tvOS draws the photo while it is held in focus: larger than it rests, about its middle.
            let held = photo.convert(photo.focusedFrameGuide.layoutFrame, to: nil)
            XCTAssertGreaterThan(held.width, onScreen(photo).width,
                                 "premise: tvOS draws a photo in focus larger than it rests: \(held) in focus, \(onScreen(photo)) at rest")
            XCTAssertTrue(copy.image === photo.image, "what is carried is the photo the row shows")
            let middle = transit.convert(copy.center, to: nil)
            XCTAssertEqual(middle.x, held.midX, accuracy: 1, "the copy sets out from the photo's own place")
            XCTAssertEqual(middle.y, held.midY, accuracy: 1, "the copy sets out from the photo's own place")
            XCTAssertEqual(copy.bounds.width, held.width, accuracy: 1, "the copy sets out as large as the photo is held in focus")
            XCTAssertEqual(copy.bounds.height, held.height, accuracy: 1, "the copy sets out as large as the photo is held in focus")
            let portrait = try XCTUnwrap(headerPortrait(in: page), "a person's page has their portrait in its header")
            let lands = transit.convert(copy.frame, to: nil), header = onScreen(portrait)
            XCTAssertEqual(lands.midX, header.midX, accuracy: 1, "the copy goes to the portrait's place in the page's header: \(lands) for \(header)")
            XCTAssertEqual(lands.midY, header.midY, accuracy: 1, "the copy goes to the portrait's place in the page's header: \(lands) for \(header)")
            XCTAssertEqual(lands.width, header.width, accuracy: 1, "the copy comes to be as large as the portrait: \(lands) for \(header)")
            XCTAssertEqual(lands.height, header.height, accuracy: 1, "the copy comes to be as large as the portrait: \(lands) for \(header)")
            XCTAssertFalse(copy.layer.animationKeys()?.isEmpty ?? true, "the copy is carried there: it moves")
            XCTAssertFalse(copy.isUserInteractionEnabled, "the copy can take the remote")
            let order = transit.subviews
            XCTAssertGreaterThan(order.firstIndex(of: copy) ?? -1, order.firstIndex(of: page.view) ?? .max, "the copy flies over the page, not under it")
            XCTAssertNotNil(page.view.layer.animation(forKey: "opacity"), "the page dissolves in over the row")
            XCTAssertTrue(blurs(beside: page).isEmpty, "the row is blurred as the page comes: its own blur-fade, where a dissolve was to be")
            XCTAssertEqual(photo.alpha, 0, "the photo shows in the row while its copy is on its way: two of it are seen")
            XCTAssertEqual(portrait.alpha, 0, "the portrait shows in the header while the photo is still on its way to it")
        }
        pace(stage.window, 1)
        try await wait("the page is open") { self.isOpen(page) }
        XCTAssertEqual(page.view.superview?.subviews.count, 1, "something of the way there is left beside the page, over or under it")
        XCTAssertEqual(photo.alpha, 1, "the photo is not put back in the row, under the page")
        XCTAssertEqual(headerPortrait(in: page)?.alpha, 1, "the portrait does not show in the page's header once the photo has come to it")
        try await wait("focus is in the page, which takes the remote as soon as it is open") { self.focusIsInside(page, in: stage.window) }
        let carry = try XCTUnwrap(page.transitioningDelegate as? RemediaCastCarry, "the page was opened by the carry")
        XCTAssertFalse(carry.handleMenuBack(), "with focus inside the person's page, Back is the page's own: the carry takes it")
    }

    // MARK: Back to the row

    func test_backFromAPersonsPage_bringsTheirPhotoBackToItsPlaceInAScrolledRow_andLeavesThemInFocus_withTheRowWhereItWas() async throws {
        let stage = try await castRow()
        let rail = try sideways(of: stage)
        let atStart = rail.contentOffset.x
        scrollToItsEnd(rail, in: stage)
        let cell = try await hold(9, in: stage)
        let photo = try photoView(of: cell)
        let restedRail = rail.contentOffset.x, restedRows = stage.rows.contentOffset.y
        XCTAssertGreaterThan(restedRail, atStart, "premise: twelve people are more than the row shows, and it is scrolled to its tenth")

        try await select(9, in: stage)
        let page = try XCTUnwrap(stage.presenter.presentedViewController as? PersonDetailViewController, "Select on a person opens their page")
        try await wait("the page is open") { self.isOpen(page) }
        try await wait("focus is in the page") { self.focusIsInside(page, in: stage.window) }
        let portrait = try XCTUnwrap(headerPortrait(in: page), "a person's page has their portrait in its header")
        let header = onScreen(portrait)

        pace(stage.window, 0.02)
        // What Back does on a person's page.
        page.dismiss(animated: true)
        try await wait("a copy of the photo comes back toward its place") { self.carried(beside: page)?.layer.presentation() != nil }
        if let copy = carried(beside: page), let transit = copy.superview, let shown = copy.layer.presentation() {
            let place = onScreen(photo)
            XCTAssertTrue(copy.image === photo.image, "what comes back is the photo the row shows")
            let lands = transit.convert(copy.frame, to: nil)
            XCTAssertEqual(lands.midX, place.midX, accuracy: 1, "the copy comes back to the photo's own place, as it rests in the row: \(lands) for \(place)")
            XCTAssertEqual(lands.midY, place.midY, accuracy: 1, "the copy comes back to the photo's own place, as it rests in the row: \(lands) for \(place)")
            XCTAssertEqual(lands.width, place.width, accuracy: 1, "the copy comes back as large as the photo rests: \(lands) for \(place)")
            XCTAssertEqual(lands.height, place.height, accuracy: 1, "the copy comes back as large as the photo rests: \(lands) for \(place)")
            let seen = transit.convert(shown.frame, to: nil)
            XCTAssertLessThan(hypot(seen.midX - header.midX, seen.midY - header.midY), hypot(seen.midX - place.midX, seen.midY - place.midY),
                              "the copy sets out from the portrait in the page's header: it is at \(seen), between \(header) and \(place)")
            XCTAssertFalse(copy.isUserInteractionEnabled, "the copy can take the remote")
            XCTAssertNotNil(page.view.layer.animation(forKey: "opacity"), "the page dissolves away over the row")
            XCTAssertTrue(blurs(beside: page).isEmpty, "the row is blurred as the page goes: its own blur-fade, where a dissolve was to be")
            XCTAssertEqual(photo.alpha, 0, "the photo shows in the row while its copy is on its way back to it: two of it are seen")
            XCTAssertEqual(portrait.alpha, 0, "the portrait shows in the header while its copy is on its way back to the row")
        }
        pace(stage.window, 1)
        try await wait("the page has gone") { stage.presenter.presentedViewController == nil }
        XCTAssertEqual(photo.alpha, 1, "the photo is not put back in the row")
        XCTAssertTrue(strays(in: stage).isEmpty, "a copy of the photo is left over the row")
        try await wait("focus is back on the person the page was opened from") { self.personInFocus(in: stage) == 9 }
        try await rest(rail)
        try await rest(stage.rows)
        XCTAssertEqual(rail.contentOffset.x, restedRail, accuracy: 0.5, "the row of people is where it was")
        XCTAssertEqual(stage.rows.contentOffset.y, restedRows, accuracy: 0.5, "the film's rows are where they were")
    }

    /// The moment after the page's way in, before tvOS has moved focus into the page: some tens of
    /// milliseconds, measured for a film's page over the Time Machine on tvOS 27.2. A Back pressed then is
    /// offered to the app, and the person's page cannot take it. Where focus is in that moment is not a
    /// test's to arrange, so it is said through the carry's own hook: still on the person.
    func test_backInTheMomentAfterThePagesWayIn_beforeFocusIsInsideThePage_isTaken_andClosesThePage_ontoTheSamePerson() async throws {
        let stage = try await castRow()
        let rail = try sideways(of: stage)
        scrollToItsEnd(rail, in: stage)
        let cell = try await hold(9, in: stage)
        let restedRail = rail.contentOffset.x

        try await select(9, in: stage)
        let page = try XCTUnwrap(stage.presenter.presentedViewController as? PersonDetailViewController, "Select on a person opens their page")
        try await wait("the page is open") { self.isOpen(page) }
        let carry = try XCTUnwrap(page.transitioningDelegate as? RemediaCastCarry, "the page was opened by the carry")
        RemediaCastCarry.focused = { _ in cell }
        if !stage.window.isKeyWindow { stage.window.makeKey() }
        let taken = carry.handleMenuBack()
        RemediaCastCarry.focused = appsOwnFocus
        XCTAssertTrue(taken, "Back, in the moment after the page's way in, is taken by nobody here: it goes to the film's page underneath, with the person's page open")
        guard taken else { return }
        try await wait("the page has gone") { stage.presenter.presentedViewController == nil }
        XCTAssertNotNil(stage.presenter.view.window, "the film's rows were left with the person's page")
        XCTAssertTrue(strays(in: stage).isEmpty, "a copy of the photo is left over the row")
        try await wait("focus is on the person who was selected") { self.personInFocus(in: stage) == 9 }
        try await rest(rail)
        XCTAssertEqual(rail.contentOffset.x, restedRail, accuracy: 0.5, "the row of people is where it was")
        XCTAssertFalse(carry.handleMenuBack(), "a carry whose page has gone still takes Back")
    }

    /// The carry is asked for that Back where the app has a press before any page or recognizer does: at
    /// its Menu interceptor, which asks first whoever said last that it wants one. The interceptor's own
    /// function for a Back is private, so the press is handed to the test's window, where the interceptor
    /// sits: begun and then ended, as the remote's is, but made up here.
    func test_aBackInTheMomentAfterThePagesWayIn_reachesTheCarryThroughTheAppsMenuInterceptor_whichAsksItFirst() async throws {
        let stage = try await castRow()
        let next = whoIsAskedNext(in: stage.window)
        let cell = try await hold(4, in: stage)

        try await select(4, in: stage)
        let page = try XCTUnwrap(stage.presenter.presentedViewController as? PersonDetailViewController, "Select on a person opens their page")
        try await wait("the page is open") { self.isOpen(page) }
        RemediaCastCarry.focused = { _ in cell }
        if !stage.window.isKeyWindow { stage.window.makeKey() }
        pressBack(in: stage.window)
        RemediaCastCarry.focused = appsOwnFocus
        XCTAssertEqual(next.asked, 0, "Back, in the moment after the page's way in, went past the carry to whoever is asked next: the carry is not asked first, or not at all")
        try await wait("the page has gone: the carry took the Back, and closed it") { stage.presenter.presentedViewController == nil }
        try await wait("focus is on the person who was selected") { self.personInFocus(in: stage) == 4 }

        // With its page gone the carry wants no Back: the next one goes on to whoever is asked next.
        pressBack(in: stage.window)
        XCTAssertEqual(next.asked, 1, "a Back, once the person's page has gone, does not go on to whoever is asked next")
    }

    /// A switch of profile closes whatever is open from the window's root, with no animation: the page has
    /// no way back then. Nothing is left hidden, the carry goes when its page does, with the photo it
    /// holds, and a Back after that goes on to whoever is asked next.
    func test_aPersonsPageClosedFromTheWindowsRoot_withNoAnimation_leavesNothingHidden_andNothingKeptForIt() async throws {
        let stage = try await castRow()
        let next = whoIsAskedNext(in: stage.window)
        let photo = try await photoView(of: hold(5, in: stage))
        try await select(5, in: stage)
        weak var page = stage.presenter.presentedViewController
        weak var carry = page?.transitioningDelegate as? RemediaCastCarry
        XCTAssertNotNil(carry, "the page was opened by the carry")
        try await wait("the page is open") { page.map { self.isOpen($0) } == true }
        let portrait = try XCTUnwrap(page.flatMap { self.headerPortrait(in: $0) }, "a person's page has their portrait in its header")

        // As a switch of profile closes what is open.
        stage.window.rootViewController?.dismiss(animated: false)
        try await wait("the person's page has gone") { stage.presenter.presentedViewController == nil }
        XCTAssertEqual(photo.alpha, 1, "the photo is left hidden in the row")
        XCTAssertEqual(portrait.alpha, 1, "the portrait is left hidden in the page's header")
        try await wait("the person's page is let go once it is closed") { page == nil }
        try await wait("the carry, with the photo, is let go with its page: nothing is kept for it") { carry == nil }
        pressBack(in: stage.window)
        XCTAssertEqual(next.asked, 1, "a Back, once the person's page was closed from the root, is taken by its carry")
    }

    /// UIKit hands the app no press while a page is on its way in (measured for the Time Machine's film page).
    /// Should one come all the same, it is lost, as UIKit loses one: the page under the person's page does
    /// not get it, the person's page finishes its way in, and the next Back closes it.
    func test_backWhileThePhotoIsOnItsWayIn_isLost_andThePageSettlesOpen_andTheNextBackClosesIt() async throws {
        let stage = try await castRow()
        let cell = try await hold(1, in: stage)
        let photo = try photoView(of: cell)

        pace(stage.window, 0.02)
        try await select(1, in: stage)
        let page = try XCTUnwrap(stage.presenter.presentedViewController as? PersonDetailViewController, "Select on a person opens their page")
        try await wait("a copy of the photo is carried toward the page") { self.carried(beside: page) != nil }
        let carry = try XCTUnwrap(page.transitioningDelegate as? RemediaCastCarry, "the page was opened by the carry")
        XCTAssertNotNil(carried(beside: page), "premise: the photo is still on its way")
        XCTAssertFalse(focusIsInside(page, in: stage.window), "premise: while the photo is on its way, focus is not yet in the page")
        XCTAssertTrue(carry.handleMenuBack(), "Back, while the photo is on its way in, is left to the film's page underneath")

        pace(stage.window, 1)
        try await wait("the page is open") { self.isOpen(page) }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(stage.presenter.presentedViewController === page, "a Back pressed while the photo was on its way in closed the person's page")
        XCTAssertEqual(page.view.alpha, 1, "the page is left half dissolved")
        XCTAssertEqual(page.view.superview?.subviews.count, 1, "something of the way there is left beside the page")
        XCTAssertEqual(photo.alpha, 1, "the photo is not put back in the row, under the page")
        try await wait("focus is in the page, which answers the next press") { self.focusIsInside(page, in: stage.window) }

        // The next Back, as a person's page takes it.
        page.dismiss(animated: true)
        try await wait("the page has gone") { stage.presenter.presentedViewController == nil }
        try await wait("focus is back on the person the page was opened from") { self.personInFocus(in: stage) == 1 }
    }

    /// With a film's page, a biography or a player open over the person's page, focus is not inside the
    /// person's page either: Back is theirs all the same, and the carry closes no page under them.
    func test_withSomethingOpenOverThePersonsPage_backIsNotTheCarrysToTake() async throws {
        let stage = try await castRow()
        try await hold(0, in: stage)
        try await select(0, in: stage)
        let page = try XCTUnwrap(stage.presenter.presentedViewController as? PersonDetailViewController, "Select on a person opens their page")
        try await wait("the page is open") { self.isOpen(page) }
        let carry = try XCTUnwrap(page.transitioningDelegate as? RemediaCastCarry, "the page was opened by the carry")
        let over = UIViewController()
        over.modalPresentationStyle = .overFullScreen
        page.present(over, animated: false)
        // Focus is said to be nowhere in the page, so that nothing but what is open over the page keeps
        // Back from the carry.
        RemediaCastCarry.focused = { _ in nil }
        if !stage.window.isKeyWindow { stage.window.makeKey() }
        XCTAssertFalse(carry.handleMenuBack(), "with something open over the person's page, the carry takes Back")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(stage.presenter.presentedViewController === page, "the person's page was closed under what is open over it")
    }

    // MARK: With no photo, and with nothing to move

    func test_aPersonWhosePhotoHasNotCome_opensTheirPageInAPlainDissolve_andThePageGoesInOne_ontoTheSamePerson() async throws {
        let stage = try await castRow(photosHeld: true)
        let cell = try await hold(0, in: stage, withPhoto: false)
        XCTAssertFalse(hasPhoto(cell), "premise: the person's photo has not come")
        let plain = { [self] (page: UIViewController) -> String? in
            if carried(beside: page) != nil { return "a person whose photo had not come is carried all the same" }
            if !blurs(beside: page).isEmpty { return "the row is blurred as the page comes or goes: its own blur-fade, where a plain dissolve was to be" }
            return nil
        }

        pace(stage.window, 0.2)
        try await select(0, in: stage)
        let page = try XCTUnwrap(stage.presenter.presentedViewController as? PersonDetailViewController, "Select on a person opens their page")
        try await wait("the page is on its way in") { page.viewIfLoaded?.window != nil }
        XCTAssertNotNil(page.view.layer.animation(forKey: "opacity"), "the page dissolves in over the row")
        try await watch(until: "the page is open", { self.isOpen(page) }, wrong: { plain(page) })

        // The photo comes while the page is open. What was not carried in is not carried back.
        stage.pictures.release()
        try await wait("the person's photo has come") { self.hasPhoto(cell) }
        page.dismiss(animated: true)
        try await watch(until: "the page has gone", { stage.presenter.presentedViewController == nil }, wrong: { plain(page) })
        pace(stage.window, 1)
        try await wait("focus is back on the person the page was opened from") { self.personInFocus(in: stage) == 0 }
    }

    func test_withReduceMotionOn_thePageIsSimplyThere_andSimplyGone_ontoTheSamePerson() async throws {
        RemediaMotion.isReduced = { true }
        let stage = try await castRow()
        try await hold(1, in: stage)
        let moves = { [self] (page: UIViewController) -> String? in
            if carried(beside: page) != nil { return "a copy of the photo is carried, with Reduce Motion on" }
            if !blurs(beside: page).isEmpty { return "the row is blurred as the page comes or goes, with Reduce Motion on" }
            if page.viewIfLoaded?.layer.animation(forKey: "opacity") != nil { return "the page fades, with Reduce Motion on" }
            return nil
        }

        try await select(1, in: stage)
        let page = try XCTUnwrap(stage.presenter.presentedViewController as? PersonDetailViewController, "Select on a person opens their page")
        try await watch(until: "the page is there", { page.viewIfLoaded?.window != nil }, wrong: { moves(page) })
        XCTAssertEqual(page.view.alpha, 1, "the page is simply there")
        // Nothing begins late either.
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(moves(page))

        // Back, as a person's page takes it.
        page.dismiss(animated: true)
        try await watch(until: "the page has gone", { stage.presenter.presentedViewController == nil }, wrong: { moves(page) })
        try await wait("focus is back on the person the page was opened from") { self.personInFocus(in: stage) == 1 }
    }

    // MARK: A film's own page

    func test_selectOnAPersonOfAFilmsOwnPage_opensTheirPageThroughTheCarry_andBackLeavesThemInFocus() async throws {
        let stage = try await filmPage()
        try await wait("Down from the film's buttons puts focus on the first of its cast") { self.personInFocus(in: stage) == 0 }
        // The fourth person, not the first: the first is where the film's page puts focus by itself too.
        let cell = try await person(3, in: stage)
        try await wait("the person's photo has come") { self.hasPhoto(cell) }
        try await focus(cell, in: stage)
        let photo = try photoView(of: cell)

        pace(stage.window, 0.02)
        try await select(3, in: stage)
        let page = try XCTUnwrap(stage.presenter.presentedViewController as? PersonDetailViewController, "Select on a person of a film's page opens their page")
        XCTAssertTrue(page.transitioningDelegate is RemediaCastCarry, "a film's page opens a person's page with the page's own blur-fade, and carries nothing")
        try await wait("a copy of the photo is carried toward the page") { self.carried(beside: page) != nil }
        if let copy = carried(beside: page) {
            XCTAssertTrue(copy.image === photo.image, "what is carried is the photo the film's page shows")
        }
        pace(stage.window, 1)
        try await wait("the page is open") { self.isOpen(page) }
        try await wait("focus is in the person's page") { self.focusIsInside(page, in: stage.window) }

        // What Back does on a person's page.
        page.dismiss(animated: true)
        try await wait("the page has gone") { stage.presenter.presentedViewController == nil }
        XCTAssertTrue(strays(in: stage).isEmpty, "a copy of the photo is left over the film's page")
        try await wait("focus is back on the person the page was opened from, not on the first") { self.personInFocus(in: stage) == 3 }
        XCTAssertEqual((stage.presenter as? PreviewCarouselViewController)?.state.phase, .detailsStable, "the film's page is no longer in its rows")
    }

    // MARK: - What the tests read

    /// A row of people on screen: the page that shows it and opens a person's page over itself, the rows
    /// the row of people is one of, its place among them, the stand-in that sends the photos, and the window.
    private typealias Stage = (presenter: UIViewController, rows: UICollectionView, section: Int, pictures: HeldPictures, window: FocusWindow)

    /// A film's rows on screen in a key window, once they hold its cast of twelve, on a page that sends
    /// focus where a test says. Each person has a photo, which a stand-in on this Mac's loopback address
    /// sends: as it is asked, or with `photosHeld` not before the test lets it. Select on a person opens
    /// their page through the carry, as a film's page does.
    private func castRow(photosHeld: Bool = false) async throws -> Stage {
        let pictures = try HeldPictures(picture: picture())
        addTeardownBlock { pictures.release() }
        if !photosHeld { pictures.release() }
        let listens = try await pictures.address()
        let server = StubMediaProvider(id: "jellyfin:cast-carry-\(UUID().uuidString)", kind: .jellyfin)
        MediaProviderRegistry.shared.register(server)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: server.id) }
        let film = JellyfinFixtures.mediaItem("film", providerID: server.id)
        let content = BelowFoldCollectionView(frame: screen)
        let host = FocusHost(content)
        content.onSelectPerson = { [weak host] person in
            guard let host else { return }
            RemediaCastCarry.open(PersonDetailViewController(person: person, provider: NoFilms()), over: host)
        }
        let window = try show(host)
        content.configure(item: film, detail: detail(of: film, cast: cast(photosAt: listens, on: server.id)))
        let rows = try XCTUnwrap(content.subviews.compactMap { $0 as? UICollectionView }.first, "the film's rows have no collection")
        let source = try XCTUnwrap(rows.dataSource as? UICollectionViewDiffableDataSource<BelowFoldSectionKind, BelowFoldItem>)
        try await wait("the rows hold the film's cast") { source.snapshot().sectionIdentifiers.contains(.cast) }
        content.slideToDetailsTop(animated: false) { content.layoutIfNeeded() }
        content.layoutIfNeeded()
        let section = try XCTUnwrap(source.snapshot().indexOfSection(.cast), "the film's rows have no row of people")
        return (host, rows, section, pictures, window)
    }

    /// A film's own page on the simulator's screen, as a tile's More Info opens it, once its rows hold its
    /// cast of twelve, with Down pressed on its buttons: a film with no trailer opens on its cast.
    private func filmPage() async throws -> Stage {
        let pictures = try HeldPictures(picture: picture())
        addTeardownBlock { pictures.release() }
        pictures.release()
        let listens = try await pictures.address()
        let server = StubMediaProvider(id: "jellyfin:cast-carry-\(UUID().uuidString)", kind: .jellyfin)
        let film = JellyfinFixtures.mediaItem("film", providerID: server.id)
        server.detailResult = detail(of: film, cast: cast(photosAt: listens, on: server.id))
        MediaProviderRegistry.shared.register(server)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: server.id) }
        let host = UIViewController()
        let window = try show(host)
        window.overrideUserInterfaceStyle = .dark
        let page = PreviewCarouselViewController(items: [film], selectedIndex: 0, sourceFrame: .zero, sourceTarget: nil,
                                                 standaloneDetail: true, onDismiss: { _ in })
        host.present(page, animated: false)
        var found: FocusScrollControlledCollectionView?
        try await wait("the film's page lists its cast") {
            found = self.views(in: page.view).compactMap { $0 as? FocusScrollControlledCollectionView }.first
            let source = found?.dataSource as? UICollectionViewDiffableDataSource<BelowFoldSectionKind, BelowFoldItem>
            return source?.snapshot().sectionIdentifiers.contains(.cast) == true
        }
        let rows = try XCTUnwrap(found, "the film's page has no rows")
        let source = try XCTUnwrap(rows.dataSource as? UICollectionViewDiffableDataSource<BelowFoldSectionKind, BelowFoldItem>)
        let section = try XCTUnwrap(source.snapshot().indexOfSection(.cast), "the film's page has no row of people")
        try await wait("the film's page is open on its title") { page.state.phase == .expandedHero }
        // The page settles before it takes the remote, as it does before anybody presses.
        try await Task.sleep(for: .milliseconds(600))
        if !window.isKeyWindow { window.makeKey() }
        page.pressesBegan([RemotePress(.downArrow)], with: nil)
        return (page, rows, section, pictures, window)
    }

    /// A page on the simulator's screen, in a key window of its own, taken down when the test is over.
    private func show(_ page: UIViewController) throws -> FocusWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appsOwn = scene.keyWindow
        let window = FocusWindow(windowScene: scene)
        window.frame = screen
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            // What a test that stopped early left running at a fiftieth of its speed runs out at its own.
            window.layer.speed = 1
            window.isHidden = true
            window.rootViewController = nil
            appsOwn?.makeKey()
        }
        return window
    }

    /// What a server knows of a film with a cast, no crew, no trailer and nothing related: its row of people
    /// is its first row.
    private func detail(of film: MediaItem, cast: [MediaPerson]) -> MediaItemDetail {
        MediaItemDetail(item: film, tagline: nil, genres: [], studios: [], cast: cast, directors: [], writers: [],
                        chapters: [], mediaSources: [], trailerURL: nil, contentRating: nil, nextEpisode: nil, collections: [])
    }

    /// Twelve people, as many as a row of people lists, each with a photo under an address of its own.
    private func cast(photosAt address: String, on server: String) -> [MediaPerson] {
        (1...12).map { number in
            MediaPerson(id: "person\(number)", name: "Person \(number)", role: "Part \(number)",
                        imageURL: URL(string: "\(address)/person\(number).png"), providerID: server)
        }
    }

    /// A small picture to stand for a person's photo.
    private func picture() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40), format: format).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
    }

    /// The views in `view`, itself first. A hidden view is left out, with everything in it: a collection
    /// keeps the cells it is not using in its hierarchy, hidden.
    private func views(in view: UIView) -> [UIView] {
        [view] + view.subviews.filter { !$0.isHidden }.flatMap(views(in:))
    }

    private func onScreen(_ view: UIView) -> CGRect { view.convert(view.bounds, to: nil) }

    /// The person the row shows at `place`, counted from 0, once the row shows them.
    private func person(_ place: Int, in stage: Stage) async throws -> CastCollectionCell {
        let path = IndexPath(item: place, section: stage.section)
        try await wait("the row shows a person at place \(place)") {
            stage.rows.layoutIfNeeded()
            return stage.rows.cellForItem(at: path) is CastCollectionCell
        }
        return try XCTUnwrap(stage.rows.cellForItem(at: path) as? CastCollectionCell, "the row shows no person at place \(place)")
    }

    /// The view a person's round photo is in: the one picture that is a cast cell's own.
    private func photoView(of cell: UIView) throws -> UIImageView {
        try XCTUnwrap(views(in: cell).compactMap { $0 as? UIImageView }.first(where: { $0.superview is CastCell }), "a person's cell has no photo")
    }

    /// Whether a person's cell shows their own photo: any picture but the one a cell shows until its photo has come.
    private func hasPhoto(_ cell: UIView) -> Bool {
        guard let shown = (try? photoView(of: cell))?.image, let standIn = (try? photoView(of: CastCell()))?.image else { return false }
        return shown !== standIn
    }

    /// The round portrait in the header of a person's page: 250 points across, cut to a circle.
    private func headerPortrait(in page: UIViewController) -> UIView? {
        guard let view = page.viewIfLoaded else { return nil }
        return views(in: view).first { $0.clipsToBounds && $0.layer.cornerRadius == 125 && $0.bounds.size == CGSize(width: 250, height: 250) }
    }

    /// The place in the row of the person in focus, if one is. The app's own window can take key back from
    /// a test's window, and focus with it: the test's window is made key again, and asked for nothing.
    private func personInFocus(in stage: Stage) -> Int? {
        if !stage.window.isKeyWindow { stage.window.makeKey() }
        guard let cell = UIFocusSystem.focusSystem(for: stage.window)?.focusedItem as? UICollectionViewCell,
              let path = stage.rows.indexPath(for: cell), path.section == stage.section else { return nil }
        return path.item
    }

    /// Whether focus is inside `page`. The test's window is made key again first, as for `personInFocus`.
    private func focusIsInside(_ page: UIViewController, in window: UIWindow) -> Bool {
        if !window.isKeyWindow { window.makeKey() }
        guard let view = page.viewIfLoaded else { return false }
        return (UIFocusSystem.focusSystem(for: window)?.focusedItem as? UIView)?.isDescendant(of: view) == true
    }

    /// Focus on the person at `place`, as a move of the remote leaves it there, with their photo shown and
    /// the rows at rest. Only on the stage of `castRow`, whose page sends focus where it is told.
    @discardableResult
    private func hold(_ place: Int, in stage: Stage, withPhoto: Bool = true) async throws -> CastCollectionCell {
        let host = try XCTUnwrap(stage.presenter as? FocusHost, "the stage is one of castRow")
        let cell = try await person(place, in: stage)
        if withPhoto { try await wait("the person's photo has come") { self.hasPhoto(cell) } }
        host.wanted = cell
        try await wait("focus is on the person") {
            if !cell.isFocused {
                if !stage.window.isKeyWindow { stage.window.makeKey() }
                host.setNeedsFocusUpdate()
                host.updateFocusIfNeeded()
            }
            return cell.isFocused
        }
        host.wanted = nil
        try await rest(try sideways(of: stage))
        try await rest(stage.rows)
        return cell
    }

    /// Focus on `cell` of a film's own page, as moves of the remote leave it there, with the rows at rest.
    /// A unit test has none of the remote's moves, and the film's page sends focus where it wants it. So
    /// the window, which holds focus wherever it is, says where it is to go: tvOS asks it.
    private func focus(_ cell: UIView, in stage: Stage) async throws {
        stage.window.wanted = cell
        try await wait("focus is on the person") {
            if !cell.isFocused {
                if !stage.window.isKeyWindow { stage.window.makeKey() }
                stage.window.setNeedsFocusUpdate()
                stage.window.updateFocusIfNeeded()
            }
            return cell.isFocused
        }
        stage.window.wanted = nil
        try await rest(try sideways(of: stage))
        try await rest(stage.rows)
    }

    /// The view that scrolls the row of people sideways: a scroller of the row's own, inside the rows.
    private func sideways(of stage: Stage) throws -> UIScrollView {
        stage.rows.layoutIfNeeded()
        var view = stage.rows.visibleCells.first(where: { $0 is CastCollectionCell })?.superview
        while let current = view {
            if let scroller = current as? UIScrollView, scroller !== stage.rows { return scroller }
            view = current.superview
        }
        return try XCTUnwrap(nil as UIScrollView?, "the row of people has no scroller of its own")
    }

    /// Scrolls the row of people to its end, where holding Right leaves it, so that its last people show.
    private func scrollToItsEnd(_ rail: UIScrollView, in stage: Stage) {
        let end = rail.contentSize.width - rail.bounds.width + rail.contentInset.right
        rail.setContentOffset(CGPoint(x: end, y: rail.contentOffset.y), animated: false)
        rail.layoutIfNeeded()
        stage.rows.layoutIfNeeded()
    }

    /// Select on the person at `place`, as tvOS hands it to the rows, with focus on that person as Select
    /// finds it: the test's window is made key again first, if the app's own took key from it.
    private func select(_ place: Int, in stage: Stage) async throws {
        let path = IndexPath(item: place, section: stage.section)
        try await wait("focus is on the person as Select is pressed") {
            if !stage.window.isKeyWindow { stage.window.makeKey() }
            return stage.rows.cellForItem(at: path)?.isFocused == true
        }
        stage.rows.delegate?.collectionView?(stage.rows, didSelectItemAt: path)
    }

    /// Whoever the app's Menu interceptor asks after a carry that opens from now on: a stand-in that takes
    /// every Back it is asked for, and counts them. With it there, no made-up press goes on to tvOS. The
    /// interceptor is put in the test's window as the app puts it in its own.
    private func whoIsAskedNext(in window: UIWindow) -> BackStop {
        MenuPressInterceptor.install(in: window)
        let next = BackStop()
        MenuPressInterceptor.register(next)
        addTeardownBlock { @MainActor in MenuPressInterceptor.resign(next) }
        return next
    }

    /// A Back of the remote, begun and then ended, handed to `window` as tvOS hands it one: to `sendEvent`,
    /// where the app's Menu interceptor has it before anything else. No remote sent it: it is made up.
    private func pressBack(in window: UIWindow) {
        let press = RemotePress(.menu)
        let event = RemotePresses()
        event.carried = [press]
        window.sendEvent(event)
        press.now = .ended
        window.sendEvent(event)
    }

    /// The copy of a photo that is on its way between the row and a person's page: a picture beside the
    /// page, in its transition's own view.
    private func carried(beside page: UIViewController) -> UIImageView? {
        page.viewIfLoaded?.superview?.subviews.compactMap { $0 as? UIImageView }.first
    }

    /// The blurs laid beside a page in its transition's own view: the page's own blur-fade lays one.
    private func blurs(beside page: UIViewController) -> [UIView] {
        page.viewIfLoaded?.superview?.subviews.filter { $0 is UIVisualEffectView } ?? []
    }

    /// The pictures in the window that are not in the page that shows the row: a copy nobody took away.
    private func strays(in stage: Stage) -> [UIView] {
        views(in: stage.window).filter { $0 is UIImageView && !$0.isDescendant(of: stage.presenter.view) }
    }

    /// Whether the page is on screen with its way there over: nothing carried, and the page no longer dissolving.
    private func isOpen(_ page: UIViewController) -> Bool {
        guard let view = page.viewIfLoaded, view.window != nil else { return false }
        return view.alpha == 1 && view.layer.animation(forKey: "opacity") == nil && carried(beside: page) == nil
    }

    /// Runs every animation in `window` at `speed` from now on, with no jump in its clock. At a fiftieth, the
    /// way's 0.35 s take 17.5 s: time for a test to look, on however busy a Mac. It then lets the way run on
    /// at its own speed.
    private func pace(_ window: UIWindow, _ speed: Float) {
        let layer = window.layer
        let local = layer.convertTime(CACurrentMediaTime(), from: nil)
        layer.beginTime = CACurrentMediaTime()
        layer.timeOffset = local
        layer.speed = speed
    }

    /// Waits until a scroll view has stood still for a quarter of a second: tvOS slides it as focus moves.
    private func rest(_ scroller: UIScrollView) async throws {
        let end = ContinuousClock.now + .seconds(5)
        var last = scroller.contentOffset, since = ContinuousClock.now
        while ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(20))
            if scroller.contentOffset != last {
                last = scroller.contentOffset
                since = .now
            } else if ContinuousClock.now - since > .milliseconds(250) { return }
        }
        XCTFail("the rows never came to rest")
    }

    private func wait(_ what: String, _ condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(6)
        while !condition(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), "never came about: \(what)")
    }

    /// Looks again and again until `done`, and fails once, with what `wrong` first says, if it says anything
    /// at any look.
    private func watch(until what: String, _ done: () -> Bool, wrong: () -> String?) async throws {
        let end = ContinuousClock.now + .seconds(6)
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

/// A page whose view is a film's rows, and which sends focus where it is told.
private final class FocusHost: UIViewController {
    private let content: UIView
    var wanted: UIView?

    init(_ content: UIView) {
        self.content = content
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("unused") }

    override func loadView() { view = content }
    override var preferredFocusEnvironments: [UIFocusEnvironment] { [wanted ?? content] }
}

/// A person with no films, no shows and no biography: their page asks nobody.
private struct NoFilms: PersonFilmographyProviding {
    func load(person: MediaPerson) async throws -> PersonDetail {
        PersonDetail(id: person.id, name: person.name, biography: nil, portraitURL: person.imageURL, movies: [], shows: [])
    }
}

/// A press of the remote: it begins, and later it ends.
private final class RemotePress: UIPress {
    var now: UIPress.Phase = .began
    private let pressed: UIPress.PressType
    init(_ type: UIPress.PressType) {
        pressed = type
        super.init()
    }
    override var type: UIPress.PressType { pressed }
    override var phase: UIPress.Phase { now }
}

/// The event a press arrives in.
private final class RemotePresses: UIPressesEvent {
    var carried: Set<UIPress> = []
    override var allPresses: Set<UIPress> { carried }
}

/// A window that sends focus where a test says, while it says so.
private final class FocusWindow: UIWindow {
    weak var wanted: UIView?
    override var preferredFocusEnvironments: [UIFocusEnvironment] { wanted.map { [$0] } ?? super.preferredFocusEnvironments }
}

/// Takes every Back it is asked for, and counts them.
private final class BackStop: MenuBackHandling {
    private(set) var asked = 0
    func handleMenuBack() -> Bool {
        asked += 1
        return true
    }
}
