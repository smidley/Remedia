// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

/// A title's page as the Apple TV's: its trailers and extras, its information, its Watched button,
/// a show's Shuffle, and where the profile watching has seen a cast member.
@MainActor
final class VisionDetailParityTests: XCTestCase {
    private let pid = "jellyfin:srv"

    private func item(_ id: String, kind: MediaKind = .movie, progress: ChildProgress? = nil, played: Bool = false,
                      art: URL? = nil) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: pid, itemID: id), kind: kind, title: id, sortTitle: nil, overview: nil,
            year: 2020, runtime: 6000, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil,
            childProgress: progress, userState: MediaUserState(isPlayed: played, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: art, thumbnail: nil, logo: nil), parentArtwork: nil, grandparentArtwork: nil)
    }

    private func detail(_ item: MediaItem, extras: [MediaItemDetail.Extra] = [], trailerURL: URL? = nil,
                        genres: [String] = [], studios: [String] = [], rating: String? = nil) -> MediaItemDetail {
        var detail = MediaItemDetail(item: item, tagline: nil, genres: genres, studios: studios, cast: [], directors: [], writers: [],
                                     chapters: [], mediaSources: [], trailerURL: trailerURL, contentRating: rating,
                                     nextEpisode: nil, collections: [])
        detail.extras = extras
        return detail
    }

    private func extra(_ id: String, _ subtype: ExtraSubtype, seconds: TimeInterval? = nil, thumb: URL? = nil) -> MediaItemDetail.Extra {
        MediaItemDetail.Extra(id: id, title: id, thumbnailURL: thumb, duration: seconds, playbackKey: "key-\(id)",
                              providerID: pid, subtype: subtype)
    }

    // MARK: - Trailers and extras

    func test_extras_trailersSplitFromTheRest_YouTubeLast_onlyWithNoTrailerOfItsOwn() throws {
        let art = URL(string: "https://example.invalid/backdrop.jpg")
        let own = URL(string: "https://example.invalid/own.jpg")
        let youTube = URL(string: "https://www.youtube.com/watch?v=abcdefghijk")
        let film = item("film", art: art)
        let rows = VisionDetailRules.extraRows(
            of: detail(film, extras: [extra("bts", .behindTheScenes), extra("t1", .trailer, thumb: own), extra("feat", .featurette)]),
            fallbackArt: art)
        XCTAssertEqual(rows.trailers.map(\.id), ["t1"], "a title with a trailer of its own gets no YouTube one")
        XCTAssertEqual(rows.extras.map(\.id), ["bts", "feat"], "the other extras in the server's order")
        XCTAssertEqual(rows.trailers.first?.thumbnailURL, own)
        XCTAssertEqual(rows.extras.first?.thumbnailURL, art, "an extra with no picture takes the title's")

        let none = VisionDetailRules.extraRows(of: detail(film, extras: [extra("bts", .behindTheScenes)], trailerURL: youTube),
                                               fallbackArt: art)
        let tube = try XCTUnwrap(none.trailers.first)
        XCTAssertEqual(VisionDetailRules.youTubeID(of: tube), "abcdefghijk")
        XCTAssertEqual(VisionDetailRules.extraTime(tube), "YouTube")
        XCTAssertEqual(VisionDetailRules.extraRows(of: nil, fallbackArt: art).trailers, [])
    }

    func test_extras_aShowsChosenSeasonJoinsTheShows() {
        let rows = VisionDetailRules.extraRows(of: detail(item("show", kind: .show), extras: [extra("t1", .trailer)]),
                                               adding: [extra("s1", .trailer), extra("t1", .trailer)], fallbackArt: nil)
        XCTAssertEqual(rows.trailers.map(\.id), ["t1", "s1"], "each extra once")
    }

    func test_extras_sayTheirLength_asTheAppleTVsTiles() {
        XCTAssertEqual(VisionDetailRules.extraTime(extra("a", .trailer, seconds: 45)), "45s")
        XCTAssertEqual(VisionDetailRules.extraTime(extra("a", .trailer, seconds: 60)), "1m")
        XCTAssertEqual(VisionDetailRules.extraTime(extra("a", .trailer, seconds: 150)), "2m 30s")
        XCTAssertNil(VisionDetailRules.extraTime(extra("a", .trailer)))
    }

    func test_anExtraPlays_asTheTitleItsServerNamesByItsPlaybackHandle() async throws {
        let stub = StubMediaProvider(id: pid)
        let played = detail(item("key-t1", kind: .movie))
        stub.detailResultFor = { ref in
            guard ref.itemID == "key-t1" else { throw MediaProviderError.notFound }
            return played
        }
        let model = VisionDetailModel(item: item("film")) { _ in stub }
        let title = await model.playable(extra("t1", .trailer))
        XCTAssertEqual(title?.ref.itemID, "key-t1", "asked by its playback handle, not its id")
    }

    func test_anExtraOfAServerTheAppCannotPlay_isNotAskedFor() async {
        let stub = StubMediaProvider(id: pid)
        let any = detail(item("key-t1"))
        stub.detailResultFor = { _ in any }
        let model = VisionDetailModel(item: item("film")) { _ in stub }
        let foreign = MediaItemDetail.Extra(id: "t1", title: "t1", thumbnailURL: nil, duration: nil, playbackKey: "key-t1",
                                            providerID: "unknown", subtype: .trailer)
        let title = await model.playable(foreign)
        XCTAssertNil(title, "the page's play gate holds an extra too")
    }

    // MARK: - Information

    func test_info_saysWhatTheAppleTVsColumnsSay() {
        let film = item("film")
        let columns = RemediaInfoColumns.columns(of: detail(film, genres: ["Drama", "Crime", "War", "History", "Music"],
                                                            studios: ["A", "B", "C"], rating: "PG-13"))
        XCTAssertEqual(columns.map(\.title), ["Information", "Languages", "Accessibility"])
        XCTAssertEqual(columns[0].rows.map(\.label), ["Released", "Run Time", "Rated", "Genres", "Studio"])
        XCTAssertEqual(columns[0].rows.map(\.value), ["2020", "1h 40m", "PG-13", "Drama, Crime, War, History", "A, B"])
        XCTAssertEqual(columns[1].rows, [RemediaInfoColumns.Row(label: "Audio", value: "Unknown")])
        XCTAssertEqual(columns[2].rows, [RemediaInfoColumns.Row(label: "", value: "No accessibility features detected.")])
    }

    // MARK: - Watched

    func test_watched_changesAtOnce_andTheServerTakesIt() async {
        let model = VisionDetailModel(item: item("film")) { _ in StubMediaProvider() }
        let gate = AsyncStream<Void>.makeStream()
        var refreshed = false
        let told = expectation(forNotification: .watchStateChanged, object: nil)
        let write = model.setWatched(true, write: { _ in for await _ in gate.stream { break } },
                                     refreshAfterRefusal: { refreshed = true })
        XCTAssertTrue(model.watched, "the mark changes at once")
        XCTAssertTrue(model.isWritingWatched)
        XCTAssertNil(model.setWatched(false, write: { _ in XCTFail("a second press while writing") }, refreshAfterRefusal: {}),
                     "a press while the server has yet to answer is ignored")
        gate.continuation.yield()
        await write?.value
        await fulfillment(of: [told], timeout: 2)
        XCTAssertTrue(model.watched, "a mark the server took stays")
        XCTAssertFalse(model.isWritingWatched)
        XCTAssertNil(model.watchFailure)
        XCTAssertFalse(refreshed, "the write that was taken has had every surface read again itself")
    }

    func test_watched_aReadThatLandsDuringTheWrite_givesTheServersWord_onceTheWriteEnds() async {
        let stub = StubMediaProvider(id: pid)
        let unwatched = detail(item("film", played: false))
        stub.detailResultFor = { _ in unwatched }
        let model = VisionDetailModel(item: item("film")) { _ in stub }
        await model.load(revision: 0)
        // The server bumps the watch state before the write returns: its reload lands while writing.
        await model.setWatched(true, write: { _ in await model.load(revision: 1) }, refreshAfterRefusal: {})?.value
        XCTAssertFalse(model.watched, "the server's word, read during the write, stands once it ends")
    }

    func test_watched_refused_isPutBack_andSaysWhy_forItsTime() async throws {
        VisionDetailModel.failureStays = .milliseconds(200)
        defer { VisionDetailModel.failureStays = .seconds(3) }
        let model = VisionDetailModel(item: item("film")) { _ in StubMediaProvider() }
        var refreshed = false
        let told = expectation(forNotification: .watchStateChanged, object: nil)
        await model.setWatched(true, write: { _ in throw URLError(.cannotConnectToHost) },
                               refreshAfterRefusal: { refreshed = true })?.value
        await fulfillment(of: [told], timeout: 2)
        XCTAssertFalse(model.watched, "a refused mark is put back")
        XCTAssertEqual(model.watchFailure, "Couldn't reach the server.")
        XCTAssertTrue(refreshed, "every surface reads the server again, refused too")
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertNil(model.watchFailure, "said for its time, then gone")
    }

    func test_aShowsWatched_asksFirst_withOnlyTheChoicesThatChangeSomething() {
        let show = VisionDetailModel(item: item("show", kind: .show, progress: ChildProgress(played: 3, total: 10))) { _ in StubMediaProvider() }
        XCTAssertEqual(show.showWatchPrompt.message, "3 of 10 episodes watched.")
        XCTAssertEqual(show.showWatchPrompt.choices, [ShowWatchPrompt.markWatched, ShowWatchPrompt.markUnwatched])
        let done = VisionDetailModel(item: item("show", kind: .show, progress: ChildProgress(played: 10, total: 10))) { _ in StubMediaProvider() }
        XCTAssertEqual(done.showWatchPrompt.choices, [ShowWatchPrompt.markUnwatched])
    }

    // MARK: - Shuffle

    func test_aShowShuffles_firstBehindMore_andPlaysEveryEpisode() async throws {
        let row = VisionDetailRules.actions(VisionDetailRules.Facts(kind: .show, canPlay: true))
        XCTAssertEqual(row.more.first, .shuffle)
        XCTAssertFalse(VisionDetailRules.actions(VisionDetailRules.Facts(kind: .movie, canPlay: true)).more.contains(.shuffle))
        XCTAssertFalse(VisionDetailRules.actions(VisionDetailRules.Facts(kind: .show, canPlay: false)).more.contains(.shuffle))

        let stub = StubMediaProvider(id: pid)
        stub.episodesByShow["show"] = [item("e1", kind: .episode), item("e2", kind: .episode), item("e3", kind: .episode)]
        let model = VisionDetailModel(item: item("show", kind: .show)) { _ in stub }
        let queue = try await model.shuffleQueue()
        XCTAssertEqual(Set(queue?.entries.map(\.item.ref.itemID) ?? []), ["e1", "e2", "e3"])
    }

    // MARK: - Where you've seen them

    private func person(_ id: String) -> MediaPerson { MediaPerson(id: id, name: "Name \(id)", role: nil, imageURL: nil) }

    private func castModel(clock: @escaping () -> TimeInterval, asked: @escaping (MediaPerson) async throws -> RemediaCastSeen?) -> VisionCastSeenModel {
        let model = VisionCastSeenModel()
        model.clock = clock
        model.ask = { person, _ in try await asked(person) }
        model.show(title: item("page"))
        return model
    }

    func test_castSeen_restingOnAPerson_showsTheLineAndCharacter() async {
        let model = castModel(clock: { 0 }) { _ in RemediaCastSeen(item: self.item("arrival"), title: "Arrival", role: "Louise") }
        model.follow(person("a"))
        await model.task?.value
        XCTAssertEqual(model.shown?.line, "You watched Name a in Arrival")
        XCTAssertEqual(model.shown?.role, "as Louise")
    }

    func test_castSeen_aLineThatComes_isSaidToVoiceOver() async {
        let model = castModel(clock: { 0 }) { _ in RemediaCastSeen(item: self.item("arrival"), title: "Arrival", role: "Louise") }
        var said: [String] = []
        model.announce = { said.append($0) }
        model.follow(person("a"))
        await model.task?.value
        XCTAssertEqual(said, ["You watched Name a in Arrival, as Louise"])
    }

    func test_castSeen_aPersonThePointerOnlyPasses_isNotAskedFor() async {
        var now: TimeInterval = 10
        var asked: [String] = []
        let model = castModel(clock: { now }) { person in asked.append(person.id); return nil }
        model.follow(person("a"))
        await model.task?.value
        now += 0.05
        model.follow(person("b"))
        // Time enough for a person asked for at once to be asked.
        for _ in 0..<10 { await Task.yield() }
        now += 0.05
        model.follow(person("c"))
        await model.task?.value
        XCTAssertEqual(asked, ["a", "c"], "b, passed within the rest, is never asked for")
    }

    func test_castSeen_aLateAnswer_forAPersonNoLongerWanted_isDropped() async {
        var now: TimeInterval = 10
        let gate = AsyncStream<Void>.makeStream()
        let model = castModel(clock: { now }) { person in
            if person.id == "a" { for await _ in gate.stream { break } }
            return RemediaCastSeen(item: self.item("t-\(person.id)"), title: "T \(person.id)", role: nil)
        }
        model.follow(person("a"))
        let first = model.task
        now += 1
        model.follow(person("b"))
        await model.task?.value
        gate.continuation.yield()
        await first?.value
        XCTAssertEqual(model.shown?.person.id, "b")
    }

    func test_castSeen_anAnswerThatCouldNotBeGiven_showsNothing_andANewTitleForgets() async {
        let model = castModel(clock: { 0 }) { _ in throw CancellationError() }
        model.follow(person("a"))
        await model.task?.value
        XCTAssertNil(model.shown, "an answer for a sign-in that left is not shown")
        model.show(title: item("another"))
        XCTAssertNil(model.wanted)
    }
}
