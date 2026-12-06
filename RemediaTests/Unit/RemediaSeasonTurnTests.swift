// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeasonTurnTests.swift
//  RemediaTests
//
//  The holiday's large card takes turns: each day another of the holiday's best films not watched
//  in its days, as a mood's card shows another of its pictures each day. The day is read when a
//  page draws its sections, so Home's kept titles show the day's film with no read of the server.
//

import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaSeasonTurnTests: XCTestCase {
    private let christmas = RemediaSeasons.christmas
    private let began = RemediaSeasonTurnTests.noon(2026, 11, 27)
    private let thisWeek = RemediaSeasonTurnTests.noon(2026, 12, 2)

    private static func noon(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func title(_ name: String, _ kind: MediaKind = .movie, rating: Double, watched: Date? = nil,
                       id: String? = nil, tmdb: String? = nil) -> RemediaNetworkTitle {
        let item = MediaItem(
            ref: MediaItemRef(providerID: "jellyfin:srv", itemID: id ?? name), kind: kind, title: name, sortTitle: nil, overview: nil,
            year: nil, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: watched != nil, viewOffset: 0, isFavorite: false, lastViewedAt: watched),
            artwork: MediaArtwork(poster: nil, backdrop: URL(string: "http://nas.test/wide/\(id ?? name)"), thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil, externalIDs: tmdb.map { ["tmdb": $0] })
        return RemediaNetworkTitle(item: item, studios: [], added: nil, rating: rating)
    }

    /// Films rated 9.0, 8.9, ... named "Film 0", "Film 1", ...
    private func films(_ count: Int, watched: Set<Int> = []) -> [RemediaNetworkTitle] {
        (0..<count).map { title("Film \($0)", rating: 9.0 - Double($0) / 10, watched: watched.contains($0) ? thisWeek : nil) }
    }

    private func featured(_ tagged: [RemediaNetworkTitle]) -> [MediaItem] {
        RemediaSeasons.featured(tagged: tagged, named: [], of: christmas, since: began)
    }

    /// The card and the row, on `day`.
    private func turned(_ items: [MediaItem], on day: Int?) -> [String] {
        RemediaSeasons.turned(items, on: day, since: began).map(\.title)
    }

    // MARK: - The rule

    func test_withNoDay_theLargeCardIsTheBestFilm_asBefore() {
        let items = featured(films(4))
        XCTAssertEqual(turned(items, on: nil), items.map(\.title))
    }

    func test_eachDay_anotherOfTheBestUnwatchedFilmsHasTheLargeCard_andTheRowKeepsItsOrder() {
        let items = featured(films(8))
        XCTAssertEqual(turned(items, on: 0), items.map(\.title), "day 0: the best film")
        XCTAssertEqual(turned(items, on: 2), ["Film 2", "Film 0", "Film 1", "Film 3", "Film 4", "Film 5", "Film 6", "Film 7"],
                       "day 2: the third best has the card, and the row is the other films by rating")
        XCTAssertEqual(turned(items, on: RemediaSeasons.cardsInTurn).first, "Film 0", "round and round")
        XCTAssertEqual(turned(items, on: RemediaSeasons.cardsInTurn - 1).first, "Film \(RemediaSeasons.cardsInTurn - 1)",
                       "only the best \(RemediaSeasons.cardsInTurn) take turns")
        XCTAssertEqual(turned(items, on: -1).first, "Film \(RemediaSeasons.cardsInTurn - 1)", "a day before the count's start")
    }

    func test_aFilmWatchedInTheHolidaysDays_takesNoTurn_andKeepsItsPlaceInTheRow() {
        let items = featured(films(6, watched: [0, 2]))
        XCTAssertEqual(items.map(\.title), ["Film 1", "Film 0", "Film 2", "Film 3", "Film 4", "Film 5"], "premise")
        // The turns are 1, 3, 4, 5. Film 1 stands where Film 3 stood: after Film 2, which a draw cannot tell is rated
        // below it (the ceiling `turned` names).
        XCTAssertEqual(turned(items, on: 1), ["Film 3", "Film 0", "Film 2", "Film 1", "Film 4", "Film 5"],
                       "day 1 is Film 3, and the watched films keep their places")
        XCTAssertFalse([0, 2].map { "Film \($0)" }.contains(turned(items, on: 3).first!))
    }

    func test_whenEveryFilmWasWatched_theCardIsTheOneWatchedLongestAgo_everyDay() {
        let items = featured(films(3, watched: [0, 1, 2]))
        XCTAssertEqual(turned(items, on: 1), items.map(\.title))
    }

    func test_aFilmWatchedAsItsOtherCopy_takesNoTurn() {
        let tagged = [title("Klaus", rating: 8.2, id: "klaus", tmdb: "1"),
                      title("Klaus", rating: 8.2, watched: thisWeek, id: "klaus-4k", tmdb: "1"),
                      title("Elf", rating: 7.1), title("Scrooged", rating: 6.9)]
        let items = featured(tagged)
        XCTAssertEqual(items.first?.title, "Elf", "premise")
        XCTAssertEqual(turned(items, on: 1), ["Scrooged", "Klaus", "Elf"], "Elf and Scrooged take turns, Klaus does not")
    }

    func test_aSeriesOrAnEpisode_takesNoTurn() {
        let items = featured([title("Klaus", rating: 8.2), title("Rudolph", .show, rating: 9.5)])
        XCTAssertEqual(turned(items, on: 1), ["Klaus", "Rudolph"])
    }

    // MARK: - On the page

    /// The day is read where the page splits the section: Home's kept titles turn with no read.
    func test_thePagesSections_showTheDaysFilm_andNotAlsoInTheRow() {
        let holiday = christmas, began = self.began
        RemediaSeasonRow.began = { began }
        RemediaGenreRow.day = { 3 }
        addTeardownBlock { @MainActor in
            RemediaSeasonRow.began = RemediaSeasonRow.todaysBeginning
            RemediaGenreRow.day = RemediaGenreRow.todays
        }
        let sections = RemediaSeasonRow.split([.hub(id: RemediaSeasonRow.sectionID, title: holiday.name, items: featured(films(6)),
                                                     isContinueWatching: false, hubKey: nil, hubIdentifier: nil)])
        XCTAssertEqual(sections.first?.items.map(\.title), ["Film 3"])
        XCTAssertEqual(sections.last?.items.map(\.title), ["Film 0", "Film 1", "Film 2", "Film 4", "Film 5"])
    }

    /// Home is told when the day changes, so a Home left on screen draws the day's film.
    func test_homesStore_tellsHomeWhenTheDayChanges() {
        var told = 0
        let name = "remedia-season-turn-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let store = RemediaSeasonStore(defaults: defaults, signedIn: { nil }, changed: { told += 1 })
        store.followWatchState()
        NotificationCenter.default.post(name: UIApplication.significantTimeChangeNotification, object: nil)
        XCTAssertEqual(told, 1)
    }
}
