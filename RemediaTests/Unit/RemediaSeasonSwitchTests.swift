// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeasonSwitchTests.swift
//  RemediaTests
//
//  The switch for the holiday's section on Home, and for the year's, which stands in its place at
//  the turn of the year: Settings, Appearance, Rows, Seasonal. On until it is switched off, and
//  the Apple TV's own. Off, Home's store holds nothing and asks the server nothing, Home's top
//  picture leaves no title out for the section, and the Search page keeps its sections.
//

import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaSeasonSwitchTests: XCTestCase {
    private let server = FakeJellyfinServer()
    private let christmas = RemediaSeasons.christmas

    // MARK: - What the tests are made of

    /// A test's pages are in Christmas's season until the test ends.
    private func inSeason() {
        let holiday = christmas
        RemediaSeasonRow.holiday = { holiday }
        RemediaSeasonRow.began = { nil }
        addTeardownBlock { @MainActor in
            RemediaSeasonRow.holiday = RemediaSeasonRow.todays
            RemediaSeasonRow.began = RemediaSeasonRow.todaysBeginning
        }
    }

    private func eventually(within seconds: TimeInterval = 3, _ arrived: () -> Bool) async {
        for _ in 0..<Int(seconds * 50) where !arrived() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func film(_ name: String, rating: Double) -> String {
        let id = name.lowercased().replacingOccurrences(of: " ", with: "-")
        return "{" + [#""Id":"\#(id)""#, #""Name":"\#(name)""#, #""Type":"Movie""#, #""ImageTags":{"Primary":"tag-\#(id)"}"#,
                      #""CommunityRating":\#(rating)"#, #""BackdropImageTags":["wide"]"#,
                      #""UserData":{"Played":false,"PlaybackPositionTicks":0},"RunTimeTicks":72000000000"#].joined(separator: ",") + "}"
    }

    private func answer(_ items: [String]) -> String {
        #"{"Items":[\#(items.joined(separator: ","))],"TotalRecordCount":\#(items.count)}"#
    }

    /// The fake server lists two of Christmas's films by tag, and nothing else of anything.
    private func christmasOnTheServer() {
        server.reset()
        server.respond("/Items", query: ["tags": christmas.tags.joined(separator: "|"), "parentId": "films"],
                       body: answer([film("Klaus", rating: 8.2), film("Elf", rating: 7.1)]))
        server.respond("", body: answer([]))
    }

    /// The requests the fake server had for a holiday's titles.
    private func askedForTheSeason() -> [URLRequest] {
        server.requests.filter { request in
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            return request.url!.path.hasSuffix("/Items") && items.contains { $0.name == "tags" || $0.name == "searchTerm" }
        }
    }

    /// A Jellyfin server behind the fake one. `hold` is run before a request reaches it.
    private func jellyfin(hold: @escaping @Sendable (URLRequest) async -> Void = { _ in }) -> JellyfinProvider {
        let answers = server.transport
        let transport: JellyfinClient.Transport = { request in
            await hold(request)
            return try await answers(request)
        }
        return JellyfinProvider(serverID: "season-switch-test", displayName: "NAS", userID: "user-1",
                                client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "tok", transport: transport))
    }

    private func libraries(on server: JellyfinProvider) -> [MediaLibrary] {
        [MediaLibrary(id: "films", providerID: server.id, title: "Films", kind: .movies),
         MediaLibrary(id: "shows", providerID: server.id, title: "Shows", kind: .shows)]
    }

    private func scratchDefaults() -> UserDefaults {
        let name = "remedia-season-switch-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    /// A store of Home's holiday of its own. `told` counts how often it told Home.
    private func store(for jellyfin: JellyfinProvider, kept: UserDefaults, told: Counted? = nil) -> RemediaSeasonStore {
        let store = RemediaSeasonStore(defaults: kept, signedIn: { jellyfin.id }, changed: { told?.add() })
        store.watching = { jellyfin }
        store.note = { _ in }
        return store
    }

    /// The app's own store of Home's holiday, asked as `jellyfin`, and as it was again when the test ends.
    private func appsStore(asking jellyfin: JellyfinProvider) -> RemediaSeasonStore {
        let store = RemediaSeasonStore.shared, was = store.watching
        store.watching = { jellyfin }
        addTeardownBlock { @MainActor in
            store.isOn = true
            store.watching = was
            store.forget()
            UserDefaults.standard.removeObject(forKey: RemediaSeasonStore.switchKey)
            RemediaKeptFiles.shared.removeObject(forKey: RemediaSeasonStore.keptKey)
        }
        return store
    }

    /// Signed in to the fake server, as far as Settings and the servers' store can tell: Home Rows
    /// lists its rows only then.
    private func signIn() async throws {
        let jellyfin = jellyfin()
        let account = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "season-switch-test",
                                              serverName: "Den", userID: "user-1", userName: "viewer")
        let was = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        let links = DeepLinkHandler.shared, wasReady = links.isShellReady   // reading the servers tells the link handler
        let servers = ServerDataStore.shared
        server.respond("/UserViews", body: #"{"Items":[{"Id":"films","Name":"Films","CollectionType":"movies"}],"TotalRecordCount":1}"#)
        server.respond("/Items/Latest", body: "[]")
        server.respond("", body: answer([]))
        MediaProviderRegistry.shared.register(jellyfin)
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        addTeardownBlock { @MainActor in
            MediaProviderRegistry.shared.unregister(providerID: jellyfin.id)
            if let was { UserDefaults.standard.set(was, forKey: JellyfinSession.accountKey) }
            else { UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey) }
            servers.reload()
            await RemediaNetworkStore.shared.refresh(force: true)   // signed out: what was kept of the rows goes
            links.isShellReady = wasReady
        }
        servers.reload()
        await eventually { !servers.isLoading && servers.libraries.contains { $0.providerID == jellyfin.id } }
        XCTAssertTrue(servers.isSignedIn, "premise: the servers' store has the server")
    }

    /// The app's own store of the year holds 2026, on 5 January 2027, until the test ends. A year
    /// that has ended is read once and kept, so the store takes what is kept and asks no server.
    private func theAppsYear(of jellyfin: JellyfinProvider, in libraries: [MediaLibrary]) async throws {
        let summary = RemediaYearSummary(year: 2026, movies: 6, episodes: 10, hours: 17,
                                         kinds: [.init(key: "comedy", share: 60, picture: nil), .init(key: "drama", share: 40, picture: nil)],
                                         picture: nil, mood: nil, show: nil)
        let day = try XCTUnwrap(RemediaSeasons.today(now: Date(), environment: ["REMEDIA_SEASON_DAY": "2027-01-05"]))
        let record: [String: Any] = [
            "server": jellyfin.id, "user": jellyfin.userID, "year": 2026, "read": day.timeIntervalSinceReferenceDate,
            "libraries": RemediaYearCatalog.asked(of: libraries).sorted(),
            "summary": try JSONSerialization.jsonObject(with: JSONEncoder().encode(summary)),
        ]
        let year = RemediaYearStore.shared, was = year.watching
        RemediaKeptFiles.shared.set(try JSONSerialization.data(withJSONObject: record), forKey: RemediaYearStore.keptKey)
        year.watching = { jellyfin }
        RemediaYearRow.day = { day }
        RemediaSeasonRow.holiday = { nil }
        addTeardownBlock { @MainActor in
            year.watching = was
            year.forget()
            RemediaKeptFiles.shared.removeObject(forKey: RemediaYearStore.keptKey)
            RemediaYearRow.day = RemediaYearRow.todays
            RemediaSeasonRow.holiday = RemediaSeasonRow.todays
        }
        await year.bringUpToDate(of: jellyfin, in: libraries)
        XCTAssertEqual(year.summary?.year, 2026, "premise: the app's own store holds the year")
    }

    private func views<Kind: UIView>(_ kind: Kind.Type, in view: UIView) -> [Kind] {
        ((view as? Kind).map { [$0] } ?? []) + view.subviews.flatMap { views(kind, in: $0) }
    }

    // MARK: - The switch

    func test_theSwitch_isOnAsTheAppComes_isKeptUnderItsKey_andStaysOnThisAppleTV() {
        let kept = scratchDefaults(), key = RemediaSeasonStore.switchKey
        let one = store(for: jellyfin(), kept: kept)

        XCTAssertEqual(key, "remediaSeasonOnHome", "one key for the Apple TV, whoever is watching")
        XCTAssertTrue(one.isOn, "on unless switched off")
        XCTAssertNil(kept.object(forKey: key), "nothing is written until it is switched")
        one.isOn = false
        XCTAssertEqual(kept.object(forKey: key) as? Bool, false, "kept")
        XCTAssertFalse(store(for: jellyfin(), kept: kept).isOn, "still off when the app starts again")
        XCTAssertFalse(SyncCatalog.isSynced(key), "iCloud does not carry it")
    }

    // MARK: - Home's store

    func test_switchedOff_homesStoreHoldsNothing_tellsHome_andAsksTheServerNothing() async {
        inSeason()
        christmasOnTheServer()
        let jellyfin = jellyfin(), kept = scratchDefaults(), told = Counted()
        let home = store(for: jellyfin, kept: kept, told: told)
        await home.bringUpToDate(of: jellyfin, in: libraries(on: jellyfin))
        XCTAssertEqual(home.titles.map(\.title), ["Klaus", "Elf"], "premise: on, the store holds the holiday's titles")
        XCTAssertNotNil(kept.data(forKey: RemediaSeasonStore.keptKey), "premise: and keeps them for the next start")
        XCTAssertEqual(told.count, 1)

        home.isOn = false

        XCTAssertEqual(home.titles, [], "what it held is dropped at the press")
        XCTAssertNil(home.holiday)
        XCTAssertEqual(told.count, 2, "and Home is told its rows changed")
        XCTAssertNil(kept.data(forKey: RemediaSeasonStore.keptKey), "nothing is kept for the next start")

        christmasOnTheServer()
        await home.bringUpToDate(of: jellyfin, in: libraries(on: jellyfin))   // what the Networks row's clock asks
        await home.again()                                                    // and a watch mark

        XCTAssertEqual(askedForTheSeason().count, 0, "off, the server is asked nothing for Home's holiday")
        XCTAssertEqual(home.titles, [])
        XCTAssertEqual(told.count, 2)
    }

    /// An Apple TV switched off by one build can still hold what an earlier start kept.
    func test_switchedOff_whatWasKeptOnDisk_isNotDrawnAtTheNextStart() async {
        inSeason()
        christmasOnTheServer()
        let jellyfin = jellyfin(), kept = scratchDefaults()
        await store(for: jellyfin, kept: kept).bringUpToDate(of: jellyfin, in: libraries(on: jellyfin))
        XCTAssertEqual(store(for: jellyfin, kept: kept).titles.map(\.title), ["Klaus", "Elf"], "premise: on, the next start draws what was kept")

        kept.set(false, forKey: RemediaSeasonStore.switchKey)

        XCTAssertEqual(store(for: jellyfin, kept: kept).titles, [], "off, nothing of it is drawn")
    }

    func test_switchedOnAgain_homesStoreAsksTheServer_andTellsHome_withNoNewStart() async {
        inSeason()
        christmasOnTheServer()
        let jellyfin = jellyfin(), kept = scratchDefaults(), told = Counted()
        kept.set(false, forKey: RemediaSeasonStore.switchKey)
        let home = store(for: jellyfin, kept: kept, told: told)
        await home.bringUpToDate(of: jellyfin, in: libraries(on: jellyfin))   // the app's start, switched off
        XCTAssertEqual(askedForTheSeason().count, 0, "premise")

        home.isOn = true
        await eventually { !home.titles.isEmpty }

        XCTAssertEqual(home.titles.map(\.title), ["Klaus", "Elf"], "the titles are read at the press")
        XCTAssertEqual(home.holiday, christmas)
        XCTAssertEqual(told.count, 2, "and Home is told: at the press, for the year's section, and as the titles land")
    }

    func test_anAnswerOnItsWay_whenTheSwitchGoesOff_isDropped() async {
        inSeason()
        christmasOnTheServer()
        let gate = Gate()
        let jellyfin = jellyfin(hold: { _ in await gate.passed() }), kept = scratchDefaults(), told = Counted()
        let home = store(for: jellyfin, kept: kept, told: told)
        let asking = Task { await home.bringUpToDate(of: jellyfin, in: libraries(on: jellyfin)) }
        await eventually { !self.server.requests.isEmpty || !self.askedForTheSeason().isEmpty }
        for _ in 0..<5 { await Task.yield() }

        home.isOn = false
        await gate.open()
        await asking.value

        XCTAssertEqual(home.titles, [], "titles asked for before the press are not held after it")
        XCTAssertNil(kept.data(forKey: RemediaSeasonStore.keptKey), "nor kept")
        XCTAssertEqual(told.count, 1, "Home is told of the press, and of nothing after it")
    }

    // MARK: - Home and the Search page

    func test_switchedOff_homeHasNoHolidaySection_itsTopPictureLeavesNoTitleOut_andOnBringsBothBack() async throws {
        inSeason()
        christmasOnTheServer()
        let jellyfin = jellyfin()
        let home = appsStore(asking: jellyfin)
        home.isOn = true
        await home.bringUpToDate(of: jellyfin, in: libraries(on: jellyfin))
        func holidaysRows() -> [HomeSectionData] { RemediaNetworkRow.onHome([]).filter(RemediaSeasonRow.isRow) }
        let klaus = try XCTUnwrap(home.titles.first, "premise: the app's store holds the holiday's titles")
        let other = MediaItem(ref: MediaItemRef(providerID: jellyfin.id, itemID: "heat"), kind: .movie, title: "Heat", sortTitle: nil,
                              overview: nil, year: nil, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil,
                              seasonNumber: nil, childProgress: nil,
                              userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                              artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                              parentArtwork: nil, grandparentArtwork: nil, externalIDs: nil)
        XCTAssertEqual(holidaysRows().map(\.id), [RemediaSeasonRow.sectionID, RemediaSeasonRow.moreID], "premise: on, Home has the section")
        XCTAssertEqual(RemediaSeasonRow.besideHomesSection([klaus, other]).map(\.title), ["Heat"], "premise: and its top picture leaves the section's titles out")

        home.isOn = false

        XCTAssertEqual(holidaysRows().map(\.id), [], "off, Home has no holiday section")
        XCTAssertEqual(RemediaSeasonRow.besideHomesSection([klaus, other]).map(\.title), ["Klaus", "Heat"], "and its top picture has its titles as they came")

        home.isOn = true
        await eventually { !holidaysRows().isEmpty }

        XCTAssertEqual(holidaysRows().map(\.id), [RemediaSeasonRow.sectionID, RemediaSeasonRow.moreID], "on again, the section is back")
        XCTAssertEqual(RemediaSeasonRow.besideHomesSection([klaus, other]).map(\.title), ["Heat"])
    }

    /// At the turn of the year the year's section stands on Home where a holiday's would
    /// (`RemediaYearRow`). The switch is for that place on Home, so it takes the year's off too.
    /// The year is still read: the Search page shows it.
    func test_switchedOff_homeHasNoYearSection_either_andTheSearchPageKeepsIt() async throws {
        let jellyfin = jellyfin(), shown = libraries(on: jellyfin)
        let home = appsStore(asking: jellyfin)
        home.isOn = true
        try await theAppsYear(of: jellyfin, in: shown)
        func yearsRows() -> [HomeSectionData] { RemediaNetworkRow.onHome([]).filter(RemediaYearRow.isRow) }
        XCTAssertEqual(yearsRows().map(\.title), ["Your 2026", nil], "premise: on, Home has the year's section")

        home.isOn = false

        XCTAssertEqual(yearsRows().map(\.title), [], "off, Home has no section of the year")
        XCTAssertEqual(RemediaYearRow.inserted(into: []).map(\.title), ["Your 2026", nil], "and the Search page keeps its own")

        home.isOn = true
        XCTAssertEqual(yearsRows().map(\.title), ["Your 2026", nil], "on again, it is back at the press")
    }

    func test_switched_homeIsToldAtThePress_whateverTheStoreHeld() {
        let told = Counted()
        let home = store(for: jellyfin(), kept: scratchDefaults(), told: told)

        home.isOn = false
        XCTAssertEqual(told.count, 1, "off: the year's section goes from Home with no titles of a holiday in hand")
        home.isOn = false
        XCTAssertEqual(told.count, 1, "a switch set to what it is tells nothing")
        home.isOn = true
        XCTAssertEqual(told.count, 2, "on: and comes back")
    }

    func test_switchedOff_theSearchPageKeepsItsHolidaySection() async throws {
        inSeason()
        christmasOnTheServer()
        let jellyfin = jellyfin(), shown = libraries(on: jellyfin)
        appsStore(asking: jellyfin).isOn = false
        var provider = RemediaNetworkProvider(server: jellyfin, kept: RemediaNetworkTitles(), shown: { shown }, watching: { [] })
        provider.note = { _ in }

        let rows = try await provider.hubs(in: RemediaDiscoverPage.library)

        let holidays = try XCTUnwrap(rows.first { $0.title == christmas.name }, "the Search page's rows hold the holiday's: \(rows.map(\.title))")
        XCTAssertEqual(holidays.items.map(\.title), ["Klaus", "Elf"])
    }

    // MARK: - Settings

    func test_homeRows_listTheSeasonalSwitch_withAJellyfinSignIn_whichSetsTheSwitch_andChangesSides() async throws {
        let ids = { SettingsContent.remediaRows(for: .homeRows).map(\.id) }
        XCTAssertFalse(ids().contains("seasonalOnHome"), "no server, no row to switch")
        try await signIn()
        let store = appsStore(asking: jellyfin())

        let rows = SettingsContent.remediaRows(for: .homeRows)
        let at = try XCTUnwrap(rows.firstIndex { $0.id == "seasonalOnHome" }, "Home Rows lists the row: \(rows.map(\.id))")
        XCTAssertEqual(rows[at].title, "Seasonal")
        XCTAssertFalse(rows[..<at].contains { $0.id == "hdr_Hidden from Home" }, "among the rows that are on")
        XCTAssertNotNil(SettingsDescriptorStore.remediaDescriptor(for: rows[at].id), "the left panel says what it does")
        guard case .toggle(let isOn, let set, _) = rows[at].kind else { return XCTFail("a switch") }
        XCTAssertTrue(isOn(), "on unless switched off")

        set(false)

        XCTAssertFalse(store.isOn, "the row sets the store's switch")
        XCTAssertFalse(isOn())
        let hidden = ids()
        let caption = try XCTUnwrap(hidden.firstIndex(of: "hdr_Hidden from Home"), "it is listed as hidden: \(hidden)")
        XCTAssertGreaterThan(try XCTUnwrap(hidden.firstIndex(of: "seasonalOnHome")), caption, "under Hidden from Home")

        set(true)
        XCTAssertTrue(store.isOn)
        let back = ids()
        XCTAssertLessThan(try XCTUnwrap(back.firstIndex(of: "seasonalOnHome")), back.firstIndex(of: "hdr_Hidden from Home") ?? back.count,
                          "and back among the rows that are on: \(back)")
    }

    /// Pins the line marked "Remedia:" in Reset's handler: a row under Hidden from Home that Reset
    /// left there would read as a row Reset forgot.
    func test_homeRows_reset_switchesTheSeasonalRowBackOn() async throws {
        try await signIn()
        let store = appsStore(asking: jellyfin())
        store.isOn = false
        let page = UIViewController()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow, window = UIWindow(windowScene: scene)
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            page.dismiss(animated: false)
            window.isHidden = true
            appWindow?.makeKey()
        }
        let reset = try XCTUnwrap(SettingsContent.remediaRows(for: .homeRows).first { $0.id == "resetHomeRows" })
        guard case .action(_, let ask) = reset.kind else { return XCTFail("Reset asks first") }

        ask(page)
        await eventually { page.presentedViewController is ConfirmationPopupViewController }
        let card = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController, "Reset asks first")
        card.loadViewIfNeeded()
        let confirm = try XCTUnwrap(views(PopupPillButton.self, in: card.view).first { pill in
            views(UILabel.self, in: pill).contains { $0.text == "Reset" }
        }, "the card has its Reset button")
        let pressed = NSSelectorFromString("pressed")
        _ = try XCTUnwrap(confirm.responds(to: pressed) ? pressed : nil, "the button is pressed another way now")
        confirm.perform(pressed)

        await eventually { store.isOn }
        XCTAssertTrue(store.isOn, "Reset brings every row back, the holiday's too")
    }

    /// A row of Settings shows its name on one line, and cuts it where the row has no room for it
    /// beside On or Off. The row's name fits either way, in every language the app carries.
    func test_theSwitchsName_fitsItsRow_inEveryLanguage() async throws {
        try await signIn()
        _ = appsStore(asking: jellyfin())
        let settings = SettingsContainerViewController(rootPage: .homeRows)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = settings
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
        }
        // The page's own row, as wide as the page lays its rows out.
        func row() -> SettingsCell? {
            settings.view.layoutIfNeeded()
            return views(SettingsCell.self, in: settings.view).first { row in
                views(UILabel.self, in: row).contains { $0.text == "Seasonal" }
            }
        }
        await eventually(within: 5) { row() != nil }
        let cell = try XCTUnwrap(row(), "Home Rows shows the row")
        func fits(_ name: String, beside value: String) -> Bool {
            cell.configure(title: name, value: value, showsChevron: false, destructive: false)
            cell.layoutIfNeeded()
            guard let label = views(UILabel.self, in: cell).first(where: { $0.text == name }) else { return false }
            return label.bounds.width >= label.intrinsicContentSize.width
        }
        XCTAssertFalse(fits(String(repeating: "Seasonal ", count: 12), beside: "Off"), "premise: a name the row has no room for is found cut")

        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(languages.count, 8, "premise: the app carries its languages: \(languages)")
        for language in languages {
            // English is the catalog's key: the built app holds no entry for it.
            let bundle = language == "en" ? nil : try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            func shown(_ english: String) -> String { bundle?.localizedString(forKey: english, value: english, table: nil) ?? english }
            XCTAssertTrue(language == "en" || shown("Seasonal") != "Seasonal", "\(language) shows the English name")
            for value in ["On", "Off"] {
                XCTAssertTrue(fits(shown("Seasonal"), beside: shown(value)), "\(language): \"\(shown("Seasonal"))\" is cut beside \"\(shown(value))\"")
            }
        }
    }
}

// MARK: - Find something to watch

/// Settings, Appearance, Rows, Find Something to Watch: whether Home has the bar that opens the
/// three questions. On until it is switched off, and the Apple TV's own.
@MainActor
final class RemediaFunnelSwitchTests: XCTestCase {
    override func setUp() async throws {
        UserDefaults.standard.removeObject(forKey: RemediaFunnelEntry.switchKey)
        addTeardownBlock { @MainActor in UserDefaults.standard.removeObject(forKey: RemediaFunnelEntry.switchKey) }
    }

    private func views<Kind: UIView>(_ kind: Kind.Type, in view: UIView) -> [Kind] {
        ((view as? Kind).map { [$0] } ?? []) + view.subviews.flatMap { views(kind, in: $0) }
    }

    private let server = FakeJellyfinServer()

    /// Signed in to a fake server, as far as Settings and the servers' store can tell: Home Rows lists
    /// its rows only then.
    private func signIn() async throws {
        let jellyfin = JellyfinProvider(serverID: "funnel-switch-test", displayName: "NAS", userID: "user-1",
                                        client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "tok", transport: server.transport))
        let account = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "funnel-switch-test",
                                              serverName: "Den", userID: "user-1", userName: "viewer")
        let was = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        let links = DeepLinkHandler.shared, wasReady = links.isShellReady
        let servers = ServerDataStore.shared
        server.respond("/UserViews", body: #"{"Items":[{"Id":"films","Name":"Films","CollectionType":"movies"}],"TotalRecordCount":1}"#)
        server.respond("/Items/Latest", body: "[]")
        server.respond("", body: #"{"Items":[],"TotalRecordCount":0}"#)
        MediaProviderRegistry.shared.register(jellyfin)
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        addTeardownBlock { @MainActor in
            MediaProviderRegistry.shared.unregister(providerID: jellyfin.id)
            if let was { UserDefaults.standard.set(was, forKey: JellyfinSession.accountKey) }
            else { UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey) }
            servers.reload()
            await RemediaNetworkStore.shared.refresh(force: true)
            links.isShellReady = wasReady
        }
        servers.reload()
        for _ in 0..<150 where servers.isLoading || !servers.libraries.contains(where: { $0.providerID == jellyfin.id }) {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(servers.isSignedIn, "premise: the servers' store has the server")
    }

    func test_theSwitch_isOnAsTheAppComes_isKeptUnderItsKey_staysOnThisAppleTV_andTellsHome() {
        XCTAssertEqual(RemediaFunnelEntry.switchKey, "remediaFunnelOnHome")
        XCTAssertTrue(RemediaFunnelEntry.isOn, "on unless switched off")
        XCTAssertFalse(SyncCatalog.isSynced(RemediaFunnelEntry.switchKey), "iCloud does not carry it")
        let told = expectation(forNotification: HomeRowSettings.changedNotification, object: nil)

        RemediaFunnelEntry.isOn = false

        wait(for: [told], timeout: 1)
        XCTAssertEqual(UserDefaults.standard.object(forKey: RemediaFunnelEntry.switchKey) as? Bool, false, "kept")
    }

    func test_switchedOff_homeHasNoBar_andOnBringsItBack() {
        let ids = { RemediaFunnelEntry.inserted(into: [], available: true).map(\.id) }
        XCTAssertEqual(ids(), [RemediaFunnelEntry.sectionID], "premise: on, Home has the bar")

        RemediaFunnelEntry.isOn = false
        XCTAssertEqual(ids(), [], "off, Home has no bar")

        RemediaFunnelEntry.isOn = true
        XCTAssertEqual(ids(), [RemediaFunnelEntry.sectionID])
    }

    func test_homeRows_listTheSwitch_withAJellyfinSignIn_whichSetsIt_andChangesSides() async throws {
        let ids = { SettingsContent.remediaRows(for: .homeRows).map(\.id) }
        XCTAssertFalse(ids().contains("funnelOnHome"), "no server, no row to switch")
        try await signIn()

        let rows = SettingsContent.remediaRows(for: .homeRows)
        let at = try XCTUnwrap(rows.firstIndex { $0.id == "funnelOnHome" }, "Home Rows lists the row: \(rows.map(\.id))")
        XCTAssertEqual(rows[at].title, "Find Something to Watch")
        XCTAssertFalse(rows[..<at].contains { $0.id == "hdr_Hidden from Home" }, "among the rows that are on")
        XCTAssertNotNil(SettingsDescriptorStore.remediaDescriptor(for: rows[at].id), "the left panel says what it does")
        guard case .toggle(let isOn, let set, _) = rows[at].kind else { return XCTFail("a switch") }
        XCTAssertTrue(isOn())

        set(false)

        XCTAssertFalse(RemediaFunnelEntry.isOn, "the row sets the switch")
        let hidden = ids()
        let caption = try XCTUnwrap(hidden.firstIndex(of: "hdr_Hidden from Home"), "listed as hidden: \(hidden)")
        XCTAssertGreaterThan(try XCTUnwrap(hidden.firstIndex(of: "funnelOnHome")), caption, "under Hidden from Home")
    }

    /// Pins the line marked "Remedia:" in Reset's handler.
    func test_homeRows_reset_switchesTheBarBackOn() async throws {
        try await signIn()
        RemediaFunnelEntry.isOn = false
        let page = UIViewController()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow, window = UIWindow(windowScene: scene)
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            page.dismiss(animated: false)
            window.isHidden = true
            appWindow?.makeKey()
        }
        let reset = try XCTUnwrap(SettingsContent.remediaRows(for: .homeRows).first { $0.id == "resetHomeRows" })
        guard case .action(_, let ask) = reset.kind else { return XCTFail("Reset asks first") }

        ask(page)
        for _ in 0..<150 where !(page.presentedViewController is ConfirmationPopupViewController) { try await Task.sleep(for: .milliseconds(20)) }
        let card = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController, "Reset asks first")
        card.loadViewIfNeeded()
        let confirm = try XCTUnwrap(views(PopupPillButton.self, in: card.view).first { pill in
            views(UILabel.self, in: pill).contains { $0.text == "Reset" }
        })
        confirm.perform(NSSelectorFromString("pressed"))
        for _ in 0..<150 where !RemediaFunnelEntry.isOn { try await Task.sleep(for: .milliseconds(20)) }

        XCTAssertTrue(RemediaFunnelEntry.isOn, "Reset brings the bar back too")
    }

    func test_theSwitchsName_fitsItsRow_inEveryLanguage() async throws {
        try await signIn()
        let settings = SettingsContainerViewController(rootPage: .homeRows)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = settings
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
        }
        let name = "Find Something to Watch"
        func row() -> SettingsCell? {
            settings.view.layoutIfNeeded()
            return views(SettingsCell.self, in: settings.view).first { row in views(UILabel.self, in: row).contains { $0.text == name } }
        }
        for _ in 0..<250 where row() == nil { try await Task.sleep(for: .milliseconds(20)) }
        let cell = try XCTUnwrap(row(), "Home Rows shows the row")
        func fits(_ title: String, beside value: String) -> Bool {
            cell.configure(title: title, value: value, showsChevron: false, destructive: false)
            cell.layoutIfNeeded()
            guard let label = views(UILabel.self, in: cell).first(where: { $0.text == title }) else { return false }
            return label.bounds.width >= label.intrinsicContentSize.width
        }
        XCTAssertFalse(fits(String(repeating: "\(name) ", count: 4), beside: "Off"), "premise: a name the row has no room for is found cut")
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(languages.count, 8)
        for language in languages {
            let bundle = language == "en" ? nil : try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            func shown(_ english: String) -> String { bundle?.localizedString(forKey: english, value: english, table: nil) ?? english }
            XCTAssertTrue(language == "en" || shown(name) != name, "\(language) shows the English name")
            for value in ["On", "Off"] {
                XCTAssertTrue(fits(shown(name), beside: shown(value)), "\(language): \"\(shown(name))\" is cut beside \"\(shown(value))\"")
            }
        }
    }
}

/// How often a closure was called.
private final class Counted: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    func add() { lock.withLock { calls += 1 } }
    var count: Int { lock.withLock { calls } }
}

/// Holds whoever passes until it is opened.
private actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func passed() async {
        if isOpen { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}
