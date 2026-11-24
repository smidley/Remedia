// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaHoldArcTests.swift
//  RemediaTests
//
//  While Select is held on a poster, a short arc traces the corner its menu opens beside,
//  and is whole as the menu opens. A click shows nothing, a hold let go early recedes, a focus move
//  takes the arc at once, and a poster whose hold opens no menu promises none.
//

import XCTest
@testable import Remedia

@MainActor
final class RemediaHoldArcTests: XCTestCase {
    private var reduced: (() -> Bool)?
    private var heard: NotificationCenter?
    private var kept: [AnyObject] = []

    override func setUp() async throws {
        try await super.setUp()
        reduced = RemediaMotion.isReduced
        RemediaMotion.isReduced = { false }
        // The app these tests run in moves focus on its own pages, at times of its own, and a focus move
        // takes an arc away: a poster's arc hears of focus from a centre of the test's own.
        heard = RemediaHoldArc.hearing
        RemediaHoldArc.hearing = NotificationCenter()
    }

    override func tearDown() async throws {
        if let reduced { RemediaMotion.isReduced = reduced }
        if let heard { RemediaHoldArc.hearing = heard }
        kept = []
        try await super.tearDown()
    }

    // MARK: - Stand-ins

    /// A press of the remote, for a view that reads `pressesBegan`.
    private final class Press: UIPress {
        private let pressed: UIPress.PressType
        init(_ type: UIPress.PressType) {
            pressed = type
            super.init()
        }
        override var type: UIPress.PressType { pressed }
    }

    /// Stands between a poster and its list: counts the presses the poster hands on, and hands them no
    /// further. A made-up press has no event, and a real list is not asked what it makes of one.
    private final class PressSink: UIView {
        private(set) var began = 0, ended = 0, cancelled = 0
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) { began += 1 }
        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) { ended += 1 }
        override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) { cancelled += 1 }
    }

    /// Whom a list's own hold tells.
    private final class HoldTarget: NSObject {
        @objc func held() {}
    }

    /// Waits by the clock until `arrived`, five seconds at most.
    private func until(_ arrived: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !arrived(), Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
    }

    /// A signed-in server: a title on it has a menu.
    private func aServer() -> String {
        let server = StubMediaProvider(id: "jellyfin:hold-arc-\(UUID().uuidString)", kind: .jellyfin)
        MediaProviderRegistry.shared.register(server)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: server.id) }
        return server.id
    }

    private func title(_ kind: MediaKind = .movie, on providerID: String = "jellyfin:hold-arc") -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: providerID, itemID: "title-\(kind.rawValue)"), kind: kind, title: "A Title",
                  sortTitle: nil, overview: nil, year: nil, runtime: nil, parentRef: nil, grandparentRef: nil,
                  episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil)
    }

    /// A page in a window of the test's own, on screen. What is drawn there is under way when a test reads
    /// it: a line in no window loses its stroke at the screen's next update, whatever the code did, so
    /// "nothing is drawn" would pass unasked.
    private func aPage() throws -> UIView {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let page = UIViewController()
        window.rootViewController = page
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }
        return page.view
    }

    /// The arc on a cover the size of a poster's, on screen, told of focus through `center`.
    private func anArc(hearing center: NotificationCenter = NotificationCenter()) throws -> RemediaHoldArc.View {
        let cover = UIView(frame: CGRect(origin: CGPoint(x: 200, y: 200), size: MediaRowMetrics.poster.art))
        cover.layer.cornerRadius = 20
        try aPage().addSubview(cover)
        let arc = RemediaHoldArc.View(hearing: center)
        cover.addSubview(arc)
        addTeardownBlock { @MainActor in arc.drop() }
        return arc
    }

    private func shape(of arc: RemediaHoldArc.View) throws -> CAShapeLayer {
        try XCTUnwrap(arc.layer as? CAShapeLayer, "the arc is a line of its own layer")
    }

    private typealias Hosted = (cell: PosterCell, sink: PressSink, shelf: ShelfRowCell)

    /// A poster of `item` in a shelf whose page opens a menu at a hold. The poster's left edge is at `x`
    /// of the shelf, and the shelf is put in `parent` when one is given.
    private func poster(showing item: MediaItem, at x: CGFloat = 70, in parent: UIView? = nil) -> Hosted {
        let shelf = ShelfRowCell(frame: CGRect(x: 0, y: 300, width: 1920, height: 480))
        shelf.onLongPressItem = { _ in }
        let sink = PressSink(frame: CGRect(origin: CGPoint(x: x, y: 0), size: MediaRowMetrics.poster.frame))
        shelf.rowCollectionView.addSubview(sink)
        let cell = PosterCell(frame: sink.bounds)
        sink.addSubview(cell)
        cell.configure(item: item)
        parent?.addSubview(shelf)
        kept.append(shelf)
        addTeardownBlock { @MainActor in cell.prepareForReuse() }
        return (cell, sink, shelf)
    }

    private func shows(_ cell: PosterCell) -> Bool { RemediaHoldArc.arc(on: cell)?.isShowing ?? false }

    /// The control of a test that no arc shows: held on the same poster as it stands, Select traces its
    /// corner. Asked alone, "no arc" is true of a poster nothing was built for. Select is then let go, and
    /// the arc is gone before the press that must show none.
    private func heldTraces(_ hosted: Hosted, file: StaticString = #filePath, line: UInt = #line) async throws {
        hosted.cell.pressesBegan([Press(.select)], with: nil)
        try await until { self.shows(hosted.cell) }
        let arc = try XCTUnwrap(RemediaHoldArc.arc(on: hosted.cell), "the control: Select held on this poster traces its corner",
                                file: file, line: line)
        XCTAssertTrue(arc.isShowing, "the control: Select held on this poster traces its corner", file: file, line: line)
        hosted.cell.pressesEnded([Press(.select)], with: nil)
        try await until { arc.isHidden }
        XCTAssertTrue(arc.isHidden, "the control's arc is gone once Select is let go", file: file, line: line)
    }

    // MARK: - The times

    func test_theArcIsWholeAsTheHoldOpensTheMenu_andAClickIsOverBeforeItBegins() {
        XCTAssertEqual(RemediaHoldArc.trace, RemediaMotion.quick, "it is drawn over the shorter of the app's two lengths")
        XCTAssertEqual(RemediaHoldArc.pause + RemediaHoldArc.trace, TileLongPress.minimumPressDuration, accuracy: 0.0001,
                       "and is whole as the inherited hold opens the menu")
        XCTAssertGreaterThan(RemediaHoldArc.pause, RemediaHoldArc.trace,
                             "most of the hold shows nothing: a click, a slow one too, is over before the line begins")
    }

    // MARK: - Where a hold opens a menu

    func test_aHoldPromisesAMenu_onlyForATitleThePagesMenuHasRowsFor() {
        for kind in [MediaKind.movie, .show, .season, .episode] {
            XCTAssertTrue(RemediaHoldArc.opensMenu(title(kind), onAServer: true), "\(kind)")
        }
        XCTAssertFalse(RemediaHoldArc.opensMenu(title(.collection), onAServer: true),
                       "a collection opens its page on Select, and has no menu")
        XCTAssertFalse(RemediaHoldArc.opensMenu(title(.playlist), onAServer: true),
                       "a playlist's menu depends on its page: none is promised")
        XCTAssertFalse(RemediaHoldArc.opensMenu(title(.movie), onAServer: false),
                       "a title no signed-in server holds (Seerr's) has no menu")
    }

    func test_aPageListens_whereItOpensAMenuAtAHold() {
        let shelf = ShelfRowCell(frame: CGRect(x: 0, y: 0, width: 1920, height: 480)), tile = UIView()
        shelf.rowCollectionView.addSubview(tile)
        XCTAssertFalse(RemediaHoldArc.listens(around: tile), "a shelf whose page takes no hold: the Related row, a person's films")
        shelf.onLongPressItem = { _ in }
        XCTAssertTrue(RemediaHoldArc.listens(around: tile), "a shelf whose page opens a menu")

        let list = UICollectionView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                    collectionViewLayout: UICollectionViewFlowLayout())
        let own = UIView()
        list.addSubview(own)
        XCTAssertFalse(RemediaHoldArc.listens(around: own), "a list that takes no hold")
        let target = HoldTarget()
        list.addGestureRecognizer(TileLongPress.makeRecognizer(target: target, action: #selector(HoldTarget.held)))
        XCTAssertTrue(RemediaHoldArc.listens(around: own), "a list's own tiles, where the list takes the hold")

        XCTAssertFalse(RemediaHoldArc.listens(around: UIView()), "a tile in no list")
    }

    // MARK: - Which corner

    func test_theArcStandsOnTheSideTheMenuOpensOn() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let poster = MediaRowMetrics.poster, pitch = poster.frame.width + poster.gap
        let tiles = (0..<6).map { CGRect(origin: CGPoint(x: poster.leading + CGFloat($0) * pitch, y: 330), size: poster.frame) }
        XCTAssertEqual(tiles.map { RemediaHoldArc.menuOpensOnLeft(of: $0, in: screen) }, [false, false, false, false, true, true],
                       "a menu opens on the right of its poster, and on the left of the last two of six")
        for tile in tiles {
            let menu = TileMenuPlacement.place(panel: CGSize(width: RemediaHoldArc.narrowestMenu, height: 400), beside: tile, in: screen)
            XCTAssertEqual(RemediaHoldArc.menuOpensOnLeft(of: tile, in: screen), menu.frame.maxX <= tile.minX,
                           "the side the menu itself takes, for the poster at \(tile.minX)")
        }
    }

    /// The side is judged by the narrowest menu, which is the popup's own number: this says when it changes.
    func test_theNarrowestMenu_isAsWideAsTheSideIsJudgedBy() throws {
        let menu = TileMenuPopupViewController(sections: [[TileMenuAction(verbatim: "Play", systemImage: "play") {}]],
                                               sourceFrame: CGRect(x: 70, y: 330, width: 280, height: 420))
        menu.loadViewIfNeeded()
        let panel = try XCTUnwrap(menu.view.subviews.compactMap { $0 as? UIVisualEffectView }.first, "the menu's glass panel")
        XCTAssertEqual(panel.bounds.width, RemediaHoldArc.narrowestMenu, "a menu of short rows")
    }

    func test_theArcTakesTheCoversTopCorner_onTheMenusSide() throws {
        let arc = try anArc(), cover = try XCTUnwrap(arc.superview)
        let reach = RemediaHoldArc.reach, inset = RemediaHoldArc.inset
        XCTAssertGreaterThan(reach, 0)

        arc.press(onLeft: false)
        XCTAssertEqual(arc.frame, CGRect(x: cover.bounds.width - reach, y: 0, width: reach, height: reach), "the top right corner")
        var box = arc.convert(try XCTUnwrap(shape(of: arc).path).boundingBoxOfPath, to: cover)
        XCTAssertEqual(box.maxX, cover.bounds.width - inset, accuracy: 0.01, "down the right edge, a little inside it")
        XCTAssertEqual(box.minY, inset, accuracy: 0.01, "along the top edge, a little inside it")
        XCTAssertEqual(box.minX, cover.bounds.width - reach, accuracy: 0.01, "as far along the top")
        XCTAssertEqual(box.maxY, reach, accuracy: 0.01, "as down the side")

        arc.press(onLeft: true)
        XCTAssertEqual(arc.frame, CGRect(x: 0, y: 0, width: reach, height: reach), "the top left corner, where the menu opens on the left")
        box = arc.convert(try XCTUnwrap(shape(of: arc).path).boundingBoxOfPath, to: cover)
        XCTAssertEqual(box.minX, inset, accuracy: 0.01, "down the left edge: the same line, mirrored")
        XCTAssertEqual(box.minY, inset, accuracy: 0.01)
        XCTAssertEqual(box.maxX, reach, accuracy: 0.01)
    }

    func test_theLineIsWhite_withADarkEdgeOfItsOwn_andTakesNoPress() throws {
        let arc = try anArc(), line = try shape(of: arc)
        let colour = try XCTUnwrap(line.strokeColor.map { UIColor(cgColor: $0) }, "the line has a colour")
        var white: CGFloat = 0, alpha: CGFloat = 0
        let read = colour.getWhite(&white, alpha: &alpha)
        XCTAssertTrue(read)
        XCTAssertEqual(white, 1, accuracy: 0.01, "a white line, for a dark cover")
        XCTAssertEqual(alpha, 1, accuracy: 0.01)
        XCTAssertNil(line.fillColor, "a line, not a shape")
        XCTAssertGreaterThan(line.shadowOpacity, 0.5, "with a dark edge of its own, for a bright cover")
        XCTAssertEqual(line.shadowOffset, .zero, "on both sides of the line")
        XCTAssertFalse(arc.isUserInteractionEnabled, "it takes no press and no focus")
        XCTAssertTrue(arc.isHidden, "and nothing of it shows until Select is held")
    }

    // MARK: - The arc

    func test_theArcShowsNothingUntilThePauseIsOver() async throws {
        let arc = try anArc(), pressed = Date()
        arc.press(onLeft: false)
        XCTAssertTrue(arc.isHidden, "nothing shows as Select goes down")
        XCTAssertFalse(arc.isShowing)

        try await until { arc.isShowing }
        XCTAssertTrue(arc.isShowing, "the arc comes once the pause is over")
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(pressed), RemediaHoldArc.pause - 0.01, "and not before")
        XCTAssertFalse(arc.isHidden)
        XCTAssertEqual(try shape(of: arc).strokeEnd, 1, "it ends whole")
    }

    /// What the arc does as its pause ends, read in the same turn: its stroke is under way only until it
    /// ends, a fifth of a second on, which a test that waited for the pause could come too late for.
    func test_onceThePauseIsOver_theArcIsDrawnFromNothingToItsEnd() throws {
        let arc = try anArc(), line = try shape(of: arc)
        arc.press(onLeft: false)
        arc.show()
        XCTAssertTrue(arc.isShowing)
        XCTAssertFalse(arc.isHidden)
        XCTAssertEqual(line.strokeEnd, 1, "it ends whole")
        let draw = try XCTUnwrap(line.animation(forKey: RemediaHoldArc.View.key) as? CABasicAnimation, "it is drawn, not simply there")
        XCTAssertEqual(draw.keyPath, "strokeEnd")
        XCTAssertEqual((draw.fromValue as? NSNumber)?.doubleValue, 0, "from nothing")
        XCTAssertEqual(draw.duration, RemediaHoldArc.trace, accuracy: 0.0001)
    }

    func test_aClick_showsNothingAtAll() async throws {
        let arc = try anArc()
        arc.press(onLeft: false)
        arc.release()   // Select came up before the pause was over
        try await Task.sleep(for: .seconds(RemediaHoldArc.pause + RemediaHoldArc.trace + 0.5))
        XCTAssertFalse(arc.isShowing)
        XCTAssertTrue(arc.isHidden, "a click leaves nothing on the cover")
        XCTAssertNil(arc.layer.animation(forKey: RemediaHoldArc.View.key))
    }

    func test_letGoEarly_theArcRecedes_andIsGone() async throws {
        let arc = try anArc()
        arc.press(onLeft: false)
        try await until { arc.isShowing }
        XCTAssertTrue(arc.isShowing, "premise: the arc is up")

        arc.release()
        XCTAssertFalse(arc.isShowing, "it is let go")
        XCTAssertFalse(arc.isHidden, "and recedes: it is not simply gone")
        let line = try shape(of: arc)
        XCTAssertEqual(line.strokeEnd, 0, "back to nothing")
        let back = try XCTUnwrap(line.animation(forKey: RemediaHoldArc.View.key) as? CABasicAnimation, "it runs back")
        XCTAssertEqual(back.keyPath, "strokeEnd")
        XCTAssertEqual(back.duration, RemediaMotion.quick, accuracy: 0.0001)

        try await until { arc.isHidden }
        XCTAssertTrue(arc.isHidden, "nothing is left on the cover")
        XCTAssertNil(line.animation(forKey: RemediaHoldArc.View.key))
    }

    /// Select held again while the arc of the hold before still recedes: the new hold's arc is not taken
    /// away when the old one's time is up.
    func test_heldAgainWhileItRecedes_theArcStartsOver() async throws {
        let arc = try anArc()
        arc.press(onLeft: false)
        try await until { arc.isShowing }
        arc.release()
        arc.press(onLeft: false)
        XCTAssertTrue(arc.isHidden, "the new hold starts with nothing")
        try await until { arc.isShowing }
        XCTAssertTrue(arc.isShowing, "premise: the arc is up again")
        try await Task.sleep(for: .seconds(RemediaMotion.quick + 0.5))
        XCTAssertTrue(arc.isShowing, "it stays for as long as Select is held")
        XCTAssertFalse(arc.isHidden)
    }

    func test_aFocusMove_takesTheArcAtOnce_andAHoldStillInItsPauseNeverShows() async throws {
        let center = NotificationCenter(), arc = try anArc(hearing: center)
        arc.press(onLeft: false)
        try await until { arc.isShowing }
        XCTAssertTrue(arc.isShowing, "premise: the arc is up")
        center.post(name: UIFocusSystem.didUpdateNotification, object: nil)
        XCTAssertTrue(arc.isHidden, "gone at once: nothing recedes")
        XCTAssertFalse(arc.isShowing)
        XCTAssertNil(arc.layer.animation(forKey: RemediaHoldArc.View.key))

        arc.press(onLeft: false)
        center.post(name: UIFocusSystem.didUpdateNotification, object: nil)   // focus moved while Select was in its pause
        try await Task.sleep(for: .seconds(RemediaHoldArc.pause + 0.5))
        XCTAssertFalse(arc.isShowing, "the poster focus left stays clean")
        XCTAssertTrue(arc.isHidden)
    }

    func test_withReduceMotion_theCornerIsSimplyLitWhileSelectIsHeld_andSimplyGone() async throws {
        RemediaMotion.isReduced = { true }
        let arc = try anArc(), pressed = Date()
        arc.press(onLeft: false)
        XCTAssertTrue(arc.isHidden, "a click still shows nothing")

        try await until { arc.isShowing }
        XCTAssertTrue(arc.isShowing, "the corner is lit once the pause is over")
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(pressed), RemediaHoldArc.pause - 0.01)
        XCTAssertFalse(arc.isHidden)
        let line = try shape(of: arc)
        XCTAssertEqual(line.strokeEnd, 1, "the whole corner, steady")
        XCTAssertNil(line.animation(forKey: RemediaHoldArc.View.key), "nothing is drawn in")

        arc.release()
        XCTAssertTrue(arc.isHidden, "and nothing recedes")
        XCTAssertNil(line.animation(forKey: RemediaHoldArc.View.key))
    }

    // MARK: - The poster

    func test_aHeldSelectOnAPoster_tracesItsCorner_andThePressGoesOnAsItCame() async throws {
        let hosted = poster(showing: title(on: aServer()))
        hosted.cell.pressesBegan([Press(.select)], with: nil)
        XCTAssertEqual(hosted.sink.began, 1, "the list still hears that Select went down")
        XCTAssertFalse(shows(hosted.cell), "nothing shows as Select goes down")

        try await until { self.shows(hosted.cell) }
        XCTAssertTrue(shows(hosted.cell), "the arc traces the poster's corner while Select is held")
        let arc = try XCTUnwrap(RemediaHoldArc.arc(on: hosted.cell))
        XCTAssertTrue(arc.superview === hosted.cell.previewArtworkView, "on the cover, so it grows with the cover in focus")
        XCTAssertEqual(arc.frame.maxX, hosted.cell.previewArtworkView.bounds.width, "at its right edge: out of a window, the menu's usual side")

        hosted.cell.pressesCancelled([Press(.select)], with: nil)   // the hold's recognizer took the press: the menu is on its way
        XCTAssertEqual(hosted.sink.cancelled, 1, "the list still hears that the press was taken")
        XCTAssertFalse(shows(hosted.cell), "the hold is over")
        try await until { arc.isHidden }
        XCTAssertTrue(arc.isHidden, "and nothing is left on the cover")
    }

    func test_aHoldLetGoEarlyOnAPoster_recedes_andTheListStillHearsSelectComeUp() async throws {
        let hosted = poster(showing: title(on: aServer()))
        hosted.cell.pressesBegan([Press(.select)], with: nil)
        try await until { self.shows(hosted.cell) }
        XCTAssertTrue(shows(hosted.cell), "premise: the arc is up")
        let arc = try XCTUnwrap(RemediaHoldArc.arc(on: hosted.cell))

        hosted.cell.pressesEnded([Press(.select)], with: nil)
        XCTAssertEqual(hosted.sink.ended, 1, "the list still hears Select come up, and opens the title")
        XCTAssertFalse(shows(hosted.cell), "the arc is let go")
        XCTAssertFalse(arc.isHidden, "and recedes")
        try await until { arc.isHidden }
        XCTAssertTrue(arc.isHidden)
    }

    /// A focus move while Select is held on a poster takes its arc at once, so the poster focus left is
    /// clean. In the app a poster's arc hears of focus from the app's own centre.
    func test_aFocusMoveWhileSelectIsHeldOnAPoster_takesItsArcAtOnce() async throws {
        XCTAssertTrue(heard === NotificationCenter.default, "in the app, a poster's arc hears the app's own focus moves")
        let hosted = poster(showing: title(on: aServer()))
        hosted.cell.pressesBegan([Press(.select)], with: nil)
        try await until { self.shows(hosted.cell) }
        XCTAssertTrue(shows(hosted.cell), "premise: the arc is up")

        RemediaHoldArc.hearing.post(name: UIFocusSystem.didUpdateNotification, object: nil)
        XCTAssertFalse(shows(hosted.cell), "focus moved: the arc is gone")
        XCTAssertEqual(RemediaHoldArc.arc(on: hosted.cell)?.isHidden, true, "at once: nothing recedes on the poster focus left")
    }

    func test_aPosterWhoseTitleHasNoMenu_showsNoArc() async throws {
        let server = aServer(), film = title(on: server)
        let hosted = poster(showing: film)
        for item in [title(.collection, on: server), title(.movie, on: TMDBMediaMapper.providerID)] {
            hosted.cell.configure(item: film)
            try await heldTraces(hosted)   // the control: the same poster, showing a film the page has a menu for
            hosted.cell.configure(item: item)
            let handedOn = hosted.sink.began
            hosted.cell.pressesBegan([Press(.select)], with: nil)
            XCTAssertEqual(hosted.sink.began, handedOn + 1, "the press is handed on all the same")
            try await Task.sleep(for: .seconds(RemediaHoldArc.pause + 0.5))
            XCTAssertFalse(shows(hosted.cell), "no menu, so no arc: a \(item.kind) on \(item.ref.providerID)")
            hosted.cell.pressesEnded([Press(.select)], with: nil)
        }
    }

    func test_aPosterOnAPageThatOpensNoMenu_showsNoArc() async throws {
        let hosted = poster(showing: title(on: aServer()))
        try await heldTraces(hosted)   // the control: the same poster, while its page opens a menu at a hold
        hosted.shelf.onLongPressItem = nil
        hosted.cell.pressesBegan([Press(.select)], with: nil)
        XCTAssertEqual(hosted.sink.began, 2, "the press is handed on all the same")
        try await Task.sleep(for: .seconds(RemediaHoldArc.pause + 0.5))
        XCTAssertFalse(shows(hosted.cell), "a title's Related row and a person's films open no menu at a hold")
    }

    func test_anotherButtonHeldOnAPoster_showsNoArc() async throws {
        let hosted = poster(showing: title(on: aServer()))
        try await heldTraces(hosted)   // the control: Select, held on the same poster
        hosted.cell.pressesBegan([Press(.playPause)], with: nil)
        XCTAssertEqual(hosted.sink.began, 2, "the press is handed on")
        try await Task.sleep(for: .seconds(RemediaHoldArc.pause + 0.5))
        XCTAssertFalse(shows(hosted.cell), "only Select opens the menu")
    }

    /// A cell handed on (`prepareForReuse`), and a slot of a list whose title has not loaded
    /// (`configurePlaceholder`): the arc of the hold before goes at once, and no menu is promised.
    func test_aCellHandedOn_keepsNoArc_andPromisesNoMenu() async throws {
        let film = title(on: aServer())
        let hosted = poster(showing: film)
        let ways: [() -> Void] = [{ hosted.cell.prepareForReuse() }, { hosted.cell.configurePlaceholder() }]
        for handOn in ways {
            hosted.cell.configure(item: film)
            hosted.cell.pressesBegan([Press(.select)], with: nil)
            try await until { self.shows(hosted.cell) }
            XCTAssertTrue(shows(hosted.cell), "premise: the arc is up")

            handOn()
            XCTAssertFalse(shows(hosted.cell), "the arc goes with its title, at once")
            XCTAssertEqual(RemediaHoldArc.arc(on: hosted.cell)?.isHidden, true)

            hosted.cell.pressesBegan([Press(.select)], with: nil)
            try await Task.sleep(for: .seconds(RemediaHoldArc.pause + 0.5))
            XCTAssertFalse(shows(hosted.cell), "a cell with no title promises no menu")
        }
    }

    /// A row drawn again under a held Select hands the poster the same title: the arc goes on.
    func test_aPosterGivenItsTitleAgainWhileSelectIsHeld_keepsItsArc() async throws {
        let film = title(on: aServer())
        let hosted = poster(showing: film)
        hosted.cell.pressesBegan([Press(.select)], with: nil)
        try await until { self.shows(hosted.cell) }
        XCTAssertTrue(shows(hosted.cell), "premise: the arc is up")
        hosted.cell.configure(item: film)
        XCTAssertTrue(shows(hosted.cell), "the menu still opens, so the arc stays")
    }

    func test_aPosterAtTheRightOfTheScreen_hasItsArcOnTheLeft_whereItsMenuOpens() async throws {
        let page = try aPage(), server = aServer()
        let first = poster(showing: title(on: server), at: 70, in: page)
        let last = poster(showing: title(on: server), at: 1570, in: page)
        page.window?.layoutIfNeeded()
        XCTAssertNotNil(first.cell.window, "premise: the posters are on screen, where a menu has a side")
        for hosted in [first, last] { hosted.cell.pressesBegan([Press(.select)], with: nil) }
        try await until { self.shows(first.cell) && self.shows(last.cell) }

        let onRight = try XCTUnwrap(RemediaHoldArc.arc(on: first.cell)), onLeft = try XCTUnwrap(RemediaHoldArc.arc(on: last.cell))
        XCTAssertEqual(onRight.frame.maxX, first.cell.previewArtworkView.bounds.width,
                       "the first poster's menu opens on its right: the arc is on its top right corner")
        XCTAssertEqual(onRight.transform.a, 1, "as it is drawn")
        XCTAssertEqual(onLeft.frame.minX, 0, "the last poster's menu opens on its left: the arc is on its top left corner")
        XCTAssertEqual(onLeft.transform.a, -1, "mirrored")
    }
}
