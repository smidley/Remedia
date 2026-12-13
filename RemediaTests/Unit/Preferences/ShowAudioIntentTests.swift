// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  ShowAudioIntentTests.swift
//  RemediaTests
//
//  An audio pick in an episode is remembered for its show; a show with no pick of its own,
//  a film and anything else read and write the one global audio intent.
//

import XCTest
@testable import Remedia

@MainActor
final class ShowAudioIntentTests: XCTestCase {

    private var suiteName: String!
    private var testDefaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "ShowAudioIntentTests.\(UUID().uuidString)"
        testDefaults = UserDefaults(suiteName: suiteName)!
        TrackIntentStore.defaults = testDefaults
        TrackIntentStore.resetAll()
    }

    override func tearDown() {
        testDefaults.removePersistentDomain(forName: suiteName)
        TrackIntentStore.defaults = .standard
        super.tearDown()
    }

    private let japanese = AudioIntent(language: "jpn", codec: "aac", channels: 2)
    private let english = AudioIntent(language: "eng")

    func test_aShowsPick_isItsOwn_andLeavesTheGlobalAndOtherShowsAlone() {
        TrackIntentStore.audioIntent = english
        TrackIntentStore.setAudioIntent(japanese, forShow: "show-1")

        XCTAssertEqual(TrackIntentStore.effectiveAudioIntent(forShow: "show-1"), japanese)
        XCTAssertEqual(TrackIntentStore.audioIntent, english, "an episode's pick does not reach the global intent")
        XCTAssertEqual(TrackIntentStore.effectiveAudioIntent(forShow: "show-2"), english,
                       "a show with no pick of its own reads the global intent")
        XCTAssertEqual(TrackIntentStore.effectiveAudioIntent(forShow: nil), english)
    }

    func test_noShow_readsAndWritesTheGlobalIntent() {
        TrackIntentStore.setAudioIntent(japanese, forShow: nil)
        XCTAssertEqual(TrackIntentStore.audioIntent, japanese)
        XCTAssertEqual(TrackIntentStore.effectiveAudioIntent(forShow: nil), japanese)
    }

    func test_noPickAnywhere_defaultsToEnglish_andIsNotStored() {
        XCTAssertEqual(TrackIntentStore.effectiveAudioIntent(forShow: "show-1").language, TrackLanguage.english)
        XCTAssertNil(TrackIntentStore.audioIntent(forShow: "show-1"))
    }

    func test_storedIntent_forAShow_fallsBackToTheGlobalStoredOne() {
        TrackIntentStore.audioIntent = english
        XCTAssertEqual(TrackIntentStore.audioIntent(forShow: "show-1"), english)
    }

    func test_showsAreKeptInOneValue_andTheOldestGivesWayPastTheCap() {
        for i in 0...TrackIntentStore.showsKept {
            TrackIntentStore.setAudioIntent(japanese, forShow: "show-\(i)")
        }
        XCTAssertNil(TrackIntentStore.audioIntent(forShow: "show-0"), "the oldest show gave way")
        XCTAssertEqual(TrackIntentStore.audioIntent(forShow: "show-1"), japanese)
        XCTAssertEqual(TrackIntentStore.audioIntent(forShow: "show-\(TrackIntentStore.showsKept)"), japanese)
        let keys = testDefaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("trackIntent.") }
        XCTAssertEqual(Set(keys), ["trackIntent.migratedFromLegacy", "trackIntent.audioByShow"],
                       "every show is in one stored value, not a key each")
        XCTAssertTrue(testDefaults.object(forKey: "trackIntent.audioByShow") is Data,
                      "a sent log's settings pass Data over")
    }

    func test_aShowPickedAgain_isTheNewest_andKeptPastTheCap() {
        TrackIntentStore.setAudioIntent(japanese, forShow: "show-0")
        for i in 1..<TrackIntentStore.showsKept {
            TrackIntentStore.setAudioIntent(english, forShow: "show-\(i)")
        }
        TrackIntentStore.setAudioIntent(english, forShow: "show-0")
        TrackIntentStore.setAudioIntent(english, forShow: "show-new")
        XCTAssertEqual(TrackIntentStore.audioIntent(forShow: "show-0"), english)
        XCTAssertNil(TrackIntentStore.audioIntent(forShow: "show-1"))
    }

    func test_audioAndSubtitleShowMemory_areSeparate() {
        TrackIntentStore.setAudioIntent(japanese, forShow: "show-1")
        XCTAssertNil(TrackIntentStore.subtitleIntent(forShow: "show-1"))
    }

    // MARK: - A pick

    private func track(_ id: Int, _ language: String) -> MediaTrack {
        MediaTrack(id: id, name: language, language: language, languageCode: language, codec: "aac",
                   isDefault: id == 1, channels: 2)
    }

    func test_anAudioPickedInAnEpisode_isSavedForItsShowOnly() {
        TrackIntentStore.audioIntent = english
        let tracks = [track(1, "eng"), track(2, "jpn")]

        TrackIntentStore.recordAudioPick(tracks[1], in: tracks, forShow: "show-1")

        XCTAssertEqual(TrackIntentStore.audioIntent(forShow: "show-1")?.language, "jpn")
        XCTAssertEqual(TrackIntentStore.audioIntent, english, "the global intent is untouched by an episode's pick")
    }

    func test_anAudioPickedInAFilm_isSavedGlobally() {
        TrackIntentStore.audioIntent = english
        let tracks = [track(1, "eng"), track(2, "jpn")]

        TrackIntentStore.recordAudioPick(tracks[1], in: tracks, forShow: nil)

        XCTAssertEqual(TrackIntentStore.audioIntent?.language, "jpn")
    }

    func test_aPickTheShowsIntentAlreadyChooses_writesNothing() {
        TrackIntentStore.setAudioIntent(japanese, forShow: "show-1")
        let tracks = [track(1, "eng"), track(2, "jpn")]

        TrackIntentStore.recordAudioPick(tracks[1], in: tracks, forShow: "show-1")

        XCTAssertEqual(TrackIntentStore.audioIntent(forShow: "show-1"), japanese, "kept as it was, codec and channels too")
    }
}
