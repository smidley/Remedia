// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSpoilerSafeTests.swift
//  RemediaTests
//
//  Spoiler-safe episodes: which episodes are held back (unwatched and in progress, never watched),
//  that a reveal changes nothing of the watch state, that the preference is each profile's own, and
//  what a held-back card says and shows.
//

import TVUIKit
import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaSpoilerSafeTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let seasonPoster = URL(string: "http://127.0.0.1:1/season.png")!
    private let showBackdrop = URL(string: "http://127.0.0.1:1/show-backdrop.png")!
    private let still = URL(string: "http://127.0.0.1:1/still.png")!

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: RemediaSpoilerSafe.key)
        UserDefaults.standard.removeObject(forKey: RemediaProfiles.scoped(RemediaSpoilerSafe.key))
        UserDefaults.standard.removeObject(forKey: RemediaProfiles.scopeKey)
        super.tearDown()
    }

    private func episode(_ id: String = "e7", number: Int = 7, title: String = "The Reveal", overview: String? = "He is the killer.",
                         watched: Bool = false, offset: TimeInterval = 0, seasonArt: Bool = true) -> MediaItem {
        let ref = { MediaItemRef(providerID: "jellyfin:srv", itemID: $0) }
        return MediaItem(
            ref: ref(id), kind: .episode, title: title, sortTitle: nil, overview: overview, year: nil, runtime: 2400,
            parentRef: ref("s1"), grandparentRef: ref("show"), episodeNumber: number, seasonNumber: 1, childProgress: nil,
            userState: MediaUserState(isPlayed: watched, viewOffset: offset, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: still, logo: nil),
            parentArtwork: seasonArt ? MediaArtwork(poster: seasonPoster, backdrop: nil, thumbnail: seasonPoster, logo: nil) : nil,
            grandparentArtwork: MediaArtwork(poster: nil, backdrop: showBackdrop, thumbnail: nil, logo: nil))
    }

    // MARK: - Which episodes are held back

    func test_anUnwatchedEpisode_isHeldBack_whenSwitchedOn() {
        XCTAssertTrue(RemediaSpoilerSafe.conceals(episode(), revealed: [], isOn: true))
    }

    /// A resume point is not a watch: an episode in progress keeps its spoilers hidden.
    func test_anEpisodeInProgress_isHeldBack() {
        XCTAssertTrue(RemediaSpoilerSafe.conceals(episode(offset: 900), revealed: [], isOn: true))
    }

    func test_aWatchedEpisode_isNeverHeldBack_evenWhileItIsWatchedAgain() {
        XCTAssertFalse(RemediaSpoilerSafe.conceals(episode(watched: true), revealed: [], isOn: true))
        XCTAssertFalse(RemediaSpoilerSafe.conceals(episode(watched: true, offset: 900), revealed: [], isOn: true),
                       "a second viewing has nothing left to spoil")
    }

    func test_nothingIsHeldBack_whenSwitchedOff() {
        XCTAssertFalse(RemediaSpoilerSafe.conceals(episode(), revealed: [], isOn: false))
    }

    func test_aRevealedEpisode_isShown_andOnlyThatEpisode() {
        XCTAssertFalse(RemediaSpoilerSafe.conceals(episode("e7"), revealed: ["e7"], isOn: true))
        XCTAssertTrue(RemediaSpoilerSafe.conceals(episode("e8"), revealed: ["e7"], isOn: true))
    }

    /// Only an episode has a plot to give away: a film or a show is never held back.
    func test_onlyEpisodesAreHeldBack() {
        var film = episode()
        film = MediaItem(ref: film.ref, kind: .movie, title: "F", sortTitle: nil, overview: nil, year: nil, runtime: 1,
                         parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                         userState: film.userState, artwork: film.artwork, parentArtwork: nil, grandparentArtwork: nil)
        XCTAssertFalse(RemediaSpoilerSafe.conceals(film, revealed: [], isOn: true))
    }

    // MARK: - The artwork

    /// One rule for every place that stands in for the still: the series' wide picture, else the season's own wide
    /// or thumbnail picture, else the season's poster, else the show's poster. Never the episode's still.
    func test_theStandIn_isTheSeriesWidePicture_thenTheSeasonsOwn_thenPosters() {
        let seasonBackdrop = URL(string: "http://127.0.0.1:1/season-backdrop.png")!
        let seasonThumb = URL(string: "http://127.0.0.1:1/season-thumb.png")!
        let showPoster = URL(string: "http://127.0.0.1:1/show-poster.png")!
        func make(show: MediaArtwork?, season: MediaArtwork?) -> MediaItem {
            let base = episode()
            return MediaItem(ref: base.ref, kind: .episode, title: base.title, sortTitle: nil, overview: nil, year: nil, runtime: 2400,
                             parentRef: base.parentRef, grandparentRef: base.grandparentRef, episodeNumber: 7, seasonNumber: 1,
                             childProgress: nil, userState: base.userState, artwork: base.artwork,
                             parentArtwork: season, grandparentArtwork: show)
        }
        let all = MediaArtwork(poster: showPoster, backdrop: showBackdrop, thumbnail: nil, logo: nil)
        let seasonAll = MediaArtwork(poster: seasonPoster, backdrop: seasonBackdrop, thumbnail: seasonThumb, logo: nil)
        XCTAssertEqual(RemediaSpoilerSafe.art(of: make(show: all, season: seasonAll)), showBackdrop, "the series' wide picture first")
        XCTAssertEqual(RemediaSpoilerSafe.art(of: episode()), showBackdrop, "not the season's poster")
        let noShowWide = MediaArtwork(poster: showPoster, backdrop: nil, thumbnail: nil, logo: nil)
        XCTAssertEqual(RemediaSpoilerSafe.art(of: make(show: noShowWide, season: seasonAll)), seasonBackdrop)
        let seasonThumbOnly = MediaArtwork(poster: seasonPoster, backdrop: nil, thumbnail: seasonThumb, logo: nil)
        XCTAssertEqual(RemediaSpoilerSafe.art(of: make(show: noShowWide, season: seasonThumbOnly)), seasonThumb)
        let seasonPosterOnly = MediaArtwork(poster: seasonPoster, backdrop: nil, thumbnail: nil, logo: nil)
        XCTAssertEqual(RemediaSpoilerSafe.art(of: make(show: noShowWide, season: seasonPosterOnly)), seasonPoster)
        XCTAssertEqual(RemediaSpoilerSafe.art(of: make(show: noShowWide, season: nil)), showPoster)
        XCTAssertNil(RemediaSpoilerSafe.art(of: make(show: nil, season: nil)), "never the episode's own still")
    }

    // MARK: - The preference is each profile's own

    func test_thePreference_isOffAsTheAppComes_andKeptForTheProfileWatching() {
        XCTAssertFalse(RemediaSpoilerSafe.isOn())
        RemediaSpoilerSafe.set(true)
        XCTAssertTrue(RemediaSpoilerSafe.isOn())
        // Another profile of the Apple TV has its own.
        UserDefaults.standard.set("other-user", forKey: RemediaProfiles.scopeKey)
        XCTAssertFalse(RemediaSpoilerSafe.isOn(), "a profile's choice is not another's")
        RemediaSpoilerSafe.set(true)
        UserDefaults.standard.removeObject(forKey: RemediaProfiles.scopeKey)
        RemediaSpoilerSafe.set(false)
        XCTAssertFalse(RemediaSpoilerSafe.isOn())
        UserDefaults.standard.set("other-user", forKey: RemediaProfiles.scopeKey)
        XCTAssertTrue(RemediaSpoilerSafe.isOn(), "switching the first profile off leaves the other on")
    }

    // MARK: - The menu

    func test_theMenu_offersReveal_inPlaceOfMoreInfo_forAHeldBackEpisode() {
        var revealed = 0
        let sections = [[TileMenuAction(title: "Watch from Beginning", systemImage: "x") {},
                         TileMenuAction(title: "More Info", systemImage: "info.circle") {}]]
        let held = RemediaSpoilerSafe.menu(sections, concealed: true, reveal: { revealed += 1 }, hide: { XCTFail("not shown yet") })
        XCTAssertEqual(held[0].map(\.title), [String(localized: "Watch from Beginning"), String(localized: "Reveal Episode")])
        held[0][1].handler()
        XCTAssertEqual(revealed, 1)

        let open = RemediaSpoilerSafe.menu(sections, concealed: false, reveal: { revealed += 1 }, hide: nil)
        XCTAssertEqual(open[0].map(\.title), [String(localized: "Watch from Beginning"), String(localized: "More Info")])
    }

    func test_theMenu_ofARevealedEpisode_offersHide_afterMoreInfo() {
        var hidden = 0
        let sections = [[TileMenuAction(title: "Watch from Beginning", systemImage: "x") {},
                         TileMenuAction(title: "More Info", systemImage: "info.circle") {}],
                        [TileMenuAction(title: "Mark as Watched", systemImage: "eye") {}]]
        let shown = RemediaSpoilerSafe.menu(sections, concealed: false, reveal: {}, hide: { hidden += 1 })
        XCTAssertEqual(shown[0].map(\.title), [String(localized: "Watch from Beginning"), String(localized: "More Info"), String(localized: "Hide Episode")])
        XCTAssertEqual(shown[1].count, 1, "the other group is as it was")
        shown[0][2].handler()
        XCTAssertEqual(hidden, 1)
    }

    // MARK: - The card on the season line

    private func card(_ item: MediaItem, on: Bool, revealed: Bool = false,
                      point: RemediaSeasonProgress.Point = .init()) -> RemediaEpisodeCardCell {
        let cell = RemediaEpisodeCardCell(frame: CGRect(origin: .zero, size: RemediaSeasonTimeline.cellSize))
        cell.configure(episode: item, point: point, concealed: RemediaSpoilerSafe.conceals(item, revealed: revealed ? [item.ref.itemID] : [], isOn: on))
        cell.layoutIfNeeded()
        return cell
    }

    private func texts(in view: UIView) -> [String] {
        ((view as? UILabel).flatMap { $0.isHidden ? nil : $0.text }.map { [$0] } ?? []) + view.subviews.flatMap { texts(in: $0) }
    }

    func test_aHeldBackCard_saysTheEpisodesNumber_andNothingOfItsTitle() {
        let cell = card(episode(), on: true)
        XCTAssertEqual(texts(in: cell), [String(localized: "Episode \(7)")])
    }

    /// What VoiceOver reads is the card's own label: it has the number and not the title.
    func test_aHeldBackCards_voiceOverLabel_hasNoTitle() throws {
        let cell = card(episode(), on: true)
        let element = try XCTUnwrap(descendants(TVCardView.self, in: cell).first)
        let said = (element.accessibilityLabel ?? "") + " " + (element.accessibilityValue ?? "") + " " + (element.accessibilityHint ?? "")
        XCTAssertFalse(said.contains("The Reveal"), "the title is not spoken: \(said)")
        XCTAssertTrue(said.contains("7"))
    }

    func test_aCardThatIsNotHeldBack_saysItsTitle() throws {
        let cell = card(episode(), on: false)
        XCTAssertTrue(texts(in: cell).contains("The Reveal"))
        let element = try XCTUnwrap(descendants(TVCardView.self, in: cell).first)
        XCTAssertTrue((element.accessibilityLabel ?? "").contains("The Reveal"))
    }

    /// A card in progress keeps what says so: its stretch of the season line, filled as far as it was seen.
    func test_aHeldBackCardInProgress_keepsItsResumeAffordance() throws {
        let item = episode(offset: 1200)
        let point = RemediaSeasonProgress.Point(isWatched: false, isNext: true, reached: 0.5, startsLine: true, endsLine: true)
        let cell = card(item, on: true, point: point)
        let play = descendants(UIImageView.self, in: cell).filter { !$0.isHidden && $0.image != nil && $0.bounds.width == 64 }
        XCTAssertFalse(play.isEmpty, "the play mark of the episode up next stays")
        XCTAssertEqual(texts(in: cell), [String(localized: "Episode \(7)")])
        XCTAssertEqual(try XCTUnwrap(descendants(TVCardView.self, in: cell).first).accessibilityValue, String(localized: "Up Next"))
    }

    func test_revealingAnEpisode_changesNothingOfItsWatchState() {
        let item = episode(offset: 1200)
        let before = item.userState
        _ = RemediaSpoilerSafe.conceals(item, revealed: [item.ref.itemID], isOn: true)
        XCTAssertEqual(item.userState, before)
        let cell = card(item, on: true, revealed: true)
        XCTAssertTrue(texts(in: cell).contains("The Reveal"), "a revealed card shows the title")
    }

    private func descendants<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        ((root as? T).map { [$0] } ?? []) + root.subviews.flatMap { descendants(type, in: $0) }
    }

    // MARK: - On the show page

    private func cards(in root: UIView) -> [RemediaEpisodeCardCell] {
        ((root as? RemediaEpisodeCardCell).map { [$0] } ?? []) + root.subviews.flatMap { cards(in: $0) }
    }

    /// The page's rail: a watched, an in-progress and an untouched episode. With the preference on the last two
    /// hold their spoilers back; Reveal Episode shows the untouched one and leaves every watch state as it was.
    func test_theShowPage_holdsBackWhatIsNotWatched_andARevealShowsThatOneAlone() throws {
        RemediaSpoilerSafe.set(true)
        let ref = { MediaItemRef(providerID: "stub", itemID: $0) }
        func item(_ id: String, _ n: Int, watched: Bool = false, offset: TimeInterval = 0) -> MediaItem {
            MediaItem(ref: ref(id), kind: .episode, title: "Title \(n)", sortTitle: nil, overview: "Plot \(n)", year: nil, runtime: 2400,
                      parentRef: ref("s1"), grandparentRef: ref("show"), episodeNumber: n, seasonNumber: 1, childProgress: nil,
                      userState: MediaUserState(isPlayed: watched, viewOffset: offset, isFavorite: false, lastViewedAt: nil),
                      artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                      parentArtwork: nil, grandparentArtwork: nil)
        }
        let show = MediaItem(ref: ref("show"), kind: .show, title: "Show", sortTitle: nil, overview: nil, year: nil, runtime: nil,
                             parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                             userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                             artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                             parentArtwork: nil, grandparentArtwork: nil)
        let episodes = [item("e1", 1, watched: true), item("e2", 2, offset: 900), item("e3", 3)]
        let stub = StubMediaProvider()
        stub.episodesByShow["show"] = episodes
        MediaProviderRegistry.shared.register(stub)
        defer { MediaProviderRegistry.shared.unregister(providerID: stub.id) }

        let window = UIWindow()
        window.frame = screen
        let view = BelowFoldCollectionView(frame: screen)
        window.addSubview(view)
        window.isHidden = false
        let applied = expectation(description: "episodes applied")
        view.configureEpisodesOnly(item: show)
        view.onEpisodesApplied = { applied.fulfill() }
        wait(for: [applied], timeout: 3)
        view.layoutIfNeeded()

        func standing() -> [String: Bool] {
            Dictionary(cards(in: view).compactMap { cell in cell.episodeID.map { ($0, cell.isConcealed) } }, uniquingKeysWith: { a, _ in a })
        }
        XCTAssertEqual(standing(), ["e1": false, "e2": true, "e3": true])

        view.remediaReveal(episodes[2])
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        XCTAssertEqual(standing(), ["e1": false, "e2": true, "e3": false], "the revealed episode alone")
        XCTAssertEqual(episodes.map(\.userState.isPlayed), [true, false, false], "and no watch state is changed by it")
        XCTAssertTrue(view.remediaConceals(episodes[1]))
        XCTAssertFalse(view.remediaConceals(episodes[2]))

        XCTAssertTrue(view.remediaProtects(episodes[2]), "a revealed episode is still one the rule protects")
        XCTAssertFalse(view.remediaProtects(episodes[0]), "a watched episode is not protected, so it cannot be hidden")
        view.remediaHide(episodes[2])
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        XCTAssertEqual(standing(), ["e1": false, "e2": true, "e3": true], "hidden again, that one alone")
        XCTAssertEqual(episodes.map(\.userState.isPlayed), [true, false, false], "and no watch state is changed by it")
        view.remediaHide(episodes[0])
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        XCTAssertEqual(standing()["e1"], false, "a watched episode is never hidden")
    }

    /// The Up Next card names an episode nobody has watched by its number alone.
    func test_theUpNextCard_keepsAnUnwatchedEpisodesTitleOffItsFace() {
        var next = TitleMetadata()
        next.ratingKey = "next"
        next.type = "episode"
        next.grandparentTitle = "Clock Show"
        next.parentIndex = 1
        next.index = 2
        next.title = "Secret Title"
        func words() -> [String] {
            let host = UIView(frame: screen)
            let card = PostVideoOverlayView()
            host.addSubview(card)
            card.configure(nextEpisode: next, errorMessage: nil)
            host.layoutIfNeeded()
            func labels(_ view: UIView) -> [UILabel] { (view as? UILabel).map { [$0] } ?? [] + view.subviews.flatMap(labels) }
            return labels(card).filter { !$0.isHidden }.compactMap(\.text)
        }
        XCTAssertTrue(words().contains("Secret Title"), "off, the card names the episode")
        RemediaSpoilerSafe.set(true)
        let held = words()
        XCTAssertFalse(held.contains("Secret Title"), "the title is on the card: \(held)")
        XCTAssertTrue(held.contains("S01E02"), "its number stays: \(held)")
        next.viewCount = 1
        next.ratingKey = "next2"
        XCTAssertTrue(words().contains("Secret Title"), "watched, the card names it")
    }
}
