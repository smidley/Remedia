// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaServerReadsTests.swift
//  RemediaTests
//
//  When every server's rows are read again, and what Home says of a read that failed
//  (`RemediaServerReads`).
//
//  A read is told by when it began (`RemediaServerReads.began`), on a clock the test moves. The
//  stand-in server's own requests are no measure: it is registered under the signed-in id, so the
//  app's own store asks it too whenever it reads its servers.
//

import Combine
import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaServerReadsTests: XCTestCase {
    private var savedJellyfin: Data?
    private var clock = Date(timeIntervalSince1970: 2_000_000)
    private var playerOnScreen = true

    override func setUp() async throws {
        try await super.setUp()
        savedJellyfin = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
    }

    // MARK: - Helpers

    /// A Jellyfin server of the test's own, signed in to: a film library with one new film.
    @discardableResult
    private func signedInServer() throws -> StubMediaProvider {
        let server = StubMediaProvider(id: "jellyfin:scope-test", kind: .jellyfin)
        server.libraryList = [MediaLibrary(id: "films", providerID: server.id, title: "Films", kind: .movies)]
        server.hubsByLibrary = ["films": [MediaHub(id: "films.recentlyAdded", providerID: server.id, title: "Recently Added",
                                                   style: .shelf, items: [JellyfinFixtures.mediaItem("film", providerID: server.id)])]]
        let account = JellyfinSession.Account(
            serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "scope-test",
            serverName: "Den", userID: "u1", userName: "scott")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        MediaProviderRegistry.shared.register(server)
        let links = DeepLinkHandler.shared, wasReady = links.isShellReady   // reading the servers tells the link handler
        let saved = savedJellyfin
        addTeardownBlock { @MainActor in
            MediaProviderRegistry.shared.unregister(providerID: server.id)
            if let saved {
                UserDefaults.standard.set(saved, forKey: JellyfinSession.accountKey)
            } else {
                UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
            }
            ServerDataStore.shared.reload()
            links.isShellReady = wasReady
        }
        return server
    }

    /// A store of the test's own, on the test's clock, with a player on screen while `playerOnScreen` says so.
    private func store(observing: Bool) -> ServerDataStore {
        let store = ServerDataStore(observesRefresh: observing)
        store.remediaReads.now = { [unowned self] in self.clock }
        store.remediaReads.playerUp = { [unowned self] in self.playerOnScreen }
        return store
    }

    /// Waits until a store's read has ended, five seconds at most.
    private func settled(_ store: ServerDataStore) async {
        let limit = Date().addingTimeInterval(5)
        while store.isLoading, Date() < limit { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(store.isLoading, "the read never ended")
    }

    /// What a page's state view says, when it shows one.
    private func said(by page: UIViewController) -> [String] {
        func views<V: UIView>(_ type: V.Type, in root: UIView) -> [V] {
            root.subviews.flatMap { [$0 as? V].compactMap { $0 } + views(type, in: $0) }
        }
        return views(HomeStateView.self, in: page.view).filter { !$0.isHidden }
            .flatMap { views(UILabel.self, in: $0).filter { !$0.isHidden }.compactMap(\.text) }
    }

    /// Home in a window of its own on the simulator's screen.
    private func homeInAWindow() throws -> HomeViewController {
        let page = HomeViewController(mode: .home)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in window.isHidden = true }
        return page
    }

    /// How many times Home has applied its page, once the count has held for half a second (five seconds at most).
    private func quietApplies(of home: HomeViewController) async -> Int {
        let limit = Date().addingTimeInterval(5)
        var count = home.remediaPageApplies, since = Date()
        while Date() < limit, Date().timeIntervalSince(since) < 0.5 {
            try? await Task.sleep(for: .milliseconds(20))
            if home.remediaPageApplies != count { count = home.remediaPageApplies; since = Date() }
        }
        return count
    }

    /// Home on the simulator's screen, once it has said something that is not "Loading".
    private func homeOnScreen() async throws -> HomeViewController {
        let page = try homeInAWindow()
        let limit = Date().addingTimeInterval(5)
        while Date() < limit, said(by: page).isEmpty || said(by: page).contains("Loading") {
            try await Task.sleep(for: .milliseconds(20))
        }
        return page
    }

    // MARK: - Home's rows, handed on when they change

    /// A read that brings back what the store holds hands Home no new rows; one in which a title's
    /// watched mark changed hands them on once. Pins the line marked "Remedia:" in `publish()`.
    func test_aReadThatChangesNothing_handsOnNoNewRows_andAWatchedMarkHandsThemOnOnce() async throws {
        let server = try signedInServer()
        let store = store(observing: false)
        store.reload()
        await settled(store)
        XCTAssertFalse(store.homeRows.isEmpty, "premise: the film's row is read")
        var handed = 0
        let following = store.$homeRows.dropFirst().sink { _ in handed += 1 }
        defer { following.cancel() }

        store.reload()
        await settled(store)
        XCTAssertEqual(handed, 0, "a read that changed nothing handed the rows on again")

        server.hubsByLibrary["films"] = [MediaHub(id: "films.recentlyAdded", providerID: server.id, title: "Recently Added",
                                                  style: .shelf, items: [JellyfinFixtures.mediaItem("film", providerID: server.id, played: true)])]
        store.reload()
        await settled(store)
        XCTAssertEqual(handed, 1, "a watched mark on a title of a row is a change, handed on once")
    }

    /// A read that changes nothing applies Home's page no times, one that changes a row once, and
    /// one that fails with rows on screen keeps them and applies nothing. Pins the line marked
    /// "Remedia:" on Home's loading flag, and with it the one in the store's `publish()`.
    func test_home_aReadThatChangesNothing_appliesItsPageNoTimes_andOneThatChangesARowOnce() async throws {
        let server = try signedInServer()
        let servers = ServerDataStore.shared   // the one Home reads
        servers.reload()
        await settled(servers)
        XCTAssertFalse(servers.homeRows.isEmpty, "premise: the film's row is read")
        let home = try homeInAWindow()
        let drawn = await quietApplies(of: home)
        XCTAssertGreaterThan(drawn, 0, "premise: Home has drawn its rows")

        servers.reload()
        await settled(servers)
        let afterNothing = await quietApplies(of: home)
        XCTAssertEqual(afterNothing, drawn, "a read that changed nothing applied Home's page")

        server.hubsByLibrary["films"] = [MediaHub(id: "films.recentlyAdded", providerID: server.id, title: "Recently Added",
                                                  style: .shelf, items: [JellyfinFixtures.mediaItem("film", providerID: server.id, played: true)])]
        servers.reload()
        await settled(servers)
        let afterAMark = await quietApplies(of: home)
        XCTAssertEqual(afterAMark, drawn + 1, "a read that changed a row applies the page once")

        server.librariesError = MediaProviderError.unreachable
        servers.reload()
        await settled(servers)
        let afterAFailure = await quietApplies(of: home)
        XCTAssertEqual(afterAFailure, drawn + 1, "a read that failed with rows on screen applied the page")
        XCTAssertTrue(said(by: home).isEmpty, "Home keeps its rows: \(said(by: home))")
    }

    /// With every row of the server hidden from Home and nothing pinned, Home holds rows it shows
    /// none of, so it says the library is empty. A read that fails there says that the server could
    /// not be reached, and the next read that goes well takes that back: the loading flag turning
    /// is how Home learns of both. Pins the line marked "Remedia:" on Home's loading flag.
    func test_home_withEveryRowHidden_saysWhenAReadFails_andWhenTheNextGoesWell() async throws {
        let server = try signedInServer()
        let servers = ServerDataStore.shared   // the one Home reads
        servers.reload()
        await settled(servers)
        let rows = servers.homeRows.compactMap(\.hubIdentifier)
        XCTAssertFalse(rows.isEmpty, "premise: the film's row is read")
        let hiddenBefore = HomeRowSettings.hiddenIdentifiers
        addTeardownBlock { @MainActor in rows.forEach { HomeRowSettings.setHidden(hiddenBefore.contains($0), for: $0) } }
        rows.forEach { HomeRowSettings.setHidden(true, for: $0) }
        XCTAssertTrue(servers.visibleHomeRows.isEmpty, "premise: Home shows none of its rows")
        let home = try await homeOnScreen()
        XCTAssertTrue(said(by: home).contains("Your library appears to be empty."), "premise: \(said(by: home))")

        server.librariesError = MediaProviderError.unreachable
        servers.reload()
        await settled(servers)
        var limit = Date().addingTimeInterval(5)
        while Date() < limit, !said(by: home).contains("Unable to Load") { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(said(by: home).contains("Unable to Load"), "a read that failed: \(said(by: home))")

        server.librariesError = nil
        servers.reload()
        await settled(servers)
        limit = Date().addingTimeInterval(5)
        while Date() < limit, said(by: home).contains("Unable to Load") { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(said(by: home).contains("Your library appears to be empty."), "a read that went well: \(said(by: home))")
    }

    // MARK: - Behind a film

    /// A film played to its end said three times that its title is watched: at its credits, at the
    /// stream's end, and as its player closed. Each read every server's rows, and Home was on
    /// screen only for the last. Pins the store's observer, which is the line marked "Remedia:"
    /// in `ServerDataStore.init`, and the line that follows the player there.
    func test_aWatchStateChangeBehindAFilm_waits_andThePlayersLastWordReadsOnce() async throws {
        try signedInServer()
        let store = store(observing: true)
        let center = NotificationCenter.default
        addTeardownBlock { @MainActor in center.post(name: .playbackStopped, object: nil) }

        center.post(name: .playbackStarted, object: nil)
        clock += 100
        center.post(name: .watchStateChanged, object: nil)   // its credits: the title is marked watched
        clock += 100
        center.post(name: .watchStateChanged, object: nil)   // the stream's end marks it again
        XCTAssertNil(store.remediaReads.began, "nothing is read behind a film: Home is not on screen")
        XCTAssertTrue(store.remediaReads.owed, "the change waits")

        center.post(name: .playbackStopped, object: nil)    // the player closes, and is on screen as it goes
        XCTAssertNil(store.remediaReads.began, "nor as it closes: its stop has not reached the server yet")
        clock += 1
        center.post(name: .watchStateChanged, object: nil)   // the player's last word, after its stop

        XCTAssertEqual(store.remediaReads.began, clock, "which reads")
        XCTAssertFalse(store.remediaReads.owed, "and nothing waits any more")
        await settled(store)
        XCTAssertEqual(store.homeRows.map(\.id), ["jellyfin:scope-test|films.recentlyAdded"], "the rows are the server's")
    }

    /// Outside a film a watch-state change reads at once, as it did: Mark as Watched in a menu.
    func test_aWatchStateChange_withNoFilmPlaying_readsAtOnce() async throws {
        try signedInServer()
        let store = store(observing: true)

        NotificationCenter.default.post(name: .watchStateChanged, object: nil)

        XCTAssertEqual(store.remediaReads.began, clock)
        await settled(store)
    }

    /// The player's word that it started is believed only while a player is on screen. One that
    /// went without saying that it stopped must not hold every later change back.
    func test_aFilmThatWentWithoutSayingSo_holdsNoReadBack() async throws {
        try signedInServer()
        let store = store(observing: true)
        let center = NotificationCenter.default
        addTeardownBlock { @MainActor in center.post(name: .playbackStopped, object: nil) }
        center.post(name: .playbackStarted, object: nil)
        playerOnScreen = false   // its page was let go, and never said it stopped

        center.post(name: .watchStateChanged, object: nil)

        XCTAssertEqual(store.remediaReads.began, clock, "the change is read for")
        XCTAssertFalse(store.remediaReads.owed)
        await settled(store)
    }

    /// Top Shelf is seen from outside the app. Leaving with a change waiting (the TV button during
    /// the credits) reads at once, so the title just finished is not left on the Home screen. On a
    /// notification center of the test's own: the real notice would tell the whole app that it left.
    func test_leavingTheApp_withAChangeWaiting_readsAtOnce_andOnce() async throws {
        try signedInServer()
        let store = store(observing: false)
        let center = NotificationCenter()
        store.remediaReads.follow(store, center: center)
        center.post(name: .playbackStarted, object: nil)
        store.remediaWatchStateChanged()
        XCTAssertNil(store.remediaReads.began, "premise: the change waits behind the film")

        clock += 30
        center.post(name: UIApplication.willResignActiveNotification, object: nil)

        XCTAssertEqual(store.remediaReads.began, clock, "the rows are read as the app is left")
        let read = clock
        await settled(store)   // that read ended well, so the change no longer waits
        clock += 30
        center.post(name: UIApplication.willResignActiveNotification, object: nil)
        XCTAssertEqual(store.remediaReads.began, read, "and not again: nothing waits")
    }

    /// A read begun as the app left may never end: tvOS can suspend the app first. The change it was for is still
    /// waiting then, and the app back in front reads for it, however lately the rows were read.
    func test_aReadBegunAsTheAppLeft_thatHasNotEnded_isMadeAgainWhenTheAppIsBack() async throws {
        final class Gate: @unchecked Sendable { var open = false }
        let server = try signedInServer()
        let store = store(observing: false)
        let center = NotificationCenter()
        store.remediaReads.follow(store, center: center)
        store.reload()
        await settled(store)
        let read = clock
        center.post(name: .playbackStarted, object: nil)
        clock = read + 10
        store.remediaWatchStateChanged()
        XCTAssertEqual(store.remediaReads.began, read, "premise: the change waits behind the film")

        // The app is left, and the read that begins there does not end.
        let gate = Gate()
        server.hubsGate = { while !gate.open, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) } }
        clock = read + 20
        center.post(name: UIApplication.willResignActiveNotification, object: nil)
        XCTAssertEqual(store.remediaReads.began, clock, "premise: the rows are read as the app is left")

        gate.open = true   // the read made when the app is back is answered
        clock = read + 40
        store.remediaReloadOnReturn()
        XCTAssertEqual(store.remediaReads.began, clock, "a read that never ended stood for the one the change was waiting for")

        await settled(store)
        clock = read + 50
        store.remediaReloadOnReturn()
        XCTAssertEqual(store.remediaReads.began, read + 40, "and once a read has ended well nothing waits")
    }

    // MARK: - The app back in front

    /// The launch read every server twice: its own set-up, and half a second on the scene turning
    /// active, which let the first read go and began again. And every return to the app read it
    /// all again, whatever was read a moment before. Pins `begins()` in `reload()` and `read(_:)`
    /// in `load(from:)`.
    func test_theAppBackInFront_readsNothing_whileAReadBeganAMomentAgo_orEndedWellWithinTheMinute() async throws {
        try signedInServer()
        let store = store(observing: false)
        let launch = clock
        store.reload()   // the launch's own read
        XCTAssertEqual(store.remediaReads.began, launch, "premise: a read says when it began")

        clock = launch + 0.5
        store.remediaReloadOnReturn()   // the scene turns active
        XCTAssertEqual(store.remediaReads.began, launch, "no second read while the launch's own is half a second old")

        await settled(store)   // the rows were read well, at `launch + 0.5` on this clock
        clock = launch + 0.5 + RemediaServerReads.fresh - 1
        store.remediaReloadOnReturn()   // back from Control Center, Siri or another app
        XCTAssertEqual(store.remediaReads.began, launch, "nor within the minute after the rows were read")

        clock = launch + 0.5 + RemediaServerReads.fresh + 1
        store.remediaReloadOnReturn()
        XCTAssertEqual(store.remediaReads.began, clock, "after that a return reads again")
        await settled(store)
    }

    /// A read that failed stands for nothing: the next return to the app tries again.
    func test_theAppBackInFront_readsAgain_afterAReadThatFailed() async throws {
        let server = try signedInServer()
        server.librariesError = MediaProviderError.unreachable
        let store = store(observing: false)
        store.reload()
        await settled(store)
        let failed = clock

        clock = failed + 10
        store.remediaReloadOnReturn()

        XCTAssertEqual(store.remediaReads.began, clock, "ten seconds after a read that failed")
        await settled(store)
    }

    /// A read that failed is none to wait for either. At a launch before the network is up the launch's own read
    /// fails at once, and the scene turning active half a second later is the app's next chance.
    func test_theAppBackInFront_readsAgain_aMomentAfterAReadThatFailed() async throws {
        let server = try signedInServer()
        server.librariesError = MediaProviderError.unreachable
        let store = store(observing: false)
        let launch = clock
        store.reload()
        await settled(store)

        clock = launch + 0.5
        store.remediaReloadOnReturn()

        XCTAssertEqual(store.remediaReads.began, clock, "half a second after a read that had failed already")
        await settled(store)
    }

    /// The list of libraries can be answered and a row's own request not. Such a read keeps the rows that were
    /// there and stands for nothing: the app back in front reads again, and where no row loaded Home is told that
    /// the server could not be reached. Pins `ended(_:continuing:recent:)` in `load(from:)`.
    func test_aReadWhoseRowsFailed_standsForNothing_andIsSaidWhereNoRowLoaded() async throws {
        let server = try signedInServer()
        server.continueWatchingError = MediaProviderError.unreachable
        let store = store(observing: false)
        let first = clock
        store.reload()
        await settled(store)
        XCTAssertEqual(store.remediaFailure, "Couldn't reach the server.", "Continue Watching was not answered")

        clock = first + 10
        store.remediaReloadOnReturn()
        XCTAssertEqual(store.remediaReads.began, clock, "a read with a row missing stood for the minute")
        await settled(store)

        server.continueWatchingError = nil
        server.hubsError = MediaProviderError.unauthorized
        clock = first + 20
        store.reload()
        await settled(store)
        XCTAssertEqual(store.remediaFailure, "The server didn't accept the sign-in.",
                       "a library's Recently Added was not answered: in its own error's words")

        server.hubsError = nil
        clock = first + 30
        store.reload()
        await settled(store)
        XCTAssertNil(store.remediaFailure, "every request was answered")
    }

    /// With nobody signed in no read stands for another, and a switch of profile forgets when the last one began.
    func test_noReadStands_withNoServerNamed_orOnceItIsForgotten() {
        let reads = RemediaServerReads()
        reads.now = { [unowned self] in self.clock }
        reads.begins()
        XCTAssertTrue(reads.isForNothing(["jellyfin:scope-test"]), "premise: a read that began this moment")
        reads.forget()
        XCTAssertFalse(reads.isForNothing(["jellyfin:scope-test"]), "the read of the user before, begun this moment, stood for the next user's")
        reads.read("jellyfin:scope-test")
        XCTAssertTrue(reads.isForNothing(["jellyfin:scope-test"]), "premise: read well this moment")
        XCTAssertFalse(reads.isForNothing([]), "with no server signed in nothing was read")
    }

    // MARK: - The minute's look

    /// The look reads the rows again when the server's newest title or its count has changed. A read of the rows
    /// that failed leaves Home out of step with a server whose newest title is still the same, so the first look
    /// the server answers after it reads them again: Home mends itself within a minute of the server being back.
    func test_aLookTheServerAnswers_readsTheRowsAgain_whileTheirLastReadFailed() async {
        let body = #"{"Items":[{"Id":"a","Name":"Low Tide","Type":"Movie","DateCreated":"2026-11-16T04:45:05.2333027Z","ImageTags":{"Primary":"p"}}],"TotalRecordCount":10}"#
        let jellyfin = JellyfinProvider(serverID: "srv", displayName: "NAS", userID: "u1", client: JellyfinClient(
            baseURL: JellyfinFixtures.baseURL, token: "tok",
            transport: { request in (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!) }))
        var reads = 0, failed = false
        var notes: [String] = []
        let logged = RemediaNewTitlesLook.note
        RemediaNewTitlesLook.note = { notes.append($0) }
        defer { RemediaNewTitlesLook.note = logged }
        let look = RemediaNewTitlesLook()
        look.server = { jellyfin }
        look.readAgain = { reads += 1 }
        look.mayLook = { true }
        look.rowsFailed = { failed }

        _ = await look.remember()
        let same = await look.look()
        XCTAssertEqual(same, .same)
        XCTAssertEqual(reads, 0, "premise: the same newest title, and the rows were read well")

        failed = true
        let mended = await look.look()
        XCTAssertEqual(reads, 1, "the rows' last read failed, and the server answers")
        XCTAssertEqual(mended, .caughtUp)
        XCTAssertEqual(notes.last, "New titles: the rows' last read failed and the server answers; the rows are read again")

        failed = false
        let after = await look.look()
        XCTAssertEqual(after, .same)
        XCTAssertEqual(reads, 1, "once the rows are read well, a look with nothing new reads nothing")
    }

    /// The app's own look asks the app's own store whether the rows' last read failed. Pins `rowsFailed` where
    /// `RemediaNewTitlesLook.shared` is made.
    func test_theAppsOwnLook_asksTheAppsOwnStore_whetherTheRowsLastReadFailed() async throws {
        let server = try signedInServer()
        XCTAssertFalse(RemediaNewTitlesLook().rowsFailed(), "a look of a test's own has no rows that failed")
        server.librariesError = MediaProviderError.unreachable
        ServerDataStore.shared.reload()
        await settled(ServerDataStore.shared)
        XCTAssertNotNil(ServerDataStore.shared.remediaFailure, "premise: the app's own read of the rows failed")

        XCTAssertTrue(RemediaNewTitlesLook.shared.rowsFailed(), "the app's own look does not hear that the rows' last read failed")
        server.librariesError = nil
    }

    /// A change that waits behind a film is read for when the app is back in front, however lately
    /// the rows were read.
    func test_theAppBackInFront_makesTheReadAWatchStateChangeIsWaitingFor() async throws {
        try signedInServer()
        let store = store(observing: false)
        let center = NotificationCenter()
        store.remediaReads.follow(store, center: center)
        store.reload()
        await settled(store)
        let read = clock
        center.post(name: .playbackStarted, object: nil)
        clock = read + 20
        store.remediaWatchStateChanged()
        XCTAssertEqual(store.remediaReads.began, read, "premise: the change waits")

        clock = read + 30
        store.remediaReloadOnReturn()

        XCTAssertEqual(store.remediaReads.began, clock, "read, though the rows are thirty seconds old")
        await settled(store)
    }

    /// Two users of one server have one provider id. A switch of profile empties the store, and
    /// the read of the user before does not stand for the next user's rows.
    func test_aSwitchOfProfile_leavesNoReadStandingForTheNextUser() async throws {
        try signedInServer()
        let store = store(observing: false)
        store.reload()
        await settled(store)
        let read = clock

        store.remediaForget()
        clock = read + 10
        store.remediaReloadOnReturn()

        XCTAssertEqual(store.remediaReads.began, clock, "ten seconds after the user before was read for")
        await settled(store)
    }

    /// The root view's part, which no test can run: SwiftUI starts its launch set-up again each
    /// time the root view comes back from under a player, and that run made every provider anew
    /// and read every server again. And its read on the scene turning active is the one that asks
    /// first whether it would be for nothing. Read from the file, as a merge leaves it.
    func test_theRootView_setsUpOnce_andItsReadOnReturnAsksWhetherItIsForNothing() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("Remedia/ContentView.swift"), encoding: .utf8)

        let setUp = try XCTUnwrap(text.range(of: "MediaProviderRegistry.shared.populateFromCurrentAuth()"),
                                  "the root view no longer makes the providers in its launch set-up: read `ContentView` again")
        let once = try XCTUnwrap(text.range(of: "guard RemediaServerReads.launches() else {"),
                                 "the launch set-up runs each time the root view comes back from under a player")
        // A run that sets nothing up still takes the splash down: a root view made a second time starts with one up.
        let later = text[once.upperBound...].prefix(200)
        XCTAssertTrue(later.contains("showSplash = false") && later.contains("return"),
                      "a later run of the set-up leaves a splash up with nothing to take it down")
        XCTAssertLessThan(once.lowerBound, setUp.lowerBound, "the set-up is let run once before it makes the providers")
        let task = try XCTUnwrap(text.range(of: ".task {", options: .backwards, range: text.startIndex..<setUp.lowerBound))
        XCTAssertGreaterThan(once.lowerBound, task.lowerBound, "and inside the set-up's own task")

        let active = try XCTUnwrap(text.range(of: "if phase == .active {"),
                                   "the root view no longer reads on the scene turning active: read `ContentView` again")
        let body = text[active.upperBound...].prefix(400)
        XCTAssertTrue(body.contains("ServerDataStore.shared.remediaReloadOnReturn()"),
                      "a return to the app reads every server's rows whatever was read a moment before")
        XCTAssertFalse(body.contains("ServerDataStore.shared.reload()"))
    }

    // MARK: - A read that failed

    /// A read that fails was logged and dropped. It is kept by server, in the error's own words
    /// where it has them, and a read that then goes well clears it. Pins `failed(_:_:)` in
    /// `load(from:)`.
    func test_aReadThatFails_isKept_inTheErrorsOwnWords_untilAReadGoesWell() async throws {
        let server = try signedInServer()
        let store = store(observing: false)
        XCTAssertNil(store.remediaFailure)

        server.librariesError = MediaProviderError.unreachable
        store.reload()
        await settled(store)
        XCTAssertEqual(store.remediaFailure, "Couldn't reach the server.")

        server.librariesError = MediaProviderError.unauthorized
        clock += 100
        store.reload()
        await settled(store)
        XCTAssertEqual(store.remediaFailure, "The server didn't accept the sign-in.")

        server.librariesError = MediaProviderError.backendSpecific(underlying: "Jellyfin HTTP 502 on UserViews")
        clock += 100
        store.reload()
        await settled(store)
        XCTAssertEqual(store.remediaFailure, "Couldn't reach the server.", "a proxy's error page is not words for a screen")

        server.librariesError = nil
        clock += 100
        store.reload()
        await settled(store)
        XCTAssertNil(store.remediaFailure, "a read that goes well clears it")
    }

    /// A read that is let go for a newer one did not fail: only the newer one says what the server did.
    func test_aReadThatWasLetGo_isNoFailure() async {
        let reads = RemediaServerReads()

        let letGo = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            reads.failed("jellyfin:scope-test", MediaProviderError.unreachable)
        }
        await letGo.value
        XCTAssertNil(reads.failure(in: ["jellyfin:scope-test"]))

        reads.failed("jellyfin:scope-test", MediaProviderError.unreachable)
        XCTAssertEqual(reads.failure(in: ["jellyfin:scope-test"]), "Couldn't reach the server.", "premise: a read that failed is kept")
    }

    /// With the server asleep, restarting or out of reach, Home had no rows and said "Your library
    /// appears to be empty.", which points the wrong way. It says that the server could not be
    /// reached, over Try Again. Pins the line marked "Remedia:" in `updateHomeState`.
    func test_home_withAServerThatCannotBeReached_saysSo_whereItSaidTheLibraryIsEmpty() async throws {
        let server = try signedInServer()
        server.librariesError = MediaProviderError.unreachable
        let servers = ServerDataStore.shared   // the one Home reads
        servers.reload()
        await settled(servers)
        XCTAssertTrue(servers.homeRows.isEmpty, "premise: nothing loaded")

        let home = try await homeOnScreen()

        let said = said(by: home)
        XCTAssertTrue(said.contains("Unable to Load"), "\(said)")
        XCTAssertTrue(said.contains("Couldn't reach the server."), "\(said)")
        XCTAssertTrue(said.contains("Try Again"), "\(said)")
        XCTAssertFalse(said.contains("Your library appears to be empty."), "\(said)")
    }

    /// A server that answers, and has nothing, is still an empty library.
    func test_home_withAServerThatAnswersAndHasNothing_stillSaysTheLibraryIsEmpty() async throws {
        let server = try signedInServer()
        server.libraryList = []
        server.hubsByLibrary = [:]
        let servers = ServerDataStore.shared
        servers.reload()
        await settled(servers)
        XCTAssertTrue(servers.homeRows.isEmpty, "premise: nothing loaded")

        let home = try await homeOnScreen()

        let said = said(by: home)
        XCTAssertTrue(said.contains("Your library appears to be empty."), "\(said)")
        XCTAssertFalse(said.contains("Unable to Load"), "\(said)")
    }
}
