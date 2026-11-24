// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit
import XCTest
@testable import Remedia

/// While the top picture is paged through, a title's facts line and synopsis wait until paging
/// settles; the picture, the dots and the title answer each press, and the button row stays where it is.
@MainActor
final class RemediaHeroSynopsisTests: XCTestCase {

    private var wasReduced: (() -> Bool)!

    override func setUp() async throws {
        wasReduced = RemediaMotion.isReduced
        RemediaMotion.isReduced = { false }
    }

    override func tearDown() async throws {
        RemediaMotion.isReduced = wasReduced
    }

    /// Five presses, each a little slower than the inherited 0.4 s swap, so the code before this showed
    /// every title's synopsis on the way. Only the last one's shows, and Play and Info go to the title shown.
    func test_fivePresses_showOnlyTheLastSynopsis_andPlayAndInfoTargetTheTitleShown() async throws {
        let overlay = try onScreen(items: (0..<6).map { item($0) })
        await wait(1.0)

        for press in 1...5 {
            let pressed = Date()
            overlay.advance()
            try await titleIn("Title \(press)", in: overlay)
            // The title is in; its facts line and synopsis are not.
            XCTAssertFalse(isVisible(label("Movie · 200\(press)", in: overlay)), "facts of \(press)")
            XCTAssertFalse(isVisible(label("Synopsis \(press).", in: overlay)), "synopsis of \(press)")
            await wait(0.6 - Date().timeIntervalSince(pressed))
        }
        var played: String?, informed: String?
        overlay.onPlay = { played = $0.title }
        overlay.onInfo = { informed = $0.title }
        overlay.remediaButtons.onPlay?()
        overlay.remediaButtons.onInfo?()
        XCTAssertEqual(played, "Title 5")
        XCTAssertEqual(informed, "Title 5")

        await wait(1.6)
        try expectVisible("Movie · 2005", in: overlay)
        try expectVisible("Synopsis 5.", in: overlay)
    }

    func test_onePressForward_titleFirst_thenFactsAndSynopsis_andNothingMoves() async throws {
        try await onePress(back: false)
    }

    func test_onePressBack_titleFirst_thenFactsAndSynopsis_andNothingMoves() async throws {
        try await onePress(back: true)
    }

    /// One press: the title first, then the facts and synopsis together, and neither the title nor the
    /// button row moves when they come.
    private func onePress(back: Bool) async throws {
        let overlay = try onScreen(items: (0..<3).map { item($0) }, initialIndex: 1)
        await wait(1.0)
        let row = frame(of: overlay.remediaButtons)

        if back { overlay.remediaButtons.onPrevious?() } else { overlay.advance() }
        let shown = back ? 0 : 2
        try await titleIn("Title \(shown)", in: overlay)
        XCTAssertFalse(isVisible(label("Synopsis \(shown).", in: overlay)))
        XCTAssertFalse(isVisible(label("Movie · 200\(shown)", in: overlay)))
        let title = try frame(of: XCTUnwrap(label("Title \(shown)", in: overlay)))
        XCTAssertEqual(frame(of: overlay.remediaButtons), row)

        await wait(1.6)
        try expectVisible("Movie · 200\(shown)", in: overlay)
        try expectVisible("Synopsis \(shown).", in: overlay)
        XCTAssertEqual(try frame(of: XCTUnwrap(label("Title \(shown)", in: overlay))), title)
        XCTAssertEqual(frame(of: overlay.remediaButtons), row)
    }

    /// A title with no synopsis still gets its facts line once paging settles, and the row holds.
    func test_aTitleWithNoSynopsis_getsItsFactsLine_andTheRowHolds() async throws {
        let overlay = try onScreen(items: [item(0), item(1, synopsis: nil)])
        await wait(1.0)
        let row = frame(of: overlay.remediaButtons)

        overlay.advance()
        try await titleIn("Title 1", in: overlay)
        XCTAssertFalse(isVisible(label("Movie · 2001", in: overlay)))
        await wait(1.6)
        try expectVisible("Movie · 2001", in: overlay)
        XCTAssertEqual(frame(of: overlay.remediaButtons), row)
    }

    /// A logo that is slow to come: nothing of the title shows until it is there, and the facts line and
    /// synopsis still wait for paging to settle after it.
    func test_aSlowLogo_theFactsAndSynopsisStillComeAfterTheTitle() async throws {
        let server = try HeldPictures(picture: logoPicture())
        let address = try await server.address()
        let logo = try XCTUnwrap(URL(string: address))
        let overlay = try onScreen(items: [item(0), item(1, logo: logo)])
        await wait(1.0)

        overlay.advance()
        await wait(2.0)
        server.release()
        let shown = await until(4.0) { self.logoShown(in: overlay) }
        XCTAssertTrue(shown, "the logo came")
        XCTAssertFalse(isVisible(label("Synopsis 1.", in: overlay)))
        await wait(1.6)
        try expectVisible("Synopsis 1.", in: overlay)
    }

    /// With Reduce Motion the order is the same, and the title, the facts and the synopsis are simply there.
    func test_reduceMotion_sameOrder_withNoAnimation() async throws {
        RemediaMotion.isReduced = { true }
        let overlay = try onScreen(items: (0..<2).map { item($0) })
        await wait(1.0)
        let views = overlay.subviews.count

        overlay.advance()
        XCTAssertEqual(overlay.subviews.count, views, "the old title does not slide away")
        try await titleIn("Title 1", in: overlay)
        let title = try XCTUnwrap(label("Title 1", in: overlay))
        let moving = ancestors(of: title, below: overlay).compactMap { view in
            view.layer.animationKeys().map { "\(type(of: view)): \($0)" }
        }
        XCTAssertEqual(moving, [], "the title is not faded in")
        XCTAssertFalse(isVisible(label("Synopsis 1.", in: overlay)))
        let synopsis = try XCTUnwrap(label("Synopsis 1.", in: overlay))
        let facts = try XCTUnwrap(label("Movie · 2001", in: overlay)?.superview)
        await until(2.0) { synopsis.alpha == 1 }
        try expectVisible("Synopsis 1.", in: overlay)
        XCTAssertNil(synopsis.layer.animationKeys())
        XCTAssertNil(facts.layer.animationKeys())
    }

    /// The hero handed new titles while a synopsis waits shows them whole, as it always did.
    func test_newTitlesWhilePaging_showTheirSynopsis() async throws {
        let overlay = try onScreen(items: (0..<3).map { item($0) })
        await wait(1.0)

        overlay.advance()
        overlay.configure(items: (0..<3).map { item($0) }, initialIndex: 2,
                          onIndexChanged: { _, _, _ in }, onPlay: { _ in }, onInfo: { _ in })
        await wait(2.0)
        try expectVisible("Synopsis 2.", in: overlay)
    }

    // MARK: - Helpers

    private func onScreen(items: [MediaItem], initialIndex: Int = 0) throws -> MediaItemHeroOverlayView {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let page = UIViewController()
        window.rootViewController = page
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }
        let overlay = MediaItemHeroOverlayView(frame: page.view.bounds)
        page.view.addSubview(overlay)
        overlay.configure(items: items, initialIndex: initialIndex,
                          onIndexChanged: { _, _, _ in }, onPlay: { _ in }, onInfo: { _ in })
        overlay.layoutIfNeeded()
        return overlay
    }

    private func wait(_ seconds: TimeInterval) async {
        guard seconds > 0 else { return }
        try? await Task.sleep(for: .seconds(seconds))
    }

    @discardableResult
    private func until(_ seconds: TimeInterval, _ done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if done() { return true }
            await wait(0.02)
        }
        return done()
    }

    /// Waits for the title to show, two seconds at most: what follows is asked in the same turn.
    private func titleIn(_ text: String, in overlay: UIView, file: StaticString = #filePath, line: UInt = #line) async throws {
        let shown = await until(2.0) { self.isVisible(self.label(text, in: overlay)) }
        XCTAssertTrue(shown, "\(text) came", file: file, line: line)
    }

    private func label(_ text: String, in view: UIView) -> UILabel? {
        if let label = view as? UILabel, label.text == text { return label }
        return view.subviews.lazy.compactMap { self.label(text, in: $0) }.first
    }

    private func ancestors(of view: UIView, below top: UIView) -> [UIView] {
        var chain: [UIView] = [], current: UIView? = view
        while let at = current, at !== top { chain.append(at); current = at.superview }
        return chain
    }

    private func isVisible(_ view: UIView?) -> Bool {
        guard var current = view else { return false }
        while true {
            if current.alpha < 0.01 || current.isHidden { return false }
            guard let parent = current.superview else { return true }
            current = parent
        }
    }

    private func expectVisible(_ text: String, in overlay: UIView, file: StaticString = #filePath, line: UInt = #line) throws {
        let found = try XCTUnwrap(label(text, in: overlay), file: file, line: line)
        XCTAssertTrue(isVisible(found), text, file: file, line: line)
    }

    private func frame(of view: UIView) -> CGRect {
        view.window?.layoutIfNeeded()   // the whole layout, as the screen gets it: a stack laid out alone keeps its old centre
        return view.convert(view.bounds, to: nil)
    }

    /// The test's logo, 40 by 20, on the slide: not a button's icon.
    private func logoShown(in view: UIView) -> Bool {
        if let image = view as? UIImageView, image.image?.cgImage?.width == 40, image.image?.cgImage?.height == 20,
           !image.isHidden { return true }
        return view.subviews.contains { logoShown(in: $0) }
    }

    private func logoPicture() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 40, height: 20), format: format).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        }
    }

    private func item(_ n: Int, synopsis: String? = "", logo: URL? = nil) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: "test", itemID: "hero-\(n)"), kind: .movie,
                  title: "Title \(n)", sortTitle: nil,
                  overview: synopsis == "" ? "Synopsis \(n). More of it." : synopsis,
                  year: 2000 + n, runtime: nil,
                  parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil,
                  childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: logo),
                  parentArtwork: nil, grandparentArtwork: nil)
    }
}
