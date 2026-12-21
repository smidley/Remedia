// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
import UIKit
@testable import Remedia

/// The Shortlist's page and its bar on Home, on a stand-in server. A unit test has none of tvOS's own
/// focus moves: what the page draws, and what it asks the server, is what these read.
@MainActor
final class RemediaShortlistPageTests: XCTestCase {
    private var suite: UserDefaults!
    private var suiteName = ""
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    override func setUp() {
        super.setUp()
        suiteName = "RemediaShortlistPageTests.\(UUID().uuidString)"
        suite = UserDefaults(suiteName: suiteName)
        RemediaShortlist.defaults = suite
    }

    override func tearDown() {
        RemediaShortlist.defaults = .standard
        suite.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func item(_ id: String, in server: JellyfinProvider, runtime: TimeInterval? = 5_400) -> MediaItem {
        MediaItem(ref: .init(providerID: server.id, itemID: id), kind: .movie, title: "Film \(id)", sortTitle: nil, overview: nil,
                  year: 2001, runtime: runtime, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil,
                  childProgress: nil, userState: .init(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: .init(poster: nil, backdrop: nil, thumbnail: nil, logo: nil), parentArtwork: nil, grandparentArtwork: nil)
    }

    private func stage(_ fake: FakeJellyfinServer) -> JellyfinProvider {
        let server = JellyfinProvider(serverID: "shortlist-page", displayName: "NAS", userID: "viewer",
                                      client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture", transport: fake.transport))
        MediaProviderRegistry.shared.register(server)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: server.id) }
        return server
    }

    private func descendants(of view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants(of: $0) } }

    private func titles(on page: RemediaShortlistViewController) -> [String] {
        descendants(of: page.view).compactMap { ($0 as? RemediaFunnelChoiceView)?.accessibilityLabel?.components(separatedBy: ",").first }
    }

    private func eventually(_ holds: () -> Bool) async {
        let end = ContinuousClock.now + .seconds(5)
        while !holds(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(10)) }
    }

    func test_thePage_showsTheTitles_asksTheServerOnce_dropsWhatWasWatched_andFollowsARemoval() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("Items", body: #"{"Items":[{"Id":"a","Name":"Film a","Type":"Movie","RunTimeTicks":54000000000},{"Id":"b","Name":"Film b","Type":"Movie","RunTimeTicks":54000000000,"UserData":{"Played":true}},{"Id":"c","Name":"Film c","Type":"Movie","RunTimeTicks":54000000000}],"TotalRecordCount":3}"#)
        let server = stage(fake)
        XCTAssertTrue(RemediaNetworkStore.signedIn === server, "premise: the stand-in server is the one the app is signed in to")
        for id in ["a", "b", "c"] { RemediaShortlist.toggle(item(id, in: server)) }

        let page = RemediaShortlistViewController(server: server)
        page.loadViewIfNeeded()
        page.view.frame = screen
        XCTAssertEqual(titles(on: page).count, 3, "the saved list is drawn at once, before the server answers")

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.frame = screen
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
            appWindow?.makeKey()
        }

        // On screen, the page asks the server which of its titles were watched: one request, one id list.
        await eventually { self.titles(on: page).count == 2 }
        XCTAssertEqual(titles(on: page), ["Film a", "Film c"], "the watched title left, the others stayed in their order")
        XCTAssertEqual(RemediaShortlist.titles().map(\.ref.itemID), ["a", "c"])
        let asks = fake.requests.filter { $0.url?.path.hasSuffix("Items") == true }
        XCTAssertEqual(asks.count, 1)
        XCTAssertEqual(URLComponents(url: try XCTUnwrap(asks.first?.url), resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "ids" }?.value, "a,b,c")

        // A title taken off, from the menu or anywhere: the page draws what is left.
        RemediaShortlist.toggle(item("a", in: server))
        await eventually { self.titles(on: page).count == 1 }
        XCTAssertEqual(titles(on: page), ["Film c"])
    }

    /// A page that sits behind the player is not listening: what changed meanwhile is drawn as it comes back.
    func test_aListThatChangedWhileThePageWasNotListening_isDrawnAsItAppears() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("Items", status: 500)   // the server says nothing: only the page's own look can redraw it
        let server = stage(fake)
        for id in ["a", "b"] { RemediaShortlist.toggle(item(id, in: server)) }
        let page = RemediaShortlistViewController(server: server)
        page.loadViewIfNeeded()
        page.view.frame = screen
        XCTAssertEqual(titles(on: page).count, 2)
        RemediaShortlist.toggle(item("b", in: server))   // no observer yet: the page does not hear it
        XCTAssertEqual(titles(on: page).count, 2, "premise: the page has not heard of the change")

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.frame = screen
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
            appWindow?.makeKey()
        }
        await eventually { self.titles(on: page).count == 1 }
        XCTAssertEqual(titles(on: page), ["Film a"])
    }

    /// A page that comes up with nothing to show closes itself, and takes what is over it along.
    func test_aPageThatAppearsWithAnEmptyList_closesItself() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("Items", body: #"{"Items":[],"TotalRecordCount":0}"#)
        let server = stage(fake)
        RemediaShortlist.toggle(item("a", in: server))
        let page = RemediaShortlistViewController(server: server)
        page.loadViewIfNeeded()
        RemediaShortlist.toggle(item("a", in: server))   // emptied before it appears

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let host = UIViewController()
        let window = UIWindow(windowScene: scene)
        window.frame = screen
        window.rootViewController = host
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
            appWindow?.makeKey()
        }
        host.present(page, animated: false)
        await eventually { host.presentedViewController == nil }
        XCTAssertNil(host.presentedViewController, "the empty page went")
    }

    /// Brings the page up over a host, as Home does, and tears it down with the test.
    private func present(_ page: RemediaShortlistViewController) throws -> UIViewController {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let host = UIViewController()
        let window = UIWindow(windowScene: scene)
        window.frame = screen
        window.rootViewController = host
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
            appWindow?.makeKey()
        }
        host.present(page, animated: false)
        return host
    }

    /// The registry is brought in line again (a read, a return to the app): the same user's sign-in is a new
    /// provider object. The page is still that user's and stays.
    func test_theSameUsersSignIn_builtAnew_whileThePageIsOpen_keepsThePage() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("Items", status: 500)
        let server = stage(fake)
        for id in ["a", "b"] { RemediaShortlist.toggle(item(id, in: server)) }
        let page = RemediaShortlistViewController(server: server)
        let host = try present(page)
        await eventually { self.titles(on: page).count == 2 }

        let rebuilt = JellyfinProvider(serverID: "shortlist-page", displayName: "NAS", userID: "viewer",
                                       client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "renewed", transport: fake.transport))
        MediaProviderRegistry.shared.register(rebuilt)
        XCTAssertFalse(RemediaNetworkStore.signedIn === server, "premise: the sign-in is another object now")
        RemediaShortlist.toggle(item("c", in: rebuilt))   // anything that tells the page the list changed
        await eventually { self.titles(on: page).count == 3 }
        XCTAssertEqual(titles(on: page).count, 3, "the page drew the list again")
        XCTAssertTrue(host.presentedViewController === page, "and stayed")
    }

    /// Another user is another sign-in: the page goes.
    func test_anotherUsersSignIn_whileThePageIsOpen_closesThePage() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("Items", status: 500)
        let server = stage(fake)
        RemediaShortlist.toggle(item("a", in: server))
        let page = RemediaShortlistViewController(server: server)
        let host = try present(page)
        await eventually { self.titles(on: page).count == 1 }

        let other = JellyfinProvider(serverID: "shortlist-page", displayName: "NAS", userID: "someone-else",
                                     client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "other", transport: fake.transport))
        MediaProviderRegistry.shared.register(other)
        RemediaShortlist.toggle(item("b", in: other))
        await eventually { host.presentedViewController == nil }
        XCTAssertNil(host.presentedViewController)
    }

    /// A server that does not answer (or answers an error) changes nothing: the page keeps its list.
    func test_aReadThatFails_keepsThePageAndItsList() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("Items", status: 500)
        let server = stage(fake)
        for id in ["a", "b"] { RemediaShortlist.toggle(item(id, in: server)) }
        let page = RemediaShortlistViewController(server: server)
        let host = try present(page)
        await eventually { !fake.requests.filter { $0.url?.path.hasSuffix("Items") == true }.isEmpty }
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(host.presentedViewController === page)
        XCTAssertEqual(titles(on: page).count, 2)
        XCTAssertEqual(RemediaShortlist.titles().count, 2)
    }

    // MARK: - An episode or a season in a result is set aside as its show

    private func episode(of showID: String, in server: JellyfinProvider, kind: MediaKind = .episode, hasShow: Bool = true) -> MediaItem {
        let show = hasShow ? MediaItemRef(providerID: server.id, itemID: showID) : nil
        return MediaItem(ref: .init(providerID: server.id, itemID: "ep-\(showID)"), kind: kind, title: "Episode", sortTitle: nil, overview: nil,
                         year: 2001, runtime: 2_700, parentRef: kind == .season ? show : nil,
                         grandparentRef: kind == .episode ? show : nil, episodeNumber: 1, seasonNumber: 1,
                         childProgress: nil, userState: .init(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                         artwork: .init(poster: nil, backdrop: nil, thumbnail: nil, logo: nil), parentArtwork: nil, grandparentArtwork: nil)
    }

    private func showAnswer(played: Bool = false) -> String {
        #"{"Items":[{"Id":"s1","Name":"The Show","Type":"Series","RunTimeTicks":27000000000,"UserData":{"Played":\#(played)}}],"TotalRecordCount":1}"#
    }

    func test_anEpisodeOrSeason_isSetAside_asItsShow_andTakenOffAgain() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("Items", body: showAnswer())
        let server = stage(fake)
        for kind in [MediaKind.episode, .season] {
            let result = episode(of: "s1", in: server, kind: kind)
            let add = RemediaShortlistMenu.action(for: result, provider: server)
            XCTAssertEqual(add?.title, "Add to Shortlist", "\(kind) result offers the row")
            add?.handler()
            await eventually { RemediaShortlist.titles().count == 1 }
            XCTAssertEqual(RemediaShortlist.titles().map(\.ref.itemID), ["s1"], "the show is on the list, not the \(kind)")
            XCTAssertEqual(RemediaShortlist.titles().first?.kind, .show)
            let remove = RemediaShortlistMenu.action(for: result, provider: server)
            XCTAssertEqual(remove?.title, "Remove from Shortlist", "and the \(kind) says so once its show is on it")
            remove?.handler()
            XCTAssertTrue(RemediaShortlist.titles().isEmpty)
        }
    }

    /// A show that is watched is set aside too, with the date of its last watch (a show has none of its own: the server
    /// is asked for its newest played episode), so it leaves only when an episode is watched after that.
    func test_anEpisodeWhoseShowIsWatched_setsTheShowAside_markedWithItsLastWatch() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("Items", query: ["parentId": "s1"], body: #"{"Items":[{"Id":"e1","Name":"E","Type":"Episode","UserData":{"Played":true,"LastPlayedDate":"2026-01-02T00:00:00Z"}}],"TotalRecordCount":1}"#)
        fake.respond("Items", body: showAnswer(played: true))
        let server = stage(fake)
        let result = episode(of: "s1", in: server)
        RemediaShortlistMenu.action(for: result, provider: server)?.handler()
        await eventually { RemediaShortlist.titles().count == 1 }
        XCTAssertEqual(RemediaShortlist.titles().map(\.ref.itemID), ["s1"])
        let mark = RemediaShortlist.markers()["s1"]
        XCTAssertEqual(mark?.watched, true)
        XCTAssertEqual(mark?.since, ISO8601DateFormatter().date(from: "2026-01-02T00:00:00Z"))
        XCTAssertNil(RemediaShortlistMenu.action(for: episode(of: "s1", in: server, hasShow: false), provider: server),
                     "an episode that does not say its show has no row")
    }

    func test_aServerThatDoesNotAnswer_setsNoShowAside() async throws {
        let server = stage(FakeJellyfinServer())
        RemediaShortlistMenu.action(for: episode(of: "s1", in: server), provider: server)?.handler()
        try? await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(RemediaShortlist.titles().isEmpty)
    }

    /// A watched show on the list is dated from its episodes when the page reads the server, so a show watched
    /// again leaves and one that is not stays.
    func test_aWatchedShowOnTheList_isDatedFromItsEpisodes_whenTheServerIsRead() async throws {
        let fake = FakeJellyfinServer()
        let day = ISO8601DateFormatter().date(from: "2026-01-02T00:00:00Z")!
        fake.respond("Items", query: ["parentId": "s1"], body: #"{"Items":[{"Id":"e1","Name":"E","Type":"Episode","UserData":{"Played":true,"LastPlayedDate":"2026-03-04T00:00:00Z"}}],"TotalRecordCount":1}"#)
        fake.respond("Items", body: showAnswer(played: true))
        let server = stage(fake)
        let show = MediaItem(ref: .init(providerID: server.id, itemID: "s1"), kind: .show, title: "The Show", sortTitle: nil, overview: nil,
                             year: 2001, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil,
                             childProgress: nil, userState: .init(isPlayed: true, viewOffset: 0, isFavorite: false, lastViewedAt: day),
                             artwork: .init(poster: nil, backdrop: nil, thumbnail: nil, logo: nil), parentArtwork: nil, grandparentArtwork: nil)
        RemediaShortlist.toggle(show)
        XCTAssertEqual(RemediaShortlist.markers()["s1"]?.since, day)
        await RemediaShortlist.refresh(from: server)
        XCTAssertTrue(RemediaShortlist.titles().isEmpty, "an episode was watched in March, after the show was set aside in January")
        XCTAssertTrue(fake.requests.contains { $0.url!.query?.contains("parentId=s1") == true })
    }

    func test_theLongPressMenu_ofAnEpisodeResult_hasTheRow() {
        let server = stage(FakeJellyfinServer())
        let sections = HomeViewController.providerTileMenuSections(
            for: episode(of: "s1", in: server), provider: server, isContinueWatching: false, onWatchFromBeginning: {}, onMoreInfo: {})
        XCTAssertTrue(sections.flatMap { $0 }.contains { $0.title == "Add to Shortlist" })
    }

    func test_theBarOnHome_isThereOnlyWhileTheShortlistHoldsATitle_andItsCountIsInItsIdentity() {
        let fake = FakeJellyfinServer()
        let server = stage(fake)
        let first = RemediaFunnelEntry.inserted(into: [], available: true)
        XCTAssertFalse(first.contains { $0.id == RemediaFunnelEntry.shortlistID }, "an empty shortlist has no bar")

        RemediaShortlist.toggle(item("a", in: server))
        let one = RemediaFunnelEntry.inserted(into: [], available: true)
        let bar = one.first { $0.id == RemediaFunnelEntry.shortlistID }
        XCTAssertEqual(bar?.items.first?.title, "Shortlist")
        // Find something to watch stands before it, when it is switched on.
        if let funnel = one.firstIndex(where: { $0.id == RemediaFunnelEntry.sectionID }) {
            XCTAssertLessThan(funnel, try! XCTUnwrap(one.firstIndex { $0.id == RemediaFunnelEntry.shortlistID }))
        }
        RemediaShortlist.toggle(item("b", in: server))
        let two = RemediaFunnelEntry.inserted(into: [], available: true).first { $0.id == RemediaFunnelEntry.shortlistID }
        XCTAssertNotEqual(bar?.items.first?.ref, two?.items.first?.ref, "a bar whose count changed is drawn again")
        XCTAssertTrue(RemediaFunnelEntry.isEntry(try! XCTUnwrap(two)))
        // Nobody signed in: neither bar.
        XCTAssertTrue(RemediaFunnelEntry.inserted(into: [], available: false).isEmpty)
        // Home's own rows come through: an empty-handed call leaves a list with the rows it was handed.
        XCTAssertTrue(RemediaNetworkRow.comesLate(RemediaFunnelEntry.shortlistID))
    }
}
