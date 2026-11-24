// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPlayCarryTests.swift
//  RemediaTests
//
//  Play on a title's own page. The page's picture comes up over its words and buttons
//  while the title starts, the player is handed that very picture and holds it over its loading
//  screen, and the film takes over when it plays. A start that fails, Menu, and a player that has
//  come and gone leave the page as it was. Under its picture a page does nothing with an arrow or
//  a swipe, so it is at its top, with focus on Play, when the film is over.
//
//  No test asks anything of a server outside the test. A server is `StubMediaProvider`, a picture is
//  drawn here, and no title has a stream, so nothing is played and nothing is heard.
//

import Combine
import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaPlayCarryTests: XCTestCase {
    private var animationsWereOn = true
    private var wasReduced: () -> Bool = { false }

    override func setUp() async throws {
        try await super.setUp()
        animationsWereOn = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)   // what a test presents is there at once
        wasReduced = RemediaMotion.isReduced
        RemediaMotion.isReduced = { true }   // and a fade is simply made, unless a test asks for the motion
    }

    override func tearDown() async throws {
        // A start a test left under way ends before the next test begins one.
        for _ in 0..<500 where ProviderPlayer.isStarting { try? await Task.sleep(for: .milliseconds(20)) }
        RemediaPlayCarry.failed()   // a picture a test left up comes down
        RemediaMotion.isReduced = wasReduced
        UIView.setAnimationsEnabled(animationsWereOn)
        try await super.tearDown()
    }

    // MARK: - What the tests use

    /// A picture a page could show: 64 by 36, one colour.
    private func picture(_ colour: UIColor = .brown) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 36), format: format).image { context in
            colour.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        }
    }

    /// A file at `url`. With no address, a player made for it has nothing to play.
    private func file(_ url: URL? = nil) -> MediaSource {
        MediaSource(id: "src", container: "mkv", duration: 40, bitrate: nil, fileSize: nil, fileName: "x.mkv",
                    videoResolution: "sd", videoTracks: [], audioTracks: [], subtitleTracks: [],
                    streamKind: .directPlay, streamURL: url)
    }

    private func detail(_ item: MediaItem, _ file: MediaSource? = nil) -> MediaItemDetail {
        MediaItemDetail(item: item, tagline: nil, genres: [], studios: [], cast: [], directors: [], writers: [],
                        chapters: [], mediaSources: [file ?? self.file()], trailerURL: nil, contentRating: nil,
                        nextEpisode: nil, collections: [])
    }

    /// A film or an episode on `server`, with no artwork of its own.
    private func title(_ id: String, _ kind: MediaKind = .movie, on server: String) -> MediaItem {
        let isEpisode = kind == .episode
        return MediaItem(
            ref: MediaItemRef(providerID: server, itemID: id), kind: kind, title: id, sortTitle: nil, overview: nil,
            year: nil, runtime: 40,
            parentRef: isEpisode ? MediaItemRef(providerID: server, itemID: "season1") : nil,
            grandparentRef: isEpisode ? MediaItemRef(providerID: server, itemID: "show") : nil,
            episodeNumber: isEpisode ? 1 : nil, seasonNumber: isEpisode ? 1 : nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    /// A server signed in for as long as the test runs. It knows no title, so a start of one fails.
    private func server() -> StubMediaProvider {
        let server = StubMediaProvider(id: "jellyfin:play-carry-\(UUID().uuidString)", kind: .jellyfin)
        MediaProviderRegistry.shared.register(server)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: server.id) }
        return server
    }

    /// `server` answers for `item`: its details, and a stream with no address. A start of it makes a player.
    private func starts(_ item: MediaItem, on server: StubMediaProvider) {
        server.detailResult = detail(item)
        server.streamResult = StreamInfo(source: file(), playSessionID: "ps", trackInfoAvailable: true)
    }

    private func eventually(within seconds: Double = 3, _ arrived: () -> Bool) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        while !arrived(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// Every view under `view`, itself first.
    private func everything(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap { everything(in: $0) } }

    /// A page that says when it has appeared. With `opening`, what it is asked to present is handed
    /// to `opening` and not presented: a player that never comes on screen never starts.
    private final class Page: UIViewController {
        var appeared = false
        var opening: ((UIViewController) -> Void)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            appeared = true
        }

        override func present(_ presented: UIViewController, animated: Bool, completion: (() -> Void)? = nil) {
            guard let opening else { return super.present(presented, animated: animated, completion: completion) }
            opening(presented)
        }
    }

    /// A page in a window on the app's scene, once UIKit has told it that it appeared: a page presents
    /// nothing cleanly before that. With `passingMenu`, the window is one a test can press Menu in.
    private func pageOnScreen(passingMenu: Bool = false, opening: ((UIViewController) -> Void)? = nil) async throws -> Page {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window: UIWindow = passingMenu ? MenuWindow(windowScene: scene) : UIWindow(windowScene: scene)
        let page = Page()
        page.opening = opening
        window.rootViewController = page
        window.isHidden = false
        addTeardownBlock { @MainActor in
            page.dismiss(animated: false)
            window.isHidden = true
        }
        await eventually { page.appeared }
        XCTAssertTrue(page.appeared, "premise: the page is on screen")
        return page
    }

    /// A title's own page on screen (the carousel's card, opened out), once its row of buttons takes
    /// presses. It is presented over the page it was opened from, as in the app. With `passingMenu`,
    /// its window is one a test can press Menu in.
    private func titlePage(of item: MediaItem, passingMenu: Bool = false) async throws -> PreviewCarouselViewController {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window: UIWindow = passingMenu ? MenuWindow(windowScene: scene) : UIWindow(windowScene: scene)
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in window.isHidden = true; appWindow?.makeKey() }
        let page = PreviewCarouselViewController(items: [item], selectedIndex: 0, sourceFrame: .zero,
                                                 sourceTarget: nil, standaloneDetail: true, onDismiss: { _ in })
        host.present(page, animated: false)
        addTeardownBlock { @MainActor in host.dismiss(animated: false) }
        await eventually(within: 6) {
            page.state.phase == .expandedHero && self.playButton(on: page) != nil
                && page.remediaRow?.superview?.isUserInteractionEnabled == true
        }
        XCTAssertEqual(page.state.phase, .expandedHero, "premise: the title's page is open")
        return page
    }

    /// The Play button of a title's page: the first button of its row.
    private func playButton(on page: PreviewCarouselViewController) -> FocusableActionButton? {
        page.remediaRow?.arrangedSubviews.compactMap { $0 as? FocusableActionButton }.first
    }

    /// The picture that stands over everything `view` holds, if one does.
    private func raised(over view: UIView) -> RemediaPlayCarry.Picture? {
        guard let top = view.subviews.last as? RemediaPlayCarry.Picture, !top.isHidden, top.alpha == 1 else { return nil }
        return top
    }

    /// Every picture `view` holds, raised or not.
    private func pictures(in view: UIView) -> [RemediaPlayCarry.Picture] {
        view.subviews.compactMap { $0 as? RemediaPlayCarry.Picture }
    }

    /// A start is under way for as long as the test runs, as after a press of Play that began one.
    private func aStartIsUnderWay() {
        XCTAssertTrue(ProviderPlayer.claimStart(), "premise: no start was under way")
        addTeardownBlock { @MainActor in ProviderPlayer.finishStart() }
    }

    /// A page whose one button is where tvOS's focus goes.
    private final class FocusPage: UIViewController {
        let play = UIButton(type: .system)

        override func viewDidLoad() {
            super.viewDidLoad()
            play.frame = CGRect(x: 160, y: 700, width: 320, height: 90)
            view.addSubview(play)
        }

        override var preferredFocusEnvironments: [UIFocusEnvironment] { [play] }
    }

    /// A page in a key window with tvOS's own focus on its button. The app's own window takes key
    /// back now and then, a moment after the test's took it, so key is taken again until focus is there.
    private func pageWithPlayInFocus() async throws -> FocusPage {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene), page = FocusPage()
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            page.dismiss(animated: false)
            window.isHidden = true
            appWindow?.makeKey()
        }
        for _ in 0..<150 where !page.play.isFocused {
            if !window.isKeyWindow { window.makeKey() }
            page.setNeedsFocusUpdate()
            page.updateFocusIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(page.play.isFocused, "premise: tvOS's focus is on the page's button")
        return page
    }

    /// A press of the remote: for a page that reads `pressesBegan`, and for the interceptor that
    /// sees every press before the app does, where a press begins and later ends.
    private final class Press: UIPress {
        var now: UIPress.Phase = .began
        private let pressed: UIPress.PressType
        init(_ type: UIPress.PressType) {
            pressed = type
            super.init()
        }
        override var type: UIPress.PressType { pressed }
        override var phase: UIPress.Phase { now }
    }

    /// The event a made-up press arrives in.
    private final class Presses: UIPressesEvent {
        var carried: Set<UIPress> = []
        override var allPresses: Set<UIPress> { carried }
    }

    /// A window a test can press Menu in. Its presses pass the app's Menu interceptor first, as the
    /// app's own window's do, and a made-up press the interceptor lets through stops here: it is
    /// not UIKit's to deliver.
    private final class MenuWindow: UIWindow {
        override func sendEvent(_ event: UIEvent) {
            if !(event is Presses) { super.sendEvent(event) }
        }
    }

    /// What stands under the picture, as far as Menu goes. It says how often it was asked, and takes
    /// the press, so nothing of the app's own is asked about a press nobody made.
    @MainActor
    private final class Under: MenuBackHandling {
        var asked = 0
        func handleMenuBack() -> Bool {
            asked += 1
            return true
        }
    }

    /// Asked about Menu after whatever claims Menu later in the test, as a picture does when it
    /// comes up: the interceptor asks whoever claimed it last first.
    private func under() -> Under {
        let under = Under()
        MenuPressInterceptor.register(under)
        addTeardownBlock { @MainActor in MenuPressInterceptor.resign(under) }
        return under
    }

    /// Menu as the remote sends it, through the interceptor that sees every press before the app
    /// does: the press begins, and it ends.
    private func pressMenu(in window: UIWindow) {
        XCTAssertTrue(window is MenuWindow, "premise: a made-up press goes no further than the test's own window")
        MenuPressInterceptor.install(in: window)
        let press = Press(.menu), event = Presses()
        event.carried = [press]
        window.sendEvent(event)
        press.now = .ended
        window.sendEvent(event)
    }

    /// The model of a player for a film whose file is `playing`: made, and not started. With no
    /// file named, its stream has no address.
    private func playerModel(playing: MediaSource? = nil) -> UniversalPlayerViewModel {
        let film = title("film", on: "jellyfin:srv"), source = playing ?? file()
        let playback = ProviderPlayback(
            provider: StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin), item: film, detail: detail(film, source),
            stream: StreamInfo(source: source, playSessionID: "ps", trackInfoAvailable: true), extras: PlaybackExtras())
        return UniversalPlayerViewModel(providerPlayback: playback, startOffset: nil)
    }

    // MARK: - The rule

    /// The picture is held for as long as the title is on its way, through its loading, its buffering
    /// and the pause a start can pass through. It fades when the title plays. A title that failed, or
    /// ended, has it cut: what the player says of a failure is under the picture, and takes focus there.
    func test_thePictureIsHeld_untilTheTitlePlays_andCut_whenItFailsOrEnds() {
        for waiting in [UniversalPlaybackState.idle, .loading, .ready, .buffering, .paused] {
            XCTAssertEqual(RemediaPlayCarry.step(at: waiting), .hold, "\(waiting)")
        }
        XCTAssertEqual(RemediaPlayCarry.step(at: .playing), .fade, "the film takes over when it plays")
        XCTAssertEqual(RemediaPlayCarry.step(at: .failed(.invalidURL)), .cut, "a failure is said under the picture")
        XCTAssertEqual(RemediaPlayCarry.step(at: .ended), .cut)
    }

    // MARK: - On the page

    /// Play raises the page's picture over its words and buttons only when the press began a start,
    /// the page shows a picture, and nothing stands over the page. A second press raises no second one.
    func test_playOnAPage_raisesItsPicture_onlyForAStartUnderWay_aPictureToShow_andAPageWithNothingOverIt() async throws {
        let page = try await pageOnScreen()
        let shown = picture()

        RemediaPlayCarry.begin(over: page, showing: shown)
        XCTAssertTrue(pictures(in: page.view).isEmpty, "no start is under way: a page whose Play asks first keeps its words")

        aStartIsUnderWay()
        RemediaPlayCarry.begin(over: page, showing: nil)
        XCTAssertTrue(pictures(in: page.view).isEmpty, "a page with no picture has none to raise")

        let over = UIViewController()
        over.modalPresentationStyle = .overFullScreen
        page.present(over, animated: false)
        await eventually { page.presentedViewController === over }
        XCTAssertTrue(page.presentedViewController === over, "premise: another page is over this one")
        RemediaPlayCarry.begin(over: page, showing: shown)
        XCTAssertTrue(pictures(in: page.view).isEmpty, "a page under another is not the page Play was pressed on")
        page.dismiss(animated: false)
        await eventually { page.presentedViewController == nil }

        RemediaPlayCarry.begin(over: page, showing: shown)
        let up = try XCTUnwrap(raised(over: page.view), "Play on a page left its words and buttons up while its title started")
        XCTAssertTrue(up.picture === shown, "it is the picture the page shows, and no other")
        XCTAssertEqual(up.frame, page.view.bounds, "over the whole page")
        XCTAssertFalse(up.isUserInteractionEnabled, "it takes no press")
        XCTAssertTrue(RemediaPlayCarry.raised === up)
        up.layoutIfNeeded()
        let drawn = try XCTUnwrap(up.subviews.first as? UIImageView, "the picture is not drawn")
        XCTAssertTrue(drawn.image === shown)
        XCTAssertEqual(drawn.contentMode, .scaleAspectFill, "as a title's page draws its backdrop")
        XCTAssertEqual(up.subviews.dropFirst().filter { $0 is GradientView }.count, 3, "under the scrim of a title's page")
        XCTAssertTrue(up.subviews.allSatisfy { $0.frame == up.bounds }, "the picture and its scrim fill the page: \(up.subviews.map(\.frame))")

        RemediaPlayCarry.begin(over: page, showing: picture(.blue))
        XCTAssertEqual(pictures(in: page.view).count, 1, "a second press raises no second picture")
        XCTAssertTrue(raised(over: page.view)?.picture === shown)
    }

    /// A start that fails says so over the page, and the page is under its picture no longer: its
    /// words and buttons are as they were, since nothing of the page was changed.
    func test_aStartThatFails_takesThePictureOffThePage() async throws {
        let server = server()
        let film = title("film", on: server.id)
        let page = try await pageOnScreen()

        ProviderPlayer.play(film, fromBeginning: false, from: page, onDismiss: nil)
        RemediaPlayCarry.begin(over: page, showing: picture())
        XCTAssertNotNil(raised(over: page.view), "premise: the picture is up while the title starts")
        await eventually { page.presentedViewController is ConfirmationPopupViewController }

        XCTAssertTrue(page.presentedViewController is ConfirmationPopupViewController, "premise: the start failed, and said so")
        XCTAssertTrue(pictures(in: page.view).isEmpty, "a start that failed left the page under its picture")
        XCTAssertNil(RemediaPlayCarry.raised)
    }

    /// Menu while the title starts takes the picture off the page and is not taken from the page:
    /// what Menu does there is what it did.
    func test_menuWhileTheTitleStarts_takesThePictureOffThePage_andIsLeftToThePage() async throws {
        let page = try await pageOnScreen()
        aStartIsUnderWay()
        RemediaPlayCarry.begin(over: page, showing: picture())
        let up = try XCTUnwrap(raised(over: page.view), "premise: the picture is up while the title starts")

        XCTAssertFalse(up.handleMenuBack(), "Menu is the page's own, as it was")

        XCTAssertTrue(pictures(in: page.view).isEmpty, "Menu left the page under its picture")
        XCTAssertNil(RemediaPlayCarry.raised)
    }

    /// Menu from the remote, through the interceptor that sees every press before the app does. The
    /// picture is asked first and comes down, and it does not take the press: what stands under it
    /// is asked next.
    func test_menuFromTheRemote_reachesThePicture_whichComesDown_andLeavesThePressToWhatIsUnderIt() async throws {
        let below = under()
        let page = try await pageOnScreen(passingMenu: true)
        let window = try XCTUnwrap(page.view.window)
        aStartIsUnderWay()
        RemediaPlayCarry.begin(over: page, showing: picture())
        XCTAssertNotNil(raised(over: page.view), "premise: the picture is up while the title starts")

        pressMenu(in: window)

        XCTAssertTrue(pictures(in: page.view).isEmpty, "Menu from the remote left the page under its picture")
        XCTAssertNil(RemediaPlayCarry.raised)
        XCTAssertEqual(below.asked, 1, "the picture took the press: what stands under it was not asked")
    }

    /// A player that never comes. The page hands its picture over as the player is about to be
    /// presented, and UIKit can refuse a presentation. The picture then still answers Menu, which
    /// takes it off the page: it gives Menu up only once a player has covered the page.
    func test_aPlayerThatNeverComes_leavesMenuToTakeThePictureOffThePage() async throws {
        let below = under()
        let page = try await pageOnScreen(passingMenu: true)
        let window = try XCTUnwrap(page.view.window)
        aStartIsUnderWay()
        let shown = picture()
        RemediaPlayCarry.begin(over: page, showing: shown)
        let model = playerModel()

        RemediaPlayCarry.hand(to: model, over: page)   // and nothing is presented
        XCTAssertTrue(model.remediaCarried === shown, "premise: the page handed its picture over")
        XCTAssertNotNil(raised(over: page.view), "premise: the picture stays on the page until a player covers it")

        pressMenu(in: window)

        XCTAssertTrue(pictures(in: page.view).isEmpty, "Menu could not take the picture off a page whose player never came")
        XCTAssertNil(RemediaPlayCarry.raised)
        XCTAssertEqual(below.asked, 1, "and the press was not left to what stands under the picture")
    }

    /// The player is presented full screen, which takes the page under it off the screen. The picture
    /// goes with it, so the page comes back as it was when the player closes.
    func test_aPageThePlayerCovers_comesBackWithNoPictureOverIt() async throws {
        let page = try await pageOnScreen()
        aStartIsUnderWay()
        RemediaPlayCarry.begin(over: page, showing: picture())
        let up = try XCTUnwrap(raised(over: page.view), "premise: the picture is up while the title starts")
        let cover = UIViewController()
        cover.modalPresentationStyle = .fullScreen   // as the player is presented

        page.present(cover, animated: false)
        await eventually { page.view.window == nil }
        XCTAssertNil(page.view.window, "premise: a full-screen page takes the page under it off the screen")
        await eventually { up.superview == nil }

        XCTAssertNil(up.superview, "the picture stayed on a page the player covers")
        XCTAssertNil(RemediaPlayCarry.raised)
        page.dismiss(animated: false)
        await eventually { page.view.window != nil }
        XCTAssertNotNil(page.view.window, "premise: the page is back")
        XCTAssertTrue(pictures(in: page.view).isEmpty, "the page came back under its picture")
    }

    /// tvOS's focus is on Play when it is pressed, and it is there when the picture has come down:
    /// the picture takes no focus, and nothing of the page is changed under it. Also after the page
    /// has asked tvOS to look at its focus again while the picture is up, with Play still the view
    /// it prefers. This is a plain page with one button: where focus would go on a page that came to
    /// prefer another view under its picture is not shown here. The app's two pages come to prefer
    /// one when an arrow takes them to their rows, and under its picture a page acts on no arrow
    /// (`test_underItsPicture_aTitlesOwnPage…` and `test_underItsPicture_anEpisodesPage…`).
    func test_focusIsOnPlay_whileThePictureIsUp_andWhenItHasComeDown() async throws {
        let page = try await pageWithPlayInFocus()
        aStartIsUnderWay()
        RemediaPlayCarry.begin(over: page, showing: picture())
        XCTAssertNotNil(raised(over: page.view), "premise: the picture is up while the title starts")

        try await Task.sleep(for: .milliseconds(500))   // what tvOS does of its own accord, it has done by now
        XCTAssertTrue(page.play.isFocused, "the picture took tvOS's focus from Play")
        page.setNeedsFocusUpdate()
        page.updateFocusIfNeeded()
        try await Task.sleep(for: .milliseconds(100))

        RemediaPlayCarry.failed()
        XCTAssertTrue(pictures(in: page.view).isEmpty, "premise: the picture has come down")
        await eventually(within: 1) { page.play.isFocused }
        XCTAssertTrue(page.play.isFocused, "the page came back with tvOS's focus off Play")
    }

    // MARK: - Into the player

    /// The player that comes up over the page is handed the picture the page shows, and holds it
    /// right over its video: under its captions, its controls and whatever takes focus. Its title has
    /// no stream, so the start fails, and the picture is gone at once: what says so is under it.
    func test_thePlayer_isHandedThePagesPicture_andHoldsItOverItsVideo_untilItsTitleFails() async throws {
        let server = server()
        let film = title("film", on: server.id)
        starts(film, on: server)
        var opened: [UIViewController] = []
        let page = try await pageOnScreen { opened.append($0) }
        let shown = picture()

        ProviderPlayer.play(film, fromBeginning: false, from: page, onDismiss: nil)
        RemediaPlayCarry.begin(over: page, showing: shown)
        await eventually { !opened.isEmpty }

        let player = try XCTUnwrap(opened.first as? PlayerContainerViewController, "no player")
        let model = try XCTUnwrap(player.viewModel)
        addTeardownBlock { @MainActor in model.stopPlayback() }
        XCTAssertTrue(model.remediaCarried === shown, "the player was not handed the picture the page shows")
        XCTAssertNotNil(raised(over: page.view), "the picture stays on the page until the player covers it")

        player.loadViewIfNeeded()
        let held = try XCTUnwrap(pictures(in: player.view).first, "the player holds no picture")
        XCTAssertTrue(held.picture === shown)
        XCTAssertEqual(player.view.subviews.firstIndex(of: held), 1,
                       "right over the video: under the captions, the controls and whatever takes focus")
        XCTAssertEqual(held.frame, player.view.bounds)
        XCTAssertFalse(held.isHidden)
        XCTAssertEqual(held.alpha, 1)
        XCTAssertFalse(held.isUserInteractionEnabled)

        await model.startPlayback()   // it has no stream
        await eventually { held.superview == nil }
        XCTAssertTrue(model.playbackState.isFailed, "premise: the title failed to start")
        XCTAssertNil(held.superview, "a title that failed to start kept the picture over what says so")
        XCTAssertNil(model.remediaCarried, "and a loading screen after that is the player's own")
    }

    /// A player that was handed a picture has it in place as its view loads, before anything of the
    /// player is on screen: right over the video, and under everything else the player draws.
    func test_aPlayerThatWasHandedAPicture_hasItRightOverItsVideo_asItsViewLoads() throws {
        let model = playerModel()
        let shown = picture()
        model.remediaCarried = shown
        let player = try XCTUnwrap(PlayerPresenter.makeViewController(viewModel: model) as? PlayerContainerViewController)

        player.loadViewIfNeeded()

        let held = try XCTUnwrap(pictures(in: player.view).first, "a player that was handed a picture holds none")
        XCTAssertTrue(held.picture === shown)
        XCTAssertEqual(player.view.subviews.firstIndex(of: held), 1,
                       "right over the video: under the captions, the controls and whatever takes focus")
        XCTAssertGreaterThan(player.view.subviews.count, 2, "premise: the player draws its controls over the video")
    }

    /// The whole way, on a real file in the engine: 40 silent seconds. A player that was handed a
    /// picture comes up with it over its video, and tvOS's focus goes to a view of the player that
    /// lies over the picture, so no press goes to anything under it. Once the title plays the
    /// picture is gone: the film has taken over, and nothing stands over it.
    func test_aTitleThatPlays_takesOverFromThePicture() async throws {
        let bundle = Bundle(for: RemediaPlayCarryTests.self)
        let clip = try XCTUnwrap(bundle.url(forResource: "muted-subtitles", withExtension: "mkv")
            ?? bundle.url(forResource: "muted-subtitles", withExtension: "mkv", subdirectory: "Fixtures"))
        let model = playerModel(playing: file(clip))
        model.remediaCarried = picture()
        let player = try XCTUnwrap(PlayerPresenter.makeViewController(viewModel: model) as? PlayerContainerViewController)
        let page = try await pageWithPlayInFocus()   // as the page Play was pressed on
        let window = try XCTUnwrap(page.view.window)
        addTeardownBlock { @MainActor in model.stopPlayback() }

        page.present(player, animated: false)
        let held = try XCTUnwrap(pictures(in: player.view).first, "premise: the player came up with the picture over its video")
        let video = try XCTUnwrap(player.view.subviews.first, "premise: the player has the view its video is drawn in")
        XCTAssertEqual(player.view.subviews.firstIndex(of: held), 1, "premise: only the video's own view is under the picture")
        var inFocus: UIView?
        for _ in 0..<150 {
            inFocus = UIFocusSystem.focusSystem(for: player.view)?.focusedItem as? UIView
            if inFocus?.isDescendant(of: player.view) == true { break }
            if !window.isKeyWindow { window.makeKey() }   // the app's own window takes key back now and then
            try? await Task.sleep(for: .milliseconds(20))
        }
        let focused = try XCTUnwrap(inFocus, "premise: tvOS's focus is somewhere")
        XCTAssertTrue(focused.isDescendant(of: player.view), "premise: tvOS's focus is in the player (\(type(of: focused)))")
        XCTAssertFalse(focused.isDescendant(of: video) || focused.isDescendant(of: held),
                       "tvOS's focus is under the picture, where a press would act unseen (\(type(of: focused)))")
        // A first start in a run of tests can wait a minute and more for the simulator's own system app.
        await eventually(within: 90) { model.playbackState == .playing || held.superview == nil }

        XCTAssertTrue(model.playbackState.isActive, "premise: the title plays (\(model.playbackState))")
        await eventually(within: 2) { held.superview == nil }
        XCTAssertNil(held.superview, "the picture stayed over a film that plays")
        XCTAssertNil(model.remediaCarried, "and a loading screen after this one is the player's own")
    }

    /// A start with no picture up is as it was: the player is handed nothing, and holds nothing.
    func test_aStartWithNoPictureUp_isThePlayersOwnLoadingScreen() async throws {
        let server = server()
        let film = title("film", on: server.id)
        starts(film, on: server)
        var opened: [UIViewController] = []
        let page = try await pageOnScreen { opened.append($0) }

        ProviderPlayer.play(film, fromBeginning: false, from: page, onDismiss: nil)
        await eventually { !opened.isEmpty }

        let player = try XCTUnwrap(opened.first as? PlayerContainerViewController, "no player")
        XCTAssertNil(player.viewModel?.remediaCarried)
        player.loadViewIfNeeded()
        XCTAssertTrue(pictures(in: player.view).isEmpty)
    }

    /// A player that comes up over another page is not handed this page's picture, and this page is
    /// under its picture no longer.
    func test_aPlayerThatComesUpOverAnotherPage_isNotHandedThisPagesPicture() async throws {
        let server = server()
        let film = title("film", on: server.id)
        starts(film, on: server)
        var opened: [UIViewController] = []
        let other = try await pageOnScreen { opened.append($0) }
        let page = try await pageOnScreen()

        ProviderPlayer.play(film, fromBeginning: false, from: other, onDismiss: nil)
        RemediaPlayCarry.begin(over: page, showing: picture())
        XCTAssertNotNil(raised(over: page.view), "premise: the picture is up while a title starts")
        await eventually { !opened.isEmpty }

        let player = try XCTUnwrap(opened.first as? PlayerContainerViewController, "no player")
        XCTAssertNil(player.viewModel?.remediaCarried, "a player over another page was handed this page's picture")
        XCTAssertTrue(pictures(in: page.view).isEmpty, "and this page was left under its picture")
    }

    /// In the player the picture stays through the title's loading, its buffering and a pause before
    /// it has played. When the title plays the picture fades and is then off the player, and the
    /// player is told once. A title that fails has it cut, with no fade.
    func test_theHeldPicture_staysUntilTheTitlePlays_thenFades_andIsCutWhenTheTitleFails() async throws {
        RemediaMotion.isReduced = { false }
        UIView.setAnimationsEnabled(true)
        let page = try await pageOnScreen()   // in a window, where a fade takes its time
        let states = PassthroughSubject<UniversalPlaybackState, Never>()
        var released = 0
        let held = RemediaPlayCarry.Picture(picture())
        page.view.addSubview(held)
        held.follow(states.eraseToAnyPublisher()) { released += 1 }

        for waiting in [UniversalPlaybackState.idle, .loading, .buffering, .paused, .ready, .loading] { states.send(waiting) }
        XCTAssertNotNil(held.superview, "the picture went before the title played")
        XCTAssertEqual(held.alpha, 1)
        XCTAssertEqual(released, 0)

        states.send(.playing)
        XCTAssertEqual(released, 1, "the player is told as the title plays")
        XCTAssertEqual(held.alpha, 0, "the film takes over")
        XCTAssertNotNil(held.superview, "by a fade, not a cut")
        await eventually { held.superview == nil }
        XCTAssertNil(held.superview, "a picture that has faded is off the player")
        states.send(.loading)
        states.send(.playing)
        XCTAssertEqual(released, 1, "once: a load after that is the player's own")

        let failing = RemediaPlayCarry.Picture(picture())
        page.view.addSubview(failing)
        failing.follow(states.eraseToAnyPublisher()) { released += 1 }
        states.send(.loading)
        states.send(.failed(.invalidURL))
        XCTAssertNil(failing.superview, "a title that failed kept the picture over what says so")
        XCTAssertEqual(released, 2)
    }

    // MARK: - The two pages

    /// Play on a film's own page: the backdrop the page shows comes up over its words and buttons as
    /// the press begins the start. The server knows no title here, so the start fails, and the page
    /// is under its picture no longer.
    func test_playOnATitlesOwnPage_raisesThePagesBackdrop_andAFailedStartTakesItOff() async throws {
        let server = server()
        let film = title("film", on: server.id)
        let page = try await titlePage(of: film)
        let plane = try XCTUnwrap(everything(in: page.view).compactMap { $0 as? BackdropPlaneView }.first)
        let backdrop = try XCTUnwrap(everything(in: plane).compactMap { $0 as? UIImageView }.first,
                                     "premise: the page has a place for its backdrop")
        let shown = picture()
        backdrop.image = shown   // as the page's backdrop, once it has come
        let play = try XCTUnwrap(playButton(on: page), "premise: the page has Play")

        play.onPrimaryAction?()

        let up = try XCTUnwrap(raised(over: page.view), "Play on a title's page left its words and buttons up while the title started")
        XCTAssertTrue(up.picture === shown, "it is the backdrop the page shows")
        await eventually { page.presentedViewController is ConfirmationPopupViewController }
        XCTAssertTrue(page.presentedViewController is ConfirmationPopupViewController, "premise: the start failed, and said so")
        XCTAssertTrue(pictures(in: page.view).isEmpty, "a start that failed left the title's page under its picture")
    }

    /// Play on an episode's own page: the still the page shows comes up as the press begins the
    /// start, and not for a press that begins none (a page whose Play asks first, or closes the page).
    func test_playOnAnEpisodesPage_raisesThePagesStill_onlyWhenThePressBeginsTheStart() async throws {
        let server = server()
        let episode = title("episode", .episode, on: server.id)
        let host = try await pageOnScreen()
        var presses = 0
        let page = MediaItemDetailPageViewController(item: episode, seriesTitle: nil, onPlay: { item, _ in
            presses += 1
            guard presses > 1 else { return }   // the first press begins nothing
            ProviderPlayer.play(item, fromBeginning: false, from: host, onDismiss: nil)
        })
        host.present(page, animated: false)
        await eventually { page.viewIfLoaded?.window != nil }
        XCTAssertNotNil(page.viewIfLoaded?.window, "premise: the episode's page is on screen")
        let still = try XCTUnwrap(page.view.subviews.first as? UIImageView, "premise: the page's picture is its first view")
        let shown = picture()
        still.image = shown
        let row = try XCTUnwrap(everything(in: page.view).compactMap { $0 as? UIStackView }
            .first { $0.arrangedSubviews.contains { $0 is FocusableActionButton } }, "premise: the page has its row of buttons")
        let play = try XCTUnwrap(row.arrangedSubviews.compactMap { $0 as? FocusableActionButton }.first,
                                 "premise: the page has Play, first on its row")

        play.onPrimaryAction?()
        XCTAssertEqual(presses, 1, "premise: the press reached the page's Play")
        XCTAssertTrue(pictures(in: page.view).isEmpty, "a press that began no start raised the picture")

        play.onPrimaryAction?()
        let up = try XCTUnwrap(raised(over: page.view), "Play on an episode's page left its words and buttons up while the episode started")
        XCTAssertTrue(up.picture === shown, "it is the still the page shows")
        await eventually { page.presentedViewController is ConfirmationPopupViewController }
        XCTAssertTrue(page.presentedViewController is ConfirmationPopupViewController, "premise: the start failed, and said so")
        XCTAssertTrue(pictures(in: page.view).isEmpty, "a start that failed left the episode's page under its picture")
    }

    /// The real page, covered as the player covers it. A title's page is itself presented over the
    /// page it was opened from, and the player is presented full screen over it, which takes the
    /// title's page off the screen. Its picture goes with it, and so does its claim on Menu, and the
    /// page comes back as it was.
    func test_aTitlesOwnPage_coveredAsThePlayerCoversIt_losesItsPicture_andItsClaimOnMenu_andComesBackAsItWas() async throws {
        let below = under()
        let server = server()
        let page = try await titlePage(of: title("film", on: server.id), passingMenu: true)
        let window = try XCTUnwrap(page.view.window)
        aStartIsUnderWay()
        RemediaPlayCarry.begin(over: page, showing: picture())
        let up = try XCTUnwrap(raised(over: page.view), "premise: the picture is up while the title starts")
        let cover = UIViewController()
        cover.modalPresentationStyle = .fullScreen   // as the player is presented

        page.present(cover, animated: false)
        await eventually { page.view.window == nil }
        XCTAssertNil(page.view.window, "premise: a full-screen page takes the title's page off the screen")
        await eventually { up.superview == nil }

        XCTAssertNil(up.superview, "the picture stayed on a title's page the player covers")
        XCTAssertNil(RemediaPlayCarry.raised)
        pressMenu(in: window)
        XCTAssertEqual(below.asked, 1, "premise: Menu went by the interceptor, to whoever claims it")
        // A picture that is asked about Menu comes down, which leaves it clear. This one was not asked.
        XCTAssertEqual(up.alpha, 1, "the picture still claimed Menu, off a page the player covers")

        page.dismiss(animated: false)
        await eventually { page.view.window != nil }
        XCTAssertNotNil(page.view.window, "premise: the title's page is back")
        XCTAssertTrue(pictures(in: page.view).isEmpty, "the title's page came back under its picture")
        XCTAssertEqual(page.state.phase, .expandedHero, "the title's page came back off its top")
        await eventually { self.playButton(on: page) != nil }
        XCTAssertNotNil(playButton(on: page), "the title's page came back with no Play")
    }

    /// Under its picture a title's page does nothing with an arrow or a swipe. tvOS moves no focus
    /// under the picture, and an arrow it declines reaches the page, which would go to the rows
    /// under its title unseen: the viewer would come back from the film to those rows, not to Play.
    /// With the picture down, the same press and the same swipe are the page's again.
    func test_underItsPicture_aTitlesOwnPage_doesNothingWithAnArrowOrASwipe_andDoesAgainOnceItIsDown() async throws {
        let server = server()
        let page = try await titlePage(of: title("film", on: server.id))
        let swipes = (page.view.gestureRecognizers ?? []).compactMap { $0 as? UISwipeGestureRecognizer }
        let down = try XCTUnwrap(swipes.first { $0.direction == .down }, "premise: the page has its swipe down")
        let up = try XCTUnwrap(swipes.first { $0.direction == .up }, "premise: the page has its swipe up")
        XCTAssertTrue(page.gestureRecognizerShouldBegin(down), "premise: at its top, a swipe down is the page's")
        XCTAssertTrue(page.gestureRecognizerShouldBegin(up), "premise: at its top, a swipe up is the page's")
        aStartIsUnderWay()
        RemediaPlayCarry.begin(over: page, showing: picture())
        XCTAssertNotNil(raised(over: page.view), "premise: the picture is up while the title starts")

        XCTAssertFalse(page.gestureRecognizerShouldBegin(down), "a swipe down was the page's, under its picture")
        XCTAssertFalse(page.gestureRecognizerShouldBegin(up), "a swipe up was the page's, under its picture")
        page.pressesBegan([Press(.downArrow)], with: nil)
        try await Task.sleep(for: .milliseconds(500))   // what a press sets going is under way by now
        XCTAssertEqual(page.state.phase, .expandedHero, "Down took the page to the rows under its title, under its picture")

        RemediaPlayCarry.failed()
        XCTAssertTrue(pictures(in: page.view).isEmpty, "premise: the picture has come down")
        XCTAssertTrue(page.gestureRecognizerShouldBegin(down), "with the picture down, a swipe down is the page's again")
        page.pressesBegan([Press(.downArrow)], with: nil)
        XCTAssertEqual(page.state.phase, .detailsStable, "with the picture down, Down takes the page to its rows again")
    }

    /// And so an episode's page: under its picture Down does not take it to its details, and with
    /// the picture down it does again.
    func test_underItsPicture_anEpisodesPage_doesNothingWithAnArrow_andDoesAgainOnceItIsDown() async throws {
        let server = server()
        let host = try await pageOnScreen()
        let page = MediaItemDetailPageViewController(item: title("episode", .episode, on: server.id), seriesTitle: nil,
                                                     onPlay: { _, _ in })
        host.present(page, animated: false)
        await eventually { page.viewIfLoaded?.window != nil }
        XCTAssertNotNil(page.viewIfLoaded?.window, "premise: the episode's page is on screen")
        let scroll = try XCTUnwrap(page.view.subviews.compactMap { $0 as? UIScrollView }.first,
                                   "premise: the page scrolls to its details")
        XCTAssertEqual(scroll.contentOffset.y, 0, "premise: the page is at its top")
        aStartIsUnderWay()
        RemediaPlayCarry.begin(over: page, showing: picture())
        XCTAssertNotNil(raised(over: page.view), "premise: the picture is up while the episode starts")

        page.pressesBegan([Press(.downArrow)], with: nil)
        try await Task.sleep(for: .milliseconds(500))   // what a press sets going is under way by now
        XCTAssertEqual(scroll.contentOffset.y, 0, "Down took the page to its details, under its picture")

        RemediaPlayCarry.failed()
        XCTAssertTrue(pictures(in: page.view).isEmpty, "premise: the picture has come down")
        page.pressesBegan([Press(.downArrow)], with: nil)
        XCTAssertGreaterThan(scroll.contentOffset.y, 0, "with the picture down, Down takes the page to its details again")
    }
}
