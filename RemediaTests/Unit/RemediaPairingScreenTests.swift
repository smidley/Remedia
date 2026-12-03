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

    func test_theStepsNumbers_keepTheirWidth_andTheWordsStartAtOneEdge() async throws {
        let (bench, _, screen) = try await shownScreen()
        await eventually { self.code(bench) != nil }
        let long = steps.map { String(repeating: $0 + " ", count: 5) }
        var words: [UILabel] = []
        var numbers: [UILabel] = []
        for (step, text) in zip(steps, long) {
            let label = try XCTUnwrap(views(screen.view).compactMap { $0 as? UILabel }.first { $0.text == step }, step)
            let stack = try XCTUnwrap(label.superview as? UIStackView)
            let number = try XCTUnwrap(stack.arrangedSubviews.first as? UILabel)
            label.text = text
            words.append(label)
            numbers.append(number)
        }
        screen.view.setNeedsLayout()
        screen.view.layoutIfNeeded()
        for (label, number) in zip(words, numbers) {
            let lines = label.bounds.height / label.font.lineHeight
            XCTAssertGreaterThanOrEqual(lines, 2.5, "premise: \(label.text?.prefix(20) ?? "") wraps to three lines")
            let fitting = number.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)).width
            XCTAssertGreaterThanOrEqual(number.bounds.width, fitting - 0.5, "number \(number.text ?? "")")
        }
        let edges = Set(words.map { $0.convert($0.bounds, to: nil).minX.rounded() })
        XCTAssertEqual(edges.count, 1, "\(edges)")
    }

    func test_theColumn_standsFromItsTop_andLongWordsPushTheRowDown() async throws {
        func titleY(in screen: Screen) throws -> CGFloat {
            let title = try XCTUnwrap(views(screen.view).compactMap { $0 as? UILabel }.first { $0.text == "Set Up with Your Phone" })
            return title.convert(title.bounds, to: nil).minY
        }
        let (bench, _, screen) = try await shownScreen()
        await eventually { self.code(bench) != nil && self.words(in: screen.view).contains(self.code(bench)!.number) }
        let failing = PairingBench()
        failing.desk.failing = URLError(.timedOut)
        let (_, down) = try await shownScreen(failing)
        await eventually { self.row(of: down) == ["Try Again", "Set Up Here Instead"] }
        screen.view.layoutIfNeeded()
        down.view.layoutIfNeeded()
        XCTAssertEqual(try titleY(in: screen), try titleY(in: down), accuracy: 0.5)

        // Words three times as long: no label is cut, and the row stands under the column and the tile.
        let labels = views(screen.view).compactMap { $0 as? UILabel }
        for step in steps {
            let label = try XCTUnwrap(labels.first { $0.text == step }, step)
            label.text = String(repeating: step + " ", count: 3)
        }
        let line = try XCTUnwrap(labels.first { $0.text == "Waiting for your phone…" })
        line.text = String(repeating: "Waiting for your phone… ", count: 3)
        screen.view.setNeedsLayout()
        screen.view.layoutIfNeeded()
        let title = try XCTUnwrap(labels.first { $0.text == "Set Up with Your Phone" })
        let column = try XCTUnwrap(title.superview)
        for label in views(column).compactMap({ $0 as? UILabel }) where !label.isHidden && !(label.text ?? "").isEmpty {
            let needs = label.sizeThatFits(CGSize(width: label.bounds.width, height: .greatestFiniteMagnitude)).height
            XCTAssertGreaterThanOrEqual(label.bounds.height, needs - 0.5, "\(label.text?.prefix(30) ?? "") is cut")
        }
        let tile = try XCTUnwrap(views(screen.view).first {
            $0.accessibilityLabel == "QR code. Point a phone's camera at it to set up this Apple TV."
        })
        let buttons = try XCTUnwrap(views(screen.view).compactMap { $0 as? UIStackView }
            .first { $0.arrangedSubviews.contains { $0 is UIButton } })
        let rowTop = buttons.convert(buttons.bounds, to: nil).minY
        XCTAssertGreaterThanOrEqual(rowTop, column.convert(column.bounds, to: nil).maxY + 40 - 0.5)
        XCTAssertGreaterThanOrEqual(rowTop, tile.convert(tile.bounds, to: nil).maxY + 40 - 0.5)
    }

    func test_aTileWithNoCode_isFaint_andIsNoElementForVoiceOver() async throws {
        func tile(of screen: Screen) throws -> UIView {
            try XCTUnwrap(views(screen.view).first {
                $0.accessibilityLabel == "QR code. Point a phone's camera at it to set up this Apple TV."
            })
        }
        let (bench, _, screen) = try await shownScreen()
        await eventually { self.code(bench) != nil && self.row(of: screen).count == 2 }
        XCTAssertEqual(try tile(of: screen).alpha, 1)
        XCTAssertTrue(try tile(of: screen).isAccessibilityElement)

        // The service away.
        let failing = PairingBench()
        failing.desk.failing = URLError(.timedOut)
        let (_, down) = try await shownScreen(failing)
        await eventually { self.row(of: down) == ["Try Again", "Set Up Here Instead"] }
        XCTAssertEqual(try tile(of: down).alpha, 0.08, accuracy: 0.001)
        XCTAssertFalse(try tile(of: down).isAccessibilityElement)

        // Under the question.
        let asking = PairingBench()
        asking.stepping = true
        let (_, questioned) = try await shownScreen(asking)
        _ = try await asked(asking, on: questioned)
        XCTAssertEqual(try tile(of: questioned).alpha, 0.08, accuracy: 0.001)
        XCTAssertFalse(try tile(of: questioned).isAccessibilityElement)

        // A code the service no longer knows.
        let gone = PairingBench()
        gone.stepping = true
        let (_, dead) = try await shownScreen(gone)
        await eventually { self.code(gone) != nil }
        gone.desk.answer = { $0 == "take" ? (404, #"{"error":"unavailable"}"#) : nil }
        gone.step()
        await eventually { self.words(in: dead.view).contains("This code is no longer good.") }
        XCTAssertEqual(try tile(of: dead).alpha, 0.08, accuracy: 0.001)
        XCTAssertFalse(try tile(of: dead).isAccessibilityElement)
    }

    // MARK: the question

    func test_aSetupThatArrives_isAskedAbout_byServerAndUser() async throws {
        let (bench, _, screen) = try await shownScreen()
        let question = try await asked(bench, on: screen)
        let words = words(in: question)
        for word in ["Connect This Apple TV?", "Connect only if you were expecting this.", "Server", "jellyfin.example.com",
                     "User", "Pat", "Connect", "Don't Connect"] {
            XCTAssertTrue(words.contains(word), "no \(word): \(words)")
        }
        let pills = views(question).compactMap { $0 as? PopupPillButton }
            .sorted { $0.convert($0.bounds, to: nil).minY < $1.convert($1.bounds, to: nil).minY }
        XCTAssertEqual(pills.map { self.words(in: $0) }, [["Connect"], ["Don't Connect"]])
        await eventually { self.focusedPill(in: question) == ["Connect"] }
        XCTAssertEqual(focusedPill(in: question), ["Connect"])
        XCTAssertGreaterThan((UIFocusSystem.focusSystem(for: question)?.focusedItem as? UIView)?.bounds.width ?? 0, 0)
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
            question.window?.layoutIfNeeded()
            let stack = try XCTUnwrap(views(question).compactMap { $0 as? UIStackView }.first { $0.axis == .vertical })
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
                XCTAssertTrue(value.clipsToBounds, "\(value.text ?? "")")
            }
            XCTAssertEqual(Set(values.compactMap(\.text)), [address, username])
            let card = question
            XCTAssertTrue(try XCTUnwrap(question.window).bounds.contains(card.convert(card.bounds, to: nil)),
                          "\(card.convert(card.bounds, to: nil))")
        }
    }

    func test_aSetupWithSeerrAndLiveTV_isAskedAbout_withARowForEach() async throws {
        let (bench, _, screen) = try await shownScreen()
        let question = try await asked(bench, on: screen, json: PairingVectors.full)
        question.window?.layoutIfNeeded()
        let stack = try XCTUnwrap(views(question).compactMap { $0 as? UIStackView }.first { $0.axis == .vertical })
        XCTAssertEqual(stack.arrangedSubviews.count, 4)
        let detail = stack.arrangedSubviews[2]
        let rows = (detail as? UIStackView)?.arrangedSubviews ?? []
        XCTAssertEqual(rows.map { self.words(in: $0) },
                       [["Server", "jellyfin.example.com"], ["User", "Pat"], ["Seerr", "requests.example.com"],
                        ["Live TV", "http://tv.example.com:9191 as pat"]])
        XCTAssertEqual(rows.map(\.accessibilityLabel), ["Server", "User", "Seerr", "Live TV"])
        XCTAssertEqual(rows.last?.accessibilityValue, "http://tv.example.com:9191 as pat")
        // Every value starts past the widest label.
        let labels = views(detail).compactMap { $0 as? UILabel }
        let names = labels.filter { ["Server", "User", "Seerr", "Live TV"].contains($0.text) }
        XCTAssertEqual(names.count, 4)
        let column = names.map { $0.convert($0.bounds, to: detail).maxX }.max() ?? 0
        for value in labels where !names.contains(value) {
            XCTAssertGreaterThanOrEqual(value.convert(value.bounds, to: detail).minX, column, value.text ?? "")
        }
        let card = question
        XCTAssertTrue(try XCTUnwrap(question.window).bounds.contains(card.convert(card.bounds, to: nil)),
                      "\(card.convert(card.bounds, to: nil))")
    }

    func test_aLiveTVSourceWithNoLogin_isAskedAbout_byItsAddressAlone() async throws {
        let (bench, _, screen) = try await shownScreen()
        let json = #"{"v":1,"jellyfin":{"address":"jellyfin.example.com","username":"Pat","password":"pw"},"#
            + #""liveTV":{"address":"tv.example.com","username":"","password":""}}"#
        let question = try await asked(bench, on: screen, json: json)
        let words = words(in: question)
        XCTAssertTrue(words.contains("Live TV"), "\(words)")
        XCTAssertTrue(words.contains("tv.example.com"), "\(words)")
        XCTAssertFalse(words.contains("Seerr"), "\(words)")
    }

    // MARK: what was not added

    /// The card over `page` that is titled `title`, once it is on screen.
    private func notice(over page: UIViewController, titled title: String) async -> ConfirmationPopupViewController? {
        func card() -> ConfirmationPopupViewController? {
            guard let card = page.presentedViewController as? ConfirmationPopupViewController,
                  card.viewIfLoaded?.window != nil, words(in: card.view).contains(title) else { return nil }
            return card
        }
        await eventually { card() != nil }
        return card()
    }

    func test_aPartThatWasNotAdded_isSaidOnACard_beforeTheScreenIsLeft() async throws {
        let (bench, _, screen) = try await shownScreen()
        bench.seerrFails = RemediaSeerrError.unreachable
        var connected = 0
        screen.onConnected = { connected += 1 }
        try await press("Connect", in: asked(bench, on: screen, json: PairingVectors.full))
        let found = await notice(over: screen, titled: "Seerr Wasn't Connected")
        let card = try XCTUnwrap(found)
        let words = words(in: card.view)
        XCTAssertTrue(words.contains("This Apple TV is signed in to Jellyfin. Add the rest in Settings."), "\(words)")
        XCTAssertEqual(views(card.view).compactMap { $0 as? PopupPillButton }.map { self.words(in: $0) }, [["OK"]])
        await aMoment()
        XCTAssertEqual(connected, 0, "the screen was left before the card was answered")
        XCTAssertEqual(bench.signIns.count, 1)
        XCTAssertEqual(bench.liveTVs.count, 1)
        try press("OK", in: card)
        await eventually { connected == 1 }
        await aMoment()
        XCTAssertEqual(connected, 1)
    }

    func test_aPartThatCouldNotBeRead_hasNoRow_andIsSaidOnTheCard_afterTheSignIn() async throws {
        let (bench, _, screen) = try await shownScreen()
        var connected = 0
        screen.onConnected = { connected += 1 }
        let object: [String: Any] = [
            "v": 1, "jellyfin": ["address": "jellyfin.example.com", "username": "Pat", "password": "correct horse battery"],
            "seerr": ["address": "requests.example.com:5O55"],
            "liveTV": ["address": "http://tv.example.com:9191", "username": "pat", "password": "xc pass"]]
        let json = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
        let question = try await asked(bench, on: screen, json: json)
        question.window?.layoutIfNeeded()
        let stack = try XCTUnwrap(views(question).compactMap { $0 as? UIStackView }.first { $0.axis == .vertical })
        let rows = (stack.arrangedSubviews[2] as? UIStackView)?.arrangedSubviews ?? []
        // Nothing is shown of an address that could not be read: nothing of it is asked.
        XCTAssertEqual(rows.map(\.accessibilityLabel), ["Server", "User", "Live TV"])
        XCTAssertFalse(words(in: question).contains { $0.contains("requests") }, "\(words(in: question))")
        try press("Connect", in: question)
        let found = await notice(over: screen, titled: "Seerr Wasn't Connected")
        let card = try XCTUnwrap(found)
        XCTAssertEqual(bench.signIns.count, 1)
        XCTAssertTrue(bench.seerrs.isEmpty)
        XCTAssertEqual(bench.liveTVs.count, 1)
        try press("OK", in: card)
        await eventually { connected == 1 }
        XCTAssertEqual(connected, 1)
    }

    func test_theQuestion_withEveryRowAsLongAsTheRulesAllow_standsWholeOnTheScreen() async throws {
        // The widest letters a name can hold, and hosts of the widest an address can.
        let host = { (first: String) in first + String(repeating: "m", count: 286) + ".example" }
        let name = String(repeating: "\u{9F8D}", count: 100)
        for hosts in [[host("a"), host("b"), host("c")], ["jellyfin.example.com", "requests.example.com", "tv.example.com"]] {
            let object: [String: Any] = [
                "v": 1, "jellyfin": ["address": hosts[0], "username": name, "password": "pw"],
                "seerr": ["address": hosts[1]],
                "liveTV": ["address": hosts[2], "username": name, "password": "pw"]]
            let json = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
            let premise = try XCTUnwrap(RemediaPairing.setup(from: json), "premise: the rules allow this package")
            XCTAssertNil(premise.unread, "premise: every part is one the rules allow")
            XCTAssertNotNil(premise.seerr)
            XCTAssertNotNil(premise.liveTV)
            let (bench, _, screen) = try await shownScreen()
            let question = try await asked(bench, on: screen, json: json)
            question.window?.layoutIfNeeded()
            let card = question
            let frame = card.convert(card.bounds, to: nil)
            XCTAssertTrue(try XCTUnwrap(question.window).bounds.contains(frame), "the card is taller than the screen: \(frame)")
            let stack = try XCTUnwrap(views(question).compactMap { $0 as? UIStackView }.first { $0.axis == .vertical })
            let rows = (stack.arrangedSubviews[2] as? UIStackView)?.arrangedSubviews ?? []
            XCTAssertEqual(rows.count, 4)
            // No value is cut: each label is as tall as its words need at its width.
            for value in rows.compactMap({ self.views($0).compactMap { $0 as? UILabel }.last }) {
                let needs = value.sizeThatFits(CGSize(width: value.bounds.width, height: .greatestFiniteMagnitude)).height
                XCTAssertLessThanOrEqual(needs, value.bounds.height + 1, "\((value.text ?? "").prefix(12)) is cut")
                XCTAssertEqual(value.numberOfLines, 0)
            }
        }
    }

    func test_aSetupOfOrdinaryLength_isAskedAboutInTheTypeItAlwaysHad() async throws {
        let (bench, _, screen) = try await shownScreen()
        let question = try await asked(bench, on: screen, json: PairingVectors.full)
        question.window?.layoutIfNeeded()
        let stack = try XCTUnwrap(views(question).compactMap { $0 as? UIStackView }.first { $0.axis == .vertical })
        let labels = views(stack.arrangedSubviews[2]).compactMap { $0 as? UILabel }
        XCTAssertEqual(labels.count, 8)
        XCTAssertEqual(Set(labels.map(\.font.pointSize)), [24])
    }

    func test_theCard_namesWhatWasNotAdded_andMenuAnswersItToo() async throws {
        for (seerr, title) in [(false, "Live TV Wasn't Added"), (true, "Seerr and Live TV Weren't Added")] {
            let (bench, _, screen) = try await shownScreen()
            if seerr { bench.seerrFails = RemediaSeerrError.needsPassword }
            bench.liveTVFails = LiveTVConnectError.source("No")
            var connected = 0
            screen.onConnected = { connected += 1 }
            try await press("Connect", in: asked(bench, on: screen, json: PairingVectors.full))
            let found = await notice(over: screen, titled: title)
            let card = try XCTUnwrap(found, title)
            try menu(on: card)
            await eventually { connected == 1 }
            XCTAssertEqual(connected, 1, title)
        }
    }

    func test_withEverythingAdded_thereIsNoCard() async throws {
        let (bench, _, screen) = try await shownScreen()
        var connected = 0
        screen.onConnected = { connected += 1 }
        try await press("Connect", in: asked(bench, on: screen, json: PairingVectors.full))
        await eventually { connected == 1 }
        XCTAssertEqual(connected, 1)
        XCTAssertNil(screen.presentedViewController)
        XCTAssertEqual(bench.seerrs.count, 1)
        XCTAssertEqual(bench.liveTVs.count, 1)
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
        let (bench, session, screen) = try await shownScreen()
        _ = try await asked(bench, on: screen)
        // Menu on a screen presented full screen: UIKit dismisses it.
        screen.presentingViewController?.dismiss(animated: false)
        await eventually { screen.viewIfLoaded?.window == nil }
        XCTAssertNil(screen.viewIfLoaded?.window)
        await aMoment()
        XCTAssertNotNil(bench.kept?.setup)
        XCTAssertTrue(bench.signIns.isEmpty)
        XCTAssertFalse(bench.desk.isClosed)
        // Opened again, the card is turned over at once to what was kept.
        let again = Screen(session: session)
        try await show(again)
        let back = try await turned(again)
        XCTAssertTrue(words(in: back).contains("jellyfin.example.com"), "\(words(in: back))")
    }

    // MARK: the card turns over

    func test_aSetupThatArrives_turnsTheCardOver_inPlace_withNothingPresented() async throws {
        let (bench, _, screen) = try await shownScreen()
        await eventually { self.code(bench) != nil }
        screen.view.layoutIfNeeded()
        let front = screen.card.convert(screen.card.bounds, to: nil)
        XCTAssertTrue(screen.cardBack.isHidden, "the question shows before a setup arrived")
        let back = try await asked(bench, on: screen)
        screen.view.layoutIfNeeded()
        let turned = back.convert(back.bounds, to: nil)
        XCTAssertNil(screen.presentedViewController, "the question was presented over the screen")
        XCTAssertEqual(turned.minX, front.minX, accuracy: 0.5)
        XCTAssertEqual(turned.minY, front.minY, accuracy: 0.5)
        XCTAssertEqual(turned.width, front.width, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(turned.height, front.height - 0.5)
        XCTAssertTrue(screen.qrFace.isHidden, "the code still shows on the card's back")
        await eventually { self.focusedPill(in: back) == ["Connect"] }
        XCTAssertEqual(focusedPill(in: back), ["Connect"])
        XCTAssertTrue(row(of: screen).isEmpty, "\(row(of: screen))")
        screen.view.layoutIfNeeded()
        XCTAssertEqual(views(screen.view).filter { !$0.isHidden && $0.hasAmbiguousLayout }.map { "\(type(of: $0)) \($0.frame)" }, [], "a view of the turned card has no one place")
    }

    func test_theCard_turnsOver_withAFlip_butWithReduceMotion_isChangedInPlace() async throws {
        for reduced in [false, true] {
            let was = RemediaMotion.isReduced
            RemediaMotion.isReduced = { reduced }
            defer { RemediaMotion.isReduced = was }
            let (bench, _, screen) = try await shownScreen()
            await eventually { self.code(bench) != nil }
            bench.desk.put(try PairingLock.seal(package(), to: try XCTUnwrap(code(bench)).publicKey))
            bench.step()
            await eventually { !screen.cardBack.isHidden }
            let keys = screen.card.layer.animationKeys() ?? []
            if reduced {
                XCTAssertTrue(keys.isEmpty, "with Reduce Motion the card moved: \(keys)")
            } else {
                XCTAssertFalse(keys.isEmpty, "the card did not turn over")
            }
            _ = try await turned(screen)
            await eventually { self.focusedPill(in: screen.cardBack) == ["Connect"] }
            XCTAssertEqual(focusedPill(in: screen.cardBack), ["Connect"], "reduced: \(reduced)")
        }
    }

    func test_theSignIn_startsOnlyOnSelect_andTheTickShowsOnlyOnceItSucceeds() async throws {
        let (bench, _, screen) = try await shownScreen()
        bench.signInHeld = true
        var connected = 0
        screen.onConnected = { connected += 1 }
        let back = try await asked(bench, on: screen)
        await aMoment()
        XCTAssertTrue(bench.signIns.isEmpty, "it connected before Select")
        XCTAssertTrue(screen.tick.isHidden)
        try press("Connect", in: back)
        await eventually { bench.signIns.count == 1 }
        await aMoment()
        XCTAssertTrue(screen.tick.isHidden, "the tick shows while it still connects")
        XCTAssertFalse(screen.cardBack.isHidden)
        bench.signInHeld = false
        await eventually { !screen.tick.isHidden }
        XCTAssertFalse(screen.tick.isHidden)
        XCTAssertEqual(row(of: screen), [], "a button stood under the tick, to be pressed by mistake")
        await eventually { connected == 1 }
        XCTAssertEqual(connected, 1)
    }

    func test_aSignInThatFails_turnsTheCardBack_withTheErrorAndTryAgain() async throws {
        let (bench, _, screen) = try await shownScreen()
        bench.signInFails = MediaProviderError.unauthorized
        let back = try await asked(bench, on: screen)
        try press("Connect", in: back)
        await eventually { screen.cardBack.isHidden }
        XCTAssertTrue(screen.cardBack.isHidden, "the card stayed turned over")
        XCTAssertFalse(screen.qrFace.isHidden)
        XCTAssertTrue(screen.tick.isHidden)
        await eventually { self.row(of: screen).contains("Try Again") }
        XCTAssertTrue(row(of: screen).contains("Try Again"), "\(row(of: screen))")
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

    // MARK: the card on the first screen

    func test_theFirstScreen_offersThePhonesCard_afterJellyfin_andFocusStaysOnJellyfin() async {
        let bench = PairingBench()
        offered { bench.session() }
        let landing = SetupLandingViewController()
        landing.loadViewIfNeeded()
        XCTAssertEqual(titles(in: landing.view), ["Jellyfin", "QR Code"])
        XCTAssertEqual(prompt(phoneCard(in: landing.view)), "Set Up with Your Phone")
        XCTAssertEqual((landing.preferredFocusEnvironments.first as? UIButton)?.configuration?.title, "Jellyfin")
        await aMoment()
        XCTAssertTrue(bench.desk.asked.isEmpty, "\(bench.desk.asked.map(\.name))")
    }

    func test_whereItIsNotOffered_theFirstScreenIsAsItWas() async {
        let bench = PairingBench()
        let made = offered(false) { bench.session() }
        let landing = SetupLandingViewController()
        landing.loadViewIfNeeded()
        XCTAssertEqual(titles(in: landing.view), ["Jellyfin"])
        await aMoment()
        XCTAssertTrue(bench.desk.asked.isEmpty)
        XCTAssertEqual(made(), 0)
    }

    func test_withSomebodySignedIn_thereIsNoCard() async throws {
        let bench = PairingBench()
        offered { bench.session() }
        try await signedIn()
        let (_, row) = try onAPage()
        let offer = RemediaPairingOffer(on: UIViewController(), card: phoneCard(), cards: row, setUpHere: {}, done: {})
        XCTAssertTrue(row.arrangedSubviews.isEmpty)
        XCTAssertNil(offer.focus)
    }

    func test_theCardsLine_followsWhatIsKept_andAReadySetupTakesFocus() async throws {
        let waiting = PairingBench()
        try await codeKept(waiting)
        offered { waiting.session() }
        let first = SetupLandingViewController()
        first.loadViewIfNeeded()
        XCTAssertEqual(prompt(phoneCard(in: first.view)), "Waiting for Setup")
        XCTAssertEqual((first.preferredFocusEnvironments.first as? UIButton)?.configuration?.title, "Jellyfin")

        let ready = PairingBench()
        try await codeKept(ready, ready: true)
        offered { ready.session() }
        let second = SetupLandingViewController()
        second.loadViewIfNeeded()
        XCTAssertEqual(prompt(phoneCard(in: second.view)), "Ready to Connect")
        XCTAssertEqual((second.preferredFocusEnvironments.first as? UIButton)?.configuration?.title, "QR Code")
    }

    func test_choosingTheCard_showsTheCodesScreen() async throws {
        let bench = PairingBench()
        bench.stepping = true
        offered { bench.session() }
        let (page, row) = try onAPage()
        let card = phoneCard()
        let offer = RemediaPairingOffer(on: page, card: card, cards: row, setUpHere: {}, done: {})
        card.sendActions(for: .primaryActionTriggered)
        await eventually { page.presentedViewController is RemediaPairingViewController }
        XCTAssertTrue(page.presentedViewController is RemediaPairingViewController)
        XCTAssertEqual(page.presentedViewController?.modalPresentationStyle, .fullScreen)
        withExtendedLifetime(offer) {}
    }

    func test_aLookWhenTheAppComesToTheFront_findsASetupThatArrived() async throws {
        let bench = PairingBench()
        let code = try await codeKept(bench)
        offered { bench.session() }
        let (page, row) = try onAPage()
        let card = phoneCard()
        let offer = RemediaPairingOffer(on: page, card: card, cards: row, setUpHere: {}, done: {})
        await eventually { bench.desk.asked.contains { $0.name == "take" } }
        XCTAssertEqual(prompt(card), "Waiting for Setup")
        bench.desk.put(try PairingLock.seal(package(), to: code.publicKey))
        let before = bench.desk.asked.filter { $0.name == "take" }.count
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        await eventually { self.prompt(card) == "Ready to Connect" }
        XCTAssertEqual(prompt(card), "Ready to Connect")
        XCTAssertGreaterThan(bench.desk.asked.filter { $0.name == "take" }.count, before)
        XCTAssertTrue(offer.focus === card)
    }

    func test_aSetupThatArrivesWhileTheFirstScreenIsUp_asksForFocus_once() async throws {
        let bench = PairingBench()
        let code = try await codeKept(bench)
        offered { bench.session() }
        let page = FocusCountingPage()
        let (_, row) = try onAPage(page)
        let card = phoneCard()
        let offer = RemediaPairingOffer(on: page, card: card, cards: row, setUpHere: {}, done: {})
        let takes = { bench.desk.asked.filter { $0.name == "take" }.count }
        await eventually { takes() == 1 }
        await aMoment()
        XCTAssertEqual(prompt(card), "Waiting for Setup")
        let before = page.focusUpdates
        bench.desk.put(try PairingLock.seal(package(), to: code.publicKey))
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        await eventually { self.prompt(card) == "Ready to Connect" }
        XCTAssertEqual(prompt(card), "Ready to Connect")
        XCTAssertEqual(page.focusUpdates, before + 1)
        XCTAssertTrue(offer.focus === card)

        // A look that brings nothing new asks for none.
        let looked = takes()
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        await eventually { takes() > looked }
        await aMoment()
        XCTAssertGreaterThan(takes(), looked)
        XCTAssertEqual(page.focusUpdates, before + 1)
    }

    func test_connectFromTheCard_leavesTheFirstScreen() async throws {
        let bench = PairingBench()
        bench.stepping = true
        try await codeKept(bench, ready: true)
        offered { bench.session() }
        let (page, row) = try onAPage()
        let card = phoneCard()
        var done = 0
        let offer = RemediaPairingOffer(on: page, card: card, cards: row, setUpHere: {}, done: { done += 1 })
        card.sendActions(for: .primaryActionTriggered)
        let question = try await questionOver(page)
        try press("Connect", in: question)
        await eventually { done == 1 && page.presentedViewController == nil }
        await aMoment()
        XCTAssertEqual(done, 1)
        XCTAssertNil(page.presentedViewController)
        XCTAssertEqual(bench.signIns.count, 1)
        withExtendedLifetime(offer) {}
    }

    func test_setUpHereInstead_closesTheScreen_thenOpensTheOtherWay() async throws {
        let bench = PairingBench()
        bench.stepping = true
        offered { bench.session() }
        let (page, row) = try onAPage()
        let card = phoneCard()
        var setUpHere = 0
        var wasUp = true
        let offer = RemediaPairingOffer(on: page, card: card, cards: row, setUpHere: {
            setUpHere += 1
            wasUp = page.presentedViewController != nil
        }, done: {})
        card.sendActions(for: .primaryActionTriggered)
        await eventually { page.presentedViewController is RemediaPairingViewController }
        let screen = try XCTUnwrap(page.presentedViewController as? RemediaPairingViewController)
        await eventually { bench.kept?.code != nil && self.row(of: screen).count == 2 }
        try button("Set Up Here Instead", in: screen).sendActions(for: .primaryActionTriggered)
        await eventually { setUpHere == 1 }
        await aMoment()
        XCTAssertEqual(setUpHere, 1)
        XCTAssertFalse(wasUp, "set up here began before the screen was dismissed")
        XCTAssertNil(page.presentedViewController)
        XCTAssertNotNil(bench.kept?.code)
        withExtendedLifetime(offer) {}
    }

    func test_aSignInAnotherWay_takesTheCardAway_andDeletesWhatWasKept() async throws {
        let bench = PairingBench()
        try await codeKeptInTheKeychain(bench)
        offered { RemediaPairingSession(service: bench.desk.service, store: .keychain) }
        let (page, row) = try onAPage()
        let card = phoneCard()
        let offer = RemediaPairingOffer(on: page, card: card, cards: row, setUpHere: {}, done: {})
        XCTAssertTrue(row.arrangedSubviews.contains(card), "premise: the card is on the row")
        try await signedIn()
        await eventually { card.superview == nil }
        XCTAssertFalse(row.arrangedSubviews.contains(card))
        XCTAssertNil(card.superview)
        XCTAssertNil(RemediaPairingSession.Store.keychain.load())
        XCTAssertNil(offer.focus)
    }

    func test_aSignInAnotherWay_closesTheCodeThatWaited_once() async throws {
        let bench = PairingBench()
        try await codeKeptInTheKeychain(bench)
        pairingWithNoSession(closesAt: bench.desk)
        offered { RemediaPairingSession(service: bench.desk.service, store: .keychain) }
        let (page, row) = try onAPage()
        let card = phoneCard()
        let offer = RemediaPairingOffer(on: page, card: card, cards: row, setUpHere: {}, done: {})
        try await signedIn()
        await eventually { card.superview == nil && bench.desk.isClosed }
        XCTAssertNil(card.superview)
        XCTAssertTrue(bench.desk.isClosed)
        // The read of the servers that follows a sign-in finds nothing kept, and asks nothing.
        RemediaPairingSession.tidy(signedIn: true)
        await aMoment()
        XCTAssertEqual(bench.desk.asked.filter { $0.name == "close" }.count, 1)
        withExtendedLifetime(offer) {}
    }

    func test_afterTheCardWasTakenAway_aWriteToTheSettings_asksForNoFocusUpdate() async throws {
        let bench = PairingBench()
        offered { bench.session() }
        let page = FocusCountingPage()
        let (_, row) = try onAPage(page)
        let card = phoneCard()
        let offer = RemediaPairingOffer(on: page, card: card, cards: row, setUpHere: {}, done: {})
        try await signedIn()
        await eventually { card.superview == nil }
        XCTAssertNil(card.superview, "premise: the sign-in took the card away")
        let asked = page.focusUpdates
        let scratch = "remediaPairingOfferTests.scratch"
        addTeardownBlock { @MainActor in UserDefaults.standard.removeObject(forKey: scratch) }
        UserDefaults.standard.set(1, forKey: scratch)
        await aMoment()
        XCTAssertEqual(page.focusUpdates, asked)
        withExtendedLifetime(offer) {}
    }

    func test_aCardPutInFront_leavesThePhonesCardLast() throws {
        let bench = PairingBench()
        offered { bench.session() }
        let (page, row) = try onAPage()
        row.addArrangedSubview(UIButton(configuration: titled("Jellyfin")))
        let offer = RemediaPairingOffer(on: page, card: phoneCard(), cards: row, setUpHere: {}, done: {})
        row.insertArrangedSubview(UIButton(configuration: titled("iCloud")), at: 0)
        XCTAssertEqual(row.arrangedSubviews.compactMap { ($0 as? UIButton)?.configuration?.title }, ["iCloud", "Jellyfin", "QR Code"])
        withExtendedLifetime(offer) {}
    }

    func test_aSignInThatLandsAfterTheScreenWasClosed_leavesTheFirstScreen() async throws {
        let bench = PairingBench()
        bench.stepping = true
        bench.signInHeld = true
        try await codeKept(bench, ready: true)
        offered { bench.session() }
        let (page, row) = try onAPage()
        let card = phoneCard()
        var done = 0
        let offer = RemediaPairingOffer(on: page, card: card, cards: row, setUpHere: {}, done: { done += 1 })
        card.sendActions(for: .primaryActionTriggered)
        let screen = try XCTUnwrap(page.presentedViewController as? RemediaPairingViewController)
        try press("Connect", in: try await questionOver(page))
        await eventually { bench.signIns.count == 1 }
        await eventually { screen.presentedViewController == nil }
        screen.dismiss(animated: false)
        await eventually { page.presentedViewController == nil && screen.viewIfLoaded?.window == nil }
        await aMoment()
        XCTAssertNil(page.presentedViewController)
        XCTAssertEqual(done, 0)
        bench.signInHeld = false
        await eventually { done == 1 }
        await aMoment()
        XCTAssertEqual(done, 1)
        withExtendedLifetime(offer) {}
    }

    func test_aSignInThatFailsAfterTheScreenWasClosed_putsTheCardBackToWaiting() async throws {
        let bench = PairingBench()
        bench.stepping = true
        bench.signInHeld = true
        bench.signInFails = MediaProviderError.unauthorized
        try await codeKept(bench, ready: true)
        offered { bench.session() }
        let (page, row) = try onAPage()
        let card = phoneCard()
        var done = 0
        let offer = RemediaPairingOffer(on: page, card: card, cards: row, setUpHere: {}, done: { done += 1 })
        card.sendActions(for: .primaryActionTriggered)
        let screen = try XCTUnwrap(page.presentedViewController as? RemediaPairingViewController)
        try press("Connect", in: try await questionOver(page))
        await eventually { bench.signIns.count == 1 }
        await eventually { screen.presentedViewController == nil }
        screen.dismiss(animated: false)
        await eventually { page.presentedViewController == nil && screen.viewIfLoaded?.window == nil }
        bench.signInHeld = false
        await eventually { self.prompt(card) == "Waiting for Setup" }
        await aMoment()
        XCTAssertEqual(prompt(card), "Waiting for Setup")
        XCTAssertNil(offer.focus)
        XCTAssertEqual(done, 0)
    }

    func test_aPartNotAdded_afterTheScreenWasClosed_isSaidOverTheFirstScreen_beforeItIsLeft() async throws {
        let bench = PairingBench()
        bench.stepping = true
        bench.signInHeld = true
        bench.liveTVFails = LiveTVConnectError.source("No")
        try await codeKept(bench, ready: true, json: PairingVectors.full)
        offered { bench.session() }
        let (page, row) = try onAPage()
        let card = phoneCard()
        var done = 0
        let offer = RemediaPairingOffer(on: page, card: card, cards: row, setUpHere: {}, done: { done += 1 })
        card.sendActions(for: .primaryActionTriggered)
        let screen = try XCTUnwrap(page.presentedViewController as? RemediaPairingViewController)
        try press("Connect", in: try await questionOver(page))
        await eventually { bench.signIns.count == 1 }
        await eventually { screen.presentedViewController == nil }
        screen.dismiss(animated: false)
        await eventually { page.presentedViewController == nil && screen.viewIfLoaded?.window == nil }
        bench.signInHeld = false
        let found = await notice(over: page, titled: "Live TV Wasn't Added")
        let said = try XCTUnwrap(found)
        await aMoment()
        XCTAssertEqual(done, 0, "the first screen was left before the card was answered")
        try press("OK", in: said)
        await eventually { done == 1 }
        await aMoment()
        XCTAssertEqual(done, 1)
        withExtendedLifetime(offer) {}
    }

    func test_aPartNotAdded_whenTheSignInLandsWhileTheScreenIsClosing_isSaidOverTheFirstScreen() async throws {
        let bench = PairingBench()
        bench.stepping = true
        bench.signInHeld = true
        bench.seerrFails = RemediaSeerrError.unreachable
        try await codeKept(bench, ready: true, json: PairingVectors.full)
        var made: RemediaPairingSession?
        offered {
            let session = bench.session()
            made = session
            return session
        }
        let (page, row) = try onAPage()
        let card = phoneCard()
        var done = 0
        let offer = RemediaPairingOffer(on: page, card: card, cards: row, setUpHere: {}, done: { done += 1 })
        card.sendActions(for: .primaryActionTriggered)
        let screen = try XCTUnwrap(page.presentedViewController as? RemediaPairingViewController)
        try press("Connect", in: try await questionOver(page))
        await eventually { bench.signIns.count == 1 }
        await eventually { screen.presentedViewController == nil }
        // Menu while it connects: the screen is on its way out, by its animation, as the sign-in lands.
        screen.dismiss(animated: true)
        bench.signInHeld = false
        let session = try XCTUnwrap(made)
        await eventually(within: 2) { session.state == .connected }
        XCTAssertEqual(session.state, .connected)
        XCTAssertTrue(page.presentedViewController === screen, "premise: the sign-in landed while the screen was still closing")
        let found = await notice(over: page, titled: "Seerr Wasn't Connected")
        let said = try XCTUnwrap(found)
        await aMoment()
        XCTAssertEqual(done, 0, "the first screen was left before the card was answered")
        try press("OK", in: said)
        await eventually { done == 1 }
        await aMoment()
        XCTAssertEqual(done, 1)
        withExtendedLifetime(offer) {}
    }

    func test_aPartNotAdded_isSaidOnce_whenConnectedFromTheCard() async throws {
        let bench = PairingBench()
        bench.stepping = true
        bench.seerrFails = RemediaSeerrError.unreachable
        try await codeKept(bench, ready: true, json: PairingVectors.full)
        offered { bench.session() }
        let (page, row) = try onAPage()
        let card = phoneCard()
        var done = 0
        let offer = RemediaPairingOffer(on: page, card: card, cards: row, setUpHere: {}, done: { done += 1 })
        card.sendActions(for: .primaryActionTriggered)
        let screen = try XCTUnwrap(page.presentedViewController as? RemediaPairingViewController)
        try press("Connect", in: try await questionOver(page))
        let found = await notice(over: screen, titled: "Seerr Wasn't Connected")
        try press("OK", in: try XCTUnwrap(found))
        await eventually { done == 1 && page.presentedViewController == nil }
        await aMoment()
        XCTAssertEqual(done, 1)
        XCTAssertNil(page.presentedViewController, "it was said a second time, over the first screen")
        withExtendedLifetime(offer) {}
    }

    func test_aSignInAnotherWay_madeWhileTheScreenIsUp_isSettledWhenItCloses() async throws {
        let bench = PairingBench()
        try await codeKeptInTheKeychain(bench)
        // Never looks by itself: a sleep that returns only when it is cancelled.
        offered { RemediaPairingSession(service: bench.desk.service, store: .keychain,
                                        sleep: { _ in try await Task.sleep(for: .seconds(86_400)) }) }
        let (page, row) = try onAPage()
        let card = phoneCard()
        let offer = RemediaPairingOffer(on: page, card: card, cards: row, setUpHere: {}, done: {})
        card.sendActions(for: .primaryActionTriggered)
        await eventually { page.presentedViewController is RemediaPairingViewController }
        let screen = try XCTUnwrap(page.presentedViewController as? RemediaPairingViewController)
        await eventually { screen.viewIfLoaded?.window != nil }
        try await signedIn()
        await aMoment()
        XCTAssertTrue(row.arrangedSubviews.contains(card), "the card was settled while its screen was up")
        screen.dismiss(animated: false)
        await eventually { card.superview == nil }
        XCTAssertFalse(row.arrangedSubviews.contains(card))
        XCTAssertNil(RemediaPairingSession.Store.keychain.load())
        withExtendedLifetime(offer) {}
    }

    func test_aSignInFromThePhone_thatLandsUnderAnotherScreen_drawsTheFirstScreensCardsAgain() async throws {
        let (landing, other, left) = try await signedInUnderAnotherScreen()
        XCTAssertEqual(prompt(firstScreenButton("Jellyfin", on: landing)), "✓ Den")
        XCTAssertEqual(firstScreenButton("Start Watching", on: landing)?.isEnabled, true)
        XCTAssertNil(phoneCard(in: landing.view), "the phone's card is still on the first screen")
        XCTAssertTrue(landing.presentedViewController === other, "the other screen was closed")
        XCTAssertEqual(left(), 0)
    }

    func test_afterASignInThatLandedUnderAnotherScreen_theFirstScreenStaysUntilItIsLeft() async throws {
        let (landing, other, left) = try await signedInUnderAnotherScreen()
        other.dismiss(animated: false)
        await eventually { landing.presentedViewController == nil }
        // The card hears every later write to the settings.
        let scratch = "remediaPairingOfferTests.scratch"
        addTeardownBlock { @MainActor in UserDefaults.standard.removeObject(forKey: scratch) }
        UserDefaults.standard.set(1, forKey: scratch)
        await aMoment()
        XCTAssertEqual(left(), 0, "the first screen left by itself")
    }

    func test_theFirstScreenSaysWhoIsSignedIn_whileTheRestIsStillBeingAdded_afterTheScreenWasClosed() async throws {
        let bench = PairingBench()
        bench.stepping = true
        bench.signInHeld = true
        bench.extrasHeld = true
        bench.liveTVFails = LiveTVConnectError.source("No")
        try await codeKept(bench, ready: true, json: PairingVectors.full)
        offered { bench.session() }
        let landing = SetupLandingViewController()
        var left = 0
        landing.onDone = { left += 1 }
        _ = try onAPage(landing)
        try XCTUnwrap(phoneCard(in: landing.view)).sendActions(for: .primaryActionTriggered)
        let screen = try XCTUnwrap(landing.presentedViewController as? RemediaPairingViewController)
        try press("Connect", in: try await questionOver(landing))
        await eventually { bench.signIns.count == 1 }
        XCTAssertEqual(prompt(firstScreenButton("Jellyfin", on: landing)), "Sign In", "premise: nobody is signed in yet")
        // As the app's own sign-in: the account is kept before the sign-in returns.
        try await signedIn()
        bench.signedIn = true
        bench.signInHeld = false
        await eventually { bench.liveTVs.count == 1 }
        await eventually { screen.presentedViewController == nil }
        // Back while it says Connecting…: somebody is signed in, and the rest is still being added.
        screen.dismiss(animated: false)
        await eventually { landing.presentedViewController == nil && screen.viewIfLoaded?.window == nil }
        await aMoment()
        XCTAssertEqual(prompt(firstScreenButton("Jellyfin", on: landing)), "✓ Den")
        XCTAssertEqual(firstScreenButton("Start Watching", on: landing)?.isEnabled, true)
        XCTAssertNil(phoneCard(in: landing.view), "the phone's card is still on the first screen")
        XCTAssertEqual(left, 0, "the first screen was left while the rest was still being added")
        bench.extrasHeld = false
        let found = await notice(over: landing, titled: "Live TV Wasn't Added")
        let said = try XCTUnwrap(found)
        XCTAssertEqual(left, 0, "the first screen was left before the card was answered")
        try press("OK", in: said)
        await eventually { left == 1 }
        await aMoment()
        XCTAssertEqual(left, 1)
    }

    /// The first screen once the phone's sign-in has landed under another screen: Connect was chosen, the
    /// code's screen was closed while it connected, and another screen was opened over the first screen.
    /// Returns the first screen, that other screen, and how often the first screen was left.
    private func signedInUnderAnotherScreen() async throws -> (SetupLandingViewController, UIViewController, () -> Int) {
        let bench = PairingBench()
        bench.stepping = true
        bench.signInHeld = true
        try await codeKept(bench, ready: true)
        offered { bench.session() }
        let landing = SetupLandingViewController()
        var left = 0
        landing.onDone = { left += 1 }
        _ = try onAPage(landing)
        try XCTUnwrap(phoneCard(in: landing.view)).sendActions(for: .primaryActionTriggered)
        let screen = try XCTUnwrap(landing.presentedViewController as? RemediaPairingViewController)
        try press("Connect", in: try await questionOver(landing))
        await eventually { bench.signIns.count == 1 }
        await eventually { screen.presentedViewController == nil }
        screen.dismiss(animated: false)
        await eventually { landing.presentedViewController == nil && screen.viewIfLoaded?.window == nil }
        let other = UIViewController()
        other.modalPresentationStyle = .fullScreen
        landing.present(other, animated: false)
        await eventually { other.viewIfLoaded?.window != nil }
        XCTAssertEqual(prompt(firstScreenButton("Jellyfin", on: landing)), "Sign In", "premise: nobody is signed in yet")
        XCTAssertEqual(firstScreenButton("Start Watching", on: landing)?.isEnabled, false, "premise")
        // As the app's own sign-in: the account is kept before the sign-in returns.
        try await signedIn()
        bench.signedIn = true
        bench.signInHeld = false
        await eventually { bench.kept == nil }
        await aMoment()
        return (landing, other, { left })
    }

    // MARK: the card's helpers

    /// Offers the card for this test, with sessions made by `make`. Returns how many were made.
    @discardableResult
    private func offered(_ isOffered: Bool = true, _ make: @escaping () -> RemediaPairingSession) -> () -> Int {
        let wasOffered = RemediaPairingOffer.isOffered, wasMade = RemediaPairingOffer.makeSession
        var made = 0
        RemediaPairingOffer.isOffered = { isOffered }
        RemediaPairingOffer.makeSession = { made += 1; return make() }
        addTeardownBlock { @MainActor in
            RemediaPairingOffer.isOffered = wasOffered
            RemediaPairingOffer.makeSession = wasMade
        }
        return { made }
    }

    /// A code the desk said yes to, kept by the bench; with an untried setup when `ready`.
    @discardableResult
    private func codeKept(_ bench: PairingBench, ready: Bool = false, json: String? = nil) async throws -> RemediaPairing.Code {
        let code = RemediaPairing.Code()
        _ = try await bench.desk.service.open(code)
        let setup = ready ? RemediaPairing.setup(from: json ?? package()) : nil
        bench.kept = .init(code: code, setup: setup, opened: bench.clock, deadline: bench.clock.addingTimeInterval(3600))
        return code
    }

    /// A code the desk said yes to, kept in the Keychain as the app keeps one.
    private func codeKeptInTheKeychain(_ bench: PairingBench) async throws {
        let code = RemediaPairing.Code()
        _ = try await bench.desk.service.open(code)
        let now = Date()
        XCTAssertTrue(RemediaPairingSession.Store.keychain.save(.init(code: code, opened: now, deadline: now.addingTimeInterval(3600))))
    }

    /// A Jellyfin sign-in as the app keeps one, with no server asked, put back after the test.
    private func signedIn() async throws {
        let account = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "pairing-tests",
                                              serverName: "Den", userID: "u1", userName: "alex")
        let scope = CredentialScope.server(providerID: account.providerID)
        let accountWas = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        try await CredentialRegistry.shared.setToken("a-token", for: scope)
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        addTeardownBlock { @MainActor in
            await CredentialRegistry.shared.clearToken(for: scope)
            UserDefaults.standard.set(accountWas, forKey: JellyfinSession.accountKey)
        }
    }

    /// A plain page with an empty row of cards, the root of a window of the test's own, torn down after the test.
    private func onAPage(_ page: UIViewController = UIViewController()) throws -> (UIViewController, UIStackView) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let wasKey = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.screen.bounds
        let row = UIStackView()
        page.view.addSubview(row)
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            await Self.settled()
            page.dismiss(animated: false)
            await Self.settled()
            window.isHidden = true
            wasKey?.makeKey()
            await Self.settled()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        return (page, row)
    }

    /// The question the card's screen asks, once a ready setup is shown: the back of its card.
    private func questionOver(_ page: UIViewController) async throws -> UIView {
        await eventually { (page.presentedViewController as? Screen)?.viewIfLoaded?.window != nil }
        return try await turned(try XCTUnwrap(page.presentedViewController as? Screen))
    }

    private func titled(_ title: String) -> UIButton.Configuration {
        var config = UIButton.Configuration.plain()
        config.title = title
        return config
    }

    /// A card as the first screen makes it, as far as the offer reads one.
    private func phoneCard() -> UIButton { UIButton(configuration: titled("QR Code")) }

    /// The first screen's cards, from the left.
    private func titles(in view: UIView) -> [String] {
        let row = views(view).compactMap { $0 as? UIStackView }
            .first { $0.arrangedSubviews.contains { ($0 as? UIButton)?.configuration?.image != nil } }
        return row?.arrangedSubviews.compactMap { ($0 as? UIButton)?.configuration?.title } ?? []
    }

    private func phoneCard(in view: UIView) -> UIButton? {
        views(view).compactMap { $0 as? UIButton }.first { $0.configuration?.title == "QR Code" }
    }

    /// One of the first screen's cards, or its Start Watching button, by its title.
    private func firstScreenButton(_ title: String, on landing: UIViewController) -> UIButton? {
        views(landing.view).compactMap { $0 as? UIButton }.first { $0.configuration?.title == title }
    }

    /// A card's line.
    private func prompt(_ card: UIButton?) -> String? { card?.configuration?.attributedSubtitle.map { String($0.characters) } }

    // MARK: the words

    /// The words of the screens and the card; each is a String Catalog key as written.
    private static let newWords = [
        "QR Code", "Set Up with Your Phone", "Waiting for Setup", "Ready to Connect",
        "Point your phone's camera at the code.",
        "Fill in your server, or send the page to whoever runs it.",
        "This Apple TV does the rest.",
        "This Apple TV", "Good until %@",
        "Set Up Here Instead", "Show a New Code", "Look Again", "Try Again",
        "Waiting for your phone…",
        "Stopped looking. Choose Look Again once the page has been sent.",
        "Setting up with a phone isn't available right now.",
        "What was sent couldn't be used. Show a new code and send it again.",
        "This code is no longer good.", "Connecting…",
        "Connect This Apple TV?", "Connect only if you were expecting this.",
        "Server", "User", "Connect", "Don't Connect",
        "QR code. Point a phone's camera at it to set up this Apple TV.",
        "Live TV", "%@ as %@", "OK",
        "Seerr Wasn't Connected", "Live TV Wasn't Added", "Seerr and Live TV Weren't Added",
        "This Apple TV is signed in to Jellyfin. Add the rest in Settings.",
    ]

    /// Words that no language leaves as the English.
    private static let translated = [
        "Point your phone's camera at the code.",
        "Fill in your server, or send the page to whoever runs it.",
        "This Apple TV does the rest.",
        "Connect This Apple TV?", "Connect only if you were expecting this.", "Don't Connect",
        "%@ as %@", "Seerr Wasn't Connected", "Live TV Wasn't Added", "Seerr and Live TV Weren't Added",
        "This Apple TV is signed in to Jellyfin. Add the rest in Settings.",
    ]

    /// The titles of the card that says what was not added.
    private static let notAdded = ["Seerr Wasn't Connected", "Live TV Wasn't Added", "Seerr and Live TV Weren't Added"]

    /// The text of `key` in `bundle`, nil where the bundle has none.
    private func text(_ key: String, in bundle: Bundle) -> String? {
        let miss = "\u{0}"
        let found = bundle.localizedString(forKey: key, value: miss, table: nil)
        return found == miss ? nil : found
    }

    private func width(_ text: String, _ font: UIFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }

    func test_theWords_areInEveryLanguage_andTheCardsFitTheCard() throws {
        let offer = offered { PairingBench().session() }
        _ = offer
        let landing = SetupLandingViewController()
        landing.loadViewIfNeeded()
        let insets = try XCTUnwrap(phoneCard(in: landing.view)?.configuration?.contentInsets)
        let room = 384 - insets.leading - insets.trailing
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(languages.count, 8, "\(languages)")
        for lang in languages {
            let path = try XCTUnwrap(Bundle.main.path(forResource: lang, ofType: "lproj"), lang)
            let bundle = try XCTUnwrap(Bundle(path: path), lang)
            for key in Self.newWords {
                // English is the source: a catalog key is its own English text.
                let words = try XCTUnwrap(text(key, in: bundle) ?? (lang == "en" ? key : nil), "\(lang) has no \(key)")
                XCTAssertFalse(words.isEmpty, "\(lang) \(key)")
                if lang != "en", Self.translated.contains(key) {
                    XCTAssertNotEqual(words, key, "\(lang) leaves \(key) in English")
                }
            }
            func said(_ key: String) -> String { text(key, in: bundle) ?? key }

            // The card: its title at 34 semibold, its line at 25 medium.
            let title = width(said("QR Code"), .systemFont(ofSize: 34, weight: .semibold))
            XCTAssertLessThanOrEqual(title, room, "\(lang): QR Code")
            for key in ["Set Up with Your Phone", "Waiting for Setup", "Ready to Connect"] {
                let line = width(said(key), .systemFont(ofSize: 25, weight: .medium))
                XCTAssertLessThanOrEqual(line, room, "\(lang): \(key) is \(line), the card has \(room)")
            }

            // The screen: its title on one line in the column, and its fullest row of buttons in the block.
            let screenTitle = width(said("Set Up with Your Phone"), .systemFont(ofSize: 48, weight: .bold))
            XCTAssertLessThanOrEqual(screenTitle, 760, "\(lang): the screen's title")
            let row = ["Set Up Here Instead", "Show a New Code", "Try Again", "Look Again"].map { key -> CGFloat in
                let button = UIButton(configuration: .glass())
                button.configuration?.title = said(key)
                return ceil(button.sizeThatFits(CGSize(width: 2000, height: 200)).width)
            }
            // The screen draws every button of the row as wide as the widest.
            let needed = 4 * (row.max() ?? 0) + 3 * 24
            XCTAssertLessThanOrEqual(needed, 1464, "\(lang): the fullest row needs \(needed) \(row)")

            // The card that says what was not added draws its title on two lines at most.
            let titleFont = UIFont.systemFont(ofSize: 34, weight: .bold)
            let titleRoom = 840 - 2 * PreviewCarouselGeometry.expandedChromeInset
            for key in Self.notAdded {
                let box = (said(key) as NSString).boundingRect(
                    with: CGSize(width: titleRoom, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: titleFont], context: nil)
                XCTAssertLessThanOrEqual(box.height, 2 * titleFont.lineHeight + 1, "\(lang): \(key) needs more than two lines")
            }
        }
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

    /// Sends `json` to the code the screen shows, lets one look take it, and returns the card's back, once
    /// the card has turned over to it.
    private func asked(_ bench: PairingBench, on screen: Screen, json: String? = nil) async throws -> UIView {
        await eventually { self.code(bench) != nil }
        let code = try XCTUnwrap(code(bench))
        bench.desk.put(try PairingLock.seal(json ?? package(), to: code.publicKey))
        bench.step()
        return try await turned(screen)
    }

    /// The back of `screen`'s card, once it shows.
    private func turned(_ screen: Screen) async throws -> UIView {
        await eventually { screen.cardBack.window != nil && !screen.cardBack.isHidden }
        XCTAssertFalse(screen.cardBack.isHidden, "the card did not turn over")
        return screen.cardBack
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

    private func focusedPill(in question: UIViewController) -> [String] { focusedPill(in: question.view) }

    private func focusedPill(in question: UIView) -> [String] {
        words(in: UIFocusSystem.focusSystem(for: question)?.focusedItem as? PopupPillButton)
    }

    private func press(_ title: String, in question: UIViewController) throws { try press(title, in: question.view) }

    /// Presses a question's pill by its words, through what its own recognizer calls.
    private func press(_ title: String, in question: UIView) throws {
        let pill = try XCTUnwrap(views(question).compactMap { $0 as? PopupPillButton }.first { !$0.isHidden && words(in: $0) == [title] },
                                 "the question has no \(title): \(words(in: question))")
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

/// A page that counts how often it is asked for a focus update.
private final class FocusCountingPage: UIViewController {
    private(set) var focusUpdates = 0

    override func setNeedsFocusUpdate() {
        focusUpdates += 1
        super.setNeedsFocusUpdate()
    }
}
