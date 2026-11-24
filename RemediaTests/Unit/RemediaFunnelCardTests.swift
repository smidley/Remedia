// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit
import XCTest
@testable import Remedia

/// An answer card in focus stays dark. It shows focus by a light rim, a slightly brighter face and a
/// brighter symbol, and its words stay as they are. On Select its symbol springs back from the press while the
/// next question comes in.
@MainActor
final class RemediaFunnelCardTests: XCTestCase {
    private func white(_ color: UIColor?) -> CGFloat {
        var white: CGFloat = -1, alpha: CGFloat = 0
        _ = color?.getWhite(&white, alpha: &alpha)
        return white
    }

    private func descendants(of view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants(of: $0) } }

    private func symbol(of card: RemediaFunnelChoiceView) throws -> UIImageView {
        try XCTUnwrap(descendants(of: card).compactMap { $0 as? UIImageView }.first { $0.image != nil && $0 !== card.tick })
    }

    /// Where the answer's words are, in the card.
    private func title(of card: RemediaFunnelChoiceView) -> CGRect? {
        descendants(of: card).compactMap { $0 as? UILabel }.first { $0.text == "Movie" }.map { $0.convert($0.bounds, to: card) }
    }

    private func words(of card: RemediaFunnelChoiceView) -> [UIColor?] {
        descendants(of: card).compactMap { $0 as? UILabel }.map(\.textColor)
    }

    func test_aCardInFocus_staysDark_withALightRim_aBrighterFace_andABrighterSymbol() throws {
        let card = RemediaFunnelChoiceView(title: "Movie", symbol: "film", chosen: true) {}
        card.paint(focused: false)
        let restFace = white(card.backgroundColor), restSymbol = white(try symbol(of: card).tintColor)
        let restWords = words(of: card)
        XCTAssertEqual(card.layer.borderWidth, 0, "no rim at rest")

        card.paint(focused: true)
        let face = white(card.backgroundColor)
        XCTAssertLessThan(face, 0.3, "the face stays dark in focus: no flash of white across the screen")
        XCTAssertGreaterThan(face, restFace, "and is a little brighter than at rest")
        XCTAssertGreaterThanOrEqual(card.layer.borderWidth, 3, "a rim you see from the couch")
        XCTAssertGreaterThan(white(card.layer.borderColor.map(UIColor.init(cgColor:))), 0.9, "a light rim, plain in grayscale")
        XCTAssertGreaterThan(white(try symbol(of: card).tintColor), restSymbol, "a brighter symbol")
        XCTAssertEqual(words(of: card), restWords, "the words keep their colours, so they read the same")
        XCTAssertEqual(white(card.tick.tintColor), 1, "the tick stays light on the dark card")

        card.paint(focused: false)
        XCTAssertEqual(card.layer.borderWidth, 0, "the rim goes with focus")
        XCTAssertEqual(white(card.backgroundColor), restFace)
    }

    func test_aPicksCard_inFocus_staysDark_withTheRim() {
        let card = RemediaFunnelChoiceView(title: "A film", subtitle: "1h 40m", picture: nil) {}
        card.paint(focused: true)
        XCTAssertLessThan(white(card.backgroundColor), 0.3)
        XCTAssertGreaterThanOrEqual(card.layer.borderWidth, 3)
    }

    // MARK: - Select

    private func onScreen(_ card: RemediaFunnelChoiceView) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.rootViewController = UIViewController()
        window.rootViewController?.view.addSubview(card)
        card.frame = CGRect(x: 200, y: 300, width: 500, height: 320)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
            appWindow?.makeKey()
        }
        return window
    }

    /// The ghost of the symbol that springs back, if any: a layer of the window's own, so it takes no focus.
    private func springing(in window: UIWindow) -> [CALayer] {
        (window.layer.sublayers ?? []).filter { !($0.animationKeys() ?? []).isEmpty && $0.delegate == nil }
    }

    func test_select_movesOnInTheSamePress_whileTheSymbolSpringsBackOverTheNextQuestion() async throws {
        try XCTSkipIf(RemediaMotion.isReduced(), "with Reduce Motion the symbol does not move")
        var chosen = 0
        var card: RemediaFunnelChoiceView?
        var wordsWhenChosen: CGRect?
        card = RemediaFunnelChoiceView(title: "Movie", symbol: "film") {
            chosen += 1
            card?.layoutIfNeeded()
            wordsWhenChosen = card.flatMap { self.title(of: $0) }
        }
        let window = try onScreen(try XCTUnwrap(card))
        let wordsAtRest = try XCTUnwrap(card.flatMap { title(of: $0) })
        let end = ContinuousClock.now + .seconds(3)
        while window.layer.presentation() == nil, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }

        card?.perform(NSSelectorFromString("pressed"))

        XCTAssertEqual(chosen, 1, "the answer is given in the press itself: nothing waits for the motion")
        XCTAssertEqual(wordsWhenChosen, wordsAtRest, "the words stay where they are as the symbol springs")
        let ghosts = springing(in: window)
        XCTAssertEqual(ghosts.count, 1, "the symbol springs back on a layer over the page, not a view, so it covers no card from focus")
        XCTAssertEqual(ghosts.first?.bounds.size, try symbol(of: try XCTUnwrap(card)).bounds.size, "as large as the symbol")

        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(springing(in: window).count, 0, "and is gone once it has played")
        XCTAssertFalse(window.layer.sublayers?.contains { $0 === ghosts.first } ?? false)
    }

    func test_withReduceMotion_selectMovesOn_andNothingSprings() throws {
        let wasReduced = RemediaMotion.isReduced
        addTeardownBlock { @MainActor in RemediaMotion.isReduced = wasReduced }
        RemediaMotion.isReduced = { true }
        var chosen = 0
        let card = RemediaFunnelChoiceView(title: "Movie", symbol: "film") { chosen += 1 }
        let window = try onScreen(card)

        card.perform(NSSelectorFromString("pressed"))

        XCTAssertEqual(chosen, 1)
        XCTAssertEqual(springing(in: window).count, 0, "the static rim alone: no motion")
        card.paint(focused: true)
        XCTAssertTrue((card.layer.animationKeys() ?? []).isEmpty, "focus shows at once")
    }
}
