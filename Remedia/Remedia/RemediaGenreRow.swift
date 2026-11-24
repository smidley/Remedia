// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGenreRow.swift
//  Remedia
//
//  The Moods row and the Genres row of the Search page at rest: ways of finding something to
//  watch other than a search, by mood and by genre. A tile for each
//  mood and for each genre family the library has eight titles of: the wide picture of one of his
//  titles under the mood's name or the family's, and another of its titles each day.
//  Select opens its page: the app's library page over a library that stands for it, as a
//  network's page is, answered by the extension at the end of this file.
//
//  Both rows ride the Networks row's lines in HomeViewController and ShelfRowCell
//  (`RemediaNetworkRow` hands them its own questions), so they add none. Their tile is the card a
//  show library lists its shows as (`RemediaShowCardCell`): a wide picture, a fade, and a name
//  at the lower left where a show's logo would be.
//

import UIKit

@MainActor
enum RemediaGenreRow {
    /// The Genres row.
    static let sectionID = HomeSectionID(raw: "remedia.genres")
    static let moodsID = HomeSectionID(raw: "remedia.moods")
    /// The Journeys row, which stands on the page while the journeys are not in the sidebar
    /// (`RemediaJourneyPlace`). Its card opens a journey's own page, not a library page.
    static let journeysID = HomeSectionID(raw: "remedia.journeys")
    /// The row their places are counted from: Top Unwatched Movies (`RemediaDiscoverPage.rows`),
    /// under the id the page gives a row of its provider's.
    private static let above = HomeSectionID(raw: ServerDataStore.rowID(RemediaDiscoverPage.providerID, "discover.unwatchedMovies"))

    // The day is read when a page works its sections out. The page at rest works them out again when
    // tvOS says the day has changed (`RemediaDiscover.cardsChanged`), so its cards follow the day while
    // it is on screen.
    // ponytail: its top picture keeps the titles of the day its rows were last asked on. If that
    // shows, the page can ask its rows again on the same notice.

    /// The day whose pictures the cards show: a card shows the next of its pictures each day. The
    /// app's own unless a test sets another.
    static var day: () -> Int? = todays

    /// Today's, as the page's top picture counts its days. None in a test run, unless the start
    /// names a day (`RemediaSeasons.today`): each card then shows its first picture.
    static let todays: () -> Int? = {
        RemediaGenres.day(now: Date(), environment: ProcessInfo.processInfo.environment)
    }

    static func isRow(_ section: HomeSectionData) -> Bool {
        section.id == sectionID || section.id == moodsID || section.id == journeysID
    }

    /// Both rows can come onto a page that is drawn, and go from one: their cards are made of a listing of the
    /// whole library, which after a first launch and after a switch of profile can end once the page is on screen.
    /// Above a row that has focus they would push it down, so the page moves by as much
    /// (`RemediaNetworkRow.comesLate`, `applySnapshotKeepingFocusedRowStill`).
    static func comesLate(_ id: HomeSectionID) -> Bool { id == sectionID || id == moodsID || id == journeysID }

    /// Whether the page has either row: the store holds tiles, which it does from three of a kind.
    static var isShown: Bool {
        !RemediaGenreStore.shared.tiles.isEmpty || !RemediaGenreStore.shared.moods.isEmpty || showsJourneys
    }

    /// Whether the page has the Journeys row: the journeys are not in the sidebar, and the store holds their tiles.
    static var showsJourneys: Bool { !RemediaJourneyPlace.shared.inSidebar && !RemediaGenreStore.shared.journeys.isEmpty }

    /// Discover's sections with the two rows put in, in the design's order: Moods, Top Unwatched
    /// Movies, Genres. With no Top Unwatched Movies both stand where that row would be (before the
    /// page's first row of titles), Moods first. A row with no tiles is not put in.
    static func inserted(into sections: [HomeSectionData]) -> [HomeSectionData] {
        var sections = sections
        if let genres = row(sectionID, named: String(localized: "Genres")) {
            let under = sections.firstIndex { $0.id == above }.map { $0 + 1 }
            sections.insert(genres, at: under ?? firstRowOfTitles(in: sections))
        }
        if let moods = row(moodsID, named: String(localized: "Moods")) {
            // Over Top Unwatched Movies. With no such row, over the Genres row, which stands where it would be.
            let over = sections.firstIndex { $0.id == above || $0.id == sectionID }
            sections.insert(moods, at: over ?? firstRowOfTitles(in: sections))
        }
        if showsJourneys, let journeys = row(journeysID, named: String(localized: "Journeys")) {
            // Under the Moods row. With no such row, where it would be.
            let under = sections.firstIndex { $0.id == moodsID }.map { $0 + 1 }
            let over = sections.firstIndex { $0.id == above || $0.id == sectionID }
            sections.insert(journeys, at: under ?? over ?? firstRowOfTitles(in: sections))
        }
        return sections
    }

    /// The holiday's section is a row of titles that stays over both rows (the design's order:
    /// the season, Moods, Top Unwatched Movies, Genres), so it is passed over.
    private static func firstRowOfTitles(in sections: [HomeSectionData]) -> Int {
        sections.firstIndex { ($0.kind == .recentlyAdded || $0.kind == .continueWatching) && !RemediaSeasonRow.isRow($0) } ?? sections.count
    }

    /// One of the two rows, of the tiles the store holds. nil while it has none.
    private static func row(_ id: HomeSectionID, named name: String) -> HomeSectionData? {
        let cards = cards(of: id)
        guard !cards.isEmpty else { return nil }
        // An item's id carries the tile's content and its picture of the day, so the row draws its
        // tiles again when a count or a picture changes and on a new day, and it has no artwork,
        // so the page's top picture never takes it for a title.
        let items = cards.map { stand(in: "\($0.key)|\($0.mark)", under: id, named: $0.name, picture: nil) }
        return .hub(id: id, title: name, items: items, isContinueWatching: false, hubKey: nil, hubIdentifier: nil)
    }

    /// The tile at `indexPath` of either row. nil for any other row.
    static func cell(in list: UICollectionView, at indexPath: IndexPath, section: HomeSectionData) -> UICollectionViewCell? {
        guard isRow(section), indexPath.item < section.items.count else { return nil }
        // A pool of views for each place in the row, so a place's view is still that place's when the row's cards are
        // handed out again. A card's own page is over this one, which stays in the window: the cards can be handed out
        // again under it (a new day's pictures), and tvOS brings focus back to the view it remembers. From one pool
        // that view came back as another card: Menu from the second card's page landed on the fourth (seen with the remote).
        // ponytail: a card that has left the screen keeps its view, and its picture with it, until its place is shown
        // again: one view for each card of the two rows at most, twenty-four. If that shows in memory, keep a pool
        // of its own only for the places that are on screen.
        // Registered here, not in the shelf's own list of cells.
        let pool = "\(RemediaShowCardCell.reuseID).\(indexPath.item)"
        list.register(RemediaShowCardCell.self, forCellWithReuseIdentifier: pool)
        let cell = list.dequeueReusableCell(withReuseIdentifier: pool, for: indexPath)
        let key = key(of: section.items[indexPath.item])
        // What the card draws: the name over the tile's picture. Its name alone when the row has
        // changed since the page listed it.
        let card = cards(of: section.id).first { $0.key == key }
        let named = card?.name ?? way(key, in: section.id)?.name ?? RemediaJourneys.journey(key: key)?.name ?? ""
        let drawn = stand(in: key, under: section.id, named: named, picture: card?.picture)
        (cell as? RemediaShowCardCell)?.configure(item: drawn)
        return cell
    }

    /// The page of the mood or the genre whose tile is at `index` of the row, which
    /// `RemediaNetworkRow.open` presents. nil with no Jellyfin server signed in.
    static func page(of section: HomeSectionData, at index: Int) -> UIViewController? {
        guard let item = section.items[safe: index] else { return nil }
        if section.id == journeysID { return RemediaJourneyViewController.page(forKey: key(of: item)) }
        return way(key(of: item), in: section.id).flatMap(page(for:))
    }

    /// The app's library page over one genre's titles, or one mood's. nil with no Jellyfin server signed in.
    static func page(for way: RemediaWayIn) -> HomeViewController? {
        RemediaNetworkStore.signedIn.map { RemediaNetworkRow.page(over: way.library(onServer: $0.id)) }
    }

    // MARK: - What stands for a tile

    /// A tile of either row, as the row draws it: its mood's key or its family's, the name, its
    /// picture of the day, and a mark that changes when its count or that picture does.
    struct Card {
        let key: String
        let name: String
        let picture: URL?
        let mark: Int
    }

    /// The tiles the store holds for a row, each with its picture of the day. Not private, so a test can read them.
    static func cards(of id: HomeSectionID) -> [Card] {
        let store = RemediaGenreStore.shared, today = day()
        func card(_ key: String, _ name: String?, _ tile: some Hashable, _ pictures: [URL]) -> Card {
            let picture = RemediaGenres.picture(of: pictures, on: today)
            var mark = Hasher()
            mark.combine(tile)
            mark.combine(picture)
            return Card(key: key, name: name ?? "", picture: picture, mark: mark.finalize())
        }
        if id == journeysID {
            // The week's set of them, drawn again with the day as the other cards are (`RemediaJourneys.shown`).
            let shown = RemediaJourneys.shown(store.journeys.map { (key: $0.journey, started: $0.started ?? false) },
                                              week: RemediaJourneys.week(ofDay: today))
            return store.journeys.filter { shown.contains($0.journey) }.map { card($0.journey, $0.rule?.name, $0, $0.pictures) }
        }
        return id == moodsID
            ? store.moods.map { card($0.mood, $0.rule?.name, $0, $0.pictures) }
            : store.tiles.map { card($0.genre, $0.family?.name, $0, $0.pictures) }
    }

    /// The mood, or the genre family, under `key` in a row.
    private static func way(_ key: String, in id: HomeSectionID) -> RemediaWayIn? {
        id == moodsID ? RemediaMoods.mood(key: key).map(RemediaWayIn.mood) : RemediaGenres.genre(key: key).map(RemediaWayIn.genre)
    }

    /// The key an item of a row stands for.
    private static func key(of item: MediaItem) -> String {
        String(item.ref.itemID.prefix { $0 != "|" })
    }

    /// What stands in the page's list for a tile, and what its card draws: of a kind the page
    /// never plays and has no menu for, as a Networks tile is. Each row's under a provider id of
    /// its own, so a mood and a genre are never one item to the page.
    private static func stand(in id: String, under row: HomeSectionID, named name: String, picture: URL?) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: row == moodsID ? "remedia-moods" : row == journeysID ? "remedia-journeys" : "remedia-genres", itemID: id),
            kind: .unknown, title: name, sortTitle: nil, overview: nil,
            year: nil, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: picture, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }
}

extension RemediaNetworkProvider {
    /// What a genre's page, or a mood's, is drawn from: its titles in the libraries the sidebar
    /// shows, picked from the kept listing of them (`RemediaWayIn.titles`), and its rows, Top
    /// Unwatched Movies and Top Unwatched Shows. The page's list is every title of it.
    ///
    /// With Seerr connected, More to Request is the page's last row: titles of the genre, or of
    /// the mood by its recipe, that the server lacks. It waits as Seerr's rows on a network's page
    /// wait: the page's patience behind Loading, and a visit drawn without the row stays without it.
    ///
    /// `fresh` makes the rows again. It does not ask the server again: the listing is kept ten
    /// minutes, and dropped when a watch mark changes, so a page opened after he has watched
    /// something shows the marks as they are.
    func wayAnswer(of way: RemediaWayIn, in library: MediaLibrary, fresh: Bool) async throws -> RemediaNetworkTitles.Answer {
        let page = self, visit = library.settingsKey
        return try await kept.answer(of: visit, fresh: fresh) {
            let drawn = await page.kept.hasDrawn(visit)
            // Read first: in the first moment after launch this waits for the libraries to load.
            let asked = RemediaNetworkCatalog.libraries(try await page.shown(), of: page.server)
            // Seerr is asked while the listing is read, not after, and the page's patience for its row runs from here.
            let lists = Task { await page.seerr.more(of: way, visit: visit) }
            let patience = await page.seerr.waiting()
            let listed = try await page.listing.titles(of: page.server, in: asked)
            let made = await Self.made(of: way, from: listed)
            let placing = Task { await page.moreToRequest(of: way, lists: await lists.value, own: made.titles.map(\.item)) }
            let more = await page.inTime(placing, before: patience, drawn: drawn)
            // A visit drawn without the row stays without it: a row does not come in under him.
            if more == nil { await page.seerr.leave(visit: visit) }
            // The list as a task: it is then sorted once for a sort, off the main actor.
            return .init(titles: made.titles, rows: made.rows + (more ?? []), list: Task { made.titles })
        }
    }

    /// More to Request, as the one row it is. nil: no Seerr, no lists, a server that will not say
    /// which of their titles it has, or fewer than three that it lacks. `own` are the titles the
    /// page has.
    private func moreToRequest(of way: RemediaWayIn, lists: RemediaSeerrLists.Lists?, own: [MediaItem]) async -> [RemediaNetworkPage.Row]? {
        guard let lists, let placed = await placed(lists.films + lists.series, own: own) else { return nil }
        return RemediaSeerrRows.moreToRequest(id: "\(way.key).more", films: lists.films, series: lists.series, placed: placed) {
            lists.pictures?.url($0, size: $1)
        }.map { [$0] }
    }

    /// Off the main actor: a listing runs to thousands of titles, and so can one family's or one mood's.
    @concurrent
    static func made(of way: RemediaWayIn,
                     from listed: [RemediaNetworkTitle]) async -> (titles: [RemediaNetworkTitle], rows: [RemediaNetworkPage.Row]) {
        let titles = way.titles(among: listed)
        return (titles, RemediaDiscoverPage.rows(of: RemediaDiscoverPage.unwatched(among: titles), prefix: way.key))
    }
}
