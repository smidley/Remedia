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
