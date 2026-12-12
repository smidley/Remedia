// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import AVFoundation
import MetalKit
import TVUIKit
import UIKit
import MediaAccessibility
import XCTest
@testable import Remedia

@MainActor
final class RemediaTimeMachineTests: XCTestCase {
    func testPackagingUsesTheReleaseYearEvenInsideOneDecade() {
        XCTAssertEqual(RemediaCaseFormat(year: 1963), .film)
        XCTAssertEqual(RemediaCaseFormat(year: 1984), .vhs)
        XCTAssertEqual(RemediaCaseFormat(year: 1996), .vhs)
        XCTAssertEqual(RemediaCaseFormat(year: 1997), .dvd)
        XCTAssertEqual(RemediaCaseFormat(year: 2006), .bluRay)
        XCTAssertEqual(RemediaCaseFormat(year: 2026), .bluRay)
    }

    func testMeltHasStaggeredReleaseAndAllColumnsHaveTimeToFall() {
        let breaks = (0..<RemediaTimeJump.stripCount).map(RemediaTimeJump.releaseFraction)
        for width in [0, 13, 84, 1920, 3840] {
            let edges = RemediaTimeJump.boundaries(pixelWidth: width)
            XCTAssertEqual(edges.first, 0)
            XCTAssertEqual(edges.last, width)
            let widths = zip(edges.dropFirst(), edges).map(-)
            XCTAssertTrue(widths.allSatisfy { $0 > 0 })
            if width >= 1920 { XCTAssertGreaterThan(Set(widths).count, 18) }
        }
        XCTAssertGreaterThan(Set(breaks).count, 20)
        XCTAssertGreaterThan((breaks.max() ?? 0) - (breaks.min() ?? 1), 0.40)
        XCTAssertTrue(breaks.allSatisfy { $0 > 0 && $0 < 0.64 })
    }

    func testCabinAndMediaTexturesAreInTheTVBundle() throws {
        for name in ["TimeMachineHull", "TimeMachineSkies", "TimeMachineRotor", "TimeMachineReel", "TimeMachineTape"] {
            let image = try XCTUnwrap(UIImage(named: name), name)
            XCTAssertGreaterThan(image.size.width, 100)
        }
    }

    func testWindowUsesMetalForDialInputAndParksAfterTheWarp() async throws {
        guard MTLCreateSystemDefaultDevice() != nil, !UIAccessibility.isReduceMotionEnabled else {
            throw XCTSkip("A Metal device with motion enabled is needed for this rendering test.")
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil; previous?.makeKey() }
        let viewport = RemediaTimeViewport(frame: CGRect(x: 0, y: 0, width: 640, height: 164))
        host.view.addSubview(viewport)
        viewport.layoutIfNeeded()
        let gpu = try XCTUnwrap(viewport.subviews.flatMap(\.subviews).compactMap { $0 as? MTKView }.first)
        try await wait { gpu.device != nil }
        viewport.travel(to: 1990)
        XCTAssertTrue(gpu.isPaused)
        viewport.travel(to: 1980)
        XCTAssertFalse(gpu.isPaused)
        viewport.travel(to: 2000)
        try await wait { gpu.isPaused }
        XCTAssertEqual(viewport.destination?.decade, 2000)
        viewport.travel(to: 2000)
        XCTAssertTrue(gpu.isPaused)
        viewport.bend(by: 0.9)
        XCTAssertFalse(gpu.isPaused)
        viewport.bend(by: -0.9)
        try await wait { gpu.isPaused && gpu.isHidden }
    }

    func testTitleReadoutScrollsOnlyForAVisibleSelectedMovieAndRetainsTheFullTitle() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let host = UIViewController()
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        let ticker = RemediaTimeTicker(frame: CGRect(x: 20, y: 20, width: 520, height: 62))
        host.view.addSubview(ticker)
        ticker.layoutIfNeeded()
        let track = try XCTUnwrap(ticker.subviews.first?.subviews.first)
        let title = String(repeating: "Ένα μακρύ ταξίδι • ", count: 6)
        ticker.show(title, scrolling: true)
        ticker.setActive(true)
        XCTAssertEqual(ticker.accessibilityLabel, title)
        XCTAssertEqual(track.layer.animation(forKey: "message") != nil, !UIAccessibility.isReduceMotionEnabled)
        ticker.setActive(false)
        XCTAssertNil(track.layer.animation(forKey: "message"))
        ticker.setActive(true)
        ticker.show("Finding titles…")
        XCTAssertNil(track.layer.animation(forKey: "message"))
    }

    func testAlmanacCanShowAReleaseBeforeCreditsArriveAndClearThePreviousFilm() {
        let display = RemediaTimeAlmanacDisplay()
        display.show(date: "November 18", movie: "Orbit (1993)", fact: nil)
        XCTAssertFalse(display.isHidden)
        XCTAssertTrue(display.accessibilityLabel?.contains("Orbit (1993)") == true)
        display.show(date: "November 18", movie: "Orbit (1993)", fact: "A credit from the library.")
        XCTAssertTrue(display.accessibilityLabel?.contains("A credit from the library.") == true)
        display.clear()
        XCTAssertTrue(display.isHidden)
        XCTAssertNil(display.accessibilityLabel)
    }

    func testMovieDecadesHaveDistinctPanoramasAndReturnToTheSameStars() throws {
        let rectangles = stride(from: 1880, through: 2040, by: 10).map { RemediaTimeSky(decade: $0).projection(aspect: 4.25) }
        XCTAssertEqual(Set(rectangles).count, 17)
        let oldest = RemediaTimeSky(decade: 1880)
        XCTAssertNotNil(oldest.still)
        XCTAssertNotEqual(oldest.projection(aspect: 4.25), RemediaTimeSky(decade: 2050).projection(aspect: 4.25))
        XCTAssertEqual(oldest.projection(aspect: 4.25), rectangles.first)
    }

    func testOnlyVisibleLibrariesContributeAndOnlyTheSelectedDecadeIsFetched() async throws {
        let provider = JellyfinProvider(serverID: "test", displayName: "Test", userID: "viewer",
            client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "test") { request in
                let url = try XCTUnwrap(request.url)
                let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
                func value(_ key: String) -> String? { query.first { $0.name == key }?.value }
                XCTAssertEqual(value("parentId"), "visible")
                XCTAssertEqual(value("userId"), "viewer")
                XCTAssertEqual(value("includeItemTypes"), "Movie")
                let response: String
                if url.path.hasSuffix("/Items/Filters") {
                    response = #"{"Years":[1999,1983,1990,0]}"#
                } else {
                    XCTAssertEqual(value("enableImageTypes"), "Primary,Disc")
                    XCTAssertEqual(value("years"), "1990,1991,1992,1993,1994,1995,1996,1997,1998,1999")
                    response = #"{"Items":[{"Id":"v","Name":"Tape","Type":"Movie","ProductionYear":1991,"CommunityRating":8},{"Id":"other","Name":"Series","Type":"Series","ProductionYear":1999},{"Id":"s","Name":"Disc","Type":"Movie","ImageTags":{"Disc":"blue-disc-2"},"ProductionYear":1998,"CommunityRating":5,"UserData":{"PlayCount":7}},{"Id":"u","Name":"Unknown","Type":"Movie"},{"Id":"e","Type":"Episode","ProductionYear":1996},{"Id":"v","Type":"Movie","ProductionYear":1991}],"TotalRecordCount":6}"#
                }
                return (Data(response.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            })
        let libraries: [MediaLibrary] = [
            .init(id: "visible", providerID: provider.id, title: "Video", kind: .mixed),
            .init(id: "music", providerID: provider.id, title: "Music", kind: .music),
            .init(id: "other", providerID: "elsewhere", title: "Other", kind: .movies)
        ]
        let catalog = RemediaTimeCatalog(server: provider, visible: libraries)
        let years = try await catalog.years()
        let picks = try await catalog.titles(in: 1990)
        XCTAssertEqual(years, [1983, 1990, 1999])
        XCTAssertEqual(picks.map(\.id), ["s", "v"])
        let disc = try XCTUnwrap(picks[0].discURL(on: provider))
        XCTAssertTrue(disc.path.hasSuffix("/Items/s/Images/Disc"))
        XCTAssertTrue(disc.query?.contains("tag=blue-disc-2") == true)
        XCTAssertNil(picks[1].discURL(on: provider))
    }

    func test_theCatalog_readsNoTVOSStore() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("/Items", body:
            #"{"Items":[{"Id":"a","Type":"Movie","ProductionYear":1991,"CommunityRating":6},{"Id":"b","Type":"Movie","ProductionYear":1991,"CommunityRating":9},{"Id":"c","Type":"Movie","ProductionYear":1994,"CommunityRating":4}],"TotalRecordCount":3}"#)
        let server = provider(fake)
        let catalog = RemediaTimeCatalog(server: server, visible: [library(server)])
        let picks = RemediaTimeCatalog.yearlyPicks(from: try await catalog.titles(in: 1990))
        XCTAssertEqual(picks.map(\.id), ["b", "c"])
    }

    func testLaterPageCompetesForFirstPlaceAcrossTheWholeDecade() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("/Items", query: ["startIndex": "0"], body:
            #"{"Items":[{"Id":"early","Type":"Movie","ProductionYear":1992,"CommunityRating":5}],"TotalRecordCount":2}"#)
        fake.respond("/Items", query: ["startIndex": "1"], body:
            #"{"Items":[{"Id":"late","Type":"Movie","ProductionYear":1998,"CommunityRating":9}],"TotalRecordCount":2}"#)
        let server = provider(fake)
        let source = RemediaTimeCatalog(server: server, visible: [library(server)])
        let found = try await source.titles(in: 1990)
        XCTAssertEqual(found.map(\.id), ["late", "early"])
        XCTAssertEqual(fake.requests.count, 2)
    }

    func testFailedDecadeRetriesAndTurningBackUsesThisVisitsCache() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("/Items/Filters", body: #"{"Years":[1984,1998]}"#)
        let server = provider(fake)
        let visible = [library(server)]
        let page = RemediaTimeMachineViewController(server: server, visibleLibraries: { visible }, isCurrentUser: { true })
        page.loadViewIfNeeded()
        let dial = try XCTUnwrap(page.view.subviews.compactMap { $0 as? RemediaTimeDial }.first)
        let retry = try XCTUnwrap(page.view.subviews.compactMap { $0 as? UIButton }.first { $0.currentTitle == String(localized: "Try Again") })
        let shelf = try shelf(of: page)
        try await wait { !retry.isHidden }
        XCTAssertEqual(dial.accessibilityValue, "1990s")
        let nineties = LibraryFilter(decade: 1990).decadeYears.map(String.init).joined(separator: ",")
        let eighties = LibraryFilter(decade: 1980).decadeYears.map(String.init).joined(separator: ",")
        fake.respond("/Items", query: ["years": nineties], body:
            #"{"Items":[{"Id":"disc","Name":"Disc","ProductionYear":1998,"Type":"Movie"}],"TotalRecordCount":1}"#)
        fake.respond("/Items", query: ["years": eighties], body: #"{"Items":[],"TotalRecordCount":0}"#)
        retry.sendActions(for: .primaryActionTriggered)
        try await wait { shelf.numberOfItems(inSection: 0) == 1 }
        dial.accessibilityDecrement()
        try await wait {
            page.view.subviews.compactMap { $0 as? RemediaTimeTicker }.contains {
                $0.text == String(localized: "No movies in this decade.")
            }
        }
        XCTAssertEqual(dial.accessibilityValue, "1980s")
        XCTAssertTrue(retry.isHidden)
        let count = fake.requests.count
        dial.accessibilityIncrement()
        try await wait { shelf.numberOfItems(inSection: 0) == 1 }
        XCTAssertEqual(fake.requests.count, count)
    }

    func testSignInChangingWhileLibrariesLoadStopsTheOldUsersRequest() async throws {
        let fake = FakeJellyfinServer()
        let server = provider(fake)
        var current = true
        var finished = false
        let page = RemediaTimeMachineViewController(server: server, visibleLibraries: {
            current = false
            finished = true
            return [self.library(server)]
        }, isCurrentUser: { current })
        page.loadViewIfNeeded()
        try await wait { finished }
        XCTAssertTrue(fake.requests.isEmpty)
    }

    func testYearlyPicksUseScoresAcrossMoviesOnlyAndKeepChronologicalOrder() throws {
        func entry(_ json: String) throws -> RemediaTimeCatalog.Title {
            try XCTUnwrap(.init(JellyfinFixtures.decode(json), decade: 1990))
        }
        let ranked = try [
            entry(#"{"Id":"tape","Type":"Movie","ProductionYear":1993,"CommunityRating":6}"#),
            entry(#"{"Id":"dvd","Type":"Movie","ProductionYear":1999,"CommunityRating":7}"#),
            entry(#"{"Id":"winner","Type":"Movie","ProductionYear":1993,"CommunityRating":8}"#),
            entry(#"{"Id":"tie","Type":"Movie","ProductionYear":1993,"CommunityRating":8}"#)
        ]
        XCTAssertEqual(RemediaTimeCatalog.yearlyPicks(from: ranked).map(\.id), ["winner", "dvd"])
    }

    func testAnniversariesMatchLocalMonthAndDayAcrossYears() throws {
        func title(_ json: String) -> RemediaNetworkTitle {
            let item = JellyfinMediaMapper.item(JellyfinFixtures.decode(json), providerID: "fixture", baseURL: JellyfinFixtures.baseURL)
            return .init(item: item, studios: [], added: nil, rating: nil)
        }
        let films = [
            title(#"{"Id":"today","Type":"Movie","PremiereDate":"1998-11-18T00:00:00Z"}"#),
            title(#"{"Id":"future","Type":"Movie","PremiereDate":"2027-11-18T00:00:00Z"}"#),
            title(#"{"Id":"series","Type":"Series","PremiereDate":"1997-11-18T00:00:00Z"}"#),
            title(#"{"Id":"unknown","Type":"Movie","ProductionYear":1993}"#)
        ]
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-19T05:00:00Z"))
        XCTAssertEqual(RemediaTimeAlmanac.anniversary(in: films, on: date, timeZone: TimeZone(identifier: "America/Los_Angeles")!)?.ref.itemID, "today")
        XCTAssertNil(RemediaTimeAlmanac.anniversary(in: films, on: date, timeZone: .gmt))
        let credits: JFItem = JellyfinFixtures.decode(#"{"People":[{"Id":"d","Name":"Alex","Type":"Director"},{"Id":"d","Name":"Alex","Type":"Actor"}]}"#)
        XCTAssertEqual(RemediaTimeAlmanac.fact(credits), String(localized: "\("Alex") directed and appeared in the film."))
        XCTAssertNil(RemediaTimeAlmanac.fact(JellyfinFixtures.decode("{}")))
    }

    func testRotaryDetentsAccumulateClockwiseAndCounterclockwiseMovement() {
        var detents = RemediaTimeWheel.Detents()
        XCTAssertEqual(detents.advance(by: 0.0625), 0)
        XCTAssertEqual(detents.advance(by: 0.0625), 1)
        XCTAssertEqual(detents.advance(by: -0.25), -2)
    }

    func testYearKeypadRejectsMissingYearAndShowsOnlyTheRequestedYear() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("/Items/Filters", body: #"{"Years":[1993,1998]}"#)
        fake.respond("/Items", body: #"{"Items":[{"Id":"one","Type":"Movie","ProductionYear":1993},{"Id":"two","Type":"Movie","ProductionYear":1998}],"TotalRecordCount":2}"#)
        let server = provider(fake)
        let visible = [library(server)]
        let page = RemediaTimeMachineViewController(server: server, visibleLibraries: { visible }, isCurrentUser: { true })
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.rootViewController = page
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil; previous?.makeKey() }
        let dial = try XCTUnwrap(page.view.subviews.compactMap { $0 as? RemediaTimeDial }.first)
        let shelf = try shelf(of: page)
        try await wait { shelf.numberOfItems(inSection: 0) == 2 && !dial.isHidden }
        XCTAssertTrue(dial.accessibilityActivate())
        try await wait { page.presentedViewController is TVDigitEntryViewController }
        let keypad = try XCTUnwrap(page.presentedViewController as? TVDigitEntryViewController)
        keypad.entryCompletionHandler("1990")
        XCTAssertEqual(keypad.promptText, String(localized: "No titles for that year. Enter another year."))
        keypad.entryCompletionHandler("1998")
        try await wait { dial.accessibilityValue == "1998" && shelf.numberOfItems(inSection: 0) == 1 }
        dial.accessibilityDecrement()
        try await wait { dial.accessibilityValue == "1993" }
    }

    // MARK: - The shelf stays on the hull's main panel

    /// Places on the frame the hull's picture has round its main panel, in parts of the screen's width
    /// and height, measured on the picture: the frame's face and the foot of its wall at each side, the
    /// notch the frame cuts into each lower corner of the panel, and the slope under each notch.
    private static let onTheFrame: [(CGFloat, CGFloat)] = [
        (0.030, 0.50), (0.0677, 0.50), (0.970, 0.50), (0.9333, 0.50),
        (0.088, 0.63), (0.912, 0.63), (0.105, 0.70), (0.895, 0.70)
    ]
    /// Places on the panel: its middle, beside each wall over the notches, and just inside each notch.
    private static let onThePanel: [(CGFloat, CGFloat)] = [
        (0.50, 0.50), (0.0802, 0.45), (0.9198, 0.45), (0.102, 0.64), (0.897, 0.64)
    ]

    func test_theShelf_drawsItsCasesOnTheHullsMainPanel_andNowhereOnTheFrameRoundIt() async throws {
        let (page, shelf, close) = try await machine(films: 2010...2019)
        defer { close() }
        let screen = page.view.bounds.size
        /// Whether the shelf can draw at a place of the screen: inside itself and whatever it is cut by.
        func draws(_ place: (CGFloat, CGFloat)) -> Bool {
            let point = CGPoint(x: place.0 * screen.width, y: place.1 * screen.height)
            var view: UIView? = shelf
            while let here = view, here !== page.view {
                let at = here.convert(point, from: page.view)
                if here.clipsToBounds, !here.bounds.contains(at) { return false }
                if let cut = here.layer.mask {
                    guard let shape = (cut as? CAShapeLayer)?.path, shape.contains(cut.convert(at, from: here.layer)) else { return false }
                }
                view = here.superview
            }
            return true
        }
        for place in Self.onTheFrame { XCTAssertFalse(draws(place), "a case that scrolls there is drawn over the frame, at \(place)") }
        for place in Self.onThePanel { XCTAssertTrue(draws(place), "a case is drawn on the panel at \(place)") }
    }

    func test_asFocusMovesAlongTheShelf_theCaseInFocusRestsOnThePanel_withRoomToOpen() async throws {
        let (page, shelf, close) = try await machine(films: 2010...2019)
        defer { close() }
        let width = page.view.bounds.width
        // Between the notches of its lower corners the shelf is cut from 0.0979 to 0.9026 of the screen's
        // width: on the right at the foot of the frame's wall, on the left a little inside it. A case in
        // focus opens past its own cell: a Blu-ray case's lid reaches 31 points to the left of the cell and
        // its tray 23 to the right, worked out from the cell's pose, which this test does not read.
        let room = (width * 0.0979 + 32)...(width * 0.9026 - 32)
        let count = shelf.numberOfItems(inSection: 0)
        XCTAssertGreaterThan(shelf.contentSize.width, shelf.bounds.width, "more cases than the shelf shows at once, so it scrolls")
        // Along the shelf to its last case and back to its first, a case at a time, as Right and Left go.
        // Focus is moved in code, with tvOS's own scrolling: the remote's own moves are walked.
        for item in Array(0..<count) + Array((0..<count - 1).reversed()) {
            let path = IndexPath(item: item, section: 0)
            try await wait { shelf.cellForItem(at: path) != nil }
            let cell = try XCTUnwrap(shelf.cellForItem(at: path), "case \(item) shows its edge beside the case in focus")
            try await focus(cell, in: page)
            await atRest(shelf)
            let frame = cell.convert(cell.bounds, to: page.view)
            XCTAssertTrue(room.contains(frame.minX) && room.contains(frame.maxX),
                          "case \(item) rests from \(frame.minX) to \(frame.maxX), and the panel has room from \(room.lowerBound) to \(room.upperBound)")
        }
    }

    // MARK: The shelf, once the place focus had on it is gone

    /// The shelf remembers the case focus left it on. The dial is turned with focus on the dial, so the
    /// shelf can come to hold fewer cases than that place. Up from the dial is handed on by the focus
    /// guide over the dial, which names the shelf. Left to the shelf's own memory, focus went to the shelf
    /// itself: nothing on screen was in focus, and Left and Right did nothing. The remote's own move is
    /// walked, not tested: this asks for what the guide names, once, as the focus engine does.
    func test_upFromTheDial_afterATurnToADecadeWithFewerCases_leadsToTheDecadesFirstCase() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("/Items/Filters", body: #"{"Years":[1980,1981,1982,1983,1990,1991,1992,1993,1994]}"#)
        answer(fake, decade: 1990, films: (1990...1994).map { ("film\($0)", $0) })
        answer(fake, decade: 1980, films: (1980...1983).map { ("film\($0)", $0) })
        let (page, shelf, close) = try await machine(on: fake, cases: 5)
        defer { close() }
        let dial = try XCTUnwrap(page.view.subviews.compactMap { $0 as? RemediaTimeDial }.first)
        XCTAssertEqual(dial.accessibilityValue, "1990s", "the Time Machine opens on the 1990s, which hold five cases here")
        // Focus rests on the fifth case and goes down to the dial, which is turned back to the 1980s.
        try await focus(try XCTUnwrap(shelf.cellForItem(at: IndexPath(item: 4, section: 0))), in: page)
        await atRest(shelf)
        try await focus(dial, in: page)
        dial.accessibilityDecrement()
        try await wait { dial.accessibilityValue == "1980s" && shelf.numberOfItems(inSection: 0) == 4 }
        let guide = try XCTUnwrap(page.view.layoutGuides.compactMap { $0 as? UIFocusGuide }
            .first { abs($0.layoutFrame.maxY - dial.frame.minY) < 1 }, "no focus guide lies over the dial")
        XCTAssertTrue(guide.isEnabled, "with focus on the dial and cases on the shelf, the guide over the dial takes Up")
        let named = try XCTUnwrap(guide.preferredFocusEnvironments.first as? UIView, "the guide over the dial names no view")
        let landed = try await handed(named, from: dial, in: page)
        XCTAssertEqual(landed, "case 0", "Up from the dial, with the 1980s' four cases on a shelf that was left on its fifth")
    }

    /// The pill switches the shelf between a decade's every title and its yearly picks with focus on the
    /// pill, and the picks can be fewer than the place focus had among the titles. Down from the pill
    /// picks the shelf, which hands focus on to the case it remembers: asked for focus once, as that move
    /// picks it, the shelf gave it to no case and took it itself.
    func test_downFromThePill_afterItSwitchedToAShorterList_leadsToTheListsFirstCase() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("/Items/Filters", body: #"{"Years":[1990,1991,1992,1993,1994]}"#)
        answer(fake, decade: 1990, films: (1990...1994).flatMap { year in ["a", "b"].map { ("\($0)\(year)", year) } })
        let (page, shelf, close) = try await machine(on: fake, cases: 5)
        defer { close() }
        let pill = try XCTUnwrap(page.view.subviews.compactMap { $0 as? UIButton }.first { $0.currentTitle == String(localized: "All titles") },
                                 "the Time Machine has no pill that lists all titles")
        pill.sendActions(for: .primaryActionTriggered)
        try await wait { shelf.numberOfItems(inSection: 0) == 10 }
        // A shelf that did not come to hold the ten has failed the wait: a scroll to a place it lacks would stop the run.
        guard shelf.numberOfItems(inSection: 0) == 10 else { return }
        // Focus rests on the eighth of the ten titles and goes up to the pill, which lists the five picks.
        shelf.scrollToItem(at: IndexPath(item: 7, section: 0), at: .centeredHorizontally, animated: false)
        shelf.layoutIfNeeded()
        try await focus(try XCTUnwrap(shelf.cellForItem(at: IndexPath(item: 7, section: 0))), in: page)
        await atRest(shelf)
        try await focus(pill, in: page)
        pill.sendActions(for: .primaryActionTriggered)
        try await wait { shelf.numberOfItems(inSection: 0) == 5 && pill.currentTitle == String(localized: "All titles") }
        let landed = try await handed(shelf, from: pill, in: page)
        XCTAssertEqual(landed, "case 0", "Down from the pill, with five picks on a shelf that was left on its eighth title")
    }

    /// A shelf with no case on it has no first case to hand a move to, so the shelf's own rule cannot help
    /// there. It need not: tvOS lets a shelf that remembers a place take focus only while it holds a case
    /// (measured on tvOS 27.2 in the simulator), so no move goes to an empty one. The shelf is empty while
    /// a decade's films are asked for, after a decade that could not be loaded, and on a decade or a year
    /// with no film. This is a guard, never seen failing: it says so if a tvOS lets an empty shelf take
    /// focus, where nothing on screen would then be in focus. The remote's own move is walked, not tested.
    func test_aShelfWithNoCases_takesNoFocus_andOneWithCasesStillDoes() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("/Items/Filters", body: #"{"Years":[1984,1990,1991,1992,1993,1994]}"#)
        answer(fake, decade: 1990, films: (1990...1994).map { ("film\($0)", $0) })
        answer(fake, decade: 1980, films: [])
        let (page, shelf, close) = try await machine(on: fake, cases: 5)
        defer { close() }
        let dial = try XCTUnwrap(page.view.subviews.compactMap { $0 as? RemediaTimeDial }.first)
        try await focus(try XCTUnwrap(shelf.cellForItem(at: IndexPath(item: 4, section: 0))), in: page)
        await atRest(shelf)
        try await focus(dial, in: page)
        XCTAssertTrue(shelf.canBecomeFocused, "a shelf with cases, left for the dial, is where Up from the dial goes")
        dial.accessibilityDecrement()
        try await wait {
            page.view.subviews.compactMap { $0 as? RemediaTimeTicker }.contains { $0.text == String(localized: "No movies in this decade.") }
        }
        XCTAssertEqual(shelf.numberOfItems(inSection: 0), 0, "the 1980s hold no film here")
        XCTAssertFalse(shelf.canBecomeFocused, "a shelf with no case on it can take focus, and then nothing on screen is in focus")
        let landed = try await handed(shelf, from: dial, in: page)
        XCTAssertEqual(landed, "RemediaTimeDial", "focus asked for an empty shelf, with focus on the dial")
    }

    /// One decade's films as the stand-in server answers them: an id and a release year each.
    private func answer(_ fake: FakeJellyfinServer, decade: Int, films: [(id: String, year: Int)]) {
        let items = films.map { #"{"Id":"\#($0.id)","Name":"Film \#($0.id)","Type":"Movie","ProductionYear":\#($0.year)}"# }
        fake.respond("/Items", query: ["years": LibraryFilter(decade: decade).decadeYears.map(String.init).joined(separator: ",")],
                     body: #"{"Items":[\#(items.joined(separator: ","))],"TotalRecordCount":\#(items.count)}"#)
    }

    /// Focus asked for `named` once, with focus on `before`, as one move of the remote hands it on: what
    /// holds focus then, a case by its place on the shelf and anything else by its type. Once only: asked
    /// a second time, a shelf that took focus itself has forgotten the place and gives its first case.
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

    // MARK: The sound of the Time Machine being switched on

    func test_openingTheTimeMachine_playsItsSound_once() async throws {
        let appsOwn = RemediaTimeSound.play
        defer { RemediaTimeSound.play = appsOwn }
        var played = 0
        RemediaTimeSound.play = { played += 1 }
        let (page, _, close) = try await machine(films: 2010...2019)
        defer { close() }
        try await wait { played > 0 }
        XCTAssertEqual(played, 1, "the sound plays as the Time Machine opens")
        // Back from a title's page, the Time Machine appears again: that is no second opening.
        page.beginAppearanceTransition(false, animated: false)
        page.endAppearanceTransition()
        page.beginAppearanceTransition(true, animated: false)
        page.endAppearanceTransition()
        XCTAssertEqual(played, 1, "the sound played again when the Time Machine came back into view")
    }

    func test_theTimeMachinesSound_isInTheApp_andATestRunPlaysNone() throws {
        let file = try XCTUnwrap(RemediaTimeSound.file, "the sound's file is not in the app")
        let sound = try AVAudioPlayer(contentsOf: file)
        XCTAssertGreaterThan(sound.duration, 0.2, "the file holds no sound")
        XCTAssertTrue(sound.prepareToPlay(), "the file cannot be played here")
        XCTAssertFalse(RemediaTimeSound.plays(in: ["XCTestConfigurationFilePath": "/dev/null"]), "a test run makes no sound")
        XCTAssertTrue(RemediaTimeSound.plays(in: [:]), "a plain start has the sound")
    }

    /// The Time Machine on screen, on a made-up library of one film for each of `years`, with its shelf
    /// filled. Yearly picks lists a case a year, so ten years are more cases than the shelf shows at once.
    private func machine(films years: ClosedRange<Int>) async throws -> (page: RemediaTimeMachineViewController, shelf: UICollectionView, close: () -> Void) {
        let fake = FakeJellyfinServer()
        fake.respond("/Items/Filters", body: #"{"Years":[\#(years.map(String.init).joined(separator: ","))]}"#)
        let films = years.map { #"{"Id":"film\#($0)","Name":"Film \#($0)","Type":"Movie","ProductionYear":\#($0)}"# }
        fake.respond("/Items", body: #"{"Items":[\#(films.joined(separator: ","))],"TotalRecordCount":\#(films.count)}"#)
        return try await machine(on: fake, cases: years.count)
    }

    /// The Time Machine on screen over what `fake` answers, once its shelf holds `cases` cases.
    private func machine(on fake: FakeJellyfinServer, cases: Int) async throws -> (page: RemediaTimeMachineViewController, shelf: UICollectionView, close: () -> Void) {
        let server = provider(fake)
        let visible = [library(server)]
        let page = RemediaTimeMachineViewController(server: server, visibleLibraries: { visible }, isCurrentUser: { true })
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.rootViewController = page
        window.makeKeyAndVisible()
        let close = { window.isHidden = true; window.rootViewController = nil; previous?.makeKey() }
        let shelf: UICollectionView
        do { shelf = try self.shelf(of: page) } catch { close(); throw error }
        try await wait { shelf.numberOfItems(inSection: 0) == cases }
        page.view.layoutIfNeeded()
        return (page, shelf, close)
    }

    /// The shelf of cases, which is inside the hull's panel.
    private func shelf(of page: RemediaTimeMachineViewController) throws -> UICollectionView {
        func views(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views(in:)) }
        return try XCTUnwrap(views(in: page.view).compactMap { $0 as? UICollectionView }.first, "the Time Machine has no shelf")
    }

    /// Focus on a case, on the dial or on the pill, as a move of the remote leaves it there: tvOS scrolls
    /// the shelf to a case. The app's own window can take key back from a test's window a moment after that took it,
    /// and focus with it.
    private func focus(_ view: UIView, in page: RemediaTimeMachineViewController) async throws {
        try await wait {
            if !view.isFocused {
                if let window = page.view.window, !window.isKeyWindow { window.makeKey() }
                page.focus(view)
            }
            return view.isFocused
        }
    }

    /// Once tvOS has stopped gliding the shelf to the case in focus: the shelf has not moved for two
    /// looks in a row, so one look that falls between two frames on a busy Mac is not taken for rest.
    private func atRest(_ shelf: UICollectionView) async {
        var last = CGFloat.nan, still = 0, tries = 0
        while still < 2, tries < 60 {
            still = last == shelf.contentOffset.x && !shelf.isDecelerating ? still + 1 : 0
            last = shelf.contentOffset.x
            tries += 1
            try? await Task.sleep(for: .milliseconds(120))
        }
    }

    /// Foundation posts the day's change, and MediaAccessibility its Dim Flashing Lights, from threads of
    /// their own. In Swift 6 mode the page stops the app if it hears either there.
    func testADayChangeAndDimFlashingLights_postedOffTheMainThread_areHeardOnIt() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("/Items/Filters", body: #"{"Years":[1998]}"#)
        let server = provider(fake)
        let visible = [library(server)]
        let page = RemediaTimeMachineViewController(server: server, visibleLibraries: { visible }, isCurrentUser: { true })
        page.loadViewIfNeeded()
        for name in [Notification.Name.NSCalendarDayChanged, Notification.Name(kMADimFlashingLightsChangedNotification as String)] {
            await withCheckedContinuation { (posted: CheckedContinuation<Void, Never>) in
                DispatchQueue.global().async {
                    NotificationCenter.default.post(name: name, object: nil)
                    posted.resume()
                }
            }
        }
        // What the page does with them is on the main queue: let it run.
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNotNil(page.view.window ?? page.view)
    }

    private func provider(_ fake: FakeJellyfinServer) -> JellyfinProvider {
        JellyfinProvider(serverID: "fixture", displayName: "Fixture", userID: "viewer",
                         client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture", transport: fake.transport))
    }

    private func library(_ server: JellyfinProvider) -> MediaLibrary {
        .init(id: "visible", providerID: server.id, title: "Video", kind: .mixed)
    }

    // The dial answers every click at once; the sky follows only once the dial has rested, and only for the last decade.
    func test_theSky_followsTheDialOnlyOnceItHasRested_andOnlyForTheLastDecade() async throws {
        guard !UIAccessibility.isReduceMotionEnabled else { throw XCTSkip("With Reduce Motion the sky follows at once.") }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        let rest = RemediaMotion.timeMachineSkySettle
        RemediaMotion.timeMachineSkySettle = 0.3
        defer { RemediaMotion.timeMachineSkySettle = rest; window.isHidden = true; window.rootViewController = nil; previous?.makeKey() }
        let viewport = RemediaTimeViewport(frame: CGRect(x: 0, y: 0, width: 640, height: 164))
        host.view.addSubview(viewport)
        var arrivals: [Int] = []
        viewport.onArrival = { arrivals.append($0) }
        viewport.settle(on: 1990)
        XCTAssertEqual(viewport.destination?.decade, 1990, "the first sky is there at once")
        for decade in [1980, 2000, 2010, 2000] { viewport.settle(on: decade) }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(viewport.destination?.decade, 1990, "no sky changes while the clicks keep coming")
        try await wait { viewport.destination?.decade == 2000 }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(arrivals, [2000], "only the decade the dial rested on is travelled to")
        // A dial that comes back to the decade on show lets the change that waited go.
        viewport.settle(on: 1970)
        viewport.settle(on: 2000)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(viewport.destination?.decade, 2000)
        XCTAssertEqual(arrivals, [2000])
        // A screen that stops (a film's page opens over it) takes the sky change that waited at once, with no flight.
        viewport.settle(on: 1960)
        viewport.settleAtOnce()
        XCTAssertEqual(viewport.destination?.decade, 1960)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(arrivals, [2000], "no flight and no light behind the page")
    }

    // The new sky is in the window first; its light reaches the metal round it a beat later.
    func test_theRim_catchesTheNewSkysLight_aBeatAfterTheSky() throws {
        guard !UIAccessibility.isReduceMotionEnabled, !MADimFlashingLightsEnabled() else { throw XCTSkip("No light moves here.") }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil; previous?.makeKey() }
        let cabin = RemediaTimeCabin(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        host.view.addSubview(cabin)
        let spill = cabin.jumpSpill
        XCTAssertNil(spill.animation(forKey: "flight"), "nothing lights the metal before a sky changes")
        let before = spill.convertTime(CACurrentMediaTime(), from: nil)
        cabin.reflectFlight(of: 2000)
        let light = try XCTUnwrap(spill.animation(forKey: "flight") as? CAKeyframeAnimation)
        XCTAssertEqual(light.beginTime - before, RemediaMotion.timeMachineRimLag, accuracy: 0.05)
        let colour = try XCTUnwrap(spill.colors?.first)
        XCTAssertEqual(UIColor(cgColor: colour as! CGColor).cgColor.components?.prefix(3).map { $0 },
                       RemediaTimeCabin.phosphor(of: 2000).cgColor.components?.prefix(3).map { $0 }, "in the new decade's colour")
    }

    private func wait(_ condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition())
    }

    // Only the segments a year change switches off glow, and fade to the unlit glass.
    func test_aYearChange_darkensOnlyTheSegmentsThatSwitchOff() {
        let lowerLeft = 1 << 4, middle = 1 << 6
        XCTAssertEqual(RemediaTimeDisplay.darkened(from: 1988, to: 1989), [0, 0, 0, lowerLeft])
        XCTAssertEqual(RemediaTimeDisplay.darkened(from: 1989, to: 1990), [0, 0, lowerLeft, middle])
        XCTAssertEqual(RemediaTimeDisplay.darkened(from: 1990, to: 1989), [0, 0, 0, lowerLeft], "back across the decade too")
        XCTAssertEqual(RemediaTimeDisplay.darkened(from: 1993, to: 1993), [0, 0, 0, 0])
        XCTAssertEqual(RemediaTimeDisplay.darkened(from: nil, to: 1988), [0, 0, 0, 0], "the first year shown has no afterglow")
        for (old, new) in [(1979, 1980), (2000, 1999), (1960, 2026)] {
            let gone = RemediaTimeDisplay.darkened(from: old, to: new)
            for (dark, lit) in zip(gone, RemediaTimeDisplay.masks(of: new)) {
                XCTAssertEqual(dark & lit, 0, "\(old) to \(new): a segment lit in the new year never glows")
            }
        }
    }

    func test_aFastSpin_glowsOnlyTheLatestStep_andQuietShowsAtOnce() {
        let quiet = RemediaTimeDisplay.quiet
        defer { RemediaTimeDisplay.quiet = quiet }
        RemediaTimeDisplay.quiet = { false }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 800, height: 400))
        let display = RemediaTimeDisplay(frame: CGRect(x: 0, y: 0, width: 402, height: 153))
        window.addSubview(display)
        window.isHidden = false
        defer { window.isHidden = true }
        display.number = 1988
        XCTAssertEqual(display.glowing, [0, 0, 0, 0])
        display.number = 1989
        XCTAssertEqual(display.glowing, [0, 0, 0, 1 << 4])
        XCTAssertNotNil(display.glow.animation(forKey: RemediaTimeDisplay.fadeKey))
        display.number = 1990
        XCTAssertEqual(display.glowing, [0, 0, 1 << 4, 1 << 6], "no ghost of the step before")
        display.number = 2000
        XCTAssertEqual(display.glowing, RemediaTimeDisplay.darkened(from: 1990, to: 2000))
        RemediaTimeDisplay.quiet = { true }
        display.number = 2001
        XCTAssertEqual(display.glowing, [0, 0, 0, 0])
        XCTAssertNil(display.glow.animation(forKey: RemediaTimeDisplay.fadeKey))
    }
}
