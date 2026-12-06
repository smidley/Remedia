// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

/// A backend that answers nothing: the filter's tests never reach the server.
@MainActor
private final class QuietBackend: PlayerBackend {
    func upNextPlayback(for item: TitleMetadata, quality: StreamingQuality?,
                        previous: PlaybackRequest?) async throws -> PlaybackRequest { throw MediaProviderError.notFound }
    func reloadedPlayback(of request: PlaybackRequest, quality: StreamingQuality, plan: StreamPlan?,
                          at time: TimeInterval, streams: TrackPicks?) async throws -> PlaybackRequest { request }
    func requestWithNewSubtitle(_ request: PlaybackRequest, known: Set<Int>,
                                at time: TimeInterval) async throws -> (request: PlaybackRequest, trackID: Int)? { nil }
    func reportProgress(for request: PlaybackRequest, time: TimeInterval, state: String) async -> String? { nil }
    func markWatched(_ request: PlaybackRequest) async {}
    func nextEpisode(after episode: TitleMetadata, in request: PlaybackRequest) async -> TitleMetadata? { nil }
    func stopTranscode(_ request: PlaybackRequest) async {}
    func openPlaySession(_ request: PlaybackRequest) async {}
    func selectStream(_ picks: TrackPicks, in request: PlaybackRequest) async {}
    func artworkURL(for item: TitleMetadata, kind: AppSession.ArtworkKind, width: Int, height: Int) -> URL? { nil }
    func imageURL(path: String?, width: Int, height: Int, serverID: String?) -> URL? { nil }
    func watchStateDidChange() async {}
}

@MainActor
final class VisionPlayerFilterTests: XCTestCase {
    private let filterKeys = [ContentFilterManager.Keys.enabled, ContentFilterManager.Keys.profanityStrength,
                              ContentFilterManager.Keys.customWords]
        + FilterCategory.userToggleable.map(\.enabledDefaultsKey)

    override func setUp() {
        super.setUp()
        filterKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        UserDefaults.standard.removeObject(forKey: VisionResumePrompt.key)
    }

    override func tearDown() {
        filterKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        UserDefaults.standard.removeObject(forKey: VisionResumePrompt.key)
        super.tearDown()
    }

    private func session() -> VisionPlayback {
        let request = PlaybackRequest(
            item: TitleMetadata(ratingKey: "m1", title: "Film"), url: URL(string: "http://127.0.0.1:9/film.mkv")!,
            headers: [:], markers: [], serverURL: "", token: "", quality: .original, plan: .original, sourceKbps: nil,
            mediaIndex: 0, transcodeSessionID: nil)
        return VisionPlayback(request: request, backend: QuietBackend())
    }

    private func line(_ text: String, from start: TimeInterval = 0.5, to end: TimeInterval = 3) -> AetherPlayer.SubtitleCue {
        AetherPlayer.SubtitleCue(id: 1, startTime: start, endTime: end, body: .text(text), placement: nil)
    }

    private func filtering() {
        UserDefaults.standard.set(true, forKey: ContentFilterManager.Keys.enabled)
    }

    // MARK: - The pause

    func test_theFilterButton_showsOnlyWhileFilteringIsOn() {
        let off = session()
        off.contentFilter.refreshSettings()
        XCTAssertFalse(off.offersFilterPause, "nobody who doesn't filter pays a button for it")
        off.end()

        filtering()
        let on = session()
        on.contentFilter.refreshSettings()
        XCTAssertTrue(on.offersFilterPause)
        on.end()
    }

    func test_aPause_stopsTheFilterForThisTitle_andTheNextTitleIsFilteredAgain() {
        filtering()
        let session = session()
        session.contentFilter.refreshSettings()
        session.filterCuesChanged([line("What the fuck")], at: 1)
        XCTAssertTrue(session.player.isMuted)

        session.setFilterPaused(true)
        XCTAssertFalse(session.player.isMuted, "a pause lets the line through at once")
        XCTAssertFalse(session.filterActs, "the button's glyph is outlined while paused")
        session.filterCuesChanged([line("What the fuck")], at: 1.5)
        XCTAssertFalse(session.player.isMuted)

        // The next title starts with the filter on again: the Settings switch was never touched.
        session.contentFilter.beginItem(ContentFilterItem(ratingKey: "m2"))
        XCTAssertFalse(session.contentFilter.isPaused)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: ContentFilterManager.Keys.enabled))
        session.filterCuesChanged([line("What the fuck")], at: 1)
        XCTAssertTrue(session.player.isMuted)
        session.end()
    }

    // MARK: - What the filter reads

    private func track(_ id: Int, _ language: String?, codec: String = "srt", forced: Bool = false) -> MediaTrack {
        MediaTrack(id: id, name: language ?? "Unknown", language: language, languageCode: language, codec: codec,
                   isForced: forced)
    }

    func test_theFilter_readsAnEnglishTrackUnseen_andSaysWhatItCannotRead() {
        let english = track(3, "eng"), spanish = track(4, "spa")
        func reading(enabled: Bool = true, paused: Bool = false, source: Bool = false,
                     tracks: [MediaTrack], shown: Int? = nil) -> VisionFilterReading {
            VisionFilterReading.of(enabled: enabled, paused: paused, readsText: true, hasLanguageSource: source,
                                   tracks: tracks, shown: shown)
        }

        // Subtitles off and an English track: read unseen, nothing to say.
        XCTAssertEqual(reading(tracks: [spanish, english]), VisionFilterReading(notice: nil, silent: 3))
        // A pause reads nothing; the notice stays as it was worked out.
        XCTAssertEqual(reading(paused: true, tracks: [english]), VisionFilterReading(notice: nil, silent: nil))
        // The title's own subtitle file is enough.
        XCTAssertEqual(reading(source: true, tracks: [english]), VisionFilterReading(notice: nil, silent: nil))
        // Another language on screen holds the engine's one selection.
        XCTAssertEqual(reading(tracks: [spanish, english], shown: 4),
                       VisionFilterReading(notice: String(localized: "Use English Subtitles"), silent: nil))
        // Nothing in English or unlabeled.
        XCTAssertEqual(reading(tracks: [spanish]),
                       VisionFilterReading(notice: String(localized: "No Readable Subtitles"), silent: nil))
        // An English track on screen is read as it shows.
        XCTAssertEqual(reading(tracks: [english], shown: 3), VisionFilterReading(notice: nil, silent: nil))
        // Off in Settings: neither.
        XCTAssertEqual(reading(enabled: false, tracks: [spanish]), VisionFilterReading(notice: nil, silent: nil))
    }

    /// The engine says which track it shows a main-queue turn later: a tick in between must take the
    /// pick as shown, or the unseen read would select its own track over it.
    func test_aPickedTrack_isShownAtOnce_beforeTheEngineSaysSo() {
        let saved = TrackIntentStore.subtitleIntent
        defer { TrackIntentStore.subtitleIntent = saved }
        let session = session()
        session.selectSubtitle(5)
        XCTAssertEqual(session.selectedSubtitleID, 5, "the unseen read sees the pick, not Off")
        session.selectSubtitle(nil)
        XCTAssertNil(session.selectedSubtitleID)
        session.end()
    }

    func test_aDelayedLine_isMutedWhenItShows() {
        filtering()
        let session = session()
        session.contentFilter.refreshSettings()
        session.player.subtitleDelay = 2
        session.filterCuesChanged([line("What the fuck")], at: 1)
        XCTAssertFalse(session.player.isMuted, "the line shows two seconds later")
        session.filterCuesChanged([line("What the fuck")], at: 3)
        XCTAssertTrue(session.player.isMuted)
        session.end()
    }

    // MARK: - Settings

    /// What Settings' Content Filtering page writes is what the player's filter reads.
    func test_whatTheSettingsPageWrites_reachesThePlayersFilter() {
        filtering()
        // Strong only: "damn" (mild) plays, "fuck" (strong) is muted.
        VisionContentFilterSettings.profanity = .strong
        UserDefaults.standard.set(false, forKey: FilterCategory.blasphemy.enabledDefaultsKey)
        ContentFilterManager.addCustomWord("shut up")
        let session = session()
        session.contentFilter.refreshSettings()

        session.filterCuesChanged([line("Damn it")], at: 1)
        XCTAssertFalse(session.player.isMuted, "under the strength")
        session.filterCuesChanged([line("Oh my God")], at: 1)
        XCTAssertFalse(session.player.isMuted, "Blasphemy is off")
        session.filterCuesChanged([line("Just shut up")], at: 1)
        XCTAssertTrue(session.player.isMuted, "the user's own words")
        session.filterCuesChanged([line("What the fuck")], at: 1)
        XCTAssertTrue(session.player.isMuted)

        VisionContentFilterSettings.profanity = nil
        UserDefaults.standard.set(true, forKey: FilterCategory.blasphemy.enabledDefaultsKey)
        session.contentFilter.refreshSettings()
        session.filterCuesChanged([line("What the fuck")], at: 1)
        XCTAssertFalse(session.player.isMuted, "Profanity off")
        session.filterCuesChanged([line("Oh my God")], at: 1)
        XCTAssertTrue(session.player.isMuted, "Blasphemy on")
        session.end()
    }

    // MARK: - Resume or Restart Prompt

    private func item(offset: TimeInterval, runtime: TimeInterval? = 3600, kind: MediaKind = .movie) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: "jellyfin:srv", itemID: "m1"),
            kind: kind, title: "Film", sortTitle: nil, overview: nil, year: nil, runtime: runtime,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: offset, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    func test_theResumePrompt_asksOnlyWhenOn_andForATitleInProgress() {
        XCTAssertEqual(VisionResumePrompt.key, "promptResumeOrRestart", "the Apple TV's key")
        XCTAssertNil(VisionResumePrompt.asks(item(offset: 1800)), "off unless switched on")

        UserDefaults.standard.set(true, forKey: VisionResumePrompt.key)
        XCTAssertEqual(VisionResumePrompt.asks(item(offset: 1800)), 1800)
        XCTAssertNil(VisionResumePrompt.asks(item(offset: 0)), "not started")
        XCTAssertNil(VisionResumePrompt.asks(item(offset: 30)), "under 2% is no resume point")
        XCTAssertNil(VisionResumePrompt.asks(item(offset: 3400)), "past 90% is no resume point")
    }
}
