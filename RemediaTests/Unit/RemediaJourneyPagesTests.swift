// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
import UIKit
@testable import Remedia

/// Journeys on screen: the sidebar's row and the switch that moves the journeys to the
/// Search page, that page's row, and the two pages.
@MainActor
final class RemediaJourneyPagesTests: XCTestCase {
    private func film(_ name: String, tags: [String], rating: Double? = 8, year: Int? = 2000, played: Bool = false) -> RemediaNetworkTitle {
        let item = MediaItem(
            ref: MediaItemRef(providerID: "jellyfin-test", itemID: name), kind: .movie, title: name, sortTitle: nil, overview: nil,
            year: year, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: played, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
        return RemediaNetworkTitle(item: item, studios: [], added: nil, rating: rating, tags: tags)
    }

    private func spaceFilms(played: Int, count: Int = 5) -> [RemediaNetworkTitle] {
        (0..<count).map { film("Space \($0)", tags: ["nasa"], year: 1990 + $0 * 5, played: $0 < played) }
    }

    private func journey(_ key: String) throws -> RemediaJourney { try XCTUnwrap(RemediaJourneys.journey(key: key)) }

    private func scratchDefaults() -> UserDefaults {
        let name = "remedia-journeys-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func server(_ fake: FakeJellyfinServer = FakeJellyfinServer()) -> JellyfinProvider {
        JellyfinProvider(serverID: "journeys", displayName: "Journeys", userID: "viewer",
                         client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture", transport: fake.transport))
    }

    private func onScreen(_ page: UIViewController) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
            previous?.makeKey()
        }
    }

    private func until(_ what: String, _ condition: () -> Bool) async {
        let end = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), what)
    }

    private func caption(of list: UICollectionView, at item: Int) -> String? {
        list.layoutIfNeeded()
        let view = list.supplementaryView(forElementKind: RemediaJourneyCaption.kind, at: IndexPath(item: item, section: 0))
        return (view as? RemediaJourneyCaption)?.label.text
    }

    // MARK: - The sidebar's row and the switch

    /// The journeys are a row under a movie library in the sidebar, or a row on the Search page: one switch
    /// says which, and it starts in the sidebar.
    func test_theSidebar_hasAJourneysRow_lastUnderTheLibraryItIsGiven() {
        func row(_ title: String, _ tab: SidebarTab) -> ShellSidebarItem { ShellSidebarItem(tab: tab, title: title, icon: "film") }
        let films = SidebarTab.providerLibrary(providerID: "jellyfin:srv", libraryID: "films")
        let shows = SidebarTab.providerLibrary(providerID: "jellyfin:srv", libraryID: "shows")
        let sections = [ShellSidebarSection(title: "NAS", items: [row("Films", films), row("Shows", shows)])]

        let added = RemediaCollectionsRow.added(to: sections, under: ["jellyfin:srv/films"], timeMachineLibraries: ["jellyfin:srv/films"],
                                                journeysLibrary: "jellyfin:srv/films")

        XCTAssertEqual(added.map { $0.items.map(\.title) }, [["Films", "Collections", "Time Machine", "Journeys", "Shows"]])
        let journeys = added[0].items.first { $0.tab == .remediaJourneys }
        XCTAssertEqual(journeys?.icon, RemediaJourneyPages.icon)
        XCTAssertNil(journeys?.arrangeKey, "it moves with its library, never by itself")
        let without = RemediaCollectionsRow.added(to: sections, under: [], timeMachineLibraries: ["jellyfin:srv/films"])
        XCTAssertFalse(without[0].items.contains { $0.tab == .remediaJourneys }, "switched to the Search page, the sidebar has no row")
        XCTAssertEqual(RemediaCollectionsRow.added(to: sections, under: [], journeysLibrary: "jellyfin:srv/films")[0].items.map(\.title),
                       ["Films", "Journeys", "Shows"], "the row needs no other child row")
    }

    func test_theJourneysAreInTheSidebar_asTheAppComes_andTheSwitchIsKept_andTellsTheSearchPage() {
        let defaults = scratchDefaults()
        let place = RemediaJourneyPlace(defaults: defaults)
        XCTAssertTrue(place.inSidebar, "on unless switched off")
        let told = expectation(forNotification: RemediaGenreStore.changedNotification, object: nil)
        place.inSidebar = false
        wait(for: [told], timeout: 1)
        XCTAssertEqual(defaults.object(forKey: RemediaJourneyPlace.key) as? Bool, false)
        XCTAssertFalse(RemediaJourneyPlace(defaults: defaults).inSidebar, "still off when the app starts again")
    }

    func test_settingsAppearance_hasTheSwitch_withAJellyfinSignIn_andItsWords() throws {
        let was = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        addTeardownBlock { @MainActor in
            if let was { UserDefaults.standard.set(was, forKey: JellyfinSession.accountKey) }
            else { UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey) }
        }
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        XCTAssertFalse(SettingsContent.remediaRows(for: .appearance).contains { $0.id == "journeysInSidebar" }, "no server, no journeys")

        let account = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "journeys-test",
                                              serverName: "Den", userID: "u1", userName: "scott")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        let rows = SettingsContent.remediaRows(for: .appearance)
        let place = try XCTUnwrap(rows.firstIndex { $0.id == "journeysInSidebar" }, "Appearance lists the row: \(rows.map(\.id))")
        XCTAssertEqual(rows[place].title, "Journeys in Sidebar")
        XCTAssertEqual(rows[place - 1].id, "timeMachineInSidebar", "last of the sidebar's three switches, in the page's first group")
        XCTAssertNotNil(SettingsDescriptorStore.remediaDescriptor(for: "journeysInSidebar"), "the left panel says what it does")
    }

    // MARK: - The Search page's row

    /// Four films of each of three themes, as a Jellyfin server lists a library.
    private var listedThreeThemes: String {
        let films = ["nasa", "heist", "spy"].flatMap { tag in
            (0..<4).map { number in
                #"{"Id":"\#(tag)\#(number)","Name":"\#(tag) \#(number)","Type":"Movie","ProductionYear":\#(2000 + number),"#
                    + #""CommunityRating":8,"Tags":["\#(tag)"],"BackdropImageTags":["wide"]}"#
            }
        }
        return #"{"Items":[\#(films.joined(separator: ","))]}"#
    }

    func test_theStore_makesTheJourneysTiles_keepsThemForTheNextLaunch_andDropsThemAtASwitchOfProfile() async {
        let fake = FakeJellyfinServer()
        fake.respond("/Items", body: listedThreeThemes)
        let jellyfin = server(fake)
        let library = MediaLibrary(id: "films", providerID: jellyfin.id, title: "Films", kind: .movies)
        let kept = scratchDefaults()
        var changes = 0
        let store = RemediaGenreStore(defaults: kept, listing: RemediaLibraryListing(), signedIn: { jellyfin.id }, changed: { changes += 1 })
        store.watching = { jellyfin }

        await store.bringUpToDate(of: jellyfin, in: [library])

        XCTAssertEqual(store.journeys.map(\.journey), ["leaving-earth", "the-big-score", "cloak-and-dagger"])
        XCTAssertEqual(store.journeys.map(\.count), [4, 4, 4])
        XCTAssertNotNil(store.journeys.first?.picture, "the wide picture of the film Play starts")
        XCTAssertEqual(changes, 1, "whoever draws the row is told")
        let next = RemediaGenreStore(defaults: kept, listing: RemediaLibraryListing(), signedIn: { jellyfin.id }, changed: {})
        XCTAssertEqual(next.journeys, store.journeys, "there at the next launch, before the server has answered")

        store.forget()
        XCTAssertEqual(store.journeys, [], "the next user's page shows none of them")
        XCTAssertEqual(changes, 2)
    }

    /// The row stands on the Search page only while the journeys are not in the sidebar, and the page draws it as
    /// it draws the Moods row.
    func test_theSearchPage_hasAJourneysRow_onlyWhileTheJourneysAreNotInTheSidebar() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("/Items", body: listedThreeThemes)
        let jellyfin = server(fake)
        let library = MediaLibrary(id: "films", providerID: jellyfin.id, title: "Films", kind: .movies)
        let store = RemediaGenreStore.shared, place = RemediaJourneyPlace.shared
        let watching = store.watching, wasInSidebar = place.inSidebar
        addTeardownBlock { @MainActor in
            store.forget()
            await store.bringUpToDate(of: nil, in: [])   // takes what was kept under the app's own key away again
            store.watching = watching
            place.inSidebar = wasInSidebar
            UserDefaults.standard.removeObject(forKey: RemediaJourneyPlace.key)
        }
        store.forget()
        store.watching = { jellyfin }
        await store.bringUpToDate(of: jellyfin, in: [library])
        XCTAssertEqual(store.journeys.count, 3, "premise: the store holds three journeys")

        place.inSidebar = true
        XCTAssertFalse(RemediaGenreRow.inserted(into: []).contains { $0.id == RemediaGenreRow.journeysID }, "in the sidebar, not on the page")
        XCTAssertFalse(RemediaGenreRow.showsJourneys)

        place.inSidebar = false
        let sections = RemediaGenreRow.inserted(into: [])
        let row = try XCTUnwrap(sections.first { $0.id == RemediaGenreRow.journeysID }, "\(sections.map(\.id))")
        XCTAssertEqual(row.title, "Journeys")
        XCTAssertEqual(row.items.count, 3)
        XCTAssertTrue(RemediaGenreRow.isRow(row), "the page draws it as a row of cards")
        XCTAssertTrue(RemediaGenreRow.comesLate(row.id), "and a row in focus under it stays where it is when it lands")
        XCTAssertNil(RemediaJourneyViewController.page(forKey: "no-such-journey"), "a key that is on no list has no page")
    }

    /// A journey's card shows another of its pictures each day, as a mood's does. Twelve journeys are shown at
    /// once, a new set each week, by turns in the list's order, and a journey somebody is watching in stays.
    /// Fourteen themes, none started, in week 1: the turn starts at the thirteenth and wraps, so the
    /// eleventh and the twelfth are out; each card shows its picture of the day.
    func test_theSearchRow_showsTheWeeksTwelve_eachWithTodaysPicture() async throws {
        let themes = Array(RemediaJourneys.all.prefix(14))
        let films = themes.enumerated().flatMap { theme, journey in
            (0..<4).map { number in
                #"{"Id":"t\#(theme)n\#(number)","Name":"t\#(theme) n\#(number)","Type":"Movie","ProductionYear":\#(2000 + number),"#
                    + #""CommunityRating":7.\#(number),"Tags":["\#(journey.tags.sorted()[0])"],"BackdropImageTags":["wide"]}"#
            }
        }
        let fake = FakeJellyfinServer()
        fake.respond("/Items", body: #"{"Items":[\#(films.joined(separator: ","))]}"#)
        let jellyfin = server(fake)
        let library = MediaLibrary(id: "films", providerID: jellyfin.id, title: "Films", kind: .movies)
        let store = RemediaGenreStore.shared, place = RemediaJourneyPlace.shared
        let watching = store.watching, wasInSidebar = place.inSidebar
        addTeardownBlock { @MainActor in
            store.forget()
            await store.bringUpToDate(of: nil, in: [])
            store.watching = watching
            place.inSidebar = wasInSidebar
            UserDefaults.standard.removeObject(forKey: RemediaJourneyPlace.key)
            RemediaGenreRow.day = RemediaGenreRow.todays
        }
        store.forget()
        store.watching = { jellyfin }
        await store.bringUpToDate(of: jellyfin, in: [library])
        XCTAssertEqual(store.journeys.count, 14, "premise: the store holds every journey the library has")
        place.inSidebar = false

        RemediaGenreRow.day = { 7 }
        let row = try XCTUnwrap(RemediaGenreRow.inserted(into: []).first { $0.id == RemediaGenreRow.journeysID })
        XCTAssertEqual(row.items.count, 12)
        XCTAssertEqual(Set(row.items.map(\.title)), Set(themes.map(\.name)).subtracting([themes[10].name, themes[11].name]))
        // The row's items carry no picture (the cell draws its card's), so the card itself is read.
        func picture() -> String? { RemediaGenreRow.cards(of: RemediaGenreRow.journeysID).first { $0.key == themes[0].key }?.picture?.absoluteString }
        XCTAssertTrue(picture()?.contains("t0n0") == true, "day 7 of four pictures is the fourth, its least rated: \(String(describing: picture()))")

        RemediaGenreRow.day = { 8 }
        XCTAssertTrue(picture()?.contains("t0n3") == true, "the next day, round to its best rated: \(String(describing: picture()))")
    }

    // MARK: - The pages

    /// The page of journeys shows the week's set with every started journey, keeps for the visit whatever it has
    /// shown, and shows each card's picture of the day.
    func test_thePageOfAllJourneys_showsTheWeeksTwelve_keepsWhatTheVisitShowed_andTodaysPictures() async throws {
        RemediaGenreRow.day = { 0 }
        addTeardownBlock { @MainActor in RemediaGenreRow.day = RemediaGenreRow.todays }
        let themes = Array(RemediaJourneys.all.prefix(14))
        var lastPlayed = 1
        func films(_ theme: Int) -> [RemediaNetworkTitle] {
            (0..<4).map { number in
                let named = film("\(themes[theme].key) \(number)", tags: [themes[theme].tags.sorted()[0]], rating: 7 + Double(number) / 10,
                                 played: theme == 13 && number < lastPlayed)
                let item = named.item
                let pictured = MediaItem(
                    ref: item.ref, kind: item.kind, title: item.title, sortTitle: nil, overview: nil, year: item.year, runtime: nil,
                    parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                    // Watched an hour ago: in the last four weeks, so the journey stays out of the turns.
                    userState: MediaUserState(isPlayed: item.userState.isPlayed, viewOffset: 0, isFavorite: false,
                                              lastViewedAt: item.userState.isPlayed ? Date().addingTimeInterval(-3600) : nil),
                    artwork: MediaArtwork(poster: nil, backdrop: URL(string: "http://nas.test/\(theme)-\(number)/Backdrop"), thumbnail: nil, logo: nil),
                    parentArtwork: nil, grandparentArtwork: nil)
                return RemediaNetworkTitle(item: pictured, studios: [], added: nil, rating: named.rating, tags: named.tags)
            }
        }
        let page = RemediaJourneysViewController(server: server(), listed: { _ in (0..<14).flatMap(films) }, isCurrentUser: { true })
        try onScreen(page)

        // Week 0: the fourteenth, started, is out of the turn and stays; the turn of the other thirteen is their first eleven.
        await until("the week's twelve are listed") { page.paths.count == 12 }
        XCTAssertEqual(Set(page.paths.map(\.journey.key)), Set(themes.map(\.key)).subtracting([themes[11].key, themes[12].key]),
                       "the started journey stays, and the turn fills what is left")
        let path = try XCTUnwrap(page.paths.first { $0.journey.key == themes[0].key })
        RemediaGenreRow.day = { 7 }
        XCTAssertEqual(RemediaJourneyPages.stand(for: path).artwork.backdrop, URL(string: "http://nas.test/0-0/Backdrop"), "day 7: the fourth")
        RemediaGenreRow.day = { 8 }
        XCTAssertEqual(RemediaJourneyPages.stand(for: path).artwork.backdrop, URL(string: "http://nas.test/0-3/Backdrop"), "day 8: the first")

        // Week 1, the started one finished: the turn of all fourteen starts at the thirteenth and wraps. What the visit
        // has shown stays, and the thirteenth, new, comes after.
        RemediaGenreRow.day = { 7 }
        lastPlayed = 4
        NotificationCenter.default.post(name: .watchStateChanged, object: nil)
        await until("the page reads again, and adds week 1's") { page.paths.count == 13 }
        XCTAssertEqual(page.paths.last?.journey.key, themes[12].key, "a journey that joins comes after")
        XCTAssertTrue(page.paths.contains { $0.journey.key == themes[10].key }, "out of this week's turn, its card stays for the visit")
    }

    func test_thePageOfAllJourneys_listsThem_partWayThroughFirst_andACardOpensItsJourney() async throws {
        let heists = (0..<4).map { film("Heist \($0)", tags: ["heist"], played: $0 < 1) }
        let titles = spaceFilms(played: 0) + heists
        let page = RemediaJourneysViewController(server: server(), listed: { _ in titles }, isCurrentUser: { true })
        try onScreen(page)

        await until("the journeys are listed") { page.paths.count == 2 }
        XCTAssertEqual(page.paths.map(\.journey.key), ["the-big-score", "leaving-earth"], "the one part way through first")
        XCTAssertEqual(page.list.numberOfItems(inSection: 0), 2)
        XCTAssertEqual(caption(of: page.list, at: 0), "1 of 4 watched")
        XCTAssertEqual(caption(of: page.list, at: 1), "5 films")
        XCTAssertTrue(page.message.isHidden)

        page.collectionView(page.list, didSelectItemAt: IndexPath(item: 1, section: 0))
        await until("a card opens its journey's page") { page.presentedViewController is RemediaJourneyViewController }
        XCTAssertEqual((page.presentedViewController as? RemediaJourneyViewController)?.path?.journey.key, "leaving-earth")
    }

    func test_thePageOfAllJourneys_saysWhenTheLibraryHasNone_andOffersAWayBack() async throws {
        let page = RemediaJourneysViewController(server: server(), listed: { _ in [] }, isCurrentUser: { true })
        try onScreen(page)
        await until("the page says it has none") { !page.message.isHidden }
        XCTAssertFalse(page.backButton.isHidden, "something to press: a page with nothing in focus leaves the remote in the sidebar under it")
        XCTAssertEqual(page.list.numberOfItems(inSection: 0), 0)
    }

    func test_aJourneysPage_saysHowFarAlongItIs_andPlayStartsTheNextFilm() async throws {
        let journey = try journey("leaving-earth")
        let films = spaceFilms(played: 2)
        let page = RemediaJourneyViewController(server: server(), journey: journey, listed: { _ in films }, isCurrentUser: { true })
        var played: [(String, Bool)] = [], opened: [String] = []
        page.play = { film, fromBeginning, _ in played.append((film.title, fromBeginning)) }
        page.openDetail = { film, _ in opened.append(film.title) }
        try onScreen(page)

        await until("the journey is read") { page.path != nil }
        XCTAssertEqual(page.facts, "5 films, 1990 to 2010")
        XCTAssertEqual(page.progressLabel.text, "2 of 5 watched")
        XCTAssertEqual(page.playButton.title, "Continue with Space 2")
        XCTAssertEqual(page.list.numberOfItems(inSection: 0), 5)
        XCTAssertEqual(caption(of: page.list, at: 0), "1990", "the year a film was made, under its card")
        await until("the bar fills to two fifths") { abs(page.barLength - 120) < 0.5 }

        page.playButton.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(played.map(\.0), ["Space 2"], "Play starts the first film that is not watched")
        XCTAssertEqual(played.map(\.1), [false], "where it was left")

        page.collectionView(page.list, didSelectItemAt: IndexPath(item: 4, section: 0))
        XCTAssertEqual(opened, ["Space 4"], "Select on a film opens its page")
    }

    func test_aJourneysPage_followsAWatchMark_andStartsOverOnceEveryFilmIsWatched() async throws {
        let journey = try journey("leaving-earth")
        var watched = 4
        let page = RemediaJourneyViewController(server: server(), journey: journey, listed: { [self] _ in spaceFilms(played: watched) },
                                                isCurrentUser: { true })
        var played: [(String, Bool)] = []
        page.play = { film, fromBeginning, _ in played.append((film.title, fromBeginning)) }
        try onScreen(page)
        await until("the journey is read") { page.path?.watched == 4 }
        XCTAssertEqual(page.playButton.title, "Continue with Space 4")

        watched = 5
        NotificationCenter.default.post(name: .watchStateChanged, object: nil)
        await until("the page reads the journey again at a watch mark") { page.path?.watched == 5 }
        XCTAssertEqual(page.progressLabel.text, "5 of 5 watched")
        XCTAssertEqual(page.playButton.title, "Start Over")

        page.playButton.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(played.map(\.0), ["Space 0"], "the first film again")
        XCTAssertEqual(played.map(\.1), [true], "from its beginning")
    }

    /// A film watched in a journey that is open over the page does not move the journey's card from under the remote.
    func test_thePageOfAllJourneys_keepsItsOrderAtAWatchMark_andSaysTheNewCount() async throws {
        var heistsPlayed = 0
        let page = RemediaJourneysViewController(server: server(), listed: { [self] _ in
            spaceFilms(played: 0) + (0..<4).map { film("Heist \($0)", tags: ["heist"], played: $0 < heistsPlayed) }
        }, isCurrentUser: { true })
        try onScreen(page)
        await until("the journeys are listed") { page.paths.count == 2 }
        XCTAssertEqual(page.paths.map(\.journey.key), ["leaving-earth", "the-big-score"])
        let card = page.list.cellForItem(at: IndexPath(item: 1, section: 0))

        heistsPlayed = 1
        NotificationCenter.default.post(name: .watchStateChanged, object: nil)
        await until("the page reads again at a watch mark") { page.paths.last?.watched == 1 }
        XCTAssertEqual(page.paths.map(\.journey.key), ["leaving-earth", "the-big-score"], "part way through now, and where it was")
        XCTAssertEqual(caption(of: page.list, at: 1), "1 of 4 watched")
        XCTAssertNotNil(card)
        XCTAssertTrue(page.list.cellForItem(at: IndexPath(item: 1, section: 0)) === card, "drawn again in place: focus comes back to the card it left")
    }

    /// The player marks a title watched at its credits, while it is still up. Behind a film the library is not read.
    func test_aJourneysPage_readsNothingBehindAFilm_andReadsAtTheMarkThatFollowsItsStop() async throws {
        let playerUp = RemediaJourneyPages.playerUp
        addTeardownBlock { @MainActor in
            RemediaJourneyPages.playerUp = playerUp
            NotificationCenter.default.post(name: .playbackStopped, object: nil)   // whoever else follows the player
        }
        RemediaJourneyPages.playerUp = { _ in true }
        var reads = 0
        let page = RemediaJourneyViewController(server: server(), journey: try journey("leaving-earth"), listed: { [self] _ in
            reads += 1
            return spaceFilms(played: 0)
        }, isCurrentUser: { true })
        try onScreen(page)
        await until("the journey is read") { page.path != nil }
        let first = reads

        NotificationCenter.default.post(name: .playbackStarted, object: nil)
        NotificationCenter.default.post(name: .watchStateChanged, object: nil)   // the mark at the credits
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(reads, first, "behind a film the library is not read")

        NotificationCenter.default.post(name: .playbackStopped, object: nil)
        NotificationCenter.default.post(name: .watchStateChanged, object: nil)
        await until("the mark that follows the film's stop reads") { reads == first + 1 }
    }

    func test_aJourneysPage_leaves_whenItsSignInIsNoLongerTheApps() async throws {
        let journey = try journey("leaving-earth")
        var current = true
        let host = UIViewController()
        try onScreen(host)
        let films = spaceFilms(played: 0)
        let page = RemediaJourneyViewController(server: server(), journey: journey, listed: { _ in films }, isCurrentUser: { current })
        host.present(page, animated: false)
        await until("the journey is read") { page.path != nil }
        // With a film's page open over it, as that page is presented: the page goes too, not only what is over it.
        let over = UIViewController()
        over.modalPresentationStyle = .overFullScreen
        page.present(over, animated: false)
        await until("a page is over the journey") { page.presentedViewController != nil }

        current = false
        NotificationCenter.default.post(name: .watchStateChanged, object: nil)
        await until("another user's page is taken down, with what was over it") { host.presentedViewController == nil }
    }
}
