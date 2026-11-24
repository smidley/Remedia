// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
import UIKit
@testable import Remedia

/// Journeys: the themes' rules, which films a journey is and in what order, and how far
/// along it is.
@MainActor
final class RemediaJourneysTests: XCTestCase {
    private func film(_ name: String, tags: [String], rating: Double? = 8, year: Int? = 2000, played: Bool = false,
                      kind: MediaKind = .movie, offset: TimeInterval = 0, lastViewed: Date? = nil) -> RemediaNetworkTitle {
        let item = MediaItem(
            ref: MediaItemRef(providerID: "jellyfin-test", itemID: name), kind: kind, title: name, sortTitle: nil, overview: nil,
            year: year, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: played, viewOffset: offset, isFavorite: false, lastViewedAt: lastViewed),
            artwork: MediaArtwork(poster: nil, backdrop: URL(string: "http://nas.test/\(name.replacingOccurrences(of: " ", with: "-"))/Backdrop"), thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
        return RemediaNetworkTitle(item: item, studios: [], added: nil, rating: rating, tags: tags)
    }

    private func journey(_ key: String) throws -> RemediaJourney { try XCTUnwrap(RemediaJourneys.journey(key: key)) }

    /// A journey's key is what its tile is kept on disk by, so the keys are pinned.
    func test_journeys_areThirtyTwoThemes_underKeysThatDoNotChange() {
        XCTAssertEqual(RemediaJourneys.all.map(\.key),
                       ["leaving-earth", "out-of-time", "the-big-score", "cloak-and-dagger", "thinking-machines", "against-the-odds",
                        "after-the-end", "the-open-road", "whodunit", "family-business", "swords-and-sorcery", "the-front-line",
                        "capes-and-cowls", "the-big-game", "the-high-seas", "not-alone", "heavy-crown", "settling-the-score",
                        "the-big-stage", "here-be-monsters", "behind-bars", "out-west", "stop-the-presses", "jacked-in",
                        "order-in-the-court", "on-the-trail", "the-way-of-the-warrior", "when-nature-strikes", "things-that-go-bump",
                        "back-from-the-dead", "growing-up", "best-friends"])
        for journey in RemediaJourneys.all {
            XCTAssertFalse(journey.name.isEmpty)
            XCTAssertFalse(journey.sentence.isEmpty)
            XCTAssertEqual(journey.tags, Set(journey.tags.map { $0.lowercased() }), "a theme's words are in small letters: \(journey.key)")
        }
    }

    func test_aFilmIsOfATheme_byOneOfItsTags_atTheFloor_andAShowIsNot() throws {
        let space = try journey("leaving-earth")
        XCTAssertTrue(space.fits(film("A", tags: ["Astronaut "], rating: 6.5)), "by a tag, whatever its capitals and spaces, at the floor")
        XCTAssertFalse(space.fits(film("B", tags: ["astronaut"], rating: 6.4)), "under the floor")
        XCTAssertFalse(space.fits(film("C", tags: ["astronaut"], rating: nil)), "a film nobody has scored")
        XCTAssertFalse(space.fits(film("D", tags: ["cheerful", "time travel"])), "another theme's word")
        XCTAssertFalse(space.fits(film("E", tags: ["astronaut"], kind: .show)), "films only")
    }

    func test_aJourney_isItsEightBestFilms_inTheOrderTheyWereMade() throws {
        let space = try journey("leaving-earth")
        // Ten films, rated 7.0 to 7.9, made from 2009 down to 2000: the two worst are left out.
        let films = (0..<10).map { film("F\($0)", tags: ["nasa"], rating: 7 + Double($0) / 10, year: 2009 - $0) }
        let stops = RemediaJourneys.stops(of: space, among: films + [film("Other", tags: ["heist"], rating: 9)])
        XCTAssertEqual(stops.map(\.title), ["F9", "F8", "F7", "F6", "F5", "F4", "F3", "F2"], "the best eight, the oldest first")
        let unknown = RemediaJourneys.stops(of: space, among: Array(films.prefix(3)) + [film("No year", tags: ["nasa"], year: nil)])
        XCTAssertEqual(unknown.last?.title, "No year", "a film of no known year is last")
    }

    func test_aThemeWithFewerThanFourFilms_hasNoJourney() throws {
        let space = try journey("leaving-earth")
        let three = (0..<3).map { film("F\($0)", tags: ["nasa"]) }
        XCTAssertTrue(RemediaJourneys.stops(of: space, among: three).isEmpty)
        XCTAssertEqual(RemediaJourneys.stops(of: space, among: three + [film("F3", tags: ["mars"])]).count, 4)
        XCTAssertTrue(RemediaJourneys.paths(from: three).isEmpty)
    }

    func test_aPath_saysHowFarAlongItIs_andWhichFilmPlayStarts() throws {
        func path(played: Int) -> RemediaJourneys.Path {
            let films = (0..<4).map { film("F\($0)", tags: ["nasa"], year: 2000 + $0, played: $0 < played) }
            return RemediaJourneys.Path(journey: RemediaJourneys.all[0], stops: RemediaJourneys.stops(of: RemediaJourneys.all[0], among: films))
        }
        let new = path(played: 0), begun = path(played: 2), done = path(played: 4)
        XCTAssertEqual([new.watched, begun.watched, done.watched], [0, 2, 4])
        XCTAssertEqual([new.plays?.title, begun.plays?.title, done.plays?.title], ["F0", "F2", "F0"], "the next film, or the first again")
        XCTAssertEqual([new.playLabel, begun.playLabel, done.playLabel], ["Start with F0", "Continue with F2", "Start Over"])
        XCTAssertEqual([new.progressLine, begun.progressLine, done.progressLine], ["4 films", "2 of 4 watched", "4 of 4 watched"])
        XCTAssertEqual(new.factsLine, "4 films, 2000 to 2003", "the years as written, with no thousands mark")
        XCTAssertEqual([new.isComplete, done.isComplete], [false, true])
        XCTAssertEqual(begun.picture, URL(string: "http://nas.test/F2/Backdrop"), "the picture of the film Play starts")
    }

    func test_journeysPartWayThrough_comeFirst_andFinishedOnesLast() {
        func films(_ tag: String, played: Int) -> [RemediaNetworkTitle] {
            (0..<4).map { film("\(tag) \($0)", tags: [tag], played: $0 < played) }
        }
        let listed = films("nasa", played: 4) + films("time travel", played: 0) + films("heist", played: 1) + films("spy", played: 0)
        XCTAssertEqual(RemediaJourneys.paths(from: listed).map(\.journey.key),
                       ["the-big-score", "out-of-time", "cloak-and-dagger", "leaving-earth"])
    }

    func test_theSearchRowsTiles_areThereFromOneJourney_inTheListsOrder_whateverIsWatched() {
        func films(_ tag: String, played: Int = 0) -> [RemediaNetworkTitle] {
            (0..<4).map { film("\(tag) \($0)", tags: [tag], played: $0 < played) }
        }
        XCTAssertEqual(RemediaJourneys.tiles(from: films("heist")).map(\.journey), ["the-big-score"],
                       "with the journeys out of the sidebar the row is the one way in")
        let tiles = RemediaJourneys.tiles(from: films("nasa") + films("heist", played: 1) + films("spy"))
        XCTAssertEqual(tiles.map(\.journey), ["leaving-earth", "the-big-score", "cloak-and-dagger"], "a card keeps its place")
        XCTAssertEqual(tiles.first?.count, 4)
        XCTAssertEqual(tiles.first?.picture, URL(string: "http://nas.test/nasa-0/Backdrop"))
        XCTAssertEqual(tiles.first?.rule?.name, "Leaving Earth")
    }

    // MARK: - The week's set

    /// The cards' day is counted from Monday 1 January 2001, so a week starts on a Monday.
    func test_aWeek_isSevenOfTheCardsDays_fromMonday() {
        XCTAssertEqual([0, 6, 7, 13, 14, -1, -7, -8].map { RemediaJourneys.week(ofDay: $0) }, [0, 0, 1, 1, 2, -1, -1, -2])
        XCTAssertNil(RemediaJourneys.week(ofDay: nil))
    }

    func test_theWeeksSet_isTwelve_inTurns_withEveryStartedJourneyKept() {
        let keys = RemediaJourneys.all.prefix(20).map(\.key)
        func set(started: Set<String> = [], week: Int?) -> Set<String> {
            RemediaJourneys.shown(keys.map { (key: $0, started: started.contains($0)) }, week: week)
        }
        XCTAssertEqual(set(week: nil), Set(keys.prefix(12)), "no day: the first twelve")
        XCTAssertEqual(set(week: 0), Set(keys.prefix(12)))
        XCTAssertEqual(set(week: 1), Set(keys[12..<20] + keys[0..<4]), "the next twelve, round to the start")
        XCTAssertEqual(set(week: -1), Set(keys[8..<20]), "a week before the first, never a negative place")
        let started: Set = [keys[15], keys[19]]
        XCTAssertEqual(set(started: started, week: 0), started.union(keys.prefix(12).prefix(10)),
                       "started journeys stay, and the turn fills what is left")
        XCTAssertEqual(set(started: Set(keys.prefix(13)), week: 1), Set(keys.prefix(13)), "more than twelve started: those alone")
        let few = Array(keys.prefix(8))
        XCTAssertEqual(RemediaJourneys.shown(few.map { (key: $0, started: false) }, week: 3), Set(few), "twelve or fewer: all")
    }

    /// A week in 2026 is about 1350. A journey started mid-week changes one card of the set at most: the turn is
    /// counted on the list of every journey the library has, not on those left.
    func test_aJourneyStartedMidWeek_changesOneCardOfTheSet_atMost() {
        let keys = RemediaJourneys.all.prefix(20).map(\.key)
        func set(started: Set<String> = []) -> Set<String> {
            RemediaJourneys.shown(keys.map { (key: $0, started: started.contains($0)) }, week: 1350)
        }
        let week = set()
        XCTAssertEqual(week.count, 12)
        let inside = keys.first { week.contains($0) }!, outside = keys.first { !week.contains($0) }!
        XCTAssertEqual(set(started: [inside]), week, "one of the week's journeys started: the same twelve")
        let moved = set(started: [outside])
        XCTAssertTrue(moved.contains(outside))
        XCTAssertEqual(moved.subtracting(week).count, 1, "one out of the turn started: it takes one place, the rest stay")
    }

    /// Which journeys stay outside the weekly turns: one with a film part-watched, or a film watched in the last four weeks.
    func test_aPath_isStarted_byAFilmPartWatched_orWatchedInTheLastFourWeeks_untilEveryFilmIsWatched() {
        let now = Date(timeIntervalSince1970: 2_000_000_000), day: TimeInterval = 24 * 60 * 60
        func path(played: Int, daysAgo: Double? = nil, partWatched: Bool = false) -> RemediaJourneys.Path {
            let films = (0..<4).map { index in
                film("F\(index)", tags: ["nasa"], played: index < played, offset: partWatched && index == 3 ? 60 : 0,
                     lastViewed: index == 0 ? daysAgo.map { now.addingTimeInterval(-$0 * day) } : nil).item
            }
            return RemediaJourneys.Path(journey: RemediaJourneys.all[0], stops: films)
        }
        XCTAssertFalse(path(played: 0).isStarted(at: now))
        XCTAssertTrue(path(played: 1, daysAgo: 27).isStarted(at: now), "watched in the last four weeks")
        XCTAssertFalse(path(played: 1, daysAgo: 29).isStarted(at: now), "watched longer ago: it takes its turn")
        XCTAssertFalse(path(played: 1).isStarted(at: now), "watched, no date known")
        XCTAssertTrue(path(played: 0, partWatched: true).isStarted(at: now), "a film part-watched, however long ago")
        XCTAssertFalse(path(played: 4, daysAgo: 1).isStarted(at: now), "finished: it takes its turn")
        XCTAssertTrue(path(played: 1, daysAgo: 29).isBegun, "still listed first on the page of journeys")
    }

    func test_aJourneysPictures_areItsBestRatedFilms_fourAtMost_andTheSearchRowsTileCarriesThem() throws {
        let now = Date()
        let films = (0..<6).map { film("F\($0)", tags: ["nasa"], rating: 7 + Double($0) / 10, year: 2000 + $0, played: $0 == 0,
                                       lastViewed: $0 == 0 ? now.addingTimeInterval(-3600) : nil) }
        let path = try XCTUnwrap(RemediaJourneys.paths(from: films).first)
        XCTAssertEqual(path.pictures.map(\.absoluteString),
                       ["F5", "F4", "F3", "F2"].map { "http://nas.test/\($0)/Backdrop" }, "the best rated first, four at most")
        XCTAssertTrue(path.isStarted(at: now))
        let tile = try XCTUnwrap(RemediaJourneys.tiles(from: films, now: now).first)
        XCTAssertEqual(tile.pictures, path.pictures)
        XCTAssertEqual(tile.started, true)
    }

    /// No two journey cards show the same picture. A film in two journeys gives its picture
    /// to one: they are dealt in rounds, in the list's order, as the mood cards' are, so on any day no two cards
    /// show one picture.
    func test_noTwoJourneys_shareAPicture() throws {
        // Eight films of both space and time travel, the best rated; four of time travel alone, rated lower.
        let both = (0..<8).map { film("Both \($0)", tags: ["nasa", "time travel"], rating: 9 - Double($0) / 10) }
        let time = (0..<4).map { film("Time \($0)", tags: ["time travel"], rating: 7) }
        let paths = RemediaJourneys.paths(from: both + time)
        let space = try XCTUnwrap(paths.first { $0.journey.key == "leaving-earth" })
        let travel = try XCTUnwrap(paths.first { $0.journey.key == "out-of-time" })
        XCTAssertEqual(Set(space.pictures).intersection(travel.pictures), [], "no picture in two journeys' lists")
        XCTAssertEqual(space.pictures.count, 4)
        XCTAssertEqual(travel.pictures.count, 4, "the second still has four: what the first took, it does not")
        let tiles = RemediaJourneys.tiles(from: both + time)
        XCTAssertEqual(Set(tiles[0].pictures).intersection(tiles[1].pictures), [], "nor two tiles")
        for day in 0..<12 {
            XCTAssertNotEqual(RemediaGenres.picture(of: space.pictures, on: day), RemediaGenres.picture(of: travel.pictures, on: day), "day \(day)")
        }
    }

    /// The Search row's tiles are kept on disk: what build 31 kept still reads.
    func test_aTileKeptByBuild31_stillReads() throws {
        let kept = #"{"journey":"leaving-earth","count":8,"picture":"http://nas.test/a/Backdrop"}"#
        let tile = try JSONDecoder().decode(RemediaJourneys.Tile.self, from: Data(kept.utf8))
        XCTAssertEqual(tile.pictures, [try XCTUnwrap(URL(string: "http://nas.test/a/Backdrop"))])
        XCTAssertNil(tile.started)
    }
}
