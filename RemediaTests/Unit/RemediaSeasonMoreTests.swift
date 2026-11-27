// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeasonMoreTests.swift
//  RemediaTests
//
//  The holiday's section, as it is since its large card became a film's: the card moves on once
//  its film is watched in the holiday's days, the row under it starts with the best films, and a
//  holiday with more titles than the section shows ends the row with a More card, which opens a
//  page of all of them.
//

import os
import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaSeasonMoreTests: XCTestCase {
    private let server = FakeJellyfinServer()
    private let christmas = RemediaSeasons.christmas

    // MARK: - What the tests are made of

    private func ref(_ id: String) -> MediaItemRef { MediaItemRef(providerID: "jellyfin:srv", itemID: id) }

    /// Noon of a day, where the device is.
    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    /// A film, a series or an episode as the server lists it for a holiday. `watched` is its last
    /// play, and marks it played unless `played` says otherwise.
    private func title(_ name: String, _ kind: MediaKind = .movie, rating: Double? = nil, show: String? = nil, wide: Bool = true,
                       watched: Date? = nil, played: Bool? = nil, id: String? = nil, tmdb: String? = nil) -> RemediaNetworkTitle {
        let item = MediaItem(
            ref: ref(id ?? [show, name].compactMap { $0 }.joined(separator: "/")), kind: kind, title: name, sortTitle: nil, overview: nil,
            year: nil, runtime: nil, parentRef: nil, grandparentRef: show.map(ref), episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: played ?? (watched != nil), viewOffset: 0, isFavorite: false, lastViewedAt: watched),
            artwork: MediaArtwork(poster: nil, backdrop: wide ? URL(string: "http://nas.test/wide/\(id ?? name)") : nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil, externalIDs: tmdb.map { ["tmdb": $0] })
        return RemediaNetworkTitle(item: item, studios: [], added: nil, rating: rating)
    }

    private func films(_ count: Int) -> [RemediaNetworkTitle] {
        (0..<count).map { title("Film \($0)", rating: 9.0 - Double($0) / 20) }
    }

    private func featured(_ tagged: [RemediaNetworkTitle], _ named: [RemediaNetworkTitle] = [], since began: Date? = nil) -> [MediaItem] {
        RemediaSeasons.featured(tagged: tagged, named: named, of: christmas, since: began)
    }

    /// The holiday's two sections as a page has them, of what the section features.
    private func sections(of items: [MediaItem]) -> [HomeSectionData] {
        RemediaSeasonRow.split([.hub(id: RemediaSeasonRow.sectionID, title: christmas.name, items: items, isContinueWatching: false,
                                     hubKey: nil, hubIdentifier: nil)])
    }

    /// A test's pages are in Christmas's season, whose days began on `began`, until the test ends.
    private func inSeason(since began: Date? = nil) {
        let holiday = christmas
        RemediaSeasonRow.holiday = { holiday }
        RemediaSeasonRow.began = { began }
        addTeardownBlock { @MainActor in
            RemediaSeasonRow.holiday = RemediaSeasonRow.todays
            RemediaSeasonRow.began = RemediaSeasonRow.todaysBeginning
        }
    }

    private func eventually(within seconds: TimeInterval = 3, _ arrived: () -> Bool) async {
        for _ in 0..<Int(seconds * 50) where !arrived() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func views<Kind: UIView>(_ kind: Kind.Type, in view: UIView) -> [Kind] {
        ((view as? Kind).map { [$0] } ?? []) + view.subviews.flatMap { views(kind, in: $0) }
    }

    // The fake server.

    /// A film or a series as Jellyfin lists it. `lastPlayed` marks it played then.
    private func listed(_ type: String, _ name: String, rating: Double, wide: Bool = true, lastPlayed: String? = nil) -> String {
        let id = name.lowercased().replacingOccurrences(of: " ", with: "-")
        var fields = [#""Id":"\#(id)""#, #""Name":"\#(name)""#, #""Type":"\#(type)""#, #""ImageTags":{"Primary":"tag-\#(id)"}"#,
                      #""CommunityRating":\#(rating)"#]
        if wide { fields.append(#""BackdropImageTags":["wide"]"#) }
        let played = lastPlayed.map { #""Played":true,"LastPlayedDate":"\#($0)""# } ?? #""Played":false"#
        fields.append(type == "Series" ? #""UserData":{\#(played),"UnplayedItemCount":10},"RecursiveItemCount":10"#
            : #""UserData":{\#(played),"PlaybackPositionTicks":0},"RunTimeTicks":72000000000"#)
        return "{" + fields.joined(separator: ",") + "}"
    }

    /// An episode as Jellyfin lists it by name, with its show's wide picture.
    private func episode(_ name: String, of show: String, _ season: Int, _ number: Int, rating: Double) -> String {
        let series = show.lowercased().replacingOccurrences(of: " ", with: "-")
        let id = "\(series)-s\(season)e\(number)"
        return "{" + [#""Id":"\#(id)""#, #""Name":"\#(name)""#, #""Type":"Episode""#, #""SeriesName":"\#(show)""#, #""SeriesId":"\#(series)""#,
                      #""ParentIndexNumber":\#(season)"#, #""IndexNumber":\#(number)"#, #""ImageTags":{"Primary":"still-\#(id)"}"#,
                      #""UserData":{"Played":false,"PlaybackPositionTicks":0}"#, #""RunTimeTicks":13200000000"#,
                      #""ParentBackdropItemId":"\#(series)","ParentBackdropImageTags":["wide"]"#, #""CommunityRating":\#(rating)"#]
            .joined(separator: ",") + "}"
    }

    private func answer(_ items: [String]) -> String {
        #"{"Items":[\#(items.joined(separator: ","))],"TotalRecordCount":\#(items.count)}"#
    }

    /// What the fake server lists for Christmas: `tagged` by library ("films", "shows"), and `named` by library and
    /// word ("shows christmas"). Nothing where a test names nothing.
    private func serverLists(tagged: [String: [String]] = [:], named: [String: [String]] = [:]) {
        for library in ["films", "shows"] {
            server.respond("/Items", query: ["tags": christmas.tags.joined(separator: "|"), "parentId": library], body: answer(tagged[library] ?? []))
            for word in christmas.searched(episodes: true) {
                server.respond("/Items", query: ["searchTerm": word, "parentId": library], body: answer(named["\(library) \(word)"] ?? []))
            }
        }
    }

    /// The requests the fake server had for a holiday's titles, with their parameters.
    private func askedForTheSeason() -> [[String: String]] {
        server.requests.filter { $0.url!.path.hasSuffix("/Items") }.map { request in
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        }.filter { $0["tags"] != nil || $0["searchTerm"] != nil }
    }

    /// A Jellyfin server behind the fake one. `hold` is run before a request reaches it.
    private func jellyfin(hold: @escaping @Sendable (URLRequest) async -> Void = { _ in }) -> JellyfinProvider {
        let answers = server.transport
        let transport: JellyfinClient.Transport = { request in
            await hold(request)
            return try await answers(request)
        }
        return JellyfinProvider(serverID: "season-test", displayName: "NAS", userID: "user-1",
                                client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "tok", transport: transport))
    }

    private func libraries(on server: JellyfinProvider) -> [MediaLibrary] {
        [MediaLibrary(id: "films", providerID: server.id, title: "Films", kind: .movies),
         MediaLibrary(id: "shows", providerID: server.id, title: "Shows", kind: .shows)]
    }

    private func scratchDefaults() -> UserDefaults {
        let name = "remedia-season-more-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    /// What answers a holiday's page: the provider the page is handed, over the fake server, with
    /// answers kept of its own.
    private func pagesProvider(over jellyfin: JellyfinProvider, said: Recorded? = nil) -> RemediaNetworkProvider {
        let shown = libraries(on: jellyfin)
        var provider = RemediaNetworkProvider(server: jellyfin, kept: RemediaNetworkTitles(), shown: { shown }, watching: { [] })
        provider.note = { said?.add($0) }
        return provider
    }

    /// A view controller on the simulator's screen, until the test ends.
    private func onScreen(_ root: UIViewController) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.rootViewController = root
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            root.dismiss(animated: false)
            window.isHidden = true
            appWindow?.makeKey()
        }
        return window
    }

    /// A row's own list, as a shelf holds one, with its cards handed out by the holiday's own hook.
    private func shelf(of section: HomeSectionData) throws -> (list: UICollectionView, cards: Shelf) {
        let flow = UICollectionViewFlowLayout()
        flow.scrollDirection = .horizontal
        flow.itemSize = RemediaNetworkRow.tile.frame
        let list = UICollectionView(frame: CGRect(x: 0, y: 0, width: 1920, height: flow.itemSize.height), collectionViewLayout: flow)
        let cards = Shelf(section)
        list.dataSource = cards
        let host = UIViewController()
        host.view.addSubview(list)
        _ = try onScreen(host)
        list.layoutIfNeeded()
        return (list, cards)
    }

    // MARK: - The large card

    /// Only films are used for the large card: a series or an episode that is rated higher does not take it.
    func test_theLargeCard_isTheHolidaysBestRatedFilm_neverASeriesOrAnEpisode() {
        let tagged = [title("Rudolph", .show, rating: 9.5), title("Elf", rating: 7.1), title("Klaus", rating: 8.2)]
        let named = [title("Christmas Party", .episode, rating: 9.9, show: "office")]

        let items = featured(tagged, named)

        XCTAssertEqual(items.first?.title, "Klaus", "the best rated film, though a series and an episode are rated higher")
        XCTAssertEqual(sections(of: items).first?.items.map(\.title), ["Klaus"], "and it is the large card's")
        XCTAssertEqual(sections(of: items).first?.id, RemediaSeasonRow.sectionID)
    }

    /// The large card moves on once its film is watched in the holiday's days. A film watched in an
    /// earlier year was not watched since the section started, and neither was one only begun.
    func test_aFilmWatchedSinceTheHolidaysDaysBegan_givesTheLargeCardToTheNextBest() {
        let began = day(2026, 11, 27)
        func titles(klaus: Date?, played: Bool? = nil) -> [String] {
            featured([title("Klaus", rating: 8.2, watched: klaus, played: played), title("Elf", rating: 7.1), title("Scrooged", rating: 6.9)],
                     since: began).map(\.title)
        }

        XCTAssertEqual(titles(klaus: nil), ["Klaus", "Elf", "Scrooged"], "premise: nothing watched, the best rated film has the card")
        XCTAssertEqual(titles(klaus: day(2026, 12, 2)), ["Elf", "Klaus", "Scrooged"],
                       "watched in these days: the next best film has the card, and the watched one stands in the row by its rating")
        XCTAssertEqual(titles(klaus: day(2025, 12, 20)), ["Klaus", "Elf", "Scrooged"], "watched last year: it can be the card again")
        XCTAssertEqual(titles(klaus: day(2026, 12, 2), played: false), ["Klaus", "Elf", "Scrooged"], "begun in these days and not watched")
        XCTAssertEqual(featured([title("Klaus", rating: 8.2, watched: day(2026, 12, 2)), title("Elf", rating: 7.1)]).map(\.title),
                       ["Klaus", "Elf"], "with no day the holiday began on, no film counts as watched in it")
    }

    /// With every film of the holiday watched in these days, the card is the one watched longest ago.
    func test_whenEveryFilmWasWatchedInTheseDays_theLargeCardIsTheOneWatchedLongestAgo() {
        let tagged = [title("Klaus", rating: 8.2, watched: day(2026, 12, 5)), title("Elf", rating: 7.1, watched: day(2026, 12, 1)),
                      title("Scrooged", rating: 6.9, watched: day(2026, 12, 3))]

        XCTAssertEqual(featured(tagged, since: day(2026, 11, 27)).map(\.title), ["Elf", "Klaus", "Scrooged"],
                       "there is still a large card, and the row is the other films by rating")
    }

    /// A film kept in two libraries (Films and 4K Films) is one film, and the server keeps a watch
    /// for each copy: the film is watched in these days when either copy is.
    func test_aFilmInTwoLibraries_watchedAsEitherCopy_givesTheLargeCardToTheNextBest() {
        let began = day(2026, 11, 27)
        func titles(first: Date? = nil, second: Date? = nil, secondIsWide: Bool = true) -> [String] {
            featured([title("Klaus", rating: 8.2, watched: first, id: "klaus", tmdb: "1"),
                      title("Klaus", rating: 8.2, wide: secondIsWide, watched: second, id: "klaus-4k", tmdb: "1"),
                      title("Elf", rating: 7.1), title("Scrooged", rating: 6.9)], since: began).map(\.title)
        }

        XCTAssertEqual(titles(), ["Klaus", "Elf", "Scrooged"], "premise: the two copies are one film, which has the card")
        XCTAssertEqual(titles(first: day(2026, 12, 2)), ["Elf", "Klaus", "Scrooged"], "premise: watched as the copy that is listed")
        XCTAssertEqual(titles(second: day(2026, 12, 2)), ["Elf", "Klaus", "Scrooged"],
                       "watched as the other copy: the film was watched, and the next best film has the card")
        XCTAssertEqual(titles(second: day(2026, 12, 2), secondIsWide: false), ["Elf", "Klaus", "Scrooged"],
                       "also as a copy with no wide picture, which no card is made of")
        XCTAssertEqual(titles(second: day(2025, 12, 20)), ["Klaus", "Elf", "Scrooged"], "the other copy watched last year: still the card")
    }

    /// With every film watched in these days, a film in two libraries goes by its latest watch, of
    /// either copy.
    func test_whenEveryFilmWasWatchedInTheseDays_aFilmInTwoLibraries_goesByItsLatestWatch() {
        let tagged = [title("Klaus", rating: 8.2, watched: day(2026, 12, 1), id: "klaus", tmdb: "1"),
                      title("Klaus", rating: 8.2, watched: day(2026, 12, 6), id: "klaus-4k", tmdb: "1"),
                      title("Elf", rating: 7.1, watched: day(2026, 12, 3)), title("Scrooged", rating: 6.9, watched: day(2026, 12, 5))]

        XCTAssertEqual(featured(tagged, since: day(2026, 11, 27)).map(\.title), ["Elf", "Klaus", "Scrooged"],
                       "Klaus was watched last, as its other copy: the one watched longest ago is Elf")
    }

    /// A holiday's titles are sorted off the main thread, for the section and for the page: a
    /// library's Christmas can be two thousand titles and more.
    func test_aHolidaysTitles_areSortedOffTheMainThread_forTheSectionAndForItsPage() async throws {
        serverLists(tagged: ["films": [listed("Movie", "Klaus", rating: 8.2), listed("Movie", "Elf", rating: 7.1)]])
        let jellyfin = jellyfin(), onMain = Recorded()
        RemediaSeasons.whenSorted.withLock { $0 = { onMain.add(Thread.isMainThread ? "main" : "off") } }
        addTeardownBlock { RemediaSeasons.whenSorted.withLock { $0 = nil } }

        let featured = await RemediaSeasonStore.read(of: christmas, in: libraries(on: jellyfin), of: jellyfin, saying: "Season", note: { _ in })
        XCTAssertEqual(featured?.map(\.title), ["Klaus", "Elf"], "premise: the section's titles were read and sorted")
        XCTAssertFalse(onMain.all.isEmpty, "premise: the sorting was seen")
        XCTAssertFalse(onMain.all.contains("main"), "the section's titles are sorted off the main thread: \(onMain.all)")

        let before = onMain.all.count
        let provider = pagesProvider(over: jellyfin)
        _ = try await provider.hubs(in: RemediaSeasonPage.library(for: christmas, onServer: jellyfin.id))
        XCTAssertGreaterThan(onMain.all.count, before, "premise: the page's titles were sorted")
        XCTAssertFalse(onMain.all.contains("main"), "the page's titles are sorted off the main thread: \(onMain.all)")
    }

    /// A holiday with no film has no large card: its row stands alone under the holiday's name.
    func test_aHolidayWithNoFilm_hasNoLargeCard_andItsRowStandsAloneUnderItsName() {
        let items = featured([title("Rudolph", .show, rating: 9.5)], [title("Christmas Party", .episode, rating: 8.6, show: "office")])

        XCTAssertEqual(items.map(\.title), ["Rudolph", "Christmas Party"])
        let parts = sections(of: items)
        XCTAssertEqual(parts.map(\.id), [RemediaSeasonRow.moreID], "the row of small cards alone")
        XCTAssertEqual(parts.first?.title, "Christmas", "under the holiday's name, which the large card's section has otherwise")
        XCTAssertEqual(parts.first?.items.map(\.title), ["Rudolph", "Christmas Party"])
        XCTAssertEqual(RemediaNetworkRow.kind(of: try! XCTUnwrap(parts.first)), .network, "small cards, four across")
    }

    /// A row that stands alone is a row like any other: it is not pulled up under a card that is not
    /// there. The row under a large card still is.
    func test_aRowThatStandsAlone_isLaidOutAsAnyNamedRow_andTheRowUnderALargeCardStillStandsCloseUnderIt() {
        func layout() -> NSCollectionLayoutSection {
            let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(231))
            let section = NSCollectionLayoutSection(group: .horizontal(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)]))
            section.contentInsets = NSDirectionalEdgeInsets(top: 20, leading: 0, bottom: 30, trailing: 0)
            return section
        }
        let alone = sections(of: featured([title("Rudolph", .show, rating: 9.5), title("Frosty", .show, rating: 7)]))
        let under = sections(of: featured(films(3)))

        XCTAssertEqual(alone.map(\.id), [RemediaSeasonRow.moreID], "premise: the row alone, under the holiday's name")
        XCTAssertEqual(RemediaSeasonRow.spaced(layout(), for: alone[0]).contentInsets.top, 20, "as it came")
        XCTAssertEqual(under.map(\.id), [RemediaSeasonRow.sectionID, RemediaSeasonRow.moreID], "premise: a card and its row")
        XCTAssertLessThan(RemediaSeasonRow.spaced(layout(), for: under[1]).contentInsets.top, 0, "taken up under the large card")
    }

    // MARK: - The row

    /// The row under the large card starts with the top films, then the series, then the episodes.
    func test_theRowUnderTheLargeCard_isFilmsFirstByRating_thenSeries_thenEpisodes_twentyAtMost() {
        let series = (0..<2).map { title("Series \($0)", .show, rating: 9.9 - Double($0) / 10) }
        let episodes = (0..<2).map { title("Christmas \($0)", .episode, rating: 9.8 - Double($0) / 10, show: "show-\($0)") }

        XCTAssertEqual(featured(series + films(3), episodes).map(\.title),
                       ["Film 0", "Film 1", "Film 2", "Series 0", "Series 1", "Christmas 0", "Christmas 1"],
                       "films, then series, then episodes, each by rating, though the series and the episodes are rated higher")
        let many = featured(series + films(30), episodes)
        XCTAssertEqual(many.prefix(21).map(\.title), (0..<21).map { "Film \($0)" },
                       "the large card and twenty films: the series and the episodes are on the holiday's page")
        XCTAssertEqual(Set(many.dropFirst().prefix(20).map(\.title)).count, 20, "and the large card's film is not in the row again")
        XCTAssertEqual(featured(series + films(19), episodes).prefix(21).map(\.title), (0..<19).map { "Film \($0)" } + ["Series 0", "Series 1"],
                       "the series take the places the films leave")
    }

    // MARK: - The More card

    /// A holiday with more titles than its section shows ends the row with a More card. With no more, none.
    func test_aMoreCardEndsTheRow_onlyWhenTheHolidayHasMoreTitlesThanTheSectionShows() throws {
        let many = featured(films(30))
        XCTAssertEqual(many.count, 22, "the large card, twenty in the row, and the More card")
        let more = try XCTUnwrap(many.last)
        XCTAssertTrue(RemediaSeasons.isMore(more), "the row's last place")
        XCTAssertEqual(many.filter(RemediaSeasons.isMore).count, 1)
        XCTAssertEqual(RemediaSeasons.holiday(ofMore: more), christmas, "it says whose page it opens")
        XCTAssertEqual(more.kind, .collection, "no title: a page neither plays it, nor pages onto it from the row's titles, nor has a menu for it")
        XCTAssertNil(more.artwork.backdrop, "and no page's top picture takes it for one")
        XCTAssertEqual(sections(of: many).last?.items.last, more, "it is the last card of the row under the large card")

        XCTAssertFalse(featured(films(21)).contains(where: RemediaSeasons.isMore), "the section shows every title: no More card")
        XCTAssertFalse(featured(films(1)).contains(where: RemediaSeasons.isMore))
        XCTAssertFalse(films(3).map(\.item).contains(where: RemediaSeasons.isMore), "a title is no More card")

        let passedOver = featured([title("Klaus", rating: 8.2), title("Elf", rating: 7.1, wide: false)])
        XCTAssertEqual(passedOver.map(\.title).dropLast(), ["Klaus"], "premise: a film with no wide picture has no card")
        XCTAssertTrue(passedOver.last.map(RemediaSeasons.isMore) == true, "but it is on the holiday's page, so the row says there is more")

        let twoOfAShow = featured([title("Klaus", rating: 8.2)], [title("Christmas Party", .episode, rating: 8.6, show: "office"),
                                                                  title("A Benihana Christmas", .episode, rating: 8.9, show: "office")])
        XCTAssertEqual(twoOfAShow.map(\.title).dropLast(), ["Klaus", "A Benihana Christmas"], "premise: one episode a show in the row")
        XCTAssertTrue(twoOfAShow.last.map(RemediaSeasons.isMore) == true, "the show's other episode is on the page")
    }

    /// The More card draws as a card of its own, with its word and no title's picture, among the row's cards.
    func test_theMoreCard_isACardOfItsOwn_withItsWord_besideTheRowsTitles() throws {
        let row = try XCTUnwrap(sections(of: featured(films(30))).last)
        let shelf = try shelf(of: row)
        let last = IndexPath(item: row.items.count - 1, section: 0)
        shelf.list.scrollToItem(at: last, at: .right, animated: false)
        shelf.list.layoutIfNeeded()

        let more = try XCTUnwrap(shelf.list.cellForItem(at: last), "the row's last card is on screen")
        XCTAssertTrue(more is RemediaSeasonMoreCell, "a card of its own: \(type(of: more))")
        XCTAssertEqual(views(UILabel.self, in: more).compactMap(\.text), ["More"])
        XCTAssertEqual(more.accessibilityLabel, "More, Christmas")
        XCTAssertEqual(more.frame.size, RemediaNetworkRow.tile.frame, "the size of the row's cards")
        let before = try XCTUnwrap(shelf.list.cellForItem(at: IndexPath(item: last.item - 1, section: 0)))
        XCTAssertTrue(before is RemediaFeaturedRowCardCell, "the cards before it are titles")
    }

    /// Select on the More card opens the holiday's page over the page the section is on. Any other
    /// card of the section is a title, which the page opens as it opens any row's.
    func test_selectOnTheMoreCard_opensTheHolidaysPage_overThePageItIsOn() async throws {
        server.respond("", body: answer([]))
        let signedIn = jellyfin()
        MediaProviderRegistry.shared.register(signedIn)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: signedIn.id) }
        let row = try XCTUnwrap(sections(of: featured(films(30))).last)
        let under = UIViewController()
        _ = try onScreen(under)

        XCTAssertFalse(RemediaNetworkRow.open(row, 0, from: under), "a title's card is left to the page")
        XCTAssertNil(under.presentedViewController)

        XCTAssertTrue(RemediaNetworkRow.open(row, row.items.count - 1, from: under), "the More card is opened here")
        let page = try XCTUnwrap(under.presentedViewController as? HomeViewController, "the app's library page: \(String(describing: under.presentedViewController))")
        guard case .library(let key, _) = page.mode else { return XCTFail("a library's page: \(page.mode)") }
        XCTAssertEqual(key, "jellyfin:season-test#season/christmas", "over the library that stands for the holiday, on the server signed in")
        XCTAssertTrue(page.isDrillInPage, "opened over the page its card is on, so Back closes it onto that page")
        await eventually { !page.isBeingPresented }
    }

    // MARK: - The holiday's days

    /// A film counts as watched in the holiday's days from the first of them, where the device is.
    func test_aHolidaysDaysBegin_onTheFirstDayItIsNear() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        func began(_ holiday: RemediaHoliday, on day: Date, region: String?) -> [Int]? {
            RemediaSeasons.began(holiday, on: day, region: region).map {
                let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: $0)
                return [parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? -1, parts.minute ?? -1]
            }
        }
        XCTAssertEqual(began(christmas, on: day(2026, 12, 10), region: "US"), [2026, 11, 27, 0, 0], "the day after Thanksgiving Day, at midnight")
        XCTAssertEqual(began(christmas, on: day(2026, 11, 27), region: "US"), [2026, 11, 27, 0, 0], "on its first day")
        XCTAssertEqual(began(christmas, on: day(2026, 12, 25), region: "DE"), [2026, 12, 1, 0, 0], "1 December elsewhere")
        XCTAssertEqual(began(RemediaSeasons.thanksgiving, on: day(2026, 11, 20), region: "US"), [2026, 11, 1, 0, 0])
        XCTAssertEqual(began(RemediaSeasons.halloween, on: day(2026, 10, 31), region: nil), [2026, 10, 1, 0, 0])
        XCTAssertEqual(began(RemediaSeasons.valentinesDay, on: day(2027, 2, 14), region: nil), [2027, 2, 1, 0, 0])
        XCTAssertEqual(began(RemediaSeasons.stPatricksDay, on: day(2027, 3, 1), region: nil), [2027, 3, 1, 0, 0])
        XCTAssertNil(began(christmas, on: day(2026, 7, 4), region: "US"), "not near: no days to count from")
        XCTAssertNil(began(RemediaSeasons.halloween, on: day(2026, 12, 10), region: "US"), "another holiday's days")
    }

    // MARK: - The holiday's page

    /// The page's library stands for the holiday by a key that never changes: a sort chosen on the
    /// page is remembered by it.
    func test_aHolidaysLibrary_standsForIt_onItsServer_andItsPageIsOpenedOverAnother() {
        XCTAssertEqual(RemediaSeasons.all.map(\.key), ["valentines-day", "st-patricks-day", "halloween", "thanksgiving", "christmas"])
        for holiday in RemediaSeasons.all {
            XCTAssertEqual(RemediaSeasons.holiday(key: holiday.key), holiday)
            let library = RemediaSeasonPage.library(for: holiday, onServer: "jellyfin:nas")
            XCTAssertEqual(library.providerID, "jellyfin:nas#season", "its server's id leads, so the library reads as a Jellyfin one")
            XCTAssertEqual(library.id, holiday.key)
            XCTAssertEqual(library.title, holiday.name, "the page's top line says the holiday")
            XCTAssertEqual(RemediaSeasonPage.holiday(of: library), holiday)
            XCTAssertTrue(RemediaRowsPage.isOpenedFromATile(library), "as a mood's page is: over the page its card is on")
        }
        XCTAssertEqual(RemediaSeasonPage.server(ofProvider: "jellyfin:nas#season"), "jellyfin:nas")
        XCTAssertNil(RemediaSeasonPage.server(ofProvider: "jellyfin:nas#moods"))
        XCTAssertNil(RemediaSeasonPage.holiday(of: MediaLibrary(id: "christmas", providerID: "jellyfin:nas", title: "Christmas", kind: .movies)),
                     "a server's own library, whatever its id")
        let mood = RemediaMoodPage.library(for: RemediaMoods.all[0], onServer: "jellyfin:nas")
        XCTAssertNil(RemediaSeasonPage.holiday(of: mood))
    }

    /// The page lists all of the holiday's items: also a film or a series with no wide picture, which
    /// has no card in the section, and every episode of a show, where the section has one.
    func test_aHolidaysPage_holdsEveryFilmSeriesAndEpisode_alsoThoseTheSectionPassesOver() {
        let party = title("Christmas Party", .episode, rating: 8.6, show: "office")
        let tagged = [title("Klaus", rating: 8.2), title("Elf", rating: 7.1, wide: false), title("Rudolph", .show, rating: 7.5, id: "rudolph")]
        let named = [party, party, title("A Benihana Christmas", .episode, rating: 8.9, show: "office"),
                     title("Rudolph's Christmas", .episode, rating: 9.9, show: "rudolph"), title("Santa Fe Trail", rating: 9.0),
                     title("A Christmas Carol", rating: 7.9)]

        let all = RemediaSeasons.everything(tagged: tagged, named: named, of: christmas)

        XCTAssertEqual(all.titles.map(\.item.title), ["Klaus", "A Christmas Carol", "Elf", "Rudolph"],
                       "its films by rating, then its series: by tag or by name, with or without a wide picture, and no film named for another word")
        XCTAssertEqual(all.episodes.map(\.item.title), ["A Benihana Christmas", "Christmas Party"],
                       "every episode by rating, each once, and none of a series that is itself the holiday's")
    }

    /// The section needs every title of the holiday to know whether there are more than it shows, and
    /// the page lists them: a request by tag asks for as many as a search by name does.
    func test_theSeason_asksForEveryTaggedTitle_andForTheDayEachWasAdded() async throws {
        server.respond("/Items", body: answer([]))
        let jellyfin = jellyfin()

        _ = try await RemediaSeasonCatalog.titles(of: christmas, in: libraries(on: jellyfin), of: jellyfin)

        let sent = askedForTheSeason()
        XCTAssertEqual(sent.filter { $0["tags"] != nil }.map { $0["limit"] }, ["300", "300"], "of the film library and of the TV library")
        XCTAssertEqual(sent.filter { $0["searchTerm"] != nil }.compactMap { $0["limit"] }.count, 7, "premise: a search still names its limit")
        for request in sent {
            XCTAssertEqual(request["fields"]?.contains("DateCreated"), true, "the page's list can be sorted by the day a title was added")
        }
    }

    /// The page: the holiday's episodes in a row, every film and series in its list, and its best
    /// rated films on top. One reading of the server answers all of it, and Seerr is asked nothing.
    func test_theHolidaysPage_hasItsEpisodesInARow_everyFilmAndSeriesInItsList_andItsBestFilmsOnTop() async throws {
        serverLists(tagged: ["films": [listed("Movie", "Klaus", rating: 8.2), listed("Movie", "Elf", rating: 7.1, wide: false),
                                       listed("Movie", "Scrooged", rating: 6.9)],
                             "shows": [listed("Series", "Rudolph", rating: 9.5)]],
                    named: ["shows christmas": [episode("Christmas Party", of: "The Office", 2, 10, rating: 8.6),
                                                episode("A Benihana Christmas", of: "The Office", 3, 10, rating: 8.9)]])
        let jellyfin = jellyfin(), said = Recorded()
        let provider = pagesProvider(over: jellyfin, said: said)
        let library = RemediaSeasonPage.library(for: christmas, onServer: jellyfin.id)

        let rows = try await provider.hubs(in: library)
        let list = try await provider.items(in: library, sort: .titleAsc, page: Page(offset: 0, limit: 50))
        let own = try await provider.own(in: library)

        XCTAssertEqual(rows.map(\.id), ["season.episodes"])
        XCTAssertEqual(rows.map(\.title), ["Episodes"])
        XCTAssertEqual(rows.first?.items.map(\.title), ["A Benihana Christmas", "Christmas Party"], "every episode, the best rated first")
        XCTAssertEqual(list.items.map(\.title), ["Elf", "Klaus", "Rudolph", "Scrooged"], "every film and series, in the order asked for")
        XCTAssertEqual(list.total, 4)
        XCTAssertEqual(list.items.map(\.ref.providerID), Array(repeating: jellyfin.id, count: 4), "the server's own items: they open and play as anywhere")
        XCTAssertEqual(own, 6, "the page's top line counts all of them")
        XCTAssertEqual(provider.kept.topPicture(of: library)?.map(\.title), ["Klaus", "Scrooged"],
                       "its best rated films with a wide picture, and no series while it has a film")
        XCTAssertEqual(askedForTheSeason().count, 9, "asked once: two libraries by tag, and by name for each word")
        XCTAssertEqual(server.requests.count, 9, "and nothing else is asked of the server")
        let lines = said.all.filter { $0.hasPrefix("Season page") }
        XCTAssertEqual(lines.count, 1, "\(said.all)")
        XCTAssertNotNil(lines.first?.range(of: #"^Season page: 4 films and series and 2 episodes of 6 found in \d+\.\d s$"#, options: .regularExpression),
                        "counts and a time: \(lines)")
        XCTAssertFalse(said.all.contains { $0.contains("Klaus") || $0.contains("Office") || $0.contains("Christmas") }, "no title: \(said.all)")
    }

    /// The page's row of episodes is drawn as the section's small cards are, each with its show over
    /// its number and name. Its cards are titles, which the page opens itself.
    func test_thePagesRowOfEpisodes_isDrawnAsTheSectionsSmallCards_andItsCardsAreTitles() throws {
        let library = RemediaSeasonPage.library(for: christmas, onServer: "jellyfin:nas")
        let items = [title("Christmas Party", .episode, rating: 8.6, show: "office")].map(\.item)
        let row = HomeSectionData.hub(id: HomeSectionID(raw: ServerDataStore.rowID(library.providerID, RemediaSeasonPage.episodesRowID)),
                                      title: "Episodes", items: items, isContinueWatching: false, hubKey: nil, hubIdentifier: nil)

        XCTAssertTrue(RemediaSeasonRow.isEpisodes(row))
        XCTAssertTrue(RemediaNetworkRow.isRow(row), "the page hands its cards and their size to the holiday's own lines")
        XCTAssertEqual(RemediaNetworkRow.kind(of: row), .network, "small cards, four across")
        XCTAssertFalse(RemediaSeasonRow.isRow(row), "not one of the section's two rows: it rests where the page rests any row")
        let shelf = try shelf(of: row)
        XCTAssertTrue(shelf.list.cellForItem(at: IndexPath(item: 0, section: 0)) is RemediaFeaturedRowCardCell)
        XCTAssertFalse(RemediaNetworkRow.open(row, 0, from: UIViewController()), "Select on a card is the page's own, as for any row of titles")
        let another = HomeSectionData.hub(id: HomeSectionID(raw: ServerDataStore.rowID("jellyfin:nas#moods", "feel-good.unwatchedMovies")),
                                          title: "Top Unwatched Movies", items: items, isContinueWatching: false, hubKey: nil, hubIdentifier: nil)
        XCTAssertFalse(RemediaSeasonRow.isEpisodes(another), "another page's row")
    }

    /// The page is each user's own. An answer that lands after a switch of profile was asked as the
    /// user before: it is not handed on, and its top picture is not left for the next user's page.
    func test_aHolidaysPage_askedAsAUserWhoHasLeft_isNotTheNextUsers() async throws {
        serverLists(tagged: ["films": [listed("Movie", "Klaus", rating: 8.2)]])
        let gate = Gate(), out = Recorded()
        // Held on its way to the server, which hears of a request only once the gate is open.
        let jellyfin = jellyfin(hold: { _ in
            out.add("asked")
            await gate.passed()
        })
        let provider = pagesProvider(over: jellyfin)
        let library = RemediaSeasonPage.library(for: christmas, onServer: jellyfin.id)

        let asking = Task { try await provider.hubs(in: library) }
        await eventually { !out.all.isEmpty }
        XCTAssertFalse(out.all.isEmpty, "premise: the page's question is out")
        provider.kept.forgetAll()   // what a switch of profile does
        await gate.open()

        do {
            _ = try await asking.value
            XCTFail("an answer for the user before is not handed to the page")
        } catch {}
        XCTAssertNil(provider.kept.topPicture(of: library), "and nothing of it is left where the next user's page would read it")
    }

    // MARK: - Home's holiday

    /// Home's titles are kept for a visit and on disk. A film watched while the app is open moves the
    /// large card on at the next watch mark, and the kept record holds the new card, so the next
    /// start does not bring the watched film back.
    func test_homesHoliday_givesTheLargeCardToTheNextFilm_onceItsFilmIsWatched_andKeepsThatForTheNextStart() async throws {
        inSeason(since: day(2026, 11, 27))
        serverLists(tagged: ["films": [listed("Movie", "Klaus", rating: 8.2), listed("Movie", "Elf", rating: 7.1)]])
        let jellyfin = jellyfin(), kept = scratchDefaults(), told = Recorded()
        func store() -> RemediaSeasonStore {
            let store = RemediaSeasonStore(defaults: kept, signedIn: { jellyfin.id }, changed: { told.add("told") })
            store.watching = { jellyfin }
            store.note = { _ in }
            return store
        }
        let home = store()
        await home.bringUpToDate(of: jellyfin, in: libraries(on: jellyfin))
        XCTAssertEqual(home.titles.map(\.title), ["Klaus", "Elf"], "premise: the best rated film has the card")

        server.reset()
        serverLists(tagged: ["films": [listed("Movie", "Klaus", rating: 8.2, lastPlayed: "2026-12-02T20:00:00.0000000Z"),
                                       listed("Movie", "Elf", rating: 7.1)]])
        await home.again()   // what a watch mark asks

        XCTAssertEqual(home.titles.map(\.title), ["Elf", "Klaus"], "the next film has the card, with no new start of the app")
        XCTAssertEqual(told.all.count, 2, "and Home is told its rows changed")
        XCTAssertEqual(store().titles.map(\.title), ["Elf", "Klaus"], "the next start draws the new card from what was kept")
    }

    /// The log's line counts the titles featured, and not the More card.
    func test_homesHoliday_holdsTheMoreCard_andItsLogCountsTitlesOnly() async throws {
        inSeason()
        serverLists(tagged: ["films": (0..<30).map { listed("Movie", "Film \($0)", rating: 9.0 - Double($0) / 20) }])
        let jellyfin = jellyfin(), said = Recorded()
        let store = RemediaSeasonStore(defaults: scratchDefaults(), signedIn: { jellyfin.id }, changed: {})
        store.watching = { jellyfin }
        store.note = { said.add($0) }

        await store.bringUpToDate(of: jellyfin, in: libraries(on: jellyfin))

        XCTAssertEqual(store.titles.count, 22, "the large card, twenty in the row, and the More card")
        XCTAssertTrue(store.titles.last.map(RemediaSeasons.isMore) == true)
        XCTAssertEqual(RemediaSeasonRow.besideHomesSection(store.titles).count, 22, "premise: titles handed over as they came, with no section on Home")
        XCTAssertNotNil(said.all.first?.range(of: #"^Season on Home: 21 films and series and 0 episodes featured, of 30 found in \d+\.\d s$"#,
                                              options: .regularExpression), "\(said.all)")
    }
}

/// Hands a row's cards out by the holiday's own hook, as a shelf does through the page.
@MainActor
private final class Shelf: NSObject, UICollectionViewDataSource {
    let section: HomeSectionData
    init(_ section: HomeSectionData) { self.section = section }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { self.section.items.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        if let cell = RemediaNetworkRow.cell(in: collectionView, at: indexPath, section: section) { return cell }
        collectionView.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "none")
        return collectionView.dequeueReusableCell(withReuseIdentifier: "none", for: indexPath)
    }
}

/// What a closure that runs off the main actor was handed, in order.
private final class Recorded: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []
    func add(_ value: String) { lock.withLock { values.append(value) } }
    var all: [String] { lock.withLock { values } }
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
