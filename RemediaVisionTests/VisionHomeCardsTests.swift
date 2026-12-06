// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

/// Continue Watching's line, the year's cards and the holiday's More card, as the Apple TV has them.
@MainActor
final class VisionHomeCardsTests: XCTestCase {
    private func title(_ kind: MediaKind, id: String = UUID().uuidString, runtime: TimeInterval?, position: TimeInterval,
                       backdrop: URL? = nil) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: "jellyfin:srv", itemID: id), kind: kind,
                  title: kind == .episode ? "An Episode" : kind == .show ? "A Show" : "A Film", sortTitle: nil, overview: nil, year: 2001,
                  runtime: runtime, parentRef: nil, grandparentRef: nil, seriesTitle: kind == .episode ? "A Show" : nil,
                  episodeNumber: kind == .episode ? 2 : nil, seasonNumber: kind == .episode ? 1 : nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: position, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: nil, backdrop: backdrop, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil)
    }

    // MARK: - Continue Watching's line

    func test_continueWatchingLine_saysNext_forAnEpisodeNotStarted_andWhatIsLeft_forATitleWithAPosition() {
        XCTAssertEqual(VisionContinueCard.line(of: title(.episode, runtime: 45 * 60, position: 0)), "Next · S1, E2")
        XCTAssertEqual(VisionContinueCard.line(of: title(.episode, runtime: 45 * 60, position: 10 * 60)), "S1, E2 · 35m left")
        XCTAssertEqual(VisionContinueCard.line(of: title(.movie, runtime: 115 * 60, position: 36 * 60)), "1h 19m left")
    }

    func test_continueWatchingCard_saysItsLine_toVoiceOver() {
        let next = VisionContinueCard.spoken(title(.episode, runtime: 45 * 60, position: 0), inContinueWatching: true)
        XCTAssertEqual(next.label, "A Show, Next · S1, E2")
        XCTAssertEqual(next.value, "")
        let film = VisionContinueCard.spoken(title(.movie, runtime: 115 * 60, position: 36 * 60), inContinueWatching: true)
        XCTAssertEqual(film.label, "A Film, 1h 19m left")
        XCTAssertEqual(film.value, "", "the line says what is left: it is not said twice")
        let elsewhere = VisionContinueCard.spoken(title(.episode, runtime: 45 * 60, position: 0), inContinueWatching: false)
        XCTAssertEqual(elsewhere.label, "A Show, S1, E2", "a card of another row is as it was")
    }

    func test_whosWatching_standsOnAnEmptyWindow() {
        XCTAssertEqual(VisionRootView.contentOpacity(asking: true), 0, "nothing of the page behind shows")
        XCTAssertEqual(VisionRootView.contentOpacity(asking: false), 1)
    }

    // MARK: - The year's cards

    private func summary(show: MediaItem?) -> RemediaYearSummary {
        RemediaYearSummary(year: 2026, movies: 48, episodes: 312, hours: 212,
                           kinds: [.init(key: "comedy", share: 34, picture: URL(string: "https://x/c.jpg")),
                                   .init(key: "drama", share: 22, picture: nil),
                                   .init(key: "scifi-fantasy", share: 15, picture: nil),
                                   .init(key: "thriller", share: 9, picture: nil)],
                           picture: nil, mood: .init(key: "feel-good", picture: URL(string: "https://x/m.jpg")),
                           show: show.map { .init(item: $0, episodes: 86) })
    }

    func test_yearCards_areTheTopKinds_theTopMood_andTheTopShow_eachOpeningItsPage() throws {
        let show = title(.show, id: "show", runtime: nil, position: 0, backdrop: URL(string: "https://x/s.jpg"))
        let cards = VisionYearCards.row(of: summary(show: show), providerID: "jellyfin:srv")
        XCTAssertEqual(cards.map(\.name), ["Comedy", "Drama", "Sci-Fi & Fantasy", "Feel-Good", "A Show"])
        XCTAssertEqual(cards.map(\.line), ["34% of your year", "22% of your year", "15% of your year", "Your top mood",
                                           "Your top show · 86 episodes"])
        XCTAssertEqual(cards[0].picture, URL(string: "https://x/c.jpg"))
        XCTAssertEqual(cards[3].picture, URL(string: "https://x/m.jpg"))
        XCTAssertEqual(cards[4].picture, URL(string: "https://x/s.jpg"))
        let comedy = try XCTUnwrap(RemediaGenres.genre(key: "comedy"))
        XCTAssertEqual(cards[0].route, .wayIn(.genre(comedy), providerID: "jellyfin:srv"))
        XCTAssertEqual(cards[3].route, .wayIn(.mood(try XCTUnwrap(RemediaMoods.mood(key: "feel-good"))), providerID: "jellyfin:srv"))
        XCTAssertEqual(cards[4].route, .detail(show))
        // The large card opens the top kind's page.
        XCTAssertEqual(VisionYearCards.large(of: summary(show: nil), providerID: "jellyfin:srv"), .wayIn(.genre(comedy), providerID: "jellyfin:srv"))
        XCTAssertEqual(VisionYearCards.row(of: summary(show: nil), providerID: "p").count, 4, "no show, no show card")
        // With the server gone no page of a server is opened: a kind's and the mood's card, and the large card, go nowhere.
        XCTAssertNil(VisionYearCards.large(of: summary(show: show), providerID: ""))
        XCTAssertEqual(VisionYearCards.row(of: summary(show: show), providerID: "").map(\.route), [nil, nil, nil, nil, .detail(show)])
    }

    // MARK: - The holiday's More card

    func test_holiday_keepsItsMoreCard_lastInTheRow_andMoreOpensTheHolidaysPage() throws {
        let christmas = RemediaSeasons.christmas
        let film = title(.movie, id: "film", runtime: 6000, position: 0)
        let other = title(.movie, id: "other", runtime: 6000, position: 0)
        let more = RemediaSeasons.more(of: christmas)
        let holiday = try XCTUnwrap(VisionHomeExtras.holiday(christmas, featuring: [film, other, more]))
        XCTAssertEqual(holiday.large?.ref, film.ref)
        XCTAssertEqual(holiday.row.map { $0.ref }, [other.ref, more.ref])
        XCTAssertEqual(VisionHomeExtras.route(ofMore: more, providerID: "jellyfin:srv"), .season(christmas, providerID: "jellyfin:srv"))
        XCTAssertNil(VisionHomeExtras.route(ofMore: film, providerID: "jellyfin:srv"))
        XCTAssertNil(VisionHomeExtras.route(ofMore: more, providerID: ""), "with the server gone, More opens nothing")
        // A holiday with no film has its row alone; one with only a More card has no section.
        let show = title(.show, id: "show", runtime: nil, position: 0)
        XCTAssertNil(try XCTUnwrap(VisionHomeExtras.holiday(christmas, featuring: [show, more])).large)
        XCTAssertNil(VisionHomeExtras.holiday(christmas, featuring: [more]))
    }

    // MARK: - The holiday's page

    /// A read cut short by a newer one (a watch mark while the page reads) keeps none of its older
    /// marks, even when it lands after the newer one.
    func test_seasonPage_aCancelledRead_landingLate_leavesTheNewerReadsTitles() async {
        let loader = VisionSeasonPageLoader()
        let old = RemediaNetworkTitle(item: title(.movie, id: "old", runtime: 6000, position: 0), studios: [], added: nil, rating: nil)
        let new = RemediaNetworkTitle(item: title(.movie, id: "new", runtime: 6000, position: 0), studios: [], added: nil, rating: nil)
        var gate: CheckedContinuation<Void, Never>?
        let first = Task {
            await loader.load {
                await withCheckedContinuation { gate = $0 }
                return (titles: [old], episodes: [])
            }
        }
        while gate == nil { await Task.yield() }
        first.cancel()
        await loader.load { (titles: [new], episodes: []) }
        gate?.resume()
        await first.value
        XCTAssertEqual(loader.all?.titles.map(\.item.ref.itemID), ["new"])
    }
}
