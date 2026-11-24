// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaHomeLaunchTests.swift
//  RemediaTests
//
//  Home at launch: its first look before the
//  servers' first read is loading, and it shows its rows together with its big picture, waiting
//  `RemediaHomeLaunch.pictureWait` at most for the picture.
//

import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaHomeLaunchTests: XCTestCase {
    private let server = StubMediaProvider(id: "jellyfin:scope-test", kind: .jellyfin)   // the server `signIn()` stores

    override func setUp() async throws {
        try await super.setUp()
        let wait = RemediaHomeLaunch.pictureWait
        addTeardownBlock { @MainActor [server] in
            MediaProviderRegistry.shared.unregister(providerID: server.id)
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
            ServerDataStore.shared.reload()
            RemediaHomeLaunch.pictureWait = wait
        }
    }

    // MARK: - The first look

    /// The store lists the servers signed in from its start and reads them once the launch has made their
    /// providers. Home looked before that, said the library was empty and gave its button focus.
    func test_homesFirstLook_beforeTheServersFirstRead_isLoading_notAnEmptyLibrary() async throws {
        let store = ServerDataStore.shared
        MediaProviderRegistry.shared.register(server)
        try signIn()
        store.reload()
        await eventually("the store lists the server") { store.sources.map(\.providerID) == [self.server.id] && !store.isLoading }
        // The launch before its set-up: the server signed in, its provider not made, nothing read.
        MediaProviderRegistry.shared.unregister(providerID: server.id)
        XCTAssertTrue(MediaProviderRegistry.shared.secondaryProviders.isEmpty, "no other test left a provider behind")

        let home = try openedHome()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(shownState(in: home.page), "Loading", "a Home not read yet, not an empty library")
        XCTAssertFalse(try pictureWaitIsOver(of: home.page), "and Home's wait for its big picture goes on")

        // The set-up makes the provider and reads: a server with nothing settles as an empty library.
        MediaProviderRegistry.shared.register(server)
        store.reload()
        await eventually("the read ends") { !store.isLoading && self.shownState(in: home.page) != "Loading" }
        XCTAssertNotEqual(shownState(in: home.page), "Loading", "once the read has ended, Home says what it found")
        await eventually("Home's wait is over") { (try? self.pictureWaitIsOver(of: home.page)) == true }
    }

    /// The first look is loading only while a server is signed in and not read yet: nobody's Home has no such
    /// read coming.
    func test_aReadIsDue_onlyWhileAnotherServerIsSignedIn_andItsProviderIsNotMadeYet() throws {
        let none = MediaProviderRegistry()
        XCTAssertFalse(RemediaHomeLaunch.readIsDue(ServerDataStore(observesRefresh: false), providers: none),
                       "no other server signed in, no read due")
        try signIn()
        let signedIn = ServerDataStore()
        XCTAssertTrue(RemediaHomeLaunch.readIsDue(signedIn, providers: none), "a server signed in, its provider not made")
        let made = MediaProviderRegistry()
        made.register(server)
        XCTAssertFalse(RemediaHomeLaunch.readIsDue(signedIn, providers: made), "its provider made: the read is the store's")
    }

    // MARK: - Rows with their big picture

    /// At launch Home opens before the servers' first read, and the read brings titles whose big picture is still
    /// on its way: Home says Loading until the picture comes, and shows its rows with it.
    func test_atLaunch_homeOpensBeforeTheRead_andShowsItsRowsWithTheirBigPicture() async throws {
        let pictures = try heldPictures()
        RemediaHomeLaunch.pictureWait = .seconds(30)
        let address = try await pictures.address()
        let store = ServerDataStore.shared
        MediaProviderRegistry.shared.register(server)
        try signIn()
        store.reload()
        await eventually("the store lists the server") { store.sources.map(\.providerID) == [self.server.id] && !store.isLoading }
        MediaProviderRegistry.shared.unregister(providerID: server.id)   // the launch before its set-up

        let home = try openedHome()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(shownState(in: home.page), "Loading")
        XCTAssertFalse(try pictureWaitIsOver(of: home.page), "nothing has ended Home's wait for its big picture")

        try await readServer(withPicturesAt: address)   // the set-up makes the provider and reads
        await eventually("the big picture is asked for") { pictures.asked >= 1 }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(home.list.isHidden, "no rows while the picture is on its way")
        XCTAssertEqual(shownState(in: home.page), "Loading")
        XCTAssertFalse(try pictureWaitIsOver(of: home.page))

        pictures.release()
        await eventually("Home shows its rows") { !home.list.isHidden }
        XCTAssertNotNil(bigPicture(in: home.page), "with the picture they waited for")
    }

    /// A Home of Jellyfin's showed its rows and then the picture popped in after them.
    func test_aJellyfinHome_showsItsRowsTogetherWithItsBigPicture() async throws {
        let pictures = try heldPictures()
        RemediaHomeLaunch.pictureWait = .seconds(30)
        try await readServer(withPicturesAt: try await pictures.address())

        let home = try openedHome()
        await eventually("the big picture is asked for") { pictures.asked >= 1 }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(home.list.isHidden, "no rows while the picture is on its way")
        XCTAssertEqual(shownState(in: home.page), "Loading")
        XCTAssertFalse(try pictureWaitIsOver(of: home.page))
        let timer = try XCTUnwrap(pictureWaitTimer(of: home.page), "the wait counts its length")

        pictures.release()
        await eventually("Home shows its rows") { !home.list.isHidden }
        XCTAssertNotNil(bigPicture(in: home.page), "with the picture they waited for")
        await eventually("Home's wait is over") { (try? self.pictureWaitIsOver(of: home.page)) == true }
        // The picture ended the wait, and its timer with it: one still counting would end the next wait early.
        XCTAssertTrue(timer.isCancelled, "the timer of the wait the picture ended is stopped")
        XCTAssertNil(try pictureWaitTimer(of: home.page), "and gone, so the next wait counts its own")
    }

    /// A picture that does not come holds the rows `RemediaHomeLaunch.pictureWait` at most, counted from where the
    /// wait began however often Home looks again meanwhile.
    func test_aBigPictureThatDoesNotCome_holdsHomesRowsForItsWaitAndNoLonger() async throws {
        let pictures = try heldPictures()
        RemediaHomeLaunch.pictureWait = .milliseconds(1200)
        try await readServer(withPicturesAt: try await pictures.address())

        let home = try openedHome()
        let opened = ContinuousClock.now
        await eventually("the big picture is asked for") { pictures.asked >= 1 }
        XCTAssertTrue(home.list.isHidden, "the rows wait for the picture")
        // The servers are read again and again while Home waits, and Home looks again each time.
        var shownAfter: Duration?
        while shownAfter == nil, ContinuousClock.now - opened < .seconds(5) {
            ServerDataStore.shared.reload()
            try await Task.sleep(for: .milliseconds(100))
            if !home.list.isHidden { shownAfter = ContinuousClock.now - opened }
        }
        let after = try XCTUnwrap(shownAfter, "the rows never came")
        XCTAssertGreaterThanOrEqual(after, .milliseconds(1000), "not before the wait has run")
        XCTAssertLessThan(after, .milliseconds(3000), "and no later: the wait did not begin again as Home looked again")
        XCTAssertEqual(pictures.sent, 0, "the picture never came")
        XCTAssertNil(bigPicture(in: home.page))

        // A Home that waits again, another user's after a switch of profile, ends that wait by itself too.
        try await switchUser(to: "u2", withPicturesAt: try await pictures.address())
        await eventually("Home waits again") { home.list.isHidden }
        await eventually("for the wait again, and no longer", within: 3) { !home.list.isHidden }
    }

    /// The wait's length is counted from where it begins, not from when its timer first runs: the timer starts behind
    /// whatever the main queue holds then, which at a launch is a long apply of the page.
    func test_aWaitsLength_isCountedFromWhereItBegins_thoughTheMainQueueIsBusy() async throws {
        let pictures = try heldPictures()
        RemediaHomeLaunch.pictureWait = .milliseconds(1200)
        try await readServer(withPicturesAt: try await pictures.address())

        let home = try openedHome()
        let opened = ContinuousClock.now
        XCTAssertNotNil(try pictureWaitTimer(of: home.page), "Home waits for its picture from its first look")
        Thread.sleep(forTimeInterval: 1)   // the main queue busy, as with a long apply: the timer cannot start yet
        await eventually("Home shows its rows without the picture") { !home.list.isHidden }
        XCTAssertLessThan(ContinuousClock.now - opened, .milliseconds(1800), "at the wait's end, not a second later")
        XCTAssertEqual(pictures.sent, 0)
    }

    /// With no title that has a big picture there is nothing to wait for, and once Home has shown its rows a
    /// picture that comes later does not take them away again.
    func test_aJellyfinHome_withNoBigPicture_showsItsRowsAtOnce_andKeepsThemWhenOneComesLater() async throws {
        RemediaHomeLaunch.pictureWait = .seconds(30)
        try await readServer(withPicturesAt: nil)

        let home = try openedHome()
        await eventually("Home shows its rows", within: 2) { !home.list.isHidden }

        let pictures = try heldPictures()
        try await readServer(withPicturesAt: try await pictures.address())
        await eventually("the next read's picture is asked for") { pictures.asked >= 1 }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(home.list.isHidden, "the rows stay while a picture comes")
    }

    /// Once its wait is over, Home looks no more by itself. The wait's end asks for one look, and that look must not
    /// end the wait again and ask for another, one each turn of the main queue for as long as the page lives.
    func test_aHomeWhoseWaitIsOver_looksNoMoreByItself() async throws {
        RemediaHomeLaunch.pictureWait = .seconds(30)
        try await readServer(withPicturesAt: nil)
        let home = try openedHome()
        await eventually("Home shows its rows", within: 2) { !home.list.isHidden }
        XCTAssertTrue(try pictureWaitIsOver(of: home.page))

        let work = try await mainThreadsWork(over: .milliseconds(600))
        print("The main thread's work while Home rests: \(work)")
        XCTAssertLessThan(work, .milliseconds(200), "the main thread rests once Home is up, where looks that ask for looks keep it busy")
    }

    // MARK: - A switch of profile

    /// A switch of profile gives Home another user's rows. Home did not start over at a switch, so the next user's
    /// rows showed at once and its picture popped in after them: also at a start through Who's Watching, where
    /// another face is picked.
    func test_aSwitchOfProfile_showsTheNextUsersRowsTogetherWithTheirBigPicture() async throws {
        RemediaHomeLaunch.pictureWait = .seconds(30)
        try await readServer(withPicturesAt: nil)
        let home = try openedHome()
        await eventually("the first user's rows") { !home.list.isHidden }

        let pictures = try heldPictures()
        try await switchUser(to: "u2", withPicturesAt: try await pictures.address())
        await eventually("the next user's picture is asked for") { pictures.asked >= 1 }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(home.list.isHidden, "no rows while the next user's picture is on its way")
        XCTAssertEqual(shownState(in: home.page), "Loading")

        pictures.release()
        await eventually("Home shows the next user's rows") { !home.list.isHidden }
        XCTAssertNotNil(bigPicture(in: home.page), "with the picture they waited for")
    }

    /// A switch while the user before's rows still wait for their picture gives the next user's rows a wait of
    /// their own, its whole length: the timer of the wait before is stopped with it.
    func test_aSwitchOfProfile_whileHomeWaits_givesTheNextUsersRowsAWaitOfTheirOwn() async throws {
        RemediaHomeLaunch.pictureWait = .seconds(3)
        let first = try heldPictures()
        try await readServer(withPicturesAt: try await first.address())
        let home = try openedHome()
        await eventually("the first user's picture is asked for") { first.asked >= 1 }
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(home.list.isHidden, "the first user's rows still wait")

        let next = try heldPictures()
        let switched = ContinuousClock.now
        try await switchUser(to: "u2", withPicturesAt: try await next.address())
        await eventually("the next user's rows, at the end of their own wait", within: 5) { !home.list.isHidden }
        XCTAssertGreaterThanOrEqual(ContinuousClock.now - switched, .milliseconds(2900),
                                    "not at the end of the wait before, about 2 s after the switch")
    }

    /// A next user whose big picture is the one already up is not held for it: Home draws that user's hero
    /// again, and the picture, in memory, calls back at once.
    func test_aSwitchOfProfile_toAUserWhoseBigPictureIsUpAlready_showsTheirRowsAtOnce() async throws {
        RemediaHomeLaunch.pictureWait = .seconds(30)
        let pictures = try heldPictures()
        pictures.release()
        let address = try await pictures.address()
        try await readServer(withPicturesAt: address)
        let home = try openedHome()
        await eventually("the first user's rows and picture") { !home.list.isHidden && bigPicture(in: home.page) != nil }

        try await switchUser(to: "u2", withPicturesAt: address)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(home.list.isHidden, "the next user's rows are not held for the picture already up")
        XCTAssertNotNil(bigPicture(in: home.page))
    }

    /// Signed out of every server, the app swaps its shell for the setup screen, and the next sign-in makes a
    /// new Home, whose rows wait for their own big picture too.
    func test_aSignInAfterASignOutOfEveryServer_showsHomesRowsTogetherWithTheirBigPicture() async throws {
        RemediaHomeLaunch.pictureWait = .seconds(30)
        try await readServer(withPicturesAt: nil)
        weak var before: HomeViewController?
        do {
            let first = try openedHome()
            before = first.page
            await eventually("the first Home is whole") { !first.list.isHidden && (try? self.pictureWaitIsOver(of: first.page)) == true }
            first.page.view.window?.rootViewController = nil   // the shell goes for the setup screen
        }
        await eventually("the first Home is gone", within: 5) { before == nil }

        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        MediaProviderRegistry.shared.unregister(providerID: server.id)
        ServerDataStore.shared.reload()
        XCTAssertFalse(ServerDataStore.shared.isSignedIn)

        let pictures = try heldPictures()
        try await readServer(withPicturesAt: try await pictures.address())
        let home = try openedHome()
        await eventually("the big picture is asked for") { pictures.asked >= 1 }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(home.list.isHidden, "no rows while the picture is on its way")
        XCTAssertEqual(shownState(in: home.page), "Loading")

        pictures.release()
        await eventually("Home shows its rows") { !home.list.isHidden }
        XCTAssertNotNil(bigPicture(in: home.page), "with the picture they waited for")
    }

    /// A wait's timer that runs out while the app is busy waits its turn. A switch of profile that came first stops
    /// it, and the timer then ends nothing: not the next user's wait, which has only just begun.
    func test_aWaitsTimerThatRanOutBehindASwitch_doesNotEndTheNextUsersWait() async throws {
        RemediaHomeLaunch.pictureWait = .seconds(2)
        let first = try heldPictures()
        try await readServer(withPicturesAt: try await first.address())
        let home = try openedHome()
        await eventually("the first user's picture is asked for") { first.asked >= 1 }
        XCTAssertTrue(home.list.isHidden, "the first user's rows wait")
        XCTAssertNotNil(try pictureWaitTimer(of: home.page), "and their wait counts")
        let next = try heldPictures()
        let address = try await next.address()

        // A switch, as `switchUser` makes it with nothing awaited, and then the app busy past the end of the wait:
        // the timer's turn comes after the switch's.
        ServerDataStore.shared.remediaForget()
        try startReading(withPicturesAt: address, as: "u2")
        RemediaHomeLaunch.pictureWait = .seconds(30)
        Thread.sleep(forTimeInterval: 2.2)

        await eventually("the next user's picture is asked for") { next.asked >= 1 }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(home.list.isHidden, "the next user's rows wait for their own picture")
        XCTAssertEqual(shownState(in: home.page), "Loading")

        next.release()
        await eventually("Home shows the next user's rows") { !home.list.isHidden }
        XCTAssertNotNil(bigPicture(in: home.page), "with the picture they waited for")
    }

    // MARK: - Helpers

    private func signIn(as user: String = "u1") throws {
        let account = JellyfinSession.Account(
            serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "scope-test",
            serverName: "Den", userID: user, userName: "scott")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
    }

    /// The server with a film library whose newest titles have big pictures at `address`, or none, read.
    private func readServer(withPicturesAt address: String?, as user: String = "u1") async throws {
        let backdrop = try startReading(withPicturesAt: address, as: user)
        let store = ServerDataStore.shared
        await eventually("the server's rows") {
            !store.isLoading && !store.homeRows.isEmpty && store.homeRows.first?.items.first?.artwork.backdrop == backdrop
        }
    }

    /// `readServer`'s server, its read begun with nothing awaited. The first title's big picture.
    @discardableResult
    private func startReading(withPicturesAt address: String?, as user: String = "u1") throws -> URL? {
        let films = (0..<3).map { index in
            MediaItem(
                ref: MediaItemRef(providerID: server.id, itemID: "film-\(index)"), kind: .movie, title: "Film \(index + 1)",
                sortTitle: nil, overview: nil, year: 2025, runtime: 6000, parentRef: nil, grandparentRef: nil,
                episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                artwork: MediaArtwork(poster: nil, backdrop: address.flatMap { URL(string: "\($0)/wide-\(index).png") },
                                      thumbnail: nil, logo: nil),
                parentArtwork: nil, grandparentArtwork: nil)
        }
        let library = MediaLibrary(id: "films", providerID: server.id, title: "Films", kind: .movies)
        server.libraryList = [library]
        server.hubsByLibrary = ["films": [MediaHub(id: "films.recentlyAdded", providerID: server.id,
                                                   title: "Recently Added in Films", style: .shelf, items: films)]]
        MediaProviderRegistry.shared.register(server)
        try signIn(as: user)
        ServerDataStore.shared.reload()
        return films.first?.artwork.backdrop
    }

    /// What a switch of profile does to the store (`RemediaProfileGate.enter`): the rows the user before left
    /// are dropped, the next user is signed in, and the store reads the server as that user.
    private func switchUser(to user: String, withPicturesAt address: String?) async throws {
        ServerDataStore.shared.remediaForget()
        try await readServer(withPicturesAt: address, as: user)
    }

    /// Home as it opens.
    private func openedHome() throws -> (page: HomeViewController, list: UICollectionView) {
        let page = HomeViewController(mode: .home)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor [weak page] in
            window.rootViewController = nil
            window.isHidden = true
            // The page lives on for a moment (the tasks it starts as it loads hold it), and follows the store
            // meanwhile: a later test's sign-in would reach it.
            let end = Date().addingTimeInterval(5)
            while page != nil, Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
            XCTAssertNil(page, "the page is gone before the next test")
        }
        let list = try XCTUnwrap(page.view.subviews.compactMap { $0 as? UICollectionView }.first)
        return (page, list)
    }

    /// The words of the state Home shows over its rows, or nil when it shows none.
    private func shownState(in page: HomeViewController) -> String? {
        guard let state = views(HomeStateView.self, in: page.view).first(where: { !$0.isHidden }) else { return nil }
        return views(UILabel.self, in: state).compactMap(\.text).first { !$0.isEmpty }
    }

    /// The big picture Home's backdrop shows, if it shows one.
    private func bigPicture(in page: HomeViewController) -> UIImage? {
        views(HeroBackdropView.self, in: page.view).first.flatMap { backdrop in
            views(UIImageView.self, in: backdrop).compactMap(\.image).first
        }
    }

    /// The page's timer for its wait for the big picture, read by name: the test says so when it is renamed.
    private func pictureWaitTimer(of page: HomeViewController) throws -> Task<Void, Never>? {
        let timer = try XCTUnwrap(Mirror(reflecting: page).children.first { $0.label == "remediaPictureWait" },
                                  "the page has no `remediaPictureWait`: read this test again")
        return timer.value as? Task<Void, Never>
    }

    private func pictureWaitIsOver(of page: HomeViewController) throws -> Bool {
        let shown = try XCTUnwrap(Mirror(reflecting: page).children.first { $0.label == "remediaPictureShown" },
                                  "the page has no `remediaPictureShown`: read this test again")
        return try XCTUnwrap(shown.value as? Bool)
    }

    /// The main thread's own processor time while `duration` passes (the test runs on it).
    private func mainThreadsWork(over duration: Duration) async throws -> Duration {
        func used() -> Duration {
            var info = thread_basic_info()
            var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    thread_info(pthread_mach_thread_np(pthread_self()), thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
                }
            }
            XCTAssertEqual(result, KERN_SUCCESS)
            return .seconds(info.user_time.seconds + info.system_time.seconds)
                + .microseconds(info.user_time.microseconds + info.system_time.microseconds)
        }
        XCTAssertTrue(Thread.isMainThread)
        let before = used()
        try await Task.sleep(for: duration)
        XCTAssertTrue(Thread.isMainThread)
        return used() - before
    }

    /// A picture server that holds every request until released, and releases at the test's end, so no
    /// request of this test is still waiting in a later one.
    private func heldPictures() throws -> HeldPictures {
        let pictures = try HeldPictures(picture: picture())
        addTeardownBlock { pictures.release() }
        return pictures
    }

    private func picture() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 36), format: format).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        }
    }

    private func views<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        root.subviews.flatMap { view -> [T] in (view as? T).map { [$0] } ?? views(type, in: view) }
    }

    private func eventually(_ what: String, within seconds: Double = 3, _ holds: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !holds() {
            guard Date() < end else { return XCTFail("\(what): not within \(seconds) s") }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
}
