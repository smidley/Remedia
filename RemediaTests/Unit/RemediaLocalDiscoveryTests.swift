// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
import UIKit
@testable import Remedia

/// The search for Jellyfin servers on the home network, and the screen that runs it.
///
/// No test here sends anything to the home network. The real search refuses in a test run, the
/// tests that open a socket talk to the loopback address, and the screen's tests hand the screen
/// a search of their own.
@MainActor
final class RemediaLocalDiscoveryTests: XCTestCase {
    private var savedJellyfin: Data?
    private var animationsWereOn = true

    override func setUp() async throws {
        try await super.setUp()
        // The search is offered while no Jellyfin server is signed in.
        savedJellyfin = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        // A screen a test presents is there at once, with no slide, so no test ends with one half
        // shown. With the slide, and with a test presenting from a screen before that screen had
        // been told it appeared, UIKit logged "Unbalanced calls to begin/end appearance
        // transitions" for three of these tests' screens. It logs none now.
        animationsWereOn = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
    }

    override func tearDown() async throws {
        UIView.setAnimationsEnabled(animationsWereOn)
        if let savedJellyfin {
            UserDefaults.standard.set(savedJellyfin, forKey: JellyfinSession.accountKey)
        } else {
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        }
        try await super.tearDown()
    }

    // MARK: - What a server's answer may be

    func test_localHTTPDiscoveryCandidate() {
        let data = Data(#"{"Id":"one","Address":"http://192.168.1.5:8096/jellyfin"}"#.utf8)
        XCTAssertEqual(RemediaLocalDiscovery.candidate(data)?.url.absoluteString, "http://192.168.1.5:8096/jellyfin")
    }

    func test_remoteHTTPAndCredentialURLsAreRejected() throws {
        for url in ["http://remote.example", "http://u:p@192.168.1.5:8096", "http://192.168.1.5:8096?api_key=x"] {
            let data = try JSONSerialization.data(withJSONObject: ["Id": "one", "Address": url])
            XCTAssertNil(RemediaLocalDiscovery.candidate(data), url)
        }
    }

    // MARK: - The search itself

    /// The tests run on a Mac that shares its network with real servers, so a search with no
    /// target of its own stops before it has opened a socket.
    func test_aTestRun_neverAsksTheHomeNetwork() async {
        let started = ContinuousClock.now
        do {
            try await RemediaLocalDiscovery.scan { _ in XCTFail("the search found a server") }
            XCTFail("the search ran to its end")
        } catch {
            XCTAssertTrue(error is RemediaLocalDiscovery.Failure, "\(error)")
        }
        XCTAssertLessThan(ContinuousClock.now - started, .milliseconds(500), "it did not stop at once")
    }

    /// The whole loop on the loopback address: the question is sent, the answer is read, and the
    /// address in it is asked whether it is a Jellyfin server before it is listed.
    func test_theSearch_listsAServerThatAnswers_onceItsAddressSaysItIsThatJellyfinServer() async throws {
        let responder = try LoopbackResponder(
            reply: #"{"Address":"http://127.0.0.1:8096","Id":"abc123","Name":"Den","EndpointAddress":null}"#)
        defer { responder.stop() }

        var found: [RemediaLocalDiscovery.Server] = []
        try await RemediaLocalDiscovery.scan(
            asking: .init(host: "127.0.0.1", port: responder.port), for: 1.5,
            transport: Self.publicInfo(id: "abc123", product: "Jellyfin Server", version: "10.10.3")
        ) { found.append($0) }

        XCTAssertEqual(found, [.init(id: "abc123", name: "Den", url: try XCTUnwrap(URL(string: "http://127.0.0.1:8096")))],
                       "a server is listed, and listed once")
    }

    /// The answer on port 7359 is a hint. What the address itself says decides.
    func test_theSearch_listsNothing_whenTheAddressIsNotThatJellyfinServer() async throws {
        let responder = try LoopbackResponder(
            reply: #"{"Address":"http://127.0.0.1:8096","Id":"abc123","Name":"Den","EndpointAddress":null}"#)
        defer { responder.stop() }
        let answers = [
            "another server's id": Self.publicInfo(id: "someone-else", product: "Jellyfin Server", version: "10.10.3"),
            "not Jellyfin": Self.publicInfo(id: "abc123", product: "Media Server", version: "4.9.0"),
            "too old a Jellyfin": Self.publicInfo(id: "abc123", product: "Jellyfin Server", version: "10.9.11"),
        ]
        for (what, transport) in answers {
            var found: [RemediaLocalDiscovery.Server] = []
            try await RemediaLocalDiscovery.scan(
                asking: .init(host: "127.0.0.1", port: responder.port), for: 0.6, transport: transport
            ) { found.append($0) }
            XCTAssertEqual(found, [], what)
        }
    }

    /// An answer on port 7359 names an address and an id, and anything on the home network can send
    /// one. A device that names a real server's id, and passes that server's own word about itself
    /// along, is listed under the server's name. It is listed beside the server and never in its
    /// place: every address that says it is that Jellyfin server has a row, under its address
    /// (the security read of 2026-11-17).
    func test_theSearch_listsASecondAddress_underAnIdItHasListed() async throws {
        let responder = try LoopbackResponder(replies: [
            #"{"Address":"http://127.0.0.1:8097","Id":"abc123","Name":"Den","EndpointAddress":null}"#,
            #"{"Address":"http://127.0.0.1:8096","Id":"abc123","Name":"Den","EndpointAddress":null}"#,
        ])
        defer { responder.stop() }

        var found: [RemediaLocalDiscovery.Server] = []
        try await RemediaLocalDiscovery.scan(
            asking: .init(host: "127.0.0.1", port: responder.port), for: 1.5,
            transport: Self.publicInfo(id: "abc123", product: "Jellyfin Server", version: "10.10.3")
        ) { found.append($0) }

        XCTAssertEqual(found.map(\.url.absoluteString), ["http://127.0.0.1:8097", "http://127.0.0.1:8096"],
                       "a second address under an id that was listed already was left out")
    }

    /// An address is used up by the answer it was asked about, not by whoever names it. A device on the home network
    /// can name the server's own address under an id that is not the server's: asked, the server says who it is, and
    /// is not listed as that. Its own answer, which names the same address under its own id, still lists it.
    func test_anAddressNamedUnderAnIdThatIsNotItsOwn_isStillListed_whenItIsNamedUnderItsOwn() async throws {
        let responder = try LoopbackResponder(replies: [
            #"{"Address":"http://127.0.0.1:8096","Id":"someoneelse","Name":"Den","EndpointAddress":null}"#,
            #"{"Address":"http://127.0.0.1:8097","Id":"abc123","Name":"Den","EndpointAddress":null}"#,
            #"{"Address":"http://127.0.0.1:8096","Id":"abc123","Name":"Den","EndpointAddress":null}"#,
        ])
        defer { responder.stop() }

        var found: [RemediaLocalDiscovery.Server] = []
        try await RemediaLocalDiscovery.scan(
            asking: .init(host: "127.0.0.1", port: responder.port), for: 1.5,
            transport: Self.publicInfo(id: "abc123", product: "Jellyfin Server", version: "10.10.3")
        ) { found.append($0) }

        XCTAssertEqual(found.map(\.url.absoluteString), ["http://127.0.0.1:8097", "http://127.0.0.1:8096"],
                       "the server's own address was used up by an answer that named it under another id")
    }

    // MARK: - The screen

    func test_theSearchScreen_listsAServerItFinds_andChoosingItOpensTheSignInForm_withItsAddress() async throws {
        let den = RemediaLocalDiscovery.Server(id: "abc", name: "Den", url: try XCTUnwrap(URL(string: "http://192.168.1.100:8096")))
        let screen = RemediaConnectionViewController(scan: { found in found(den) })
        try await show(screen)

        await eventually { self.words(on: screen).contains("Choose your local server") }
        let row = try XCTUnwrap(buttons(on: screen).first { $0.configuration?.title == "Den" }, "\(titles(on: screen))")
        XCTAssertEqual(row.configuration?.subtitle, "192.168.1.100:8096", "the address, without its scheme")
        XCTAssertEqual(retry(on: screen)?.isHidden, false, "Search Again is offered when the search is over")
        XCTAssertEqual(offered(on: screen), ["Den", "Search Again", "Enter Server Address Manually"],
                       "its servers, searching again and typing an address. Menu is the way back")
        XCTAssertTrue(screen.preferredFocusEnvironments.first === row, "focus goes to the first server found")

        row.sendActions(for: .primaryActionTriggered)
        await eventually { screen.presentedViewController is SettingsContainerViewController }
        XCTAssertTrue(screen.presentedViewController is SettingsContainerViewController, "the sign-in form")
        XCTAssertEqual(SettingsContent.addSourceDraft?.serverURL, "http://192.168.1.100:8096", "its address is filled in")
    }

    /// The sign-in form closes in two ways. Left with Menu, the search is there again and searches
    /// again. Closed by a sign-in, the screen tells whoever opened it, who closes it.
    func test_theSearchScreen_searchesAgainWhenTheFormIsLeft_andSaysSoWhenItClosesSignedIn() async throws {
        let den = RemediaLocalDiscovery.Server(id: "abc", name: "Den", url: try XCTUnwrap(URL(string: "http://192.168.1.100:8096")))
        var searches = 0, connected = 0
        let screen = RemediaConnectionViewController(scan: { found in searches += 1; found(den) })
        screen.onConnected = { connected += 1 }
        try await show(screen)
        func chooseDen() async throws -> SettingsContainerViewController {
            await eventually { self.offered(on: screen).contains("Den") }
            try XCTUnwrap(buttons(on: screen).first { $0.configuration?.title == "Den" }).sendActions(for: .primaryActionTriggered)
            await eventually { (screen.presentedViewController as? SettingsContainerViewController)?.isBeingPresented == false }
            return try XCTUnwrap(screen.presentedViewController as? SettingsContainerViewController, "the sign-in form")
        }

        // Menu on the form's only page.
        try await chooseDen().pop()
        await eventually { screen.presentedViewController == nil && searches == 2 }
        XCTAssertNil(screen.presentedViewController, "the form has closed")
        XCTAssertEqual(searches, 2, "back in view, the screen searches again")
        XCTAssertEqual(connected, 0, "nobody signed in")

        // A sign-in closes the form the same way, with a server signed in. The stand-in sign-in
        // names an address on this simulator that nothing answers, and has no token.
        let form = try await chooseDen()
        let account = JellyfinSession.Account(serverURL: try XCTUnwrap(URL(string: "http://127.0.0.1:9")), serverID: den.id,
                                              serverName: den.name, userID: "u1", userName: "scott")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        form.pop()
        await eventually { connected == 1 }
        XCTAssertEqual(connected, 1, "the screen says a server is signed in")
    }

    func test_theSearchScreen_saysSo_whenItFindsNothing_andWhenItCannotSearch() async throws {
        struct NoNetwork: Error {}
        let cases: [(RemediaConnectionViewController.Scan, String)] = [
            ({ _ in }, "No local servers found. Check that Jellyfin is running on the same network."),
            ({ _ in throw NoNetwork() }, "Couldn’t search your network. Try again or enter an address manually."),
        ]
        for (scan, message) in cases {
            let screen = RemediaConnectionViewController(scan: scan)
            try await show(screen)
            await eventually { self.words(on: screen).contains(message) }
            XCTAssertTrue(words(on: screen).contains(message), "\(words(on: screen))")
            XCTAssertEqual(retry(on: screen)?.isHidden, false, message)
            XCTAssertEqual(offered(on: screen), ["Search Again", "Enter Server Address Manually"], message)
        }
    }

    func test_theSearchScreen_searchesWhenItAppears_andStopsWhenItIsClosed() async throws {
        let started = expectation(description: "the search started")
        let stopped = expectation(description: "the search was stopped")
        // The screen searches again whenever the app comes to the front, which a test run may do.
        started.assertForOverFulfill = false
        stopped.assertForOverFulfill = false
        let screen = RemediaConnectionViewController(scan: { _ in
            started.fulfill()
            do { try await Task.sleep(for: .seconds(30)) } catch { stopped.fulfill(); throw error }
        })
        // Opened over a page and closed again, as the first screen opens it and Menu closes it.
        let under = UIViewController()
        try await show(under)
        screen.modalPresentationStyle = .fullScreen
        under.present(screen, animated: false)
        await fulfillment(of: [started], timeout: 2)
        XCTAssertTrue(words(on: screen).contains("Searching your network…"), "\(words(on: screen))")
        XCTAssertEqual(retry(on: screen)?.isHidden, true, "nothing to search again while it searches")
        XCTAssertEqual(offered(on: screen), ["Enter Server Address Manually"], "typing an address is always offered")
        XCTAssertTrue(screen.preferredFocusEnvironments.first === buttons(on: screen).first { $0.configuration?.title == "Enter Server Address Manually" },
                      "with no server found yet, focus is on typing an address")

        screen.dismiss(animated: false)
        await fulfillment(of: [stopped], timeout: 2)
    }

    /// The screen grows downwards. Its title and a server already listed stay where they are when
    /// another thing appears, and a server has room in its list for the size it grows to in focus.
    func test_theSearchScreen_keepsWhatItShowsInPlace_asTheSearchGoesOn() async throws {
        let den = RemediaLocalDiscovery.Server(id: "abc", name: "Den", url: try XCTUnwrap(URL(string: "http://192.168.1.100:8096")))
        var mayFind = false, mayEnd = false
        let screen = RemediaConnectionViewController(scan: { found in
            while !mayFind { try await Task.sleep(for: .milliseconds(10)) }
            found(den)
            while !mayEnd { try await Task.sleep(for: .milliseconds(10)) }
        })
        try await show(screen)
        /// Where a view's middle is on the screen. A view in focus is drawn larger about its middle.
        func place(_ view: UIView) -> CGPoint {
            screen.view.layoutIfNeeded()
            return view.superview?.convert(view.center, to: screen.view) ?? .zero
        }
        await eventually { self.words(on: screen).contains("Searching your network…") }
        let title = try XCTUnwrap(views(screen.view).compactMap { $0 as? UILabel }.first { $0.text == "Connect Your Jellyfin Server" })
        let titleAtFirst = place(title)

        mayFind = true
        await eventually { self.offered(on: screen).contains("Den") }
        let row = try XCTUnwrap(buttons(on: screen).first { $0.configuration?.title == "Den" })
        XCTAssertEqual(place(title), titleAtFirst, "the title stays put when a server is found")
        let rowAtFirst = place(row)

        mayEnd = true
        await eventually { self.words(on: screen).contains("Choose your local server") }
        XCTAssertEqual(place(title), titleAtFirst, "and when the search ends")
        XCTAssertEqual(place(row), rowAtFirst, "a server stays where it was found")

        let list = try XCTUnwrap(sequence(first: row as UIView, next: \.superview).compactMap { $0 as? UIScrollView }.first)
        let size = row.bounds.size
        let atRest = try XCTUnwrap(row.superview).convert(
            CGRect(x: row.center.x - size.width / 2, y: row.center.y - size.height / 2, width: size.width, height: size.height), to: list)
        XCTAssertTrue(list.bounds.contains(atRest.insetBy(dx: -8, dy: -8)),
                      "the list cuts off a server drawn larger in focus: \(atRest) in \(list.bounds)")
    }

    // MARK: - Where the screen is opened

    /// The first screen's Jellyfin card and Settings' Jellyfin row open the search while no
    /// Jellyfin server is signed in. Each is one `if`, in `SetupLandingViewController` and in
    /// `SettingsPageViewController`.
    func test_addingAJellyfinServer_opensTheSearch_fromTheFirstScreen_andFromSettings() async throws {
        let landing = SetupLandingViewController()
        try await show(landing)
        let card = try XCTUnwrap(buttons(on: landing).first { $0.configuration?.title == "Jellyfin" })
        card.sendActions(for: .primaryActionTriggered)
        await eventually { landing.presentedViewController is RemediaConnectionViewController }
        XCTAssertTrue(landing.presentedViewController is RemediaConnectionViewController, "the first screen's card")

        let settings = SettingsPageViewController(page: .root)
        try await show(settings)
        let rows = SettingsContent.remediaRows(for: .root)
        let index = try XCTUnwrap(rows.firstIndex { if case .navigationAction(.jellyfin, _, _) = $0.kind { true } else { false } },
                                  "Settings has no row that opens the Jellyfin server")
        var pushed: [SettingsPage] = []
        settings.onPush = { pushed.append($0) }
        settings.collectionView(settings.collectionView, didSelectItemAt: IndexPath(item: index, section: 0))
        await eventually { settings.presentedViewController is RemediaConnectionViewController }
        XCTAssertTrue(settings.presentedViewController is RemediaConnectionViewController, "Settings' Jellyfin row")
        XCTAssertEqual(pushed, [], "the sign-in form is opened from the search, not pushed under it")
    }

    // MARK: - Helpers

    /// A window of the test's own on the simulator's screen, so a screen appears, takes focus and
    /// presents as it does in the app. It returns once the screen has been told it appeared, so a
    /// test that presents from it at once does not do so mid-appearance. The window that was key is
    /// key again afterwards, and the test ends with nothing half done: see `setUp`.
    @discardableResult
    private func show(_ screen: UIViewController) async throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let wasKey = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.screen.bounds
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = screen
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            await Self.settled()
            window.rootViewController?.dismiss(animated: false)
            await Self.settled()
            window.isHidden = true
            wasKey?.makeKey()
            SettingsContent.addSourceDraft = nil
            await Self.settled()
        }
        await Self.settled()
        return window
    }

    /// Two turns of the run loop. UIKit tells a screen that it has appeared, or gone, after the
    /// frame that shows it.
    private static func settled() async {
        for _ in 0..<2 { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func views(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views) }
    private func buttons(on screen: UIViewController) -> [UIButton] { views(screen.view).compactMap { $0 as? UIButton } }
    private func titles(on screen: UIViewController) -> [String] { buttons(on: screen).compactMap { $0.configuration?.title } }
    /// The buttons that show, top to bottom: one that is hidden, or inside something hidden, is left out.
    private func offered(on screen: UIViewController) -> [String] {
        buttons(on: screen).filter { button in
            sequence(first: button as UIView, next: \.superview).allSatisfy { !$0.isHidden }
        }.compactMap { $0.configuration?.title }
    }
    private func words(on screen: UIViewController) -> [String] { views(screen.view).compactMap { ($0 as? UILabel)?.text } }
    private func retry(on screen: UIViewController) -> UIButton? {
        buttons(on: screen).first { $0.configuration?.title == "Search Again" }
    }

    private func eventually(_ arrived: () -> Bool) async {
        for _ in 0..<150 where !arrived() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// What a server's `System/Info/Public` says, as a Jellyfin server writes it.
    private static func publicInfo(id: String, product: String, version: String) -> JellyfinClient.Transport {
        { request in
            let body = #"{"Id":"\#(id)","ServerName":"Den","Version":"\#(version)","ProductName":"\#(product)"}"#
            let url = request.url ?? URL(fileURLWithPath: "/")
            guard url.path.hasSuffix("System/Info/Public"),
                  let answer = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                               headerFields: ["Content-Type": "application/json"]) else {
                throw URLError(.badURL)
            }
            return (Data(body.utf8), answer)
        }
    }
}

/// Answers "Who is JellyfinServer?" on the loopback address, as a Jellyfin server does on port 7359.
private final class LoopbackResponder: @unchecked Sendable {
    let port: UInt16
    private let descriptor: Int32

    convenience init(reply: String) throws { try self.init(replies: [reply]) }

    /// `replies` are sent one after the other to each question, as two devices would answer it.
    init(replies: [String]) throws {
        let descriptor = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard descriptor >= 0 else { throw POSIXError(.ENOTSOCK) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }
        // A read that nothing answers ends by itself, so the thread below never outlives the test run.
        var patience = timeval(tv_sec: 5, tv_usec: 0)
        let timed = setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))
        guard bound == 0, named == 0, timed == 0 else { Darwin.close(descriptor); throw POSIXError(.EADDRNOTAVAIL) }
        self.descriptor = descriptor
        self.port = UInt16(bigEndian: address.sin_port)

        Thread.detachNewThread {
            var buffer = [UInt8](repeating: 0, count: 512)
            while true {
                var from = sockaddr_in()
                var fromLength = socklen_t(MemoryLayout<sockaddr_in>.size)
                let count = withUnsafeMutablePointer(to: &from) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(descriptor, &buffer, buffer.count, 0, $0, &fromLength) }
                }
                guard count > 0 else { return }
                guard String(decoding: buffer.prefix(count), as: UTF8.self) == "Who is JellyfinServer?" else { continue }
                for reply in replies {
                    let answer = Array(reply.utf8)
                    _ = withUnsafePointer(to: &from) { pointer in
                        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(descriptor, answer, answer.count, 0, $0, fromLength) }
                    }
                }
            }
        }
    }

    func stop() { Darwin.close(descriptor) }
}
