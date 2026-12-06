// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

@MainActor
final class VisionProfilesTests: XCTestCase {
    private var kept: [String: Any?] = [:]

    /// Keys a test writes in the host's own settings, put back as they were afterwards.
    private func keep(_ keys: String...) {
        for key in keys where kept[key] == nil { kept[key] = .some(UserDefaults.standard.object(forKey: key)) }
    }

    override func tearDown() {
        for (key, value) in kept {
            if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        kept = [:]
        super.tearDown()
    }

    private func account(_ userID: String) -> JellyfinSession.Account {
        JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:1")!, serverID: "srv", serverName: "Test",
                                userID: userID, userName: userID)
    }

    /// A gate whose switch needs no server: it says it entered, and tells the window so.
    private func gate(asks: Bool, start: String? = nil, outcome: VisionProfileGate.Outcome = .entered) -> VisionProfileGate {
        let gate = VisionProfileGate { _, _, _, onEntered in
            if outcome == .entered { onEntered() }
            return outcome
        }
        gate.asksAtAStart = { asks }
        gate.startUserID = { start }
        return gate
    }

    func test_asksAtAStart_twoUsersOrOneWithAPIN_onVision() {
        XCTAssertTrue(RemediaProfileRules.asksAtAStart(users: ["a", "b"], hasPIN: { _ in false }))
        XCTAssertTrue(RemediaProfileRules.asksAtAStart(users: ["a"], hasPIN: { _ in true }))
        XCTAssertFalse(RemediaProfileRules.asksAtAStart(users: ["a"], hasPIN: { _ in false }))

        let asking = gate(asks: true)
        asking.arm(testRun: false)
        XCTAssertEqual(asking.screen, .asking(canClose: false), "a start asks, and cannot be closed")

        let alone = gate(asks: false)
        alone.arm(testRun: false)
        XCTAssertEqual(alone.screen, .none, "a lone user with no PIN opens straight in")

        let testRun = gate(asks: true)
        testRun.arm()
        XCTAssertEqual(testRun.screen, .none, "a test run never asks")

        // Half a minute away asks again; less does not.
        let back = gate(asks: true)
        let gone = Date()
        back.left(now: gone)
        back.returned(now: gone.addingTimeInterval(RemediaProfileRules.away - 1))
        XCTAssertEqual(back.screen, .none)
        back.left(now: gone)
        back.returned(now: gone.addingTimeInterval(RemediaProfileRules.away))
        XCTAssertEqual(back.screen, .asking(canClose: false))
    }

    func test_aProfileSwitch_resetsTheShellsStacks() async {
        let browse = BrowseStore()
        let paths = VisionPaths()
        paths.generationChanged(to: browse.sessionGeneration)
        paths.paths[.home] = [.favorites]
        let switching = gate(asks: true)
        var closed = 0
        switching.closesWhatIsOpen = { closed += 1 }
        switching.sessionChanged = { browse.contentSessionChanged() }
        switching.arm(testRun: false)

        let outcome = await switching.picked("kid")
        XCTAssertEqual(outcome, .entered)
        XCTAssertEqual(switching.screen, .none, "the screen goes once the user is entered")
        paths.generationChanged(to: browse.sessionGeneration)
        XCTAssertEqual(paths.paths[.home], [], "the pages of the user before are dropped")

        let refused = gate(asks: true, outcome: .refused)
        refused.arm(testRun: false)
        _ = await refused.picked("kid")
        XCTAssertEqual(refused.screen, .asking(canClose: false), "a user not let in is asked about again")
    }

    func test_aProfileWithLimits_hasNoSettings_unlessNoneIsFreer() throws {
        keep(RemediaProfiles.key, JellyfinSession.accountKey)
        let limited = RemediaProfileLimits(maxScore: 10, isRead: true)
        func save(_ profiles: [RemediaProfiles.Profile], watching: String) throws {
            UserDefaults.standard.set(try JSONEncoder().encode(profiles), forKey: RemediaProfiles.key)
            UserDefaults.standard.set(try JSONEncoder().encode(account(watching)), forKey: JellyfinSession.accountKey)
        }
        func rows() -> [VisionSidebarItem] {
            VisionSidebarItem.rows(libraries: [], hasCollections: [], liveTV: false, collectionsOn: true, timeMachineOn: true,
                                   journeysInSidebar: false, settings: !RemediaProfiles.hidesSettings)
        }
        let parent = RemediaProfiles.Profile(account: account("parent"), limits: .none)
        let kid = RemediaProfiles.Profile(account: account("kid"), limits: limited)

        try save([parent, kid], watching: "kid")
        XCTAssertFalse(rows().contains(.settings), "a freer user is saved")
        try save([parent, kid], watching: "parent")
        XCTAssertTrue(rows().contains(.settings))
        var other = kid
        other.account = account("kid2")
        try save([kid, other], watching: "kid")
        XCTAssertTrue(rows().contains(.settings), "nobody is freer, so somebody can still sign out")
    }

    func test_pin_fiveWrongTriesWait() {
        var wrong = 0, checked = 0
        let pad = VisionPINModel(check: { pin in
            checked += 1
            guard pin == "1234" else { wrong += 1; return false }
            return true
        }, wait: { wrong >= RemediaProfilePIN.tries ? RemediaProfilePIN.pause : nil })

        for _ in 1..<RemediaProfilePIN.tries { XCTAssertEqual(pad.judge("0000"), .wrong) }
        XCTAssertEqual(pad.judge("0000"), .waiting(30), "the fifth wrong try makes the pad wait")
        XCTAssertEqual(pad.judge("1234"), .waiting(30), "while it waits even the right PIN is not taken")
        XCTAssertEqual(checked, RemediaProfilePIN.tries, "nothing is checked while it waits")
        XCTAssertEqual(VisionPINModel.digits("12a3456"), "1234")
    }

    func test_setup_searchRefusesInATestRun() async {
        let refused = VisionServerSearch()
        await refused.run()
        XCTAssertEqual(refused.state, .couldNotSearch, "a test run never asks the home network")
        XCTAssertTrue(refused.servers.isEmpty)

        let server = RemediaLocalDiscovery.Server(id: "a", name: "Den", url: URL(string: "http://192.168.1.100:8096")!)
        let found = VisionServerSearch { found in
            found(server)
            found(server)
        }
        await found.run()
        XCTAssertEqual(found.state, .done)
        XCTAssertEqual(found.servers, [server], "a server is listed once")
    }

    func test_recentSearches_areEachUsersOwn() {
        keep(RemediaProfiles.scopeKey, "visionRecentSearchItems", "visionRecentSearchItems_user_second")
        let item = MediaItem(
            ref: MediaItemRef(providerID: "srv", itemID: "1"),
            kind: .movie, title: "One", sortTitle: nil, overview: nil, year: nil, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
        UserDefaults.standard.removeObject(forKey: RemediaProfiles.scopeKey)
        VisionSearchModel.save([])
        UserDefaults.standard.set("second", forKey: RemediaProfiles.scopeKey)
        XCTAssertEqual(VisionSearchModel.recentsKey, "visionRecentSearchItems_user_second")
        VisionSearchModel.save([item])
        XCTAssertEqual(VisionSearchModel.recents().map(\.ref), [item.ref])
        UserDefaults.standard.removeObject(forKey: RemediaProfiles.scopeKey)
        XCTAssertTrue(VisionSearchModel.recents().isEmpty, "the first user does not see the second's")
    }

    func test_comingBackAfterAway_tearsDownWhatWasOpen() {
        let back = gate(asks: true)
        back.arm(testRun: false)
        back.over = .picture("kid", sends: true)
        let gone = Date()
        back.left(now: gone)
        back.returned(now: gone.addingTimeInterval(1))
        XCTAssertEqual(back.resets, 0, "a moment away keeps what is open")
        XCTAssertNotNil(back.over)

        back.left(now: gone)
        back.returned(now: gone.addingTimeInterval(RemediaProfileRules.away))
        XCTAssertEqual(back.resets, 1, "the window's stacks and sheets are torn down")
        XCTAssertNil(back.over, "a picture selector opened behind a typed PIN is not left open")
        XCTAssertEqual(back.screen, .asking(canClose: false))
    }

    func test_sendLog_takesTheSettings_leavingOutAddresses() async {
        keep("visionTestFlag", "visionTestServerAddress")
        UserDefaults.standard.set(true, forKey: "visionTestFlag")
        UserDefaults.standard.set("http://192.168.1.100:8096", forKey: "visionTestServerAddress")
        let text = await VisionLogReport.text()
        XCTAssertTrue(text.contains("visionTestFlag"))
        XCTAssertTrue(text.contains("== setup =="))
        XCTAssertFalse(text.contains("192.168.1.100"), "a setting that names a server is left out")
    }

    func test_aSignOutOfTheLastServer_stopsWhatPlays() {
        let signingOut = gate(asks: false)
        var closed = 0
        var told: [Bool] = []
        signingOut.closesWhatIsOpen = { closed += 1 }
        signingOut.serversLeft(signedIn: true, changed: { told.append($0) })
        XCTAssertEqual(closed, 0, "a profile switch empties the rows with the sign-in still there")
        signingOut.serversLeft(signedIn: false, changed: { told.append($0) })
        XCTAssertEqual(closed, 1, "with no sign-in left, nothing plays on")
        XCTAssertEqual(told, [true, false])
    }

    func test_aProfileSwitch_forgetsWhichLibrariesHaveCollections() async {
        keep(RemediaProfiles.scoped(RemediaCollectionsStore.key))
        RemediaCollectionsStore.shared.having = ["the-user-befores-library"]
        let switching = VisionProfileGate { _, hooks, _, onEntered in
            hooks.forget()
            onEntered()
            return .entered
        }
        _ = await switching.enter("kid")
        XCTAssertTrue(RemediaCollectionsStore.shared.having.isEmpty,
                      "the sidebar's Collections rows were the user before's answer")
    }
}
