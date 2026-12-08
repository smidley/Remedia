// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  ShowSubtitleIntentTests.swift
//  RemediaTests
//
//  A subtitle pick in an episode is remembered for its show; a show with no pick of its own,
//  a film and anything else read and write the one global intent.
//

import XCTest
@testable import Remedia

@MainActor
final class ShowSubtitleIntentTests: XCTestCase {

    private var suiteName: String!
    private var testDefaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "ShowSubtitleIntentTests.\(UUID().uuidString)"
        testDefaults = UserDefaults(suiteName: suiteName)!
        TrackIntentStore.defaults = testDefaults
        TrackIntentStore.resetAll()
    }

    override func tearDown() {
        testDefaults.removePersistentDomain(forName: suiteName)
        TrackIntentStore.defaults = .standard
        super.tearDown()
    }

    private let spanish = SubtitleIntent.track(language: "spa", forced: false, hearingImpaired: false, codec: "srt")
    private let english = SubtitleIntent.track(language: "eng", forced: false, hearingImpaired: false, codec: nil)

    func test_anEpisode_isKeyedByItsShow_andAFilmByNothing() {
        let episode = JellyfinFixtures.mediaItem("ep-1", kind: .episode, grandparent: "show-1")
        XCTAssertEqual(TrackIntentStore.subtitleShow(of: episode), "show-1")
        XCTAssertNil(TrackIntentStore.subtitleShow(of: JellyfinFixtures.mediaItem("film-1", kind: .movie)))
        XCTAssertNil(TrackIntentStore.subtitleShow(of: JellyfinFixtures.mediaItem("ep-2", kind: .episode)),
                     "an episode whose show is not known uses the global intent")
    }

    func test_aShowsPick_isItsOwn_andLeavesTheGlobalAndOtherShowsAlone() {
        TrackIntentStore.subtitleIntent = english
        TrackIntentStore.setSubtitleIntent(spanish, forShow: "show-1")

        XCTAssertEqual(TrackIntentStore.effectiveSubtitleIntent(forShow: "show-1"), spanish)
        XCTAssertEqual(TrackIntentStore.subtitleIntent, english, "an episode's pick does not reach the global intent")
        XCTAssertEqual(TrackIntentStore.effectiveSubtitleIntent(forShow: "show-2"), english,
                       "a show with no pick of its own reads the global intent")
        XCTAssertEqual(TrackIntentStore.effectiveSubtitleIntent(forShow: nil), english)
    }

    func test_noShow_readsAndWritesTheGlobalIntent() {
        TrackIntentStore.setSubtitleIntent(.off, forShow: nil)
        XCTAssertEqual(TrackIntentStore.subtitleIntent, .off)
        XCTAssertEqual(TrackIntentStore.effectiveSubtitleIntent(forShow: nil), .off)
    }

    func test_aShowsOff_isKeptAsOff() {
        TrackIntentStore.subtitleIntent = english
        TrackIntentStore.setSubtitleIntent(.off, forShow: "show-1")
        XCTAssertEqual(TrackIntentStore.effectiveSubtitleIntent(forShow: "show-1"), .off)
        XCTAssertEqual(TrackIntentStore.subtitleIntent(forShow: "show-1"), .off)
    }

    func test_storedIntent_forAShow_fallsBackToTheGlobalStoredOne() {
        XCTAssertNil(TrackIntentStore.subtitleIntent(forShow: "show-1"))
        TrackIntentStore.subtitleIntent = english
        XCTAssertEqual(TrackIntentStore.subtitleIntent(forShow: "show-1"), english)
    }

    func test_showsAreKeptInOneValue_andTheOldestGivesWayPastTheCap() {
        for i in 0...TrackIntentStore.showsKept {
            TrackIntentStore.setSubtitleIntent(spanish, forShow: "show-\(i)")
        }
        XCTAssertNil(TrackIntentStore.subtitleIntent(forShow: "show-0"), "the oldest show gave way")
        XCTAssertEqual(TrackIntentStore.subtitleIntent(forShow: "show-1"), spanish)
        XCTAssertEqual(TrackIntentStore.subtitleIntent(forShow: "show-\(TrackIntentStore.showsKept)"), spanish)
        let keys = testDefaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("trackIntent.") }
        XCTAssertEqual(Set(keys), ["trackIntent.migratedFromLegacy", "trackIntent.subtitleByShow"],
                       "every show is in one stored value, not a key each")
        XCTAssertTrue(testDefaults.object(forKey: "trackIntent.subtitleByShow") is Data,
                      "a sent log's settings pass Data over")
    }

    func test_aShowPickedAgain_isTheNewest_andKeptPastTheCap() {
        TrackIntentStore.setSubtitleIntent(spanish, forShow: "show-0")
        for i in 1..<TrackIntentStore.showsKept {
            TrackIntentStore.setSubtitleIntent(english, forShow: "show-\(i)")
        }
        TrackIntentStore.setSubtitleIntent(.off, forShow: "show-0")
        TrackIntentStore.setSubtitleIntent(english, forShow: "show-new")
        XCTAssertEqual(TrackIntentStore.subtitleIntent(forShow: "show-0"), .off)
        XCTAssertNil(TrackIntentStore.subtitleIntent(forShow: "show-1"))
    }

    func test_captionsAlwaysOn_stillLeadsWithTheShowsLanguage() {
        TrackIntentStore.setSubtitleIntent(spanish, forShow: "show-1")
        XCTAssertEqual(TrackIntentStore.effectiveSubtitleIntent(stored: TrackIntentStore.subtitleIntent(forShow: "show-1"),
                                                                captionsAlwaysOn: true),
                       .track(language: "spa", forced: false, hearingImpaired: true, codec: nil))
    }

    // MARK: - The player

    private func player(for item: MediaItem) -> UniversalPlayerViewModel {
        let server = StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin)
        let file = MediaSource(id: "a", container: "mkv", duration: 40, bitrate: nil, fileSize: nil, fileName: nil,
                               versionName: nil, videoResolution: "sd", videoTracks: [], audioTracks: [],
                               subtitleTracks: [], streamKind: .directPlay, streamURL: URL(string: "http://127.0.0.1:9/a.mkv")!)
        let detail = MediaItemDetail(item: item, tagline: nil, genres: [], studios: [], cast: [], directors: [],
                                     writers: [], chapters: [], mediaSources: [file], trailerURL: nil,
                                     contentRating: nil, nextEpisode: nil, collections: [])
        let playback = ProviderPlayback(
            provider: server, item: item, detail: detail,
            stream: StreamInfo(source: file, playSessionID: "session", trackInfoAvailable: true),
            extras: PlaybackExtras())
        return UniversalPlayerViewModel(providerPlayback: playback, startOffset: nil)
    }

    func test_anOffPickedInAnEpisode_isSavedForItsShowOnly() {
        TrackIntentStore.subtitleIntent = english
        let player = player(for: JellyfinFixtures.mediaItem("ep-1", kind: .episode, grandparent: "show-1"))

        player.selectSubtitleTrack(id: nil)

        XCTAssertEqual(TrackIntentStore.subtitleIntent(forShow: "show-1"), .off)
        XCTAssertEqual(TrackIntentStore.subtitleIntent, english, "the global intent is untouched by an episode's pick")
    }

    func test_anOffPickedInAFilm_isSavedGlobally() {
        TrackIntentStore.subtitleIntent = english
        let player = player(for: JellyfinFixtures.mediaItem("film-1", kind: .movie))

        player.selectSubtitleTrack(id: nil)

        XCTAssertEqual(TrackIntentStore.subtitleIntent, .off)
    }
}
