// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
import UIKit
@testable import Remedia

/// Find something to watch remembers the answer given to each of its questions. Before, with Show chosen and
/// a duration other than the first, Back from the mood question drew the answers again and preferred the
/// first of them: a question that came back pointed at another answer than the one the viewer had just given.
///
/// The page is on the simulator's screen, on a stand-in server with no library: the questions need none, and
/// the picks then say that nothing matches. A unit test has none of tvOS's own focus moves: what the page
/// prefers, and where focus is after a change the page makes itself, is what these read.
@MainActor
final class RemediaFunnelAnswersTests: XCTestCase {
    /// Stands where the app's own pages do, as the page's parent, and can send focus to one view of the
    /// page. tvOS takes a focus request only from something that already holds focus.
    private final class Host: UIViewController {
        weak var target: UIView?
        override var preferredFocusEnvironments: [UIFocusEnvironment] { target.map { [$0] } ?? children }

        func sendFocus(to view: UIView) {
            target = view
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
            target = nil
        }
    }

    private typealias Opened = (page: RemediaFunnelViewController, host: Host, window: UIWindow)
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    private let kindQuestion = "What would you like to watch?"
    private let timeQuestion = "How much time do you have?"
    private let moodQuestion = "What are you in the mood for?"

    // MARK: - The page, and what is on it

    private func opened() async throws -> Opened {
        let fake = FakeJellyfinServer()
        fake.respond("", body: #"{"Items":[],"TotalRecordCount":0}"#)
        let server = JellyfinProvider(serverID: "funnel-answers", displayName: "NAS", userID: "viewer",
                                      client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture", transport: fake.transport))
        MediaProviderRegistry.shared.register(server)
        let listing = RemediaLibraryListing.shared
        addTeardownBlock { @MainActor in
            MediaProviderRegistry.shared.unregister(providerID: server.id)
            listing.forget()   // the listing the page asked for is kept ten minutes
        }
        XCTAssertTrue(RemediaNetworkStore.signedIn === server, "premise: the stand-in server is the one the app is signed in to")

        let page = RemediaFunnelViewController(server: server)
        let host = Host()
        host.addChild(page)
        host.view.addSubview(page.view)
        page.view.frame = screen
        page.didMove(toParent: host)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.frame = screen
        window.rootViewController = host
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
            appWindow?.makeKey()
        }
        // On screen, and in focus: UIKit attaches no animation to a view whose window is on no screen.
        await eventually(in: window) { window.layer.presentation() != nil && self.inFocus(page) == "Movie" }
        XCTAssertNotNil(window.layer.presentation(), "premise: the page's window is on screen")
        XCTAssertEqual(inFocus(page), "Movie", "premise: the page opens with focus on its first answer")
        return (page, host, window)
    }

    /// Waits by the clock for `arrived`, five seconds at most. Whoever calls it asserts.
    private func eventually(in window: UIWindow? = nil, _ arrived: () -> Bool) async {
        let end = ContinuousClock.now + .seconds(5)
        while !arrived(), ContinuousClock.now < end {
            // The app's own window can take key back a moment after a test's window took it, and focus goes with it.
            if let window, !window.isHidden, !window.isKeyWindow { window.makeKey() }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private func descendants(of view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants(of: $0) } }

    /// The answers of the question on the page, left to right.
    private func cards(in page: RemediaFunnelViewController) -> [RemediaFunnelChoiceView] {
        descendants(of: page.view).compactMap { $0 as? RemediaFunnelChoiceView }
    }

    private func names(_ cards: [RemediaFunnelChoiceView]) -> [String] { cards.map { $0.accessibilityLabel ?? "?" } }

    private func card(_ answer: String, in page: RemediaFunnelViewController,
                      file: StaticString = #filePath, line: UInt = #line) throws -> RemediaFunnelChoiceView {
        try XCTUnwrap(cards(in: page).first { $0.accessibilityLabel == answer },
                      "no answer reads \(answer): \(names(cards(in: page)))", file: file, line: line)
    }

    /// The answers marked as the one that was given: each wears the tick, and is selected to VoiceOver.
    private func marked(in page: RemediaFunnelViewController, file: StaticString = #filePath, line: UInt = #line) -> [String] {
        let ticked = cards(in: page).filter { $0.tick.superview === $0 && !$0.tick.isHidden }
        let selected = cards(in: page).filter { $0.accessibilityTraits.contains(.selected) }
        XCTAssertEqual(names(ticked), names(selected), "the tick and VoiceOver's word are on the same answer", file: file, line: line)
        return names(ticked)
    }

    private func pills(in page: RemediaFunnelViewController) -> [PopupPillButton] {
        descendants(of: page.view).compactMap { $0 as? PopupPillButton }
    }

    private func name(of pill: PopupPillButton) -> String {
        descendants(of: pill).compactMap { ($0 as? UILabel)?.text }.first ?? "?"
    }

    /// The buttons under the question, left to right.
    private func buttons(in page: RemediaFunnelViewController) -> [String] { pills(in: page).map { name(of: $0) } }

    private func pill(_ button: String, in page: RemediaFunnelViewController,
                      file: StaticString = #filePath, line: UInt = #line) throws -> PopupPillButton {
        try XCTUnwrap(pills(in: page).first { name(of: $0) == button },
                      "no button reads \(button): \(buttons(in: page))", file: file, line: line)
    }

    private func heading(of page: RemediaFunnelViewController) -> String? {
        page.view.subviews.compactMap { $0 as? UILabel }.first?.text
    }

    /// Select on an answer.
    private func choose(_ answer: String, in page: RemediaFunnelViewController,
                        file: StaticString = #filePath, line: UInt = #line) throws {
        _ = try card(answer, in: page, file: file, line: line).accessibilityActivate()
    }

    /// Select on one of the buttons under the question.
    private func press(_ button: String, in page: RemediaFunnelViewController,
                       file: StaticString = #filePath, line: UInt = #line) throws {
        let found = try pill(button, in: page, file: file, line: line)
        let pressed = NSSelectorFromString("pressed")
        _ = try XCTUnwrap(found.responds(to: pressed) ? pressed : nil, "the button is pressed another way now", file: file, line: line)
        found.perform(pressed)
    }

    private func focused(_ page: RemediaFunnelViewController) -> UIView? {
        UIFocusSystem.focusSystem(for: page.view)?.focusedItem as? UIView
    }

    /// What has focus, by the words on it.
    private func inFocus(_ page: RemediaFunnelViewController) -> String {
        guard let view = focused(page) else { return "nothing" }
        guard view.isDescendant(of: page.view) else { return "a \(type(of: view)) that is not on the page" }
        if let card = view as? RemediaFunnelChoiceView { return card.accessibilityLabel ?? "a card" }
        if let pill = view as? PopupPillButton { return name(of: pill) }
        return "a \(type(of: view))"
    }

    /// Show, Any length and Edge of Your Seat, and then the picks.
    private func answeredToThePicks() async throws -> Opened {
        let funnel = try await opened()
        let page = funnel.page
        try choose("Show", in: page)
        try choose("Any length", in: page)
        try choose("Edge of Your Seat", in: page)
        await eventually(in: funnel.window) {
            self.buttons(in: page) == ["Change choices", "Back", "Home"] && self.inFocus(page) == "Change choices"
        }
        XCTAssertEqual(buttons(in: page), ["Change choices", "Back", "Home"], "premise: the picks, which on a server with no library say that nothing matches")
        XCTAssertEqual(inFocus(page), "Change choices", "premise: focus is on the picks' first button")
        return funnel
    }

    /// The parts of the page a dissolve or a glide could be on: the page's own view, what is in it, and the answers.
    private func moving(on page: RemediaFunnelViewController) -> [String] {
        let own: UIView = page.view
        let parts: [UIView] = [own] + own.subviews + (cards(in: page) as [UIView])
        return parts.filter { !($0.layer.animationKeys() ?? []).isEmpty }.map { "\(type(of: $0))" }
    }

    // MARK: - Back to a question

    /// Back from the mood question, with focus where the remote leaves it: on the Back button, which the page takes
    /// away as it draws the question before. The answer that was given takes focus all the same.
    func test_backFromTheMoodQuestion_landsOnTheTimeThatWasGiven_andMarksIt() async throws {
        let (page, host, window) = try await opened()
        try choose("Show", in: page)
        XCTAssertEqual(marked(in: page), [], "a question that has no answer yet marks none")
        try choose("Any length", in: page)
        XCTAssertEqual(heading(of: page), moodQuestion, "premise: the third question")
        let back = try pill("Back", in: page)
        await eventually(in: window) {
            host.sendFocus(to: back)
            return self.focused(page) === back
        }
        XCTAssertEqual(inFocus(page), "Back", "premise: focus is on Back")

        try press("Back", in: page)

        XCTAssertEqual(heading(of: page), timeQuestion)
        let given = try card("Any length", in: page)
        XCTAssertTrue(page.preferredFocusEnvironments.first === given, "the page prefers the answer that was given: it prefers \(String(describing: (page.preferredFocusEnvironments.first as? UIView)?.accessibilityLabel))")
        XCTAssertEqual(marked(in: page), ["Any length"], "and that answer alone is marked")
        await eventually(in: window) { self.focused(page) === given }
        XCTAssertEqual(inFocus(page), "Any length", "focus is on the answer that was given")
    }

    /// Back from the picks through all three questions: each comes back with the answer it was given in focus,
    /// and marked.
    func test_backFromThePicks_throughAllThreeQuestions_landsOnEachAnswer() async throws {
        let (page, _, window) = try await answeredToThePicks()

        for (question, answer) in [(moodQuestion, "Edge of Your Seat"), (timeQuestion, "Any length"), (kindQuestion, "Show")] {
            XCTAssertTrue(page.handleMenuBack(), "\(question): the remote's Back is the page's")
            XCTAssertEqual(heading(of: page), question)
            let given = try card(answer, in: page)
            XCTAssertTrue(page.preferredFocusEnvironments.first === given, "\(question): the page prefers \(answer)")
            XCTAssertEqual(marked(in: page), [answer], "\(question): \(answer) alone is marked")
            await eventually(in: window) { self.focused(page) === given }
            XCTAssertEqual(inFocus(page), answer, "\(question): focus is on the answer that was given")
        }
    }

    // MARK: - Finish by

    func test_theTimeQuestion_offersFinishBy_afterTheLimits_andItOpensAQuestionOfClockTimes() async throws {
        let (page, _, window) = try await opened()
        try choose("Movie", in: page)
        XCTAssertEqual(names(cards(in: page)), ["Up to 90 minutes", "Up to 120 minutes", "Finish by", "Any length"])
        try choose("Finish by", in: page)
        XCTAssertEqual(heading(of: page), "When do you want to be done?")
        let times = names(cards(in: page))
        XCTAssertEqual(times.count, 4)
        XCTAssertEqual(Set(times).count, 4, "four different times")
        XCTAssertEqual(marked(in: page), [], "nothing is ticked before an answer")
        XCTAssertEqual(buttons(in: page), ["Back", "Home"])
        try press("Back", in: page)
        XCTAssertEqual(heading(of: page), timeQuestion, "Back from the clock times is the time question")
        XCTAssertEqual(marked(in: page), [], "no time was given")
        _ = window
    }

    func test_aClockTime_isAnAnswer_thatBackFindsTicked_andAnotherTimeAnswerReplaces() async throws {
        let (page, _, window) = try await opened()
        try choose("Movie", in: page)
        try choose("Finish by", in: page)
        let time = try XCTUnwrap(names(cards(in: page)).dropFirst().first)
        try choose(time, in: page)
        XCTAssertEqual(heading(of: page), moodQuestion)

        XCTAssertTrue(page.handleMenuBack())
        XCTAssertEqual(heading(of: page), "When do you want to be done?", "Back from the mood is the clock times, not the limits")
        XCTAssertEqual(marked(in: page), [time])
        XCTAssertTrue(page.preferredFocusEnvironments.first === (try card(time, in: page)))

        XCTAssertTrue(page.handleMenuBack())
        XCTAssertEqual(heading(of: page), timeQuestion)
        XCTAssertEqual(marked(in: page), ["Finish by"], "the time question marks the way it was answered")

        try choose("Any length", in: page)
        XCTAssertTrue(page.handleMenuBack())
        XCTAssertEqual(marked(in: page), ["Any length"], "a limit replaces the clock time")
        try choose("Up to 90 minutes", in: page)
        XCTAssertTrue(page.handleMenuBack())
        XCTAssertEqual(marked(in: page), ["Up to 90 minutes"])
        _ = window
    }

    // MARK: - An earlier answer that changes

    /// Show changed to Movie clears the time that was given for a show. The rule: an answer that is not
    /// the one given before forgets every answer after it, Any length and the mood too, which a film has as well.
    func test_showChangedToMovie_forgetsTheTimeAndTheMood() async throws {
        let (page, _, _) = try await answeredToThePicks()
        try press("Change choices", in: page)
        XCTAssertEqual(heading(of: page), kindQuestion, "premise: the first question again")
        XCTAssertEqual(marked(in: page), ["Show"], "the first question still has its answer")
        XCTAssertTrue(page.preferredFocusEnvironments.first === cards(in: page).last, "and the page prefers it")

        try choose("Movie", in: page)

        XCTAssertEqual(names(cards(in: page)), ["Up to 90 minutes", "Up to 120 minutes", "Finish by", "Any length"], "premise: a film's times")
        XCTAssertEqual(marked(in: page), [], "the time given for a show is forgotten, and no time is marked")
        XCTAssertTrue(page.preferredFocusEnvironments.first === cards(in: page).first, "the question starts on its first answer")
        try choose("Any length", in: page)
        XCTAssertEqual(heading(of: page), moodQuestion)
        XCTAssertEqual(marked(in: page), [], "and the mood, which was given after it")

        // Any length and Surprise me are answers like any other, once they are given.
        try choose("Surprise me", in: page)
        try press("Back", in: page)
        XCTAssertEqual(marked(in: page), ["Surprise me"])
        try press("Back", in: page)
        XCTAssertEqual(marked(in: page), ["Any length"])
        try press("Back", in: page)
        XCTAssertEqual(marked(in: page), ["Movie"], "the first question has its new answer")
    }

    func test_theSameAnswerGivenAgain_keepsTheAnswersAfterIt_andAnotherForgetsThem() async throws {
        let (page, _, _) = try await opened()
        try choose("Show", in: page)
        try choose("Up to 60 minutes", in: page)
        try choose("Feel-Good", in: page)
        for _ in 0..<3 { try press("Back", in: page) }
        XCTAssertEqual(heading(of: page), kindQuestion, "premise: back at the first question")

        try choose("Show", in: page)
        XCTAssertEqual(marked(in: page), ["Up to 60 minutes"], "the same answer again keeps the time that followed it")
        let kept = try card("Up to 60 minutes", in: page)
        XCTAssertTrue(page.preferredFocusEnvironments.first === kept, "and the page prefers it")
        try choose("Up to 60 minutes", in: page)
        XCTAssertEqual(marked(in: page), ["Feel-Good"], "and the mood that followed that")

        try press("Back", in: page)
        try choose("Up to 30 minutes", in: page)
        XCTAssertEqual(marked(in: page), [], "another time, and the mood given for the first is forgotten")
        try press("Back", in: page)
        XCTAssertEqual(marked(in: page), ["Up to 30 minutes"])
    }

    // MARK: - The tick

    /// A question nobody has answered marks none: the page that has just opened, and each later question the
    /// first time it is reached. `Choices` starts as a film of any length in any mood, and none of the three is
    /// an answer until it is given: read as one, Movie would wear the tick on a page nobody has touched.
    func test_aQuestionNobodyHasAnswered_marksNoAnswer_thoughChoicesStartsWithOneOfThem() async throws {
        let (page, _, _) = try await opened()
        // The answer that leads to each question, the question, and the answer `Choices` starts with there.
        let reached: [(String?, String, String)] = [(nil, kindQuestion, "Movie"), ("Show", timeQuestion, "Any length"),
                                                    ("Up to 60 minutes", moodQuestion, "Surprise me")]
        for (answer, question, startsWith) in reached {
            if let answer { try choose(answer, in: page) }
            XCTAssertEqual(heading(of: page), question, "premise")
            _ = try card(startsWith, in: page)   // premise: it is one of the question's answers
            XCTAssertEqual(marked(in: page), [], "\(question): no answer wears the tick before one is given")
            let selected = cards(in: page).filter { $0.accessibilityTraits.contains(.selected) }
            XCTAssertEqual(names(selected), [], "\(question): and none is selected to VoiceOver")
        }
    }

    func test_theTick_movesWithANewChoice_andChangesNoCardsFrame() async throws {
        let (page, _, _) = try await opened()
        try choose("Movie", in: page)
        page.view.layoutIfNeeded()
        let unmarked = cards(in: page).map(\.frame)
        XCTAssertEqual(unmarked.count, 4)
        XCTAssertTrue(unmarked.allSatisfy { $0.width > 100 && $0.height > 100 }, "premise: the answers are laid out: \(unmarked)")
        XCTAssertEqual(marked(in: page), [], "premise: no answer yet, and no tick")

        try choose("Up to 120 minutes", in: page)
        try press("Back", in: page)
        page.view.layoutIfNeeded()
        XCTAssertEqual(marked(in: page), ["Up to 120 minutes"])
        XCTAssertEqual(cards(in: page).map(\.frame), unmarked, "an answer with the tick is laid out as one without")
        let given = try card("Up to 120 minutes", in: page)
        let tick = given.tick.frame
        XCTAssertGreaterThan(tick.width, 0, "the tick is drawn")
        XCTAssertLessThanOrEqual(max(tick.width, tick.height), 44, "and small: \(tick)")
        XCTAssertTrue(given.bounds.contains(tick), "inside its card: \(tick) in \(given.bounds)")
        XCTAssertNotNil(given.tick.image, "a symbol tvOS has")
        let covered = descendants(of: given).filter { $0 !== given.tick && ($0 is UILabel || $0 is UIImageView) }
            .filter { $0.convert($0.bounds, to: given).intersects(tick) }
        XCTAssertEqual(covered.count, 0, "over none of the card's words or its glyph")

        try choose("Any length", in: page)
        try press("Back", in: page)
        page.view.layoutIfNeeded()
        XCTAssertEqual(marked(in: page), ["Any length"], "another answer, and the tick is on that one alone")
        XCTAssertEqual(cards(in: page).map(\.frame), unmarked)
    }

    /// The answer that was given is in focus when the question comes back. A card stays dark in focus,
    /// so its tick is light there as at rest, and stays once focus is on another answer.
    func test_theTick_isLightOnTheCardInFocus_andOnACardAtRest_whereItStays() async throws {
        let (page, host, window) = try await opened()
        try choose("Show", in: page)
        try choose("Up to 60 minutes", in: page)
        try press("Back", in: page)
        let given = try card("Up to 60 minutes", in: page)
        await eventually(in: window) { self.focused(page) === given }
        XCTAssertEqual(inFocus(page), "Up to 60 minutes", "premise: the answer that was given is in focus")
        XCTAssertEqual(given.tick.tintColor, .white, "light on the card in focus, which stays dark")

        let other = try card("Any length", in: page)
        await eventually(in: window) {
            host.sendFocus(to: other)
            return self.focused(page) === other
        }
        XCTAssertEqual(inFocus(page), "Any length", "premise: focus is on another answer")
        XCTAssertEqual(given.tick.tintColor, .white, "light on the dark card")
        XCTAssertEqual(marked(in: page), ["Up to 60 minutes"], "the tick stays while another answer is considered")
    }

    func test_anAnswersCard_thatWasGiven_isSelectedToVoiceOver_underTheNameItHas() {
        let plain = RemediaFunnelChoiceView(title: "Any length", symbol: "infinity") {}
        let given = RemediaFunnelChoiceView(title: "Any length", symbol: "infinity", chosen: true) {}

        XCTAssertEqual(plain.accessibilityTraits, .button)
        XCTAssertNil(plain.tick.superview, "an answer that was not given has no tick")
        XCTAssertTrue(given.accessibilityTraits.contains(.selected), "VoiceOver says that it is selected")
        XCTAssertTrue(given.accessibilityTraits.contains(.button), "and still a button")
        XCTAssertEqual(given.accessibilityLabel, plain.accessibilityLabel, "under the name it has without")
        XCTAssertTrue(given.tick.superview === given, "and it wears the tick")
    }

    // MARK: - Fast presses, and Reduce Motion

    /// Three presses of the remote's Back with no turn of the run loop between them, from the picks: each is the
    /// page's, and each lands on its question's answer at once. A press that found focus nowhere would not be the
    /// page's, and tvOS would close the page with it.
    private func threePressesInOneTurn(on page: RemediaFunnelViewController, file: StaticString = #filePath, line: UInt = #line) {
        var taken: [Bool] = [], questions: [String?] = [], landed: [String] = []
        for _ in 0..<3 {
            taken.append(page.handleMenuBack())
            questions.append(heading(of: page))
            landed.append(inFocus(page))
        }
        XCTAssertEqual(taken, [true, true, true], "each press is the page's", file: file, line: line)
        XCTAssertEqual(questions, [moodQuestion, timeQuestion, kindQuestion], "and goes back one question", file: file, line: line)
        XCTAssertEqual(landed, ["Edge of Your Seat", "Any length", "Show"], "and lands on the answer that was given, at once", file: file, line: line)
        XCTAssertEqual(names(cards(in: page)), ["Movie", "Show"], "nothing of the questions it passed is left on the page", file: file, line: line)
        XCTAssertEqual(buttons(in: page), ["Home"], file: file, line: line)
        XCTAssertEqual(marked(in: page, file: file, line: line), ["Show"], file: file, line: line)
        XCTAssertTrue(page.preferredFocusEnvironments.first === cards(in: page).last, "the page prefers Show", file: file, line: line)
    }

    func test_severalBackPressesInOneTurn_eachGoBackOneQuestion_andLandOnItsAnswer() async throws {
        let (page, _, window) = try await answeredToThePicks()

        threePressesInOneTurn(on: page)

        // Read in the turn of the presses: each came while the dissolve of the one before was under way, and the
        // last question's is under way now. With Reduce Motion there is none: the test after this one.
        if !RemediaMotion.isReduced() {
            XCTAssertEqual(moving(on: page).first, "UIView", "the page is dissolving to the last question")
        }
        // That dissolve is over, and focus is where it was.
        await eventually(in: window) { self.moving(on: page).isEmpty }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(inFocus(page), "Show", "focus stays on the answer once the page is at rest")
        XCTAssertEqual(names(cards(in: page)), ["Movie", "Show"])
    }

    /// The same fast presses of Back with Reduce Motion on. There is no motion then: each
    /// question is simply there, with its answer in focus and marked.
    func test_withReduceMotion_nothingDissolves_andEachPressLandsOnItsAnswerAllTheSame() async throws {
        let wasReduced = RemediaMotion.isReduced
        addTeardownBlock { @MainActor in RemediaMotion.isReduced = wasReduced }
        RemediaMotion.isReduced = { true }
        let (page, _, window) = try await answeredToThePicks()
        await eventually(in: window) { self.moving(on: page).isEmpty }
        XCTAssertEqual(moving(on: page), [], "premise: the picks are at rest")

        threePressesInOneTurn(on: page)

        // Read in the turn of the presses: a dissolve, or a card changing colour, would be under way whatever the clock.
        XCTAssertEqual(moving(on: page), [], "nothing dissolves, and no card glides to its colours")
        let given = try card("Show", in: page)
        XCTAssertGreaterThan(given.layer.borderWidth, 0, "the answer in focus has its rim at once")
    }

    // MARK: - One dissolve

    /// A question and its answers change in one quick dissolve, so the heading and the cards change as one.
    /// The dissolve is on the page's own view, which holds the heading, the explanation, the answers
    /// and the buttons: it was on the answers alone, and the words over them changed at once.
    func test_aQuestionChangesAsOne_itsHeadingItsExplanationItsAnswersAndTheButtons_inOneDissolve() async throws {
        try XCTSkipIf(RemediaMotion.isReduced(), "with Reduce Motion nothing dissolves")
        let (page, host, window) = try await opened()
        await eventually(in: window) { self.moving(on: page).isEmpty }
        XCTAssertEqual(moving(on: page), [], "premise: the first question is at rest")
        // A dissolve shows among its view's animations: or what follows would say nothing.
        let probe = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        host.view.addSubview(probe)
        RemediaMotion.swap(in: probe) { probe.backgroundColor = .red }
        XCTAssertFalse((probe.layer.animationKeys() ?? []).isEmpty, "premise: a dissolve shows among the animations of the view it is in")
        probe.removeFromSuperview()

        try choose("Show", in: page)

        // Read in the turn the answer is chosen: the dissolve is under way, whatever the clock.
        XCTAssertEqual(heading(of: page), timeQuestion, "premise: the second question")
        XCTAssertFalse((page.view.layer.animationKeys() ?? []).isEmpty, "the page dissolves as one")
        let parts = page.view.subviews.filter { !($0.layer.animationKeys() ?? []).isEmpty }.map { "\(type(of: $0))" }
        XCTAssertEqual(parts, [], "and no part of it in a dissolve of its own")
    }
}
