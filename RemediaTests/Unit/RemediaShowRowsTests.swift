// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaShowRowsTests.swift
//  RemediaTests
//
//  A row of a page whose titles are all shows is drawn as the show library's wide cards, four
//  across, where it was posters: Home's Recently Added row of a TV library, and every other row of
//  titles that holds only shows, each show once. A row with any other title in it stays posters, and so
//  does a row of one show's episodes.
//

import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaShowRowsTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private static let server = "jellyfin:scope-test"   // the server the stored sign-in below names

    // MARK: - Titles

    private func ref(_ id: String, on server: String = RemediaShowRowsTests.server) -> MediaItemRef {
        MediaItemRef(providerID: server, itemID: id)
    }

    private func title(_ name: String, _ kind: MediaKind, on server: String = RemediaShowRowsTests.server,
                       of show: String? = nil, artwork: MediaArtwork? = nil, showArtwork: MediaArtwork? = nil,
                       played: Bool = false) -> MediaItem {
        MediaItem(ref: ref(name, on: server), kind: kind, title: name, sortTitle: nil, overview: nil, year: 2024, runtime: 2400,
                  parentRef: show.map { ref("season of " + $0, on: server) }, grandparentRef: show.map { ref($0, on: server) },
                  seriesTitle: show, episodeNumber: show.map { _ in 3 }, seasonNumber: show.map { _ in 2 }, childProgress: nil,
                  userState: MediaUserState(isPlayed: played, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: artwork ?? MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: showArtwork)
    }

    /// A season as a server lists it: its parent is its show, whose name and artwork it carries.
    private func season(_ name: String, of show: String, artwork: MediaArtwork? = nil, showArtwork: MediaArtwork? = nil) -> MediaItem {
        MediaItem(ref: ref(show + " " + name), kind: .season, title: name, sortTitle: nil, overview: nil, year: 2024, runtime: nil,
                  parentRef: ref(show), grandparentRef: nil, seriesTitle: show, episodeNumber: nil, seasonNumber: 2, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: artwork ?? MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: showArtwork, grandparentArtwork: nil)
    }

    private func row(_ id: String, _ titles: [MediaItem], continueWatching: Bool = false) -> HomeSectionData {
        .hub(id: HomeSectionID(raw: id), title: "A Row", items: titles, isContinueWatching: continueWatching,
             hubKey: nil, hubIdentifier: nil)
    }

    // MARK: - Which rows

    /// A row of shows holds nothing but shows. An episode or a season of a show counts as its show: a server lists
    /// a show's one new episode, or its new season, in a TV library's Recently Added row.
    func test_aRowOfShows_holdsShowsAlone_andAnEpisodeOrASeasonCountsAsItsShow() {
        let show = title("Night Ferry", .show), other = title("Low Tide", .show)
        let episode = title("The Crossing", .episode, of: "Harbour Lights")

        XCTAssertTrue(RemediaLibraryList.isRowOfShows([show, other]))
        XCTAssertTrue(RemediaLibraryList.isRowOfShows([show, episode]), "a show's new episode stands for its show")
        XCTAssertTrue(RemediaLibraryList.isRowOfShows([episode]), "a TV library's newest can all be single episodes")
        XCTAssertTrue(RemediaLibraryList.isRowOfShows([show, season("Season 2", of: "Outpost Nine")]), "a show's new season stands for its show")
        XCTAssertTrue(RemediaLibraryList.isRowOfShows([title("To Request", .show, on: TMDBMediaMapper.providerID)]),
                      "a series the library lacks is a show too")

        XCTAssertFalse(RemediaLibraryList.isRowOfShows([show, title("A Film", .movie)]), "a row that mixes films and shows stays posters")
        XCTAssertFalse(RemediaLibraryList.isRowOfShows([show, title("Season 2", .season)]), "a season that names no show stands for none")
        XCTAssertFalse(RemediaLibraryList.isRowOfShows([show, title("A Set", .collection)]))
        XCTAssertFalse(RemediaLibraryList.isRowOfShows([title("Adrift", .episode)]), "an episode that names no show stands for none")
        XCTAssertFalse(RemediaLibraryList.isRowOfShows([]), "an empty row is no row of shows")
    }

    /// A row of shows holds each show once. A card is its show's, so two episodes of one show would be the same
    /// card twice: a row of one show's episodes (a playlist of them, favourite episodes) stays posters, each its own.
    func test_aRowOfShows_holdsEachShowOnce() {
        let crossing = title("The Crossing", .episode, of: "Harbour Lights"), tide = title("Low Water", .episode, of: "Harbour Lights")

        XCTAssertEqual(RemediaLibraryList.show(of: crossing), ref("Harbour Lights"))
        XCTAssertEqual(RemediaLibraryList.show(of: title("Harbour Lights", .show)), ref("Harbour Lights"))
        XCTAssertEqual(RemediaLibraryList.show(of: season("Season 2", of: "Harbour Lights")), ref("Harbour Lights"))
        XCTAssertNil(RemediaLibraryList.show(of: title("A Film", .movie)))

        XCTAssertFalse(RemediaLibraryList.isRowOfShows([crossing, tide]), "two episodes of one show would be one card twice")
        XCTAssertFalse(RemediaLibraryList.isRowOfShows([title("Harbour Lights", .show), crossing]), "a show and an episode of it")
        XCTAssertFalse(RemediaLibraryList.isRowOfShows([season("Season 2", of: "Harbour Lights"), tide]), "a season and an episode of one show")
        XCTAssertFalse(RemediaLibraryList.isRowOfShows([title("Night Ferry", .show), crossing, tide]), "one show twice among others")
        XCTAssertTrue(RemediaLibraryList.isRowOfShows([crossing, title("Adrift", .episode, of: "Outpost Nine")]),
                      "one new episode each of two shows is still a row of shows")
    }

    /// Which rows of a page are cards: a row of titles that holds only shows. Not Continue Watching, whose cards are
    /// its own; not a search's results, nor a collection's page, nor the holiday's row, which keep their tiles.
    func test_aPagesRowOfShows_isCards_andEveryOtherRowKeepsItsTile() {
        let shows = [title("Night Ferry", .show), title("The Crossing", .episode, of: "Harbour Lights")]

        let newest = row("jellyfin:scope-test|shows.recentlyAdded", shows)
        XCTAssertTrue(RemediaShowCard.isRow(newest))
        XCTAssertEqual(RemediaNetworkRow.shelf(of: newest), .network, "the shelf's tile of four across")
        XCTAssertEqual(RemediaNetworkRow.tile(for: newest)?.art, RemediaShowCard.tile.art, "laid out at the card's height")
        XCTAssertEqual(RemediaNetworkRow.tile.art, RemediaShowCard.tile.art, "premise: the shelf's tile is as large as the show library's card")
        XCTAssertEqual(ShelfRowCell.TileKind.network.fullCount, RemediaLibraryList.cardsAcross)

        let films = row("jellyfin:scope-test|films.recentlyAdded", [title("A Film", .movie)])
        XCTAssertFalse(RemediaShowCard.isRow(films))
        XCTAssertNil(RemediaNetworkRow.shelf(of: films), "a row of films is the page's own, of posters")
        XCTAssertNil(RemediaNetworkRow.tile(for: films))

        XCTAssertFalse(RemediaShowCard.isRow(row("watching", shows, continueWatching: true)), "Continue Watching keeps its own cards")
        XCTAssertFalse(RemediaShowCard.isRow(.searchGrid(id: .searchGroup("titles"), title: "Movies & TV", items: shows)),
                       "a search's results stay posters")
        XCTAssertFalse(RemediaShowCard.isRow(row("remedia.collection.all", shows)), "a collection's page keeps its posters and their captions")
        let holiday = row(RemediaSeasonRow.moreID.raw, shows)
        XCTAssertFalse(RemediaShowCard.isRow(holiday), "the holiday's row has cards of its own")
        XCTAssertEqual(RemediaNetworkRow.shelf(of: holiday), .network, "and is still one of the rows of tiles")
        XCTAssertEqual(RemediaNetworkRow.shelf(of: row(RemediaSeasonRow.sectionID.raw, shows)), .featured)
    }

    // MARK: - The card

    private func views<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        ((root as? T).map { [$0] } ?? []) + root.subviews.filter { !$0.isHidden }.flatMap { views(type, in: $0) }
    }

    private func letters(on card: UIView) -> [String] { views(UILabel.self, in: card).compactMap(\.text).filter { !$0.isEmpty } }
    private func pictures(on card: UIView) -> [UIImage] {
        views(UIImageView.self, in: card).compactMap(\.image).filter { !$0.isSymbolImage }
    }
    private func plusMarks(on view: UIView) -> [UIView] {
        (view.accessibilityIdentifier == RemediaPlusMark.id ? [view] : []) + view.subviews.flatMap(plusMarks)
    }

    /// A picture in one colour, stored where the image cache looks, under an address of this test's own.
    private func picture(_ name: String, _ colour: UIColor, _ size: CGSize) async throws -> URL {
        let url = try XCTUnwrap(URL(string: "https://remedia-test.invalid/show-rows-\(name).png"))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            colour.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let directory = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent(ImageCacheManager.directoryName)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(url.absoluteString.sha256Hash())
        try XCTUnwrap(image.pngData()).write(to: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        _ = await ImageCacheManager.shared.image(for: url)
        return url
    }

    private func card(showing item: MediaItem) -> RemediaShowCardCell {
        let cell = RemediaShowCardCell(frame: CGRect(origin: .zero, size: RemediaShowCard.tile.frame))
        cell.configure(item: item)
        cell.layoutIfNeeded()
        return cell
    }

    /// An episode's card is its show's: the show's wide picture and the show's name, as its poster in the row was the
    /// show's. Never the episode's own still, and never the episode's name.
    func test_anEpisodesCard_isItsShows_itsWidePicture_andItsName() async throws {
        let wide = try await picture("show-wide", .systemBlue, CGSize(width: 640, height: 360))
        let still = try await picture("episode-still", .systemRed, CGSize(width: 640, height: 360))
        let cache = ImageCacheManager.shared
        let episode = title("The Crossing", .episode, of: "Harbour Lights",
                            artwork: MediaArtwork(poster: still, backdrop: nil, thumbnail: still, logo: nil),
                            showArtwork: MediaArtwork(poster: nil, backdrop: wide, thumbnail: nil, logo: nil))

        let drawn = card(showing: episode)

        XCTAssertEqual(letters(on: drawn), ["Harbour Lights"], "the show's name")
        XCTAssertEqual(drawn.accessibilityLabel, "Harbour Lights")
        XCTAssertTrue(pictures(on: drawn).contains { $0 === cache.cachedImage(for: wide) }, "the show's wide picture")
        XCTAssertFalse(pictures(on: drawn).contains { $0 === cache.cachedImage(for: still) }, "not the episode's own still")

        let watched = card(showing: title("Seen", .episode, of: "Harbour Lights", played: true))
        XCTAssertEqual(views(UIImageView.self, in: watched).filter { $0.image?.isSymbolImage == true }.count, 1,
                       "a watched episode's card is ticked, as its poster was marked")
    }

    /// A season's card is its show's too: the show's name on the wide picture the season carries of it, or the
    /// show's poster when there is none.
    func test_aSeasonsCard_isItsShows() async throws {
        let wide = try await picture("season-show-wide", .systemGreen, CGSize(width: 640, height: 360))
        let poster = try await picture("season-show-poster", .systemOrange, CGSize(width: 400, height: 600))
        let own = try await picture("season-own-poster", .systemPink, CGSize(width: 400, height: 600))
        let cache = ImageCacheManager.shared
        let ofShow = MediaArtwork(poster: poster, backdrop: nil, thumbnail: poster, logo: nil)

        let drawn = card(showing: season("Season 2", of: "Outpost Nine",
                                         artwork: MediaArtwork(poster: own, backdrop: wide, thumbnail: own, logo: nil), showArtwork: ofShow))
        XCTAssertEqual(letters(on: drawn), ["Outpost Nine"], "the show's name, not the season's")
        XCTAssertEqual(drawn.accessibilityLabel, "Outpost Nine")
        XCTAssertTrue(pictures(on: drawn).contains { $0 === cache.cachedImage(for: wide) }, "the show's wide picture")

        let plain = card(showing: season("Season 2", of: "Outpost Nine",
                                         artwork: MediaArtwork(poster: own, backdrop: nil, thumbnail: own, logo: nil), showArtwork: ofShow))
        XCTAssertTrue(pictures(on: plain).contains { $0 === cache.cachedImage(for: poster) }, "with no wide picture, the show's poster")
        XCTAssertFalse(pictures(on: plain).contains { $0 === cache.cachedImage(for: own) }, "not the season's own")
    }

    /// A series the library lacks carries the plus on its card that it carries on its poster, and no other card does.
    func test_aCardOfATitleToRequest_carriesThePlus_andNoOtherCardDoes() throws {
        let his = title("Night Ferry", .show), missing = title("To Request", .show, on: TMDBMediaMapper.providerID)
        let cell = RemediaShowCardCell(frame: CGRect(origin: .zero, size: RemediaShowCard.tile.frame))

        cell.configure(item: his)
        XCTAssertTrue(plusMarks(on: cell).allSatisfy(\.isHidden), "a show of the library has no plus")

        cell.configure(item: missing)
        cell.layoutIfNeeded()
        let plus = try XCTUnwrap(plusMarks(on: cell).first, "a series the library lacks carries a plus")
        XCTAssertFalse(plus.isHidden)
        XCTAssertEqual(plus.accessibilityLabel, "Not in your library")
        XCTAssertEqual(letters(on: cell), ["To Request"], "and with no picture it still says which series it is")

        var asked = missing
        asked.isRequested = true
        cell.configure(item: asked)
        XCTAssertEqual(plusMarks(on: cell).first?.accessibilityLabel, "Requested", "the clock once it is asked for")

        cell.prepareForReuse()
        XCTAssertTrue(plusMarks(on: cell).allSatisfy(\.isHidden), "a card handed on starts with no plus")
        cell.configure(item: his)
        XCTAssertTrue(plusMarks(on: cell).allSatisfy(\.isHidden), "the same card, drawn for a show of the library")
    }

    // MARK: - Home on screen

    private func eventually(within seconds: TimeInterval = 4, _ arrived: () -> Bool) async {
        for _ in 0..<Int(seconds * 50) where !arrived() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func onScreen(_ view: UIView) -> CGRect { view.convert(view.bounds, to: nil) }

    private struct OpenedHome {
        let window: UIWindow, page: HomeViewController, list: UICollectionView, server: StubMediaProvider
    }

    private func films() -> [MediaItem] { (1...8).map { title("Film \($0)", .movie) } }
    private func shows() -> [MediaItem] {
        ["Night Ferry", "The Long Orbit", "Salt and Iron", "Paper Moons", "Northbound", "Glasshouse"].map { title($0, .show) }
            + [title("The Crossing", .episode, of: "Harbour Lights"), season("Season 2", of: "Outpost Nine")]
    }

    private func newest(_ library: String, _ titles: [MediaItem]) -> [MediaHub] {
        [MediaHub(id: "\(library).recentlyAdded", providerID: Self.server, title: "Recently Added in \(library)", style: .shelf, items: titles)]
    }

    /// Home on the simulator's screen, on a Jellyfin server with a film library and a TV library: the newest films
    /// in one row, and under it the TV library's newest: six shows, a seventh show's new episode and an eighth's new season.
    private func openedHome(tv: [MediaItem]? = nil) async throws -> OpenedHome {
        let tv = tv ?? shows()
        let server = StubMediaProvider(id: Self.server, kind: .jellyfin)
        server.libraryList = [MediaLibrary(id: "Films", providerID: server.id, title: "Films", kind: .movies),
                              MediaLibrary(id: "TV", providerID: server.id, title: "TV", kind: .shows)]
        server.hubsByLibrary = ["Films": newest("Films", films()), "TV": newest("TV", tv)]
        MediaProviderRegistry.shared.register(server)
        let account = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "scope-test",
                                              serverName: "Den", userID: "u1", userName: "viewer")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        let links = DeepLinkHandler.shared, wasReady = links.isShellReady   // reading the servers tells the link handler
        let store = ServerDataStore.shared   // the one Home reads
        addTeardownBlock { @MainActor in
            MediaProviderRegistry.shared.unregister(providerID: server.id)
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
            store.reload()
            links.isShellReady = wasReady
        }
        store.reload()
        await eventually { store.homeRows.count == 2 }
        XCTAssertEqual(store.homeRows.map(\.items.count), [8, tv.count], "premise: the film library's newest, then the TV library's")

        let page = HomeViewController(mode: .home)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = screen
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            page.dismiss(animated: false)
            window.isHidden = true
        }
        let list = try XCTUnwrap(page.view.subviews.compactMap { $0 as? UICollectionView }.first)
        let opened = OpenedHome(window: window, page: page, list: list, server: server)
        await eventually { self.rows(of: opened).count == 2 && self.rows(of: opened).allSatisfy { !self.tiles(in: $0).isEmpty } }
        XCTAssertEqual(rows(of: opened).count, 2, "premise: Home shows both rows")
        return opened
    }

    /// Home's rows of titles from the top of the page down, and a row's tiles from its left.
    private func rows(of home: OpenedHome) -> [ShelfRowCell] {
        home.list.layoutIfNeeded()
        return views(ShelfRowCell.self, in: home.list).filter { !views(UICollectionViewCell.self, in: $0.rowCollectionView).isEmpty }
            .sorted { onScreen($0).minY < onScreen($1).minY }
    }
    private func tiles(in row: ShelfRowCell) -> [UICollectionViewCell] {
        row.rowCollectionView.layoutIfNeeded()
        return row.rowCollectionView.visibleCells.sorted { onScreen($0).minX < onScreen($1).minX }
    }
    private func areCards(_ row: ShelfRowCell) -> Bool { !tiles(in: row).isEmpty && tiles(in: row).allSatisfy { $0 is RemediaShowCardCell } }
    private func arePosters(_ row: ShelfRowCell) -> Bool { !tiles(in: row).isEmpty && tiles(in: row).allSatisfy { $0 is PosterCell } }

    /// Home's Recently Added row of a TV library is wide cards, four whole between the margins and the edge of the
    /// fifth, in a row as tall as its cards. The row of films over it stays posters. Pins the line marked "Remedia:"
    /// in `configureShelfRow`, and what `RemediaNetworkRow.tile(for:)` and `cell(in:at:section:)` answer for the row.
    func test_home_drawsItsRowOfShowsAsCards_fourAcross_andItsRowOfFilmsAsPosters() async throws {
        let home = try await openedHome()
        let rows = rows(of: home)

        XCTAssertTrue(arePosters(rows[0]), "the films' row is posters: \(tiles(in: rows[0]).map { type(of: $0) })")
        XCTAssertTrue(areCards(rows[1]), "the shows' row is cards: \(tiles(in: rows[1]).map { type(of: $0) })")

        let card = RemediaShowCard.tile
        let artwork = tiles(in: rows[1]).map { onScreen($0).insetBy(dx: (card.frame.width - card.art.width) / 2, dy: 0) }
        XCTAssertEqual(artwork.prefix(5).map(\.minX), [80, 530, 980, 1430, 1880], "from the margin, 40 apart")
        XCTAssertEqual(artwork.filter { $0.maxX <= screen.maxX }.count, 4, "whole cards")
        XCTAssertEqual(tiles(in: rows[1]).first?.bounds.size, card.frame, "the show library's card")
        XCTAssertEqual(rows[1].bounds.height, card.frame.height + MediaRowMetrics.focusGrowthPadding, accuracy: 0.5,
                       "the row is as tall as its cards, not as a row of posters")
        XCTAssertEqual(rows[0].bounds.height, MediaRowMetrics.poster.frame.height + MediaRowMetrics.focusGrowthPadding, accuracy: 0.5)

        XCTAssertEqual(tiles(in: rows[1]).prefix(4).map(\.accessibilityLabel), ["Night Ferry", "The Long Orbit", "Salt and Iron", "Paper Moons"])
        rows[1].prepareFocusRestoreLayout(on: 7)
        XCTAssertEqual(tiles(in: rows[1]).suffix(2).map(\.accessibilityLabel), ["Harbour Lights", "Outpost Nine"],
                       "the new episode's card is its show's, and so is the new season's")
    }

    /// A row of one show's episodes is posters on the page, as it was: each episode's own tile, under its own name.
    func test_home_drawsARowOfOneShowsEpisodes_asPosters() async throws {
        let episodes = (1...5).map { title("Chapter \($0)", .episode, of: "Harbour Lights") }
        let home = try await openedHome(tv: episodes)
        let row = rows(of: home)[1]

        XCTAssertTrue(arePosters(row), "one show's episodes are posters: \(tiles(in: row).map { type(of: $0) })")
        XCTAssertEqual(row.bounds.height, MediaRowMetrics.poster.frame.height + MediaRowMetrics.focusGrowthPadding, accuracy: 0.5,
                       "in a row as tall as posters")
        XCTAssertEqual(tiles(in: row).count, 5, "each episode its own tile")
    }

    /// A card is a title, as its poster was: Select opens it, and a held Select its menu.
    func test_selectOnACardOfARow_opensItsTitle_andAHeldSelectItsMenu() async throws {
        let home = try await openedHome()
        let row = rows(of: home)[1]
        XCTAssertTrue(areCards(row), "premise: the shows' row is cards")

        row.onLongPressItem?(0)
        await eventually { home.page.presentedViewController is TileMenuPopupViewController }
        XCTAssertTrue(home.page.presentedViewController is TileMenuPopupViewController, "a show's card has a show's menu")
        home.page.dismiss(animated: false)
        await eventually { home.page.presentedViewController == nil }

        row.collectionView(row.rowCollectionView, didSelectItemAt: IndexPath(item: 0, section: 0))
        await eventually { home.page.presentedViewController is PreviewCarouselViewController }
        XCTAssertTrue(home.page.presentedViewController is PreviewCarouselViewController,
                      "Select on a card opens the show as its poster did: \(String(describing: home.page.presentedViewController))")
    }

    /// A row that gains a film is posters again, in a row as tall as posters, and cards again once it holds only
    /// shows. The page has no line for it: drawing its rows again lays each out again. Were that to stop, a row
    /// of posters that was cards would keep the cards' height and run into the row under it.
    func test_aRowThatGainsAFilm_isPostersAgain_asTallAsPosters_andCardsAgainWithoutIt() async throws {
        let home = try await openedHome()
        let store = ServerDataStore.shared
        let cards = RemediaShowCard.tile.frame.height + MediaRowMetrics.focusGrowthPadding
        let posters = MediaRowMetrics.poster.frame.height + MediaRowMetrics.focusGrowthPadding
        func tvRow() -> ShelfRowCell? { rows(of: home)[safe: 1] }
        XCTAssertEqual(try XCTUnwrap(tvRow()).bounds.height, cards, accuracy: 0.5, "premise: a row of cards")

        home.server.hubsByLibrary["TV"] = newest("TV", shows() + [title("A Film", .movie)])
        store.reload()
        await eventually { tvRow().map { self.arePosters($0) && abs($0.bounds.height - posters) < 0.5 } ?? false }
        let mixed = try XCTUnwrap(tvRow())
        XCTAssertTrue(arePosters(mixed), "a row that mixes films and shows is posters: \(tiles(in: mixed).map { type(of: $0) })")
        XCTAssertEqual(mixed.bounds.height, posters, accuracy: 0.5, "and as tall as a row of posters")

        home.server.hubsByLibrary["TV"] = newest("TV", shows())
        store.reload()
        await eventually { tvRow().map { self.areCards($0) && abs($0.bounds.height - cards) < 0.5 } ?? false }
        let again = try XCTUnwrap(tvRow())
        XCTAssertTrue(areCards(again), "shows alone again: \(tiles(in: again).map { type(of: $0) })")
        XCTAssertEqual(again.bounds.height, cards, accuracy: 0.5)
    }

    /// Poster View, switched while Home is on screen, makes a row of shows posters, as tall as posters, and
    /// switched off again cards. Home hears the switch itself: nothing reads the servers again.
    func test_posterView_makesHomesRowOfShowsPosters_whileItIsOnScreen_andCardsAgainWhenOff() async throws {
        addTeardownBlock { @MainActor in UserDefaults.standard.removeObject(forKey: RemediaLibrarySwitch.showsPosters.key) }
        let home = try await openedHome()
        let cards = RemediaShowCard.tile.frame.height + MediaRowMetrics.focusGrowthPadding
        let posters = MediaRowMetrics.poster.frame.height + MediaRowMetrics.focusGrowthPadding
        func tvRow() -> ShelfRowCell? { rows(of: home)[safe: 1] }
        XCTAssertTrue(try areCards(XCTUnwrap(tvRow())), "premise: a row of cards")

        RemediaLibrarySwitch.showsPosters.set(true)
        await eventually { tvRow().map { self.arePosters($0) && abs($0.bounds.height - posters) < 0.5 } ?? false }
        let switched = try XCTUnwrap(tvRow())
        XCTAssertTrue(arePosters(switched), "Poster View on: posters: \(tiles(in: switched).map { type(of: $0) })")
        XCTAssertEqual(switched.bounds.height, posters, accuracy: 0.5, "and as tall as a row of posters")

        RemediaLibrarySwitch.showsPosters.set(false)
        await eventually { tvRow().map { self.areCards($0) && abs($0.bounds.height - cards) < 0.5 } ?? false }
        let back = try XCTUnwrap(tvRow())
        XCTAssertTrue(areCards(back), "Poster View off: cards again: \(tiles(in: back).map { type(of: $0) }), \(back.bounds.height)")
    }
}
