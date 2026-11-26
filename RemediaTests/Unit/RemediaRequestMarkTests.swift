// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaRequestMarkTests.swift
//  RemediaTests
//
//  The mark on the Request button: a plus that becomes a clock, where it stands, once
//  Seerr has taken a request made on the page. What the two are drawn of; what the button shows
//  before a request, on one Seerr takes, on one that fails, with Reduce Motion, for a title
//  somebody asked for already and for a series with no season; and what it tells VoiceOver. On
//  the page's own row (`MediaDetailChromeView`), with a stand-in Seerr that answers from a script.
//

import UIKit
import XCTest
@testable import Remedia

/// A Seerr that answers from a script, and the Jellyfin that approves its sign-in. A route is a
/// method and a path. Its answers come in order, and the last one repeats. Whatever else is asked
/// finds nobody there.
private final class ScriptedSeerr: @unchecked Sendable {
    struct Answer: Sendable {
        var status = 200
        var body = "{}"
        var cookie: String?
    }

    private let lock = NSLock()
    private var routes: [String: [Answer]] = [:]
    private var counts: [String: Int] = [:]
    private var held: Set<String> = []
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func on(_ route: String, _ answers: Answer...) {
        lock.withLock { routes[route] = answers }
    }

    /// How many times `route` was asked.
    func asked(_ route: String) -> Int {
        lock.withLock { counts[route] ?? 0 }
    }

    /// From now on an answer to `route` waits for `letGo()`.
    func hold(_ route: String) {
        lock.withLock { _ = held.insert(route) }
    }

    /// Every answer that waits is given, and none waits from now on.
    func letGo() {
        let given = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            held = []
            defer { waiting = [] }
            return waiting
        }
        given.forEach { $0.resume() }
    }

    private func passed(_ route: String) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let waits = lock.withLock { () -> Bool in
                guard held.contains(route) else { return false }
                waiting.append(continuation)
                return true
            }
            if !waits { continuation.resume() }
        }
    }

    var transport: JellyfinClient.Transport {
        { [self] request in
            let route = "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"
            let answer = lock.withLock { () -> Answer? in
                counts[route, default: 0] += 1
                guard var answers = routes[route], let next = answers.first else { return nil }
                if answers.count > 1 {
                    answers.removeFirst()
                    routes[route] = answers
                }
                return next
            }
            guard let answer, let url = request.url else { throw URLError(.cannotConnectToHost) }
            await passed(route)
            let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: nil,
                                           headerFields: answer.cookie.map { ["Set-Cookie": $0] })!
            return (Data(answer.body.utf8), response)
        }
    }
}

@MainActor
final class RemediaRequestMarkTests: XCTestCase {
    private typealias Mark = RemediaRequestMark

    private static let jellyfin = "jellyfin:request-mark-test"
    private static let request = "POST /api/v1/request"
    private static let film = "GET /api/v1/movie/603"
    private static let series = "GET /api/v1/tv/1399"

    private var savedJellyfin: Data?
    private var savedSeerr: (record: Data?, cookies: String?) = (nil, nil)

    // Sign-ins already on the simulator are set aside, as `RemediaScopeTests` sets them aside.
    override func setUp() async throws {
        try await super.setUp()
        savedJellyfin = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        savedSeerr = (UserDefaults.standard.data(forKey: RemediaSeerr.accountKey), KeychainHelper.get(RemediaSeerr.cookiesKey))
        RemediaSeerr.forget()
        RemediaProfiles.forgetAll()
        RemediaSeerrLimits.shared.set(nil)
    }

    override func tearDown() async throws {
        if let savedJellyfin {
            UserDefaults.standard.set(savedJellyfin, forKey: JellyfinSession.accountKey)
        } else {
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        }
        RemediaSeerr.transport = nil
        RemediaSeerr.forget()
        RemediaProfiles.forgetAll()
        RemediaSeerrLimits.shared.set(nil)
        if let record = savedSeerr.record { UserDefaults.standard.set(record, forKey: RemediaSeerr.accountKey) }
        if let cookies = savedSeerr.cookies { KeychainHelper.set(cookies, forKey: RemediaSeerr.cookiesKey) }
        await CredentialRegistry.shared.clearToken(for: .server(providerID: Self.jellyfin))
        try await super.tearDown()
    }

    // MARK: - Stand-ins

    /// A film the library lacks, as a row of Seerr's hands it to its page.
    private func missingFilm() -> MediaItem {
        RemediaSeerrRows.item(RemediaSeerrTitle(tmdb: 603, isFilm: true, title: "Paper Boats", released: "2021-06-18",
                                                overview: "Two brothers build a boat.", posterPath: nil, backdropPath: nil,
                                                popularity: 50, rating: 7.9, status: nil, tvdb: nil, imdb: nil, votes: nil),
                              picture: { _, _ in nil })
    }

    /// A series the library lacks.
    private func missingSeries() -> MediaItem {
        RemediaSeerrRows.item(RemediaSeerrTitle(tmdb: 1399, isFilm: false, title: "The Greenhouse", released: "2019-05-06",
                                                overview: "A family runs a nursery.", posterPath: nil, backdropPath: nil,
                                                popularity: 50, rating: 8.5, status: nil, tvdb: nil, imdb: nil, votes: nil),
                              picture: { _, _ in nil })
    }

    /// The film as Seerr describes it. `status` 2: somebody has asked for it.
    private func filmPage(status: Int? = nil) -> String {
        #"{"id":603,"title":"Paper Boats","overview":"Two brothers build a boat.","releaseDate":"2021-06-18","runtime":102"#
            + (status.map { #","mediaInfo":{"status":\#($0),"tmdbId":603}"# } ?? "") + "}"
    }

    /// Signed in to Jellyfin and connected to a Seerr that describes the film and takes a request
    /// for it, with the app's pages asking it about a title no server has. `TMDBMetadataSource` is
    /// put back afterwards.
    private func seerr() async throws -> ScriptedSeerr {
        let account = JellyfinSession.Account(serverURL: URL(string: "http://jf.local:8096")!, serverID: "request-mark-test",
                                              serverName: "Den", userID: "u1", userName: "sam")
        XCTAssertEqual(account.providerID, Self.jellyfin, "premise: the sign-in the test takes away again")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        try await CredentialRegistry.shared.setToken("jf-token", for: .server(providerID: account.providerID))

        let seerr = ScriptedSeerr()
        seerr.on("GET /api/v1/settings/public", .init(body: #"{"initialized":true,"mediaServerType":2,"cacheImages":true}"#))
        seerr.on("POST /api/v1/auth/jellyfin/quickconnect/initiate", .init(body: #"{"code":"123456","secret":"s3cr3t"}"#))
        seerr.on("POST /QuickConnect/Authorize", .init(body: "true"))
        seerr.on("POST /api/v1/auth/jellyfin/quickconnect/authenticate",
                 .init(body: #"{"id":2,"displayName":"sam","jellyfinUsername":"sam"}"#, cookie: "connect.sid=live; Path=/; HttpOnly"))
        seerr.on(Self.film, .init(body: filmPage()))
        seerr.on(Self.request, .init(status: 201, body: #"{"id":5,"status":1}"#))
        RemediaSeerr.transport = seerr.transport
        _ = try await RemediaSeerr.connect(typed: "http://seerr.local:5055")
        RemediaSeerrSource.install()
        addTeardownBlock { @MainActor in
            MetadataSourceRegistry.shared.register(TMDBMetadataSource(), id: TMDBMediaMapper.providerID)
        }
        return seerr
    }

    /// Reduce Motion as a test says, where tvOS's own setting would decide.
    private func motion(reduced: Bool) {
        let was = RemediaMotion.isReduced
        RemediaMotion.isReduced = { reduced }
        addTeardownBlock { @MainActor in RemediaMotion.isReduced = was }
    }

    @MainActor
    private final class Cards {
        var all: [RemediaRequest.Card] = []
    }

    /// The cards the Request button shows, kept instead of drawn, so a test reads them and answers.
    private func cards() -> Cards {
        let cards = Cards()
        let drawn = RemediaRequest.show
        RemediaRequest.show = { card, _ in cards.all.append(card) }
        addTeardownBlock { @MainActor in RemediaRequest.show = drawn }
        return cards
    }

    /// The page of a title the library lacks, with its Request button, the button's icon and the
    /// mark the button draws there.
    private struct Page {
        let host: UIViewController
        let chrome: MediaDetailChromeView
        let pill: FocusableActionButton
        let icon: UIImageView
        let mark: RemediaRequestMark
    }

    /// The page of `item` on screen, in a window of its own, its row of buttons taking presses as
    /// on an opened card.
    private func page(of item: MediaItem) throws -> Page {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene), host = UIViewController()
        window.rootViewController = host
        let chrome = MediaDetailChromeView()
        chrome.translatesAutoresizingMaskIntoConstraints = false
        host.view.addSubview(chrome)
        NSLayoutConstraint.activate([chrome.leadingAnchor.constraint(equalTo: host.view.leadingAnchor, constant: 80),
                                     chrome.topAnchor.constraint(equalTo: host.view.topAnchor, constant: 300),
                                     chrome.widthAnchor.constraint(equalToConstant: 1200)])
        chrome.mode = .expandedDetail
        chrome.item = item
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }
        host.view.layoutIfNeeded()
        let pill = try XCTUnwrap(chrome.playFocusable as? FocusableActionButton, "the page's first button is its Request button")
        let mark = try XCTUnwrap(everything(in: pill).lazy.compactMap { $0 as? RemediaRequestMark }.first,
                                 "the Request button has a mark of its own")
        let icon = try XCTUnwrap(mark.superview as? UIImageView, "the mark stands in the button's icon")
        return Page(host: host, chrome: chrome, pill: pill, icon: icon, mark: mark)
    }

    /// Every view under `view`, itself first.
    private func everything(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap { everything(in: $0) } }

    /// The words a view shows.
    private func words(in view: UIView) -> [String] {
        everything(in: view).compactMap { ($0 as? UILabel)?.text }.filter { !$0.isEmpty }
    }

    private func shapes(of mark: RemediaRequestMark) -> [CAShapeLayer] { [mark.upright, mark.level, mark.face] }

    /// The change a layer is making from the plus to the clock, while it is making one.
    private func morph(of shape: CAShapeLayer) -> CABasicAnimation? {
        shape.animation(forKey: Mark.morphKey) as? CABasicAnimation
    }

    /// Fails unless `shape` draws `stroke`: a line's box is the line.
    private func assertDraws(_ shape: CAShapeLayer, _ stroke: RemediaRequestMark.Stroke, _ what: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        guard let box = shape.path?.boundingBoxOfPath else { return XCTFail("\(what): nothing is drawn", file: file, line: line) }
        XCTAssertEqual(box.minX, min(stroke.from.x, stroke.to.x), accuracy: 0.01, what, file: file, line: line)
        XCTAssertEqual(box.maxX, max(stroke.from.x, stroke.to.x), accuracy: 0.01, what, file: file, line: line)
        XCTAssertEqual(box.minY, min(stroke.from.y, stroke.to.y), accuracy: 0.01, what, file: file, line: line)
        XCTAssertEqual(box.maxY, max(stroke.from.y, stroke.to.y), accuracy: 0.01, what, file: file, line: line)
    }

    /// Fails unless the mark has come to rest as the clock: both hands and the whole face.
    private func assertRestsAsTheClock(_ mark: RemediaRequestMark, file: StaticString = #filePath, line: UInt = #line) {
        let clock = Mark.drawing(of: .clock, in: mark.bounds)
        XCTAssertEqual(mark.shows, .clock, file: file, line: line)
        assertDraws(mark.upright, clock.upright, "the hand to twelve", file: file, line: line)
        assertDraws(mark.level, clock.level, "the hand to three", file: file, line: line)
        XCTAssertEqual(mark.face.strokeEnd, 1, "the whole face", file: file, line: line)
    }

    /// Where the Request button and its mark stand, as the row of buttons measures them: the
    /// button's left edge, its middle line and its height, and the mark's middle.
    private func places(_ page: Page) -> (left: CGFloat, level: CGFloat, height: CGFloat, mark: CGPoint) {
        page.host.view.layoutIfNeeded()
        let row = page.chrome.remediaRow
        let pill = row.convert(page.pill.bounds, from: page.pill)
        let middle = row.convert(CGPoint(x: page.mark.bounds.midX, y: page.mark.bounds.midY), from: page.mark)
        return (pill.minX, pill.midY, pill.height, middle)
    }

    /// Waits, six seconds at most, until `arrived`, and says `what` when it never does.
    private func until(_ what: String, _ arrived: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(6))
        while !arrived(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(arrived(), what, file: file, line: line)
    }

    // MARK: - What the two are drawn of

    /// The strokes of the plus become a clock's hands as a small clock face is drawn round them,
    /// and the icon stays centred. The plus is two equal strokes that cross at the middle of
    /// the mark's box. As a clock each stroke has drawn back along itself to a hand that starts at
    /// that middle, the upright one to twelve and the level one, shorter, to three, inside a face
    /// round the same middle. Fails when a hand leaves its stroke's line, when the face is not round
    /// the plus's middle, when the face cuts a hand, or when anything reaches outside the box.
    func test_theClock_isThePlusDrawnBackToTwoHands_insideAFaceRoundTheSameMiddle() {
        let box = CGRect(x: 0, y: 0, width: 24, height: 24), middle = CGPoint(x: 12, y: 12)
        let plus = Mark.drawing(of: .plus, in: box), clock = Mark.drawing(of: .clock, in: box)

        XCTAssertEqual(plus.middle, middle)
        XCTAssertEqual([plus.upright.from.x, plus.upright.to.x], [12, 12], "the upright stroke stands on the middle")
        XCTAssertEqual([plus.level.from.y, plus.level.to.y], [12, 12], "and the level stroke lies on it")
        let arm = middle.y - plus.upright.from.y
        XCTAssertGreaterThan(arm, 6, "premise: a plus large enough to read in its box")
        XCTAssertEqual(plus.upright.to.y - middle.y, arm, accuracy: 0.001, "as far down as up")
        XCTAssertEqual(middle.x - plus.level.from.x, arm, accuracy: 0.001, "as far to the left")
        XCTAssertEqual(plus.level.to.x - middle.x, arm, accuracy: 0.001, "and as far to the right")

        XCTAssertEqual(clock.middle, middle, "the face is drawn round the plus's own middle: the icon stays centred")
        XCTAssertEqual(clock.upright.to, middle, "the upright stroke's lower end has come to the middle")
        XCTAssertEqual(clock.upright.from.x, 12, "and what is left of it still stands where the stroke stood")
        let long = middle.y - clock.upright.from.y
        XCTAssertGreaterThan(long, 0, "it points at twelve")
        XCTAssertLessThan(long, arm, "and is shorter than the stroke was")
        XCTAssertEqual(clock.level.from, middle, "the level stroke's left end has come to the middle")
        XCTAssertEqual(clock.level.to.y, 12, "and what is left of it still lies where the stroke lay")
        let short = clock.level.to.x - middle.x
        XCTAssertGreaterThan(short, 0, "it points at three")
        XCTAssertLessThan(short, long, "and is the shorter hand")

        XCTAssertGreaterThan(plus.line, 0)
        XCTAssertEqual(clock.line, plus.line, "one line for the plus, the hands and the face")
        XCTAssertEqual(clock.radius, plus.radius)
        XCTAssertGreaterThan(clock.radius - clock.line / 2, long + clock.line / 2, "the face holds the longer hand, clear of its tip")
        XCTAssertLessThanOrEqual(clock.radius + clock.line / 2, 12, "the face is inside the box")
        XCTAssertLessThanOrEqual(arm + plus.line / 2, 12, "and so is the plus")

        let far = Mark.drawing(of: .clock, in: CGRect(x: 100, y: 40, width: 48, height: 60))
        XCTAssertEqual(far.middle, CGPoint(x: 124, y: 70), "in another box the mark is round that box's middle")
        XCTAssertEqual(far.radius, clock.radius * 2, accuracy: 0.001, "and as large as the box's shorter side")
        XCTAssertEqual(far.level.to.x - far.middle.x, short * 2, accuracy: 0.001)
    }

    // MARK: - On the button

    /// Both states are drawn with shape layers of the app's own, so one can become the other. The Request
    /// button of a title the library lacks draws its plus itself: the mark stands in the button's
    /// icon, as large as it, the icon shows no symbol under it, and the mark is the colour the
    /// button gives its icon: white at rest, black in focus, where the button itself is white.
    /// Fails when a symbol is left under the mark, when the mark is not the icon's size, when it
    /// does not follow the icon's colour (a white clock on a white button), or when an icon asked
    /// for its mark a second time is given a second one over the first.
    func test_theRequestButton_drawsItsOwnPlus_asLargeAsItsIcon_inTheIconsColour() async throws {
        _ = try await seerr()
        let page = try page(of: missingFilm())
        let mark = page.mark, icon = page.icon

        XCTAssertEqual(words(in: page.pill), ["Request"])
        XCTAssertEqual(mark.shows, .plus)
        XCTAssertFalse(mark.isHidden)
        XCTAssertNil(icon.image, "the plus is the mark's own drawing: a symbol under it would show twice")
        XCTAssertEqual(icon.bounds.size, CGSize(width: 24, height: 24), "premise: the icon has its box")
        XCTAssertEqual(mark.frame, icon.bounds, "the mark is as large as the icon it stands in")
        XCTAssertFalse(mark.isUserInteractionEnabled, "and takes no press")
        XCTAssertEqual(page.pill.accessibilityLabel, "Request", "VoiceOver hears what the button offers")

        let plus = Mark.drawing(of: .plus, in: mark.bounds)
        assertDraws(mark.upright, plus.upright, "the upright stroke")
        assertDraws(mark.level, plus.level, "the level stroke")
        XCTAssertEqual(mark.face.strokeEnd, 0, "and no face yet")
        for shape in shapes(of: mark) {
            XCTAssertTrue(shape.superlayer === mark.layer, "each is drawn in the mark")
            XCTAssertEqual(shape.frame, mark.bounds)
            XCTAssertEqual(shape.lineWidth, plus.line)
            XCTAssertNil(shape.fillColor)
            XCTAssertEqual(shape.strokeColor.map { UIColor(cgColor: $0) }, .white, "at rest the button's content is white")
        }

        // In focus the button turns white and its content black (`FocusableActionButton.invertOnFocus`).
        icon.tintColor = .black
        for shape in shapes(of: mark) {
            XCTAssertEqual(shape.strokeColor.map { UIColor(cgColor: $0) }, .black, "in focus the mark is black, as the icon is")
        }
        icon.tintColor = .white
        for shape in shapes(of: mark) {
            XCTAssertEqual(shape.strokeColor.map { UIColor(cgColor: $0) }, .white, "and white again out of focus")
        }

        // An icon has one mark: asked for again, it is the one that stands there.
        XCTAssertTrue(Mark.stand(in: icon) === mark, "the icon's own mark is handed back")
        XCTAssertEqual(icon.subviews.filter { $0 is RemediaRequestMark }.count, 1, "and no second one stands over it")
    }

    /// The change begins only once Seerr has confirmed the request, and the icon stays centred
    /// and the button in place throughout. While the request is with Seerr nothing changes. Once
    /// Seerr has taken it the button reads Requested, to VoiceOver too, and the plus becomes the
    /// clock: both strokes and the face change over `RemediaMotion.settle`, easing out, from the
    /// plus, and come to rest as the clock. The button's left edge, its line and its height are
    /// where they were, and so is the mark's middle. Fails when the change begins before Seerr's
    /// answer, when the clock is put there with no change, when a length or the curve is not the
    /// app's own, or when the button or its mark moves.
    func test_aRequestSeerrTakes_turnsThePlusIntoTheClock_whereItStands_onlyOnceSeerrHasAnswered() async throws {
        let seerr = try await seerr()
        seerr.hold(Self.request)
        motion(reduced: false)
        let cards = cards(), page = try page(of: missingFilm()), mark = page.mark
        // What the mark begins stays under way, for the test to look at.
        mark.layer.speed = 0

        page.pill.onPrimaryAction?()
        try XCTUnwrap(cards.all.last, "Select asks first").onConfirm()
        await until("the request is with Seerr") { seerr.asked(Self.request) == 1 }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(mark.shows, .plus, "nothing changes before Seerr has answered")
        XCTAssertTrue(shapes(of: mark).allSatisfy { ($0.animationKeys() ?? []).isEmpty }, "and nothing moves")
        XCTAssertEqual(words(in: page.pill), ["Request"])
        XCTAssertEqual(page.pill.accessibilityLabel, "Request")
        let before = places(page)

        seerr.letGo()
        await until("Seerr took the request: the button reads Requested") { self.words(in: page.pill) == ["Requested"] }

        XCTAssertEqual(page.pill.accessibilityLabel, "Requested", "VoiceOver hears the new state")
        XCTAssertNil(page.icon.image, "the clock is the mark's own drawing too")
        XCTAssertFalse(mark.isHidden)
        let hands = [(mark.upright, Mark.drawing(of: .plus, in: mark.bounds).upright, "the upright stroke"),
                     (mark.level, Mark.drawing(of: .plus, in: mark.bounds).level, "the level stroke")]
        for (shape, stroke, name) in hands {
            let change = try XCTUnwrap(morph(of: shape), "\(name) draws back to a hand")
            XCTAssertEqual(change.keyPath, "path", name)
            XCTAssertEqual(change.duration, RemediaMotion.settle, "\(name): over the app's own length")
            XCTAssertEqual(change.timingFunction, CAMediaTimingFunction(name: .easeOut), "\(name): on the app's one curve")
            let from = CAShapeLayer()
            from.path = try XCTUnwrap(change.fromValue, "\(name) starts from somewhere") as! CGPath
            assertDraws(from, stroke, "\(name) starts as the plus's own stroke")
        }
        let drawing = try XCTUnwrap(morph(of: mark.face), "the face is drawn round the hands")
        XCTAssertEqual(drawing.keyPath, "strokeEnd")
        XCTAssertEqual(drawing.duration, RemediaMotion.settle, "over the app's own length")
        XCTAssertEqual(drawing.timingFunction, CAMediaTimingFunction(name: .easeOut), "on the app's one curve")
        XCTAssertEqual((drawing.fromValue as? NSNumber)?.doubleValue, 0, "from nothing")
        assertRestsAsTheClock(mark)

        let after = places(page)
        XCTAssertEqual(after.left, before.left, accuracy: 0.5, "the button's left edge is where it was")
        XCTAssertEqual(after.level, before.level, accuracy: 0.5, "and its line")
        XCTAssertEqual(after.height, before.height, accuracy: 0.5, "and its height")
        XCTAssertEqual(after.mark.x, before.mark.x, accuracy: 0.5, "the mark has not moved: the clock is where the plus was")
        XCTAssertEqual(after.mark.y, before.mark.y, accuracy: 0.5)
        XCTAssertEqual(mark.frame, page.icon.bounds, "and is as large as it was")
        XCTAssertEqual(cards.all.count, 1, "no notice follows a request that was taken")
    }

    /// With Reduce Motion on the plus is swapped for the clock at once, and VoiceOver's label says
    /// the new state too. Fails when anything moves with Reduce Motion on, or when the clock
    /// is not there.
    func test_withReduceMotion_theClockIsSimplyThere() async throws {
        _ = try await seerr()
        motion(reduced: true)
        let cards = cards(), page = try page(of: missingFilm()), mark = page.mark
        // A change wrongly begun would stay under way, and be seen.
        mark.layer.speed = 0

        page.pill.onPrimaryAction?()
        try XCTUnwrap(cards.all.last, "Select asks first").onConfirm()
        await until("Seerr took the request: the button reads Requested") { self.words(in: page.pill) == ["Requested"] }

        assertRestsAsTheClock(mark)
        XCTAssertTrue(shapes(of: mark).allSatisfy { ($0.animationKeys() ?? []).isEmpty }, "with Reduce Motion on nothing moves")
        XCTAssertNil(page.icon.image)
        XCTAssertEqual(page.pill.accessibilityLabel, "Requested", "VoiceOver hears the new state")
    }

    /// Off screen nobody sees a change, so a mark in no window is simply the clock, though it has
    /// its box and motion is not reduced. Read in the same turn the mark is told, so what is seen
    /// is the mark's own rule. Fails when a mark in no window begins the change.
    func test_offScreen_theClockIsSimplyThere() {
        motion(reduced: false)
        let mark = RemediaRequestMark()
        mark.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
        XCTAssertNil(mark.window, "premise: the mark is on no screen")
        XCTAssertEqual(mark.bounds.size, CGSize(width: 24, height: 24), "premise: and has its box")

        mark.show(.clock, morphing: true)

        assertRestsAsTheClock(mark)
        XCTAssertTrue(shapes(of: mark).allSatisfy { morph(of: $0) == nil }, "off screen no change is begun")
    }

    /// A request that fails keeps the plus, with focus on the Request button so the viewer
    /// can try again. It says what it said before, and leaves the button as it was:
    /// its plus, with nothing moving, its word, and still the button the page sends focus to. Select
    /// then asks again, and a second try that Seerr takes turns the plus into the clock. Fails when
    /// a failed request changes the mark, when the page's focus would go elsewhere, or when the
    /// button no longer asks.
    func test_aRequestThatFails_keepsThePlus_saysWhatItSaid_andTheButtonAsksAgain() async throws {
        let seerr = try await seerr()
        seerr.on(Self.request, .init(status: 500, body: #"{"message":"Something went wrong."}"#), .init(status: 201, body: "{}"))
        motion(reduced: false)
        let cards = cards(), page = try page(of: missingFilm()), mark = page.mark
        mark.layer.speed = 0

        page.pill.onPrimaryAction?()
        try XCTUnwrap(cards.all.last, "Select asks first").onConfirm()
        await until("the page says the request failed") { cards.all.count == 2 }
        let notice = try XCTUnwrap(cards.all.last)
        XCTAssertEqual(notice.title, "The request did not go through", "what a failure says is what it said")
        XCTAssertEqual(notice.message, "Try again in a moment.")
        XCTAssertEqual(notice.confirm, "Try Again", "a request that did not go through can be sent again from its message")
        XCTAssertEqual(notice.cancel, "Cancel")

        XCTAssertEqual(mark.shows, .plus, "the plus stays")
        XCTAssertFalse(mark.isHidden)
        XCTAssertTrue(shapes(of: mark).allSatisfy { ($0.animationKeys() ?? []).isEmpty }, "and nothing moves")
        assertDraws(mark.upright, Mark.drawing(of: .plus, in: mark.bounds).upright, "the upright stroke, whole")
        XCTAssertEqual(mark.face.strokeEnd, 0, "no face")
        XCTAssertEqual(words(in: page.pill), ["Request"])
        XCTAssertEqual(page.pill.accessibilityLabel, "Request", "VoiceOver hears that the title is still to ask for")
        XCTAssertTrue(page.chrome.playFocusable === page.pill, "the Request button is still where the page sends focus")
        XCTAssertTrue(page.pill.superview === page.chrome.remediaRow, "on its row")
        XCTAssertTrue(page.pill.canBecomeFocused && page.pill.isUserInteractionEnabled && !page.pill.isHidden, "and takes it")

        page.pill.onPrimaryAction?()   // the message was answered Cancel, which sends nothing
        XCTAssertEqual(cards.all.map(\.title), ["Request Paper Boats?", "The request did not go through", "Request Paper Boats?"],
                       "Select asks again")
        try XCTUnwrap(cards.all.last).onConfirm()
        await until("the second try is taken: the button reads Requested") { self.words(in: page.pill) == ["Requested"] }
        XCTAssertEqual(seerr.asked(Self.request), 2)
        assertRestsAsTheClock(mark)
        XCTAssertNotNil(morph(of: mark.face), "and the plus becomes the clock then")
    }

    /// A title somebody asked for before the page opened: once Seerr has described it the button
    /// reads Requested beside the clock, with nothing moving. Nothing was confirmed here. Fails when
    /// the button of a requested title shows anything but the clock, or when the clock is drawn in
    /// as if a request had just been taken.
    func test_aTitleSomebodyAskedForAlready_showsTheClockAtOnce_withNothingMoving() async throws {
        let seerr = try await seerr()
        seerr.on(Self.film, .init(body: filmPage(status: 2)))
        seerr.hold(Self.film)
        motion(reduced: false)
        let cards = cards(), page = try page(of: missingFilm()), mark = page.mark
        mark.layer.speed = 0
        XCTAssertEqual(mark.shows, .plus, "premise: until Seerr has described the title the button offers a request")

        seerr.letGo()
        await until("Seerr says somebody asked for it: the button reads Requested") { self.words(in: page.pill) == ["Requested"] }

        assertRestsAsTheClock(mark)
        XCTAssertTrue(shapes(of: mark).allSatisfy { ($0.animationKeys() ?? []).isEmpty }, "the clock is simply there")
        XCTAssertNil(page.icon.image)
        XCTAssertEqual(page.pill.accessibilityLabel, "Requested")
        page.pill.onPrimaryAction?()
        XCTAssertTrue(cards.all.isEmpty, "and there is nothing more to ask")
    }

    /// A series with no season to ask for keeps its calendar, which is a symbol: the mark is not
    /// drawn over it. Fails when the plus shows through the calendar.
    func test_aSeriesWithNoSeasonYet_keepsItsCalendar_andNoMarkOverIt() async throws {
        let seerr = try await seerr()
        seerr.on(Self.series, .init(body: #"{"id":1399,"name":"The Greenhouse","numberOfSeasons":1,"#
            + #""seasons":[{"seasonNumber":0,"episodeCount":3},{"seasonNumber":1,"episodeCount":0}]}"#))

        let page = try page(of: missingSeries())
        XCTAssertFalse(page.mark.isHidden, "premise: until Seerr has described the series the button offers a request")
        await until("Seerr has described the series") { self.words(in: page.pill) == ["No Seasons Yet"] }

        XCTAssertEqual(page.icon.image, UIImage(systemName: "calendar"))
        XCTAssertTrue(page.mark.isHidden, "the calendar is not drawn over")
        XCTAssertEqual(page.pill.accessibilityLabel, "No Seasons Yet")
    }
}
