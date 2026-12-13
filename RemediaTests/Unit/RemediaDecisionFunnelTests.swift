// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia

@MainActor
final class RemediaDecisionFunnelTests: XCTestCase {
    func testTimeLimitIncludesItsBoundaryButNeverUnknownOrInvalidDurations() {
        let atLimit = media("boundary", runtime: 5_400)
        XCTAssertTrue(RemediaDecisionFunnel.fitsTime(atLimit, minutes: 90))
        let invalid: [TimeInterval?] = [nil, 0, -1, .infinity, .nan, 5_401]
        for runtime in invalid {
            XCTAssertFalse(RemediaDecisionFunnel.fitsTime(media("other", runtime: runtime), minutes: 90))
        }
        XCTAssertTrue(RemediaDecisionFunnel.fitsTime(media("unknown", runtime: nil), minutes: nil))
        XCTAssertFalse(RemediaDecisionFunnel.fitsTime(atLimit, minutes: 0))
    }

    func testCandidatesExcludeWatchedStartedWrongKindAndOverBudgetTitles() {
        let titles = [title("yes", runtime: 5_400), title("long", runtime: 5_401),
                      title("watched", played: true), title("started", offset: 600),
                      title("series", kind: .show)]
        let found = RemediaDecisionFunnel.candidates(titles, for: .init(kind: .movie, minutes: 90), seed: 1)
        XCTAssertEqual(found.map(\.item.ref.itemID), ["yes"])
    }

    func testMoodUsesExistingRulesAndDoesNotTreatEveryComedyAsFeelGood() {
        let choices = RemediaDecisionFunnel.Choices(mood: .feelGood)
        let found = RemediaDecisionFunnel.candidates([
            title("light", genres: ["Comedy"]),
            title("dark", genres: ["Comedy", "Horror"]),
            title("tense", genres: ["Thriller"])
        ], for: choices, seed: 1)
        XCTAssertEqual(found.map(\.item.ref.itemID), ["light"])
    }

    func testDuplicateRefsAndDifferentCopiesOfOneTitleAppearOnce() {
        let first = title("first", externalIDs: ["tmdb": "123"])
        let second = title("second", externalIDs: ["tmdb": "123"])
        let withoutIDs = title("same-ref")
        let found = RemediaDecisionFunnel.candidates([first, second, withoutIDs, withoutIDs], for: .init(), seed: 1)
        XCTAssertEqual(found.count, 2)
    }

    func testQualityBandsAreRespectedWhileNewVisitsRotateGoodTitles() {
        let good = (0..<10).map { title("good-\($0)", rating: 8.5) }
        let all = good + [title("lower", rating: 6), title("unrated", rating: nil)]
        var firstPicks = Set<String>()
        for seed in UInt64(1)...20 {
            let found = RemediaDecisionFunnel.candidates(all, for: .init(), seed: seed)
            XCTAssertEqual(Set(found.prefix(10).map(\.item.ref.itemID)), Set(good.map(\.item.ref.itemID)))
            XCTAssertEqual(found.suffix(2).map(\.item.ref.itemID), ["lower", "unrated"])
            firstPicks.insert(found[0].item.ref.itemID)
        }
        XCTAssertGreaterThan(firstPicks.count, 1)
    }

    func testOrderingIsStableWhenTheServerReturnsTheSameTitlesInAnotherOrder() {
        let titles = (0..<10).map { title(String($0)) }
        let first = RemediaDecisionFunnel.candidates(titles, for: .init(), seed: 42)
        let second = RemediaDecisionFunnel.candidates(Array(titles.reversed()), for: .init(), seed: 42)
        XCTAssertEqual(first.map(\.item.ref), second.map(\.item.ref))
    }

    func testFirstEpisodeSkipsSpecialsAndUsesSeasonThenEpisodeOrder() {
        let episodes = [media("later", kind: .episode, season: 2, episode: 1),
                        media("special", kind: .episode, season: 0, episode: 1),
                        media("second", kind: .episode, season: 1, episode: 2),
                        media("pilot", kind: .episode, season: 1, episode: 1)]
        XCTAssertEqual(RemediaDecisionFunnel.firstEpisode(in: episodes)?.ref.itemID, "pilot")
    }

    func testShowWithAStartedEpisodeIsExcludedEvenIfTheSeriesCountsWereStale() {
        let episodes = [media("pilot", kind: .episode), media("started", kind: .episode, offset: 600)]
        XCTAssertNil(RemediaDecisionFunnel.firstEpisode(in: episodes))
        XCTAssertNil(RemediaDecisionFunnel.firstEpisode(in: [media("played", kind: .episode, played: true)]))
    }

    func testOnlySpecialsAndAnEmptyShowHaveNoRecommendation() {
        XCTAssertNil(RemediaDecisionFunnel.firstEpisode(in: []))
        XCTAssertNil(RemediaDecisionFunnel.firstEpisode(in: [media("special", kind: .episode, season: 0)]))
    }

    func testAnotherThreeNeverRepeatsAndEndsWithTheActualNumberOfMatches() async throws {
        let search = RemediaFunnelSearch(titles: (0..<7).map { title(String($0)) }, choices: .init(), seed: 1) { _ in
            XCTFail("Movies must not ask for episodes")
            return []
        }
        let first = try await search.next(), second = try await search.next(), third = try await search.next()
        XCTAssertEqual([first.picks.count, second.picks.count, third.picks.count], [3, 3, 1])
        XCTAssertEqual(Set((first.picks + second.picks + third.picks).map(\.playable.ref)).count, 7)
        XCTAssertTrue(first.hasMore)
        XCTAssertTrue(second.hasMore)
        XCTAssertFalse(third.hasMore)
        let exhausted = try await search.next()
        XCTAssertTrue(exhausted.picks.isEmpty)
        XCTAssertFalse(exhausted.hasMore)
    }

    func testShowsAreTimedByThePilotAndNeverSkipToAShorterEpisode() async throws {
        let longPilot = [media("long-pilot", kind: .episode, runtime: 3_600, episode: 1),
                         media("short-later", kind: .episode, runtime: 1_200, episode: 2)]
        let shortPilot = [media("short-pilot", kind: .episode, runtime: 1_800, episode: 1)]
        let search = RemediaFunnelSearch(titles: [title("long", kind: .show), title("short", kind: .show)],
                                       choices: .init(kind: .show, minutes: 30), seed: 1) { ref in
            ref.itemID == "long" ? longPilot : shortPilot
        }
        let batch = try await search.next()
        XCTAssertEqual(batch.picks.map(\.playable.ref.itemID), ["short-pilot"])
        XCTAssertFalse(batch.hasMore)
    }

    func testUnknownEpisodeRuntimeIsExcludedUnderATimeLimit() async throws {
        let episodes = [media("pilot", kind: .episode, runtime: nil)]
        let search = RemediaFunnelSearch(titles: [title("show", kind: .show)],
                                       choices: .init(kind: .show, minutes: 30), seed: 1) { _ in episodes }
        let batch = try await search.next()
        XCTAssertTrue(batch.picks.isEmpty)
    }

    func testAnEpisodeFailureIsAnErrorAndRetryDoesNotLoseTheCandidate() async throws {
        enum Failed: Error { case offline }
        let titles = [title("show", kind: .show)]
        let episodes = [media("pilot", kind: .episode)]
        let connection = Connection()
        let search = RemediaFunnelSearch(titles: titles, choices: .init(kind: .show), seed: 1) { _ in
            if connection.offline { throw Failed.offline }
            return episodes
        }
        do {
            _ = try await search.next()
            XCTFail("An unavailable server must not be reported as no matches")
        } catch Failed.offline { }
        connection.offline = false
        let batch = try await search.next()
        XCTAssertEqual(batch.picks.map(\.playable.ref.itemID), ["pilot"])
    }

    func testCancelledRequestConsumesNoMoviePicks() async throws {
        let search = RemediaFunnelSearch(titles: [title("film")], choices: .init(), seed: 1) { _ in [] }
        let cancelled = Task { try await search.next() }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            XCTFail("Cancelled requests must not commit a cursor")
        } catch is CancellationError { }
        let batch = try await search.next()
        XCTAssertEqual(batch.picks.map(\.playable.ref.itemID), ["film"])
    }

    func testHomeEntryIsSingleCompactUnplayableActionAfterContinueWatching() {
        let hero = HomeSectionData.hero(items: [])
        let watching = HomeSectionData.hub(id: .init(raw: "cw"), title: "Continue Watching",
                                          items: [media("film")], isContinueWatching: true, hubKey: nil, hubIdentifier: nil)
        let original = [hero, watching]
        XCTAssertEqual(RemediaFunnelEntry.inserted(into: original, available: false).count, 2)
        let once = RemediaFunnelEntry.inserted(into: original, available: true)
        let twice = RemediaFunnelEntry.inserted(into: once, available: true)
        XCTAssertEqual(twice.map(\.id), [hero.id, watching.id, RemediaFunnelEntry.sectionID])
        XCTAssertNil(twice.last?.title)
        XCTAssertEqual(twice.last?.items.first?.kind, .unknown)
        XCTAssertNil(twice.last?.items.first?.artwork.backdrop)
        XCTAssertEqual(RemediaNetworkRow.kind(of: twice[2]), .funnel)
        XCTAssertEqual(ShelfRowCell.TileKind.funnel.fullCount, 1)
        XCTAssertEqual(twice[2].items.map(\.ref.providerID), ["remedia-funnel"])
    }

    // MARK: - Finish by

    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func at(_ day: Int, _ hour: Int, _ minute: Int, month: Int = 12) -> Date {
        utc.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }
    /// 8:40 p.m., finish by 10 p.m.: eighty minutes.
    private var tonight: RemediaDecisionFunnel.Deadline { .init(now: at(5, 20, 40), by: at(5, 22, 0)) }

    func testA75MinuteFilmFinishesByTenFromTwentyToNine() throws {
        let landing = try XCTUnwrap(RemediaDecisionFunnel.landing(of: media("film", runtime: 4_500), for: tonight))
        XCTAssertEqual(landing.at, at(5, 21, 55))
        XCTAssertNil(landing.resumeAt)
        XCTAssertNil(RemediaDecisionFunnel.landing(of: media("long", runtime: 5_700), for: tonight), "95 minutes from the start ends at 10:15")
    }

    func testA95MinuteFilmWithTwentyMinutesSavedQualifiesAndResumesFromThere() throws {
        let landing = try XCTUnwrap(RemediaDecisionFunnel.landing(of: media("film", runtime: 5_700, offset: 1_200), for: tonight))
        XCTAssertEqual(landing.at, at(5, 21, 55))
        XCTAssertEqual(landing.resumeAt, 1_200)
    }

    func testASavedPositionThatIsNoResumePointStartsFromTheBeginningAndIsTimedFromThere() throws {
        // 1% in is below the resume floor, and 95% in is past the ceiling: Play starts both at 0.
        XCTAssertNil(RemediaDecisionFunnel.landing(of: media("tiny", runtime: 5_700, offset: 57), for: tonight))
        let tiny = try XCTUnwrap(RemediaDecisionFunnel.landing(of: media("tiny", runtime: 4_500, offset: 45), for: tonight))
        XCTAssertNil(tiny.resumeAt)
        XCTAssertEqual(tiny.at, at(5, 21, 55))
        XCTAssertNil(RemediaDecisionFunnel.landing(of: media("end", runtime: 5_700, offset: 5_400), for: tonight))
    }

    func testNoFinishTimeIsPromisedWithoutAKnownRemainingDuration() {
        for runtime: TimeInterval? in [nil, 0, -5, .infinity, .nan] {
            XCTAssertNil(RemediaDecisionFunnel.landing(of: media("x", runtime: runtime), for: tonight))
        }
        XCTAssertNil(RemediaDecisionFunnel.landing(of: media("played", runtime: 600, played: true), for: tonight))
    }

    func testADeadlineAfterMidnightIsCheckedAsADate() throws {
        let late = RemediaDecisionFunnel.Deadline(now: at(5, 23, 30), by: at(6, 1, 0))
        let ok = try XCTUnwrap(RemediaDecisionFunnel.landing(of: media("ok", runtime: 4_500), for: late))
        XCTAssertEqual(ok.at, at(6, 0, 45))
        XCTAssertNil(RemediaDecisionFunnel.landing(of: media("over", runtime: 6_000), for: late))
        let newYear = RemediaDecisionFunnel.Deadline(now: at(31, 23, 50), by: utc.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 1))!)
        XCTAssertNotNil(RemediaDecisionFunnel.landing(of: media("ok", runtime: 4_200), for: newYear))
    }

    func testTheTimesOfferedAreTheNextFourWholeHoursAtLeastAnHourAway() {
        XCTAssertEqual(RemediaDecisionFunnel.deadlines(from: at(5, 20, 40), calendar: utc),
                       [at(5, 22, 0), at(5, 23, 0), at(6, 0, 0), at(6, 1, 0)])
        XCTAssertEqual(RemediaDecisionFunnel.deadlines(from: at(5, 20, 0), calendar: utc).first, at(5, 21, 0))
        XCTAssertEqual(RemediaDecisionFunnel.deadlines(from: at(5, 20, 0), calendar: utc).count, 4)
        XCTAssertEqual(RemediaDecisionFunnel.deadlines(from: at(5, 23, 20), calendar: utc).first, at(6, 1, 0))
    }

    func testUnderADeadlineAFilmLeftPartWayIsACandidateAndAPlayedOneIsNot() {
        let titles = [title("part", runtime: 5_700, offset: 1_200), title("fresh", runtime: 4_500),
                      title("long", runtime: 5_700), title("played", runtime: 3_000, played: true)]
        let choices = RemediaDecisionFunnel.Choices(kind: .movie, deadline: tonight)
        let found = RemediaDecisionFunnel.candidates(titles, for: choices, seed: 1)
        XCTAssertEqual(Set(found.map(\.item.ref.itemID)), ["part", "fresh"])
        // Without a deadline a film left part way is still Continue Watching's.
        let plain = RemediaDecisionFunnel.candidates(titles, for: .init(kind: .movie, minutes: 120), seed: 1)
        XCTAssertFalse(plain.map(\.item.ref.itemID).contains("part"))
    }

    func testPicksUnderADeadlineCarryWhereTheyEndAndWhereTheyStart() async throws {
        let choices = RemediaDecisionFunnel.Choices(kind: .movie, deadline: tonight)
        let search = RemediaFunnelSearch(titles: [title("part", runtime: 5_700, offset: 1_200), title("fresh", runtime: 4_500)],
                                       choices: choices, seed: 1) { _ in [] }
        let picks = try await search.next().picks
        let part = try XCTUnwrap(picks.first { $0.playable.ref.itemID == "part" })
        XCTAssertEqual(part.landing?.resumeAt, 1_200)
        XCTAssertEqual(part.landing?.at, at(5, 21, 55))
        XCTAssertNil(try XCTUnwrap(picks.first { $0.playable.ref.itemID == "fresh" }).landing?.resumeAt)
    }

    func testAShowUnderADeadlineIsTimedByItsPlayableEpisodeAndNothingFittingIsEmpty() async throws {
        let pilot = [media("pilot", kind: .episode, runtime: 2_700, episode: 1), media("two", kind: .episode, runtime: 600, episode: 2)]
        let fits = RemediaFunnelSearch(titles: [title("show", kind: .show)],
                                     choices: .init(kind: .show, deadline: tonight), seed: 1) { _ in pilot }
        let batch = try await fits.next()
        XCTAssertEqual(batch.picks.first?.landing?.at, at(5, 21, 25))
        let tight = RemediaDecisionFunnel.Deadline(now: at(5, 20, 40), by: at(5, 21, 0))
        let none = RemediaFunnelSearch(titles: [title("show", kind: .show)],
                                     choices: .init(kind: .show, deadline: tight), seed: 1) { _ in pilot }
        let empty = try await none.next()
        XCTAssertTrue(empty.picks.isEmpty)
        XCTAssertFalse(empty.hasMore)
        let unknown = RemediaFunnelSearch(titles: [title("show", kind: .show)],
                                        choices: .init(kind: .show, deadline: tonight), seed: 1) { _ in [self.media("p", kind: .episode, runtime: nil)] }
        let nothing = try await unknown.next()
        XCTAssertTrue(nothing.picks.isEmpty)
    }

    func testPlayStartsWhereTheEstimateCountedFrom() {
        let part = media("part", runtime: 5_700, offset: 1_200), fresh = media("fresh", runtime: 4_500)
        func pick(_ item: MediaItem) -> RemediaDecisionFunnel.Pick {
            .init(title: title(item.ref.itemID), playable: item, landing: RemediaDecisionFunnel.landing(of: item, for: tonight))
        }
        XCTAssertEqual(RemediaDecisionFunnel.start(of: pick(part)).offset, 1_200)
        XCTAssertFalse(RemediaDecisionFunnel.start(of: pick(part)).fromBeginning)
        XCTAssertTrue(RemediaDecisionFunnel.start(of: pick(fresh)).fromBeginning)
        XCTAssertNil(RemediaDecisionFunnel.start(of: pick(fresh)).offset)
        // No deadline: the pick is played as before.
        let plain = RemediaDecisionFunnel.start(of: .init(title: title("x"), playable: fresh))
        XCTAssertFalse(plain.fromBeginning)
        XCTAssertNil(plain.offset)
    }

    func testTheFinishLineIsThePauseScreensOwnLineCountedFromTheResumePoint() throws {
        let part = media("part", runtime: 5_700, offset: 1_200)
        let pick = RemediaDecisionFunnel.Pick(title: title("part", runtime: 5_700, offset: 1_200), playable: part,
                                              landing: RemediaDecisionFunnel.landing(of: part, for: tonight))
        XCTAssertEqual(RemediaDecisionFunnel.finishLine(for: pick, deadline: tonight),
                       PauseScreenText.timeLine(position: 1_200, duration: 5_700, now: tonight.now))
    }

    @MainActor private final class Connection { var offline = true }

    private func title(_ id: String, kind: MediaKind = .movie, runtime: TimeInterval? = 5_000,
                       rating: Double? = 8, played: Bool = false, offset: TimeInterval = 0,
                       genres: [String] = [], externalIDs: [String: String]? = nil) -> RemediaNetworkTitle {
        .init(item: media(id, kind: kind, runtime: runtime, played: played, offset: offset,
                          genres: genres, externalIDs: externalIDs), studios: [], added: nil, rating: rating)
    }

    private func media(_ id: String, kind: MediaKind = .movie, runtime: TimeInterval? = 5_000,
                       played: Bool = false, offset: TimeInterval = 0, season: Int = 1, episode: Int = 1,
                       genres: [String] = [], externalIDs: [String: String]? = nil) -> MediaItem {
        MediaItem(ref: .init(providerID: "jellyfin:test", itemID: id), kind: kind,
                  title: id, sortTitle: nil, overview: nil, year: nil, runtime: runtime,
                  parentRef: nil, grandparentRef: nil, episodeNumber: episode, seasonNumber: season,
                  childProgress: nil, userState: .init(isPlayed: played, viewOffset: offset, isFavorite: false, lastViewedAt: nil),
                  artwork: .init(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil, genres: genres, externalIDs: externalIDs)
    }
}
