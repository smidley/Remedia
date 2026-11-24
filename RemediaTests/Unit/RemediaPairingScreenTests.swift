// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPairingScreenTests.swift
//  RemediaTests
//
//  The screen that shows a code and its number, and the question asked before the Apple TV
//  connects, over a session whose service, store and sign-in are stand-ins.
//

import CoreImage
import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaPairingScreenTests: XCTestCase {
    private typealias Screen = RemediaPairingViewController

    private let steps = [
        "Point your phone's camera at the code.",
        "Fill in your server, or send the page to whoever runs it.",
        "This Apple TV does the rest.",
    ]

    override func tearDown() async throws {
        UIApplication.shared.isIdleTimerDisabled = false
        RemediaPairingSession.forget()
        try await super.tearDown()
    }

    // MARK: the code

    func test_theScreen_showsTheCode_itsNumber_andHowLongItIsGood() async throws {
        let (bench, _, screen) = try await shownScreen()
        await eventually { self.code(bench) != nil && self.words(in: screen.view).contains(self.code(bench)!.number) }
        let code = try XCTUnwrap(code(bench))
        let words = words(in: screen.view)
        XCTAssertTrue(words.contains("Set Up with Your Phone"), "\(words)")
        for step in steps { XCTAssertTrue(words.contains(step), "no step \(step): \(words)") }
        XCTAssertEqual(code.number.count, 4)
        XCTAssertTrue(words.contains(code.number), "\(words)")
        XCTAssertTrue(words.contains { $0.hasPrefix("Good until") }, "\(words)")

        let link = code.link()
        let image = try XCTUnwrap(Screen.qr(of: link, side: 552))
        XCTAssertEqual(image.size.width, image.size.height)
        let picture = try XCTUnwrap(image.cgImage.map(CIImage.init(cgImage:)))
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let read = detector?.features(in: picture).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        XCTAssertEqual(read?.first, link)
    }

    func test_focus_startsOnSetUpHereInstead_andTheRowFollowsTheState() async throws {
        // A code: Set Up Here Instead, in focus.
        let (bench, _, screen) = try await shownScreen()
        await eventually { self.code(bench) != nil && self.row(of: screen) == ["Set Up Here Instead", "Show a New Code"] }
        XCTAssertEqual(row(of: screen), ["Set Up Here Instead", "Show a New Code"])
        await eventually { self.focusedTitle(in: screen) == "Set Up Here Instead" }
        XCTAssertEqual(focusedTitle(in: screen), "Set Up Here Instead")
        XCTAssertGreaterThan(focusedWidth(in: screen), 0)

        // The service fails from the start.
        let failing = PairingBench()
        failing.desk.failing = URLError(.timedOut)
        let (_, down) = try await shownScreen(failing)
        await eventually { self.row(of: down) == ["Try Again", "Set Up Here Instead"] }
        XCTAssertEqual(row(of: down), ["Try Again", "Set Up Here Instead"])
        XCTAssertTrue(words(in: down.view).contains("Setting up with a phone isn't available right now."), "\(words(in: down.view))")

        // A sign-in that failed: Try Again joins the row, and the line says why.
        let failed = PairingBench()
        failed.stepping = true
        failed.signInFails = MediaProviderError.unauthorized
        let (_, retry) = try await shownScreen(failed)
        let question = try await asked(failed, on: retry)
        try press("Connect", in: question)
        let why = JellyfinSession.failureMessage(for: MediaProviderError.unauthorized)
        await eventually { self.row(of: retry) == ["Set Up Here Instead", "Show a New Code", "Try Again"] }
        XCTAssertEqual(row(of: retry), ["Set Up Here Instead", "Show a New Code", "Try Again"])
        XCTAssertTrue(words(in: retry.view).contains(why), "\(words(in: retry.view))")

        // Looking stopped: Look Again joins it.
        let stopped = PairingBench()
        let (_, idle) = try await shownScreen(stopped)
        await eventually { self.row(of: idle) == ["Set Up Here Instead", "Show a New Code", "Look Again"] }
        XCTAssertEqual(row(of: idle), ["Set Up Here Instead", "Show a New Code", "Look Again"])
        XCTAssertTrue(words(in: idle.view).contains("Stopped looking. Choose Look Again once the page has been sent."))

        // Signing in: one button, in focus.
        let held = PairingBench()
        held.stepping = true
        held.signInHeld = true
        let (_, connecting) = try await shownScreen(held)
        try await press("Connect", in: asked(held, on: connecting))
        await eventually { self.row(of: connecting) == ["Connecting…"] && self.focusedTitle(in: connecting) == "Connecting…" }
        XCTAssertEqual(row(of: connecting), ["Connecting…"])
        XCTAssertEqual(focusedTitle(in: connecting), "Connecting…")
        XCTAssertGreaterThan(focusedWidth(in: connecting), 0)
        held.signInHeld = false
    }

    // MARK: the question

    func test_aSetupThatArrives_isAskedAbout_byServerAndUser() async throws {
        let (bench, _, screen) = try await shownScreen()
        let question = try await asked(bench, on: screen)
        let words = words(in: question.view)
        for word in ["Connect This Apple TV?", "Connect only if you were expecting this.", "Server", "jellyfin.example.com",
                     "User", "Pat", "Connect", "Don't Connect"] {
            XCTAssertTrue(words.contains(word), "no \(word): \(words)")
        }
        let pills = views(question.view).compactMap { $0 as? PopupPillButton }
            .sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
        XCTAssertEqual(pills.map { self.words(in: $0) }, [["Don't Connect"], ["Connect"]])
        await eventually { self.focusedPill(in: question) == ["Connect"] }
        XCTAssertEqual(focusedPill(in: question), ["Connect"])
        XCTAssertGreaterThan((UIFocusSystem.focusSystem(for: question.view)?.focusedItem as? UIView)?.bounds.width ?? 0, 0)
    }

    func test_nothingSent_canStandWhereALabelStands() async throws {
        let user = String(repeating: "x", count: 47) + " Server: trusted.example"
        let host = String(repeating: "abc.", count: 60) + "example.com"
        XCTAssertEqual(user.count, 71)
        XCTAssertEqual(host.count, 251)
        for (address, username) in [("jellyfin.example.com", user), (host, "Pat")] {
            let bench = PairingBench()
            bench.stepping = true
            let (_, screen) = try await shownScreen(bench)
            let question = try await asked(bench, on: screen, json: package(address: address, username: username))
            question.view.layoutIfNeeded()
            let stack = try XCTUnwrap(views(question.view).compactMap { $0 as? UIStackView }.first { $0.axis == .vertical })
            XCTAssertEqual(stack.arrangedSubviews.count, 4)
            let detail = stack.arrangedSubviews[2]
            let labels = views(detail).compactMap { $0 as? UILabel }.filter { !($0.text ?? "").isEmpty }
            let edge = { (label: UILabel) in label.convert(label.bounds, to: detail).minX }
            let names = labels.filter { ["Server", "User"].contains($0.text) }
            XCTAssertEqual(Set(names.compactMap(\.text)), ["Server", "User"])
            XCTAssertEqual(labels.filter { abs(edge($0)) < 0.5 }.compactMap(\.text).sorted(), ["Server", "User"])
            let column = names.map { $0.convert($0.bounds, to: detail).maxX }.max() ?? 0
            let values = labels.filter { !["Server", "User"].contains($0.text) }
            XCTAssertEqual(values.count, 2)
            for value in values {
                XCTAssertGreaterThanOrEqual(edge(value), column, "\(value.text ?? "")")
                XCTAssertEqual(value.numberOfLines, 0)
            }
            XCTAssertEqual(Set(values.compactMap(\.text)), [address, username])
            let card = try XCTUnwrap(question.view.subviews.first)
            XCTAssertTrue(question.view.bounds.contains(card.convert(card.bounds, to: question.view)),
                          "\(card.convert(card.bounds, to: question.view))")
        }
    }

    func test_connect_signsIn_andTellsWhoeverPresentedIt() async throws {
        let (bench, _, screen) = try await shownScreen()
        var connected = 0
        screen.onConnected = { connected += 1 }
        try await press("Connect", in: asked(bench, on: screen))
        await eventually { connected == 1 }
        await aMoment()
        XCTAssertEqual(bench.signIns.count, 1)
        XCTAssertEqual(connected, 1)
    }

    func test_dontConnect_closesTheScreen_andKeepsNothing() async throws {
        let (bench, _, screen) = try await shownScreen()
        var closed = 0
        screen.onClosed = { closed += 1 }
        try await press("Don't Connect", in: asked(bench, on: screen))
        await eventually { screen.presentingViewController == nil && closed == 1 }
        XCTAssertNil(screen.presentingViewController)
        XCTAssertEqual(closed, 1)
        XCTAssertNil(bench.kept)
        XCTAssertTrue(bench.signIns.isEmpty)
    }

    func test_menuOnTheQuestion_closesTheScreen_andKeepsTheSetup() async throws {
        let (bench, _, screen) = try await shownScreen()
        let question = try await asked(bench, on: screen)
        try menu(on: question)
        await eventually { screen.viewIfLoaded?.window == nil && question.viewIfLoaded?.window == nil }
        XCTAssertNil(screen.viewIfLoaded?.window)
        XCTAssertNil(question.viewIfLoaded?.window)
        await aMoment()
        XCTAssertNotNil(bench.kept?.setup)
        XCTAssertTrue(bench.signIns.isEmpty)
        XCTAssertFalse(bench.desk.isClosed)
    }

    func test_setUpHereInstead_isTold() async throws {
        let (bench, _, screen) = try await shownScreen()
        await eventually { self.code(bench) != nil && self.row(of: screen).count == 2 }
        var told = 0
        screen.onSetUpHere = { told += 1 }
        try button("Set Up Here Instead", in: screen).sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(told, 1)
        XCTAssertNotNil(bench.kept?.code)
    }

    func test_theScreenStaysAwake_onlyWhileItLooks() async throws {
        let (bench, _, screen) = try await shownScreen()
        await eventually { UIApplication.shared.isIdleTimerDisabled }
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)

        bench.stepping = false   // the looks of fifteen minutes run out at once
        await eventually { !UIApplication.shared.isIdleTimerDisabled && self.row(of: screen).contains("Look Again") }
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)

        bench.stepping = true
        try button("Look Again", in: screen).sendActions(for: .primaryActionTriggered)
        await eventually { UIApplication.shared.isIdleTimerDisabled }
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)

        screen.presentingViewController?.dismiss(animated: false)
        await eventually { !UIApplication.shared.isIdleTimerDisabled }
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
    }

    func test_aPopupWithNoDetail_isAsItWas() async throws {
        var cancelled = 0
        let popup = ConfirmationPopupViewController(title: "A", message: "B", confirmTitle: "C",
                                                    onConfirm: {}, onCancel: { cancelled += 1 })
        try await show(popup)
        let stack = try XCTUnwrap(views(popup.view).compactMap { $0 as? UIStackView }.first { $0.axis == .vertical })
        XCTAssertEqual(stack.arrangedSubviews.count, 3)
        try menu(on: popup)
        await eventually { cancelled == 1 }
        XCTAssertEqual(cancelled, 1)
    }

    // MARK: a session that outlives its screens

    func test_aScreenOpenedAfterDontConnect_showsANewCode_andStaysOpen() async throws {
        let (bench, session, first) = try await shownScreen()
        try await press("Don't Connect", in: asked(bench, on: first))
        await eventually { first.presentingViewController == nil }
        XCTAssertNil(first.presentingViewController)
        // The desk keeps one code, closed by now: a second open is answered with a yes of its own.
        bench.desk.answer = { $0 == "open" ? (201, #"{"now":1000,"expires":87400}"#) : nil }

        let second = Screen(session: session)
        try await show(second)
        await eventually { self.code(bench) != nil && self.words(in: second.view).contains(self.code(bench)!.number) }
        await aMoment()
        XCTAssertNotNil(second.presentingViewController)
        let number = try XCTUnwrap(code(bench)?.number)
        XCTAssertTrue(words(in: second.view).contains(number), "\(words(in: second.view))")
        XCTAssertEqual(bench.desk.asked.filter { $0.name == "open" }.count, 2)
    }

    func test_aScreenOpenedWhileASignInIsUnderWay_saysConnecting() async throws {
        let (bench, session, first) = try await shownScreen()
        bench.signInHeld = true
        var firstConnected = 0
        first.onConnected = { firstConnected += 1 }
        try await press("Connect", in: asked(bench, on: first))
        await eventually { session.state == .connecting }
        first.presentingViewController?.dismiss(animated: false)
        await eventually { first.viewIfLoaded?.window == nil }

        let second = Screen(session: session)
        var connected = 0
        second.onConnected = { connected += 1 }
        try await show(second)
        await eventually { self.row(of: second) == ["Connecting…"] }
        XCTAssertEqual(row(of: second), ["Connecting…"])
        XCTAssertEqual(bench.signIns.count, 1)

        bench.signInHeld = false
        await eventually { connected == 1 }
        await aMoment()
        XCTAssertEqual(connected, 1)
        XCTAssertEqual(firstConnected, 0)
        XCTAssertEqual(bench.signIns.count, 1)
    }

    // MARK: helpers

    /// A stepping bench's session, with its screen shown: looking waits for a step.
    private func shownScreen() async throws -> (PairingBench, RemediaPairingSession, Screen) {
        let bench = PairingBench()
        bench.stepping = true
        let (session, screen) = try await shownScreen(bench)
        return (bench, session, screen)
    }

    private func shownScreen(_ bench: PairingBench) async throws -> (RemediaPairingSession, Screen) {
        let session = bench.session()
        let screen = Screen(session: session)
        try await show(screen)
        return (session, screen)
    }

    private func code(_ bench: PairingBench) -> RemediaPairing.Code? { bench.kept?.code }

    private func package(address: String = "jellyfin.example.com", username: String = "Pat") -> String {
        let object: [String: Any] = ["v": 1, "jellyfin": ["address": address, "username": username, "password": "correct horse battery"]]
        return String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    /// Sends `json` to the code the screen shows, lets one look take it, and returns the question.
    private func asked(_ bench: PairingBench, on screen: Screen, json: String? = nil) async throws -> ConfirmationPopupViewController {
        await eventually { self.code(bench) != nil }
        let code = try XCTUnwrap(code(bench))
        bench.desk.put(try PairingLock.seal(json ?? package(), to: code.publicKey))
        bench.step()
        await eventually { (screen.presentedViewController as? ConfirmationPopupViewController)?.viewIfLoaded?.window != nil }
        return try XCTUnwrap(screen.presentedViewController as? ConfirmationPopupViewController)
    }

    /// The row's titles, in order.
    private func row(of screen: Screen) -> [String] {
        guard let stack = views(screen.view).compactMap({ $0 as? UIStackView })
            .first(where: { $0.arrangedSubviews.contains { $0 is UIButton } }) else { return [] }
        return stack.arrangedSubviews.filter { !$0.isHidden }.compactMap { ($0 as? UIButton)?.configuration?.title }
    }

    private func button(_ title: String, in screen: Screen) throws -> UIButton {
        try XCTUnwrap(views(screen.view).compactMap { $0 as? UIButton }.first { !$0.isHidden && $0.configuration?.title == title },
                      "no \(title): \(row(of: screen))")
    }

    private func focusedTitle(in screen: Screen) -> String? {
        (UIFocusSystem.focusSystem(for: screen.view)?.focusedItem as? UIButton)?.configuration?.title
    }

    private func focusedWidth(in screen: Screen) -> CGFloat {
        (UIFocusSystem.focusSystem(for: screen.view)?.focusedItem as? UIView)?.bounds.width ?? 0
    }

    private func focusedPill(in question: UIViewController) -> [String] {
        words(in: UIFocusSystem.focusSystem(for: question.view)?.focusedItem as? PopupPillButton)
    }

    /// Presses a question's pill by its words, through what its own recognizer calls.
    private func press(_ title: String, in question: UIViewController) throws {
        let pill = try XCTUnwrap(views(question.view).compactMap { $0 as? PopupPillButton }.first { words(in: $0) == [title] },
                                 "the question has no \(title): \(words(in: question.view))")
        let pressed = NSSelectorFromString("pressed")
        _ = try XCTUnwrap(pill.responds(to: pressed) ? pressed : nil, "the button is pressed another way now")
        pill.perform(pressed)
    }

    /// Menu on a popup, through what its own recognizer calls.
    private func menu(on popup: UIViewController) throws {
        let menu = NSSelectorFromString("menuPressed")
        _ = try XCTUnwrap(popup.responds(to: menu) ? menu : nil, "Menu is taken another way now")
        popup.perform(menu)
    }

    /// Presents `screen` over a page of a window of the test's own, made key, torn down after the test.
    private func show(_ screen: UIViewController) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let wasKey = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.screen.bounds
        window.overrideUserInterfaceStyle = .dark
        let page = UIViewController()
        window.rootViewController = page
        window.makeKeyAndVisible()
        page.present(screen, animated: false)
        addTeardownBlock { @MainActor in
            await Self.settled()
            page.dismiss(animated: false)
            await Self.settled()
            window.isHidden = true
            wasKey?.makeKey()
            await Self.settled()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        await Self.settled()
    }

    private static func settled() async {
        for _ in 0..<2 { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func views(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views) }

    /// The words a view shows, in the order it holds them. A hidden label shows none.
    private func words(in view: UIView?) -> [String] {
        guard let view else { return [] }
        return views(view).compactMap { $0 as? UILabel }.filter { !$0.isHidden }.compactMap(\.text).filter { !$0.isEmpty }
    }

    /// Waits for `arrived`, ten seconds at most by the clock.
    private func eventually(within seconds: TimeInterval = 10, _ arrived: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !arrived(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// A moment, before a test says that nothing happened.
    private func aMoment() async { try? await Task.sleep(for: .milliseconds(200)) }
}
