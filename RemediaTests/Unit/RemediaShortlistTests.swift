// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia

/// The Shortlist: titles set aside, each profile's own, until they have been watched.
@MainActor
final class RemediaShortlistTests: XCTestCase {
    private var suite: UserDefaults!
    private var suiteName = ""

    override func setUp() {
        super.setUp()
        suiteName = "RemediaShortlistTests.\(UUID().uuidString)"
        suite = UserDefaults(suiteName: suiteName)
        RemediaShortlist.defaults = suite
    }

    override func tearDown() {
        RemediaShortlist.defaults = .standard
        UserDefaults.standard.removeObject(forKey: RemediaProfiles.scopeKey)
        suite.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func test_addingTheSameTitleTwice_yieldsOneEntry() {
        let film = media("a")
        var list = RemediaShortlist.adding(film, to: [])
        list = RemediaShortlist.adding(film, to: list)
        XCTAssertEqual(list.map(\.ref.itemID), ["a"])
        // The copy in another library (Films and 4K Films) is the same title: a shared TMDB id.
        let copy = media("b", externalIDs: ["tmdb": "42"])
        list = RemediaShortlist.adding(media("a", externalIDs: ["tmdb": "42"]), to: [])
        list = RemediaShortlist.adding(copy, to: list)
        XCTAssertEqual(list.count, 1)
        XCTAssertTrue(RemediaShortlist.contains(copy, in: list))
        // A name alone proves nothing.
        XCTAssertEqual(RemediaShortlist.adding(media("c", title: "a"), to: [media("a")]).count, 2)
    }

    func test_removing_takesTheTitleAndItsCopyOff_andLeavesTheOthers() {
        let list = [media("a", externalIDs: ["tmdb": "1"]), media("b"), media("c")]
        let left = RemediaShortlist.removing(media("a2", externalIDs: ["tmdb": "1"]), from: list)
        XCTAssertEqual(left.map(\.ref.itemID), ["b", "c"])
    }

    func test_aTitleWithAnUnknownRuntime_canBeShortlisted_andHasNoFinishLine() {
        let show = media("s", kind: .show, runtime: nil)
        let list = RemediaShortlist.adding(show, to: [])
        XCTAssertEqual(list.count, 1)
        XCTAssertNil(RemediaShortlist.finishLine(for: show, now: Date()))
        XCTAssertNil(RemediaShortlist.finishLine(for: media("zero", runtime: 0), now: Date()))
    }

    func test_onlyFilmsAndShows_areOffered() {
        XCTAssertTrue(RemediaShortlist.offers(media("m", kind: .movie)))
        XCTAssertTrue(RemediaShortlist.offers(media("s", kind: .show)))
        XCTAssertFalse(RemediaShortlist.offers(media("e", kind: .episode)))
        XCTAssertFalse(RemediaShortlist.offers(media("c", kind: .collection)))
        XCTAssertFalse(RemediaShortlist.offers(media("p", kind: .playlist)))
        var seerr = media("t", kind: .movie)
        seerr.isRequested = false
        XCTAssertTrue(RemediaShortlist.offers(seerr), "a flag of Seerr's is no reason to leave a film out")
    }

    /// A title the server calls watched can be set aside too, and is offered whether it is on the list or not.
    func test_aTitleAlreadyWatched_isOffered_toAdd() {
        let film = media("w", kind: .movie, played: true)
        XCTAssertEqual(RemediaShortlistMenu.action(for: film)?.title, "Add to Shortlist")
        XCTAssertEqual(RemediaShortlistMenu.action(for: media("w", kind: .show, played: true))?.title, "Add to Shortlist")
        RemediaShortlistMenu.action(for: film)?.handler()
        XCTAssertTrue(RemediaShortlist.contains(film))
        XCTAssertEqual(RemediaShortlistMenu.action(for: film)?.title, "Remove from Shortlist")
    }

    private let added = Date(timeIntervalSince1970: 1_800_000_000)

    /// A title that was watched when it was set aside stays until it is watched again: its last watch on the
    /// server is later than the one it had then. The server's old watched flag alone changes nothing.
    func test_aTitleWatchedWhenAdded_staysUntilItIsWatchedAgain() {
        let was = media("a", played: true, viewed: added)
        let marks = ["a": RemediaShortlist.marker(for: was)]
        XCTAssertEqual(marks["a"]?.watched, true)
        XCTAssertEqual(marks["a"]?.since, added)
        let list = [was]
        XCTAssertEqual(RemediaShortlist.reconciled(list, with: [media("a", played: true, viewed: added)], markers: marks).count, 1,
                       "still watched, not watched since")
        XCTAssertEqual(RemediaShortlist.reconciled(list, with: [media("a", played: false, viewed: nil)], markers: marks).count, 1,
                       "marked unwatched: it stays")
        XCTAssertTrue(RemediaShortlist.reconciled(list, with: [media("a", played: true, viewed: added.addingTimeInterval(60))], markers: marks).isEmpty,
                      "watched again")
        XCTAssertTrue(RemediaShortlist.reconciled(list, with: [media("a", played: false, viewed: added.addingTimeInterval(60))], markers: marks).isEmpty,
                      "started again also counts as watched after it was added")
    }

    func test_aTitleNotWatchedWhenAdded_leavesWhenItIsWatched() {
        let was = media("a", offset: 600, viewed: added)
        let marks = ["a": RemediaShortlist.marker(for: was)]
        XCTAssertEqual(marks["a"]?.watched, false)
        XCTAssertEqual(RemediaShortlist.reconciled([was], with: [media("a", offset: 1_200, viewed: added.addingTimeInterval(60))], markers: marks).count, 1,
                       "started more, not finished")
        XCTAssertTrue(RemediaShortlist.reconciled([was], with: [media("a", played: true, viewed: added.addingTimeInterval(60))], markers: marks).isEmpty)
    }

    /// A list saved by an earlier build has no marks: a watched title leaves as it always did.
    func test_aTitleWithNoMark_leavesWhenWatched() {
        XCTAssertTrue(RemediaShortlist.reconciled([media("a")], with: [media("a", played: true)], markers: [:]).isEmpty)
        XCTAssertEqual(RemediaShortlist.reconciled([media("a")], with: [media("a")], markers: [:]).count, 1)
    }

    func test_whenATitleIsSetAside_itsMarkIsKept_andGoesWhenItIsTakenOff() {
        let film = media("a", played: true, viewed: added)
        RemediaShortlist.toggle(film)
        XCTAssertEqual(RemediaShortlist.markers()["a"], RemediaShortlist.Marker(watched: true, since: added))
        RemediaShortlist.toggle(film)
        XCTAssertTrue(RemediaShortlist.markers().isEmpty)
        XCTAssertNil(suite.data(forKey: RemediaShortlist.markersKey), "nothing is kept for an empty list")
    }

    /// A list saved by the build before this one, with no marks at all, still reads.
    func test_aListSavedWithNoMarks_stillReads() throws {
        suite.set(try JSONEncoder().encode([media("a"), media("b")]), forKey: RemediaShortlist.key)
        XCTAssertEqual(RemediaShortlist.titles().map(\.ref.itemID), ["a", "b"])
        XCTAssertTrue(RemediaShortlist.markers().isEmpty)
    }

    func test_refresh_keepsAWatchedTitleThatWasSetAsideWatched_untilItIsWatchedAgain() async {
        RemediaShortlist.toggle(media("a", played: true, viewed: added))
        RemediaShortlist.toggle(media("b"))
        await RemediaShortlist.refresh(stillTheSameSignIn: { true }) { _ in
            [self.media("a", played: true, viewed: self.added), self.media("b", played: true, viewed: self.added)]
        }
        XCTAssertEqual(RemediaShortlist.titles().map(\.ref.itemID), ["a"], "b was unwatched when added and is watched now")
        await RemediaShortlist.refresh(stillTheSameSignIn: { true }) { _ in
            [self.media("a", played: true, viewed: self.added.addingTimeInterval(5))]
        }
        XCTAssertTrue(RemediaShortlist.titles().isEmpty)
        XCTAssertTrue(RemediaShortlist.markers().isEmpty, "a title that left takes its mark with it")
    }

    func test_aWatchedTitleLeavesByItself_theOthersStay_inTheirOrder() {
        let list = [media("a"), media("b"), media("c")]
        let answer = [media("c"), media("b", played: true), media("a")]
        XCTAssertEqual(RemediaShortlist.reconciled(list, with: answer).map(\.ref.itemID), ["a", "c"])
    }

    func test_aTitleThatIsStartedButNotWatched_stays() {
        let list = [media("a")]
        let answer = [media("a", offset: 1_800)]
        XCTAssertEqual(RemediaShortlist.reconciled(list, with: answer).count, 1)
    }

    func test_aTitleTheServerNoLongerListsForThisProfile_leaves() {
        let list = [media("a"), media("gone")]
        XCTAssertEqual(RemediaShortlist.reconciled(list, with: [media("a")]).map(\.ref.itemID), ["a"])
    }

    func test_reconciled_takesTheServersCurrentCopy() {
        let stale = media("a", runtime: 3_000)
        let fresh = media("a", runtime: 6_000, offset: 600)
        let kept = RemediaShortlist.reconciled([stale], with: [fresh])
        XCTAssertEqual(kept.first?.runtime, 6_000)
        XCTAssertEqual(kept.first?.userState.viewOffset, 600)
    }

    func test_theListHoldsThirtyTitles_andTheOldestGoesFirst() {
        var list: [MediaItem] = []
        for index in 0..<(RemediaShortlist.limit + 2) { list = RemediaShortlist.adding(media("t\(index)"), to: list) }
        XCTAssertEqual(list.count, RemediaShortlist.limit)
        XCTAssertEqual(list.first?.ref.itemID, "t2")
        XCTAssertEqual(list.last?.ref.itemID, "t\(RemediaShortlist.limit + 1)")
    }

    func test_finishLine_countsFromTheResumePoint_inThePauseScreensWords() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let ends: (Date) -> String = { date in "T+\(Int(date.timeIntervalSince(now) / 60))" }
        // Not started: all of it. Started (a resume point): what is left.
        XCTAssertEqual(RemediaShortlist.finishLine(for: media("f", runtime: 5_400), now: now, endTime: ends),
                       PauseScreenText.timeLine(position: 0, duration: 5_400, now: now, endTime: ends))
        XCTAssertEqual(RemediaShortlist.finishLine(for: media("f", runtime: 5_400, offset: 1_800), now: now, endTime: ends),
                       PauseScreenText.timeLine(position: 1_800, duration: 5_400, now: now, endTime: ends))
        // A position under the resume floor is started from the beginning, as Play does.
        XCTAssertEqual(RemediaShortlist.finishLine(for: media("f", runtime: 5_400, offset: 5), now: now, endTime: ends),
                       PauseScreenText.timeLine(position: 0, duration: 5_400, now: now, endTime: ends))
    }

    // MARK: - What is kept

    func test_aShortlist_isStillThereWhenTheAppStartsAgain() {
        RemediaShortlist.save([media("a"), media("b")])
        // Another read of the same settings, as after a restart: nothing is held in memory.
        let again = UserDefaults(suiteName: suiteName)!
        XCTAssertEqual(RemediaShortlist.titles(in: again).map(\.ref.itemID), ["a", "b"])
    }

    func test_aShortlist_isEachProfilesOwn() {
        UserDefaults.standard.set("anna", forKey: RemediaProfiles.scopeKey)
        RemediaShortlist.save([media("a")])
        UserDefaults.standard.set("ben", forKey: RemediaProfiles.scopeKey)
        XCTAssertTrue(RemediaShortlist.titles().isEmpty, "the user before's titles are not shown to the next")
        RemediaShortlist.save([media("b"), media("c")])
        UserDefaults.standard.set("anna", forKey: RemediaProfiles.scopeKey)
        XCTAssertEqual(RemediaShortlist.titles().map(\.ref.itemID), ["a"])
        // The first user's list is under the key the app always used.
        UserDefaults.standard.removeObject(forKey: RemediaProfiles.scopeKey)
        XCTAssertTrue(RemediaShortlist.titles().isEmpty)
        RemediaShortlist.save([media("first")])
        XCTAssertNotNil(suite.data(forKey: RemediaShortlist.key))
    }

    func test_toggle_addsThenRemoves_andTellsHome() {
        let film = media("a")
        var heard = 0
        let token = NotificationCenter.default.addObserver(forName: HomeRowSettings.changedNotification, object: nil, queue: nil) { _ in heard += 1 }
        defer { NotificationCenter.default.removeObserver(token) }
        XCTAssertTrue(RemediaShortlist.toggle(film))
        XCTAssertTrue(RemediaShortlist.contains(film))
        XCTAssertFalse(RemediaShortlist.toggle(film))
        XCTAssertFalse(RemediaShortlist.contains(film))
        XCTAssertEqual(heard, 2)
    }

    // MARK: - Reading the server again

    func test_refresh_dropsWhatWasWatched_andTellsHome() async {
        RemediaShortlist.save([media("a"), media("b"), media("c")])
        var heard = 0
        let token = NotificationCenter.default.addObserver(forName: HomeRowSettings.changedNotification, object: nil, queue: nil) { _ in heard += 1 }
        defer { NotificationCenter.default.removeObserver(token) }
        var asked: [String] = []
        await RemediaShortlist.refresh(stillTheSameSignIn: { true }) { ids in
            asked = ids
            return [self.media("a"), self.media("b", played: true), self.media("c")]
        }
        XCTAssertEqual(asked, ["a", "b", "c"])
        XCTAssertEqual(RemediaShortlist.titles().map(\.ref.itemID), ["a", "c"])
        XCTAssertEqual(heard, 1)
        // Nothing changed: nothing is written, and Home is not told.
        await RemediaShortlist.refresh(stillTheSameSignIn: { true }) { _ in [self.media("a"), self.media("c")] }
        XCTAssertEqual(heard, 1)
    }

    func test_refresh_whenTheServerDoesNotAnswer_keepsTheList() async {
        RemediaShortlist.save([media("a")])
        await RemediaShortlist.refresh(stillTheSameSignIn: { true }) { _ in throw MediaProviderError.unreachable }
        XCTAssertEqual(RemediaShortlist.titles().count, 1)
    }

    func test_refresh_asksNothingOfAnEmptyList() async {
        var asked = false
        await RemediaShortlist.refresh(stillTheSameSignIn: { true }) { _ in asked = true; return [] }
        XCTAssertFalse(asked)
    }

    func test_refresh_thatLandsAfterASwitchOfProfile_writesNothingToTheNextProfile() async {
        UserDefaults.standard.set("anna", forKey: RemediaProfiles.scopeKey)
        RemediaShortlist.save([media("a"), media("b")])
        var signedIn = true
        await RemediaShortlist.refresh(stillTheSameSignIn: { signedIn }) { _ in
            // The profile changes while the server is asked.
            UserDefaults.standard.set("ben", forKey: RemediaProfiles.scopeKey)
            signedIn = false
            return [self.media("a")]
        }
        XCTAssertTrue(RemediaShortlist.titles().isEmpty, "ben has no list, and was handed none")
        UserDefaults.standard.set("anna", forKey: RemediaProfiles.scopeKey)
        XCTAssertEqual(RemediaShortlist.titles().count, 2, "anna's list was not changed by an answer that came late")
    }

    // MARK: - The menus

    func test_theMenuAction_saysWhatAPressWillDo_andDoesIt() {
        let film = media("a")
        let add = RemediaShortlistMenu.action(for: film)
        XCTAssertEqual(add?.title, "Add to Shortlist")
        add?.handler()
        XCTAssertTrue(RemediaShortlist.contains(film))
        let remove = RemediaShortlistMenu.action(for: film)
        XCTAssertEqual(remove?.title, "Remove from Shortlist")
        remove?.handler()
        XCTAssertFalse(RemediaShortlist.contains(film))
    }

    func test_theMenuAction_isOfferedForFilmsAndShowsOnly() {
        XCTAssertNotNil(RemediaShortlistMenu.action(for: media("s", kind: .show)))
        XCTAssertNil(RemediaShortlistMenu.action(for: media("e", kind: .episode)))
        XCTAssertNil(RemediaShortlistMenu.action(for: media("c", kind: .collection)))
    }

    func test_theLongPressMenu_hasTheAction_besideAddToPlaylist() {
        let film = media("a")
        let sections = HomeViewController.providerTileMenuSections(
            for: film, provider: StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin), isContinueWatching: false, onWatchFromBeginning: {}, onMoreInfo: {})
        XCTAssertTrue(sections.flatMap { $0 }.contains { $0.title == "Add to Shortlist" })
        let episode = HomeViewController.providerTileMenuSections(
            for: media("e", kind: .episode), provider: StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin), isContinueWatching: false, onWatchFromBeginning: {}, onMoreInfo: {})
        XCTAssertFalse(episode.flatMap { $0 }.contains { $0.title.contains("Shortlist") })
    }

    // MARK: - Helpers

    private func media(_ id: String, title: String? = nil, kind: MediaKind = .movie, runtime: TimeInterval? = 5_400,
                       played: Bool = false, offset: TimeInterval = 0, viewed: Date? = nil,
                       externalIDs: [String: String]? = nil) -> MediaItem {
        MediaItem(ref: .init(providerID: "jellyfin:test", itemID: id), kind: kind,
                  title: title ?? id, sortTitle: nil, overview: nil, year: 2001, runtime: runtime,
                  parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil,
                  childProgress: nil, userState: .init(isPlayed: played, viewOffset: offset, isFavorite: false, lastViewedAt: viewed),
                  artwork: .init(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil, externalIDs: externalIDs)
    }
}
