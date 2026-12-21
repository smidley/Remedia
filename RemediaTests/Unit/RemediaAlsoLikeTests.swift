// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import UIKit
import XCTest
@testable import Remedia

/// "You May Also Like": one title of the library on the Up Next card, where
/// nothing follows the title that ends. The rule, the player's two places where nothing follows,
/// and the card. Stand-ins all the way but for one test on a real clip: no server is asked.
@MainActor
final class RemediaAlsoLikeTests: XCTestCase {
    private typealias Facts = RemediaRelatedMetadata
    private let pid = "jellyfin:srv"

    // MARK: - Stand-ins

    private func title(_ id: String, kind: MediaKind = .movie, played: Bool = false, offset: TimeInterval = 0,
                       episodesPlayed: Int? = nil, season: Int? = nil, number: Int? = nil, show: String? = nil,
                       backdrop: URL? = nil, thumbnail: URL? = nil) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: pid, itemID: id), kind: kind, title: id, sortTitle: nil,
                  overview: nil, year: 2016, runtime: 6000,
                  parentRef: season.map { MediaItemRef(providerID: pid, itemID: "\(show ?? "show")-s\($0)") },
                  grandparentRef: kind == .episode ? MediaItemRef(providerID: pid, itemID: show ?? "show") : nil,
                  episodeNumber: number, seasonNumber: season,
                  childProgress: episodesPlayed.map { ChildProgress(played: $0, total: 10) },
                  userState: MediaUserState(isPlayed: played, viewOffset: offset, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: nil, backdrop: backdrop, thumbnail: thumbnail, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil)
    }

    private func source(_ url: URL?, seconds: TimeInterval = 6000) -> MediaSource {
        MediaSource(id: "src", container: "mkv", duration: seconds, bitrate: nil, fileSize: nil, fileName: "x.mkv",
                    videoResolution: "1080", videoTracks: [], audioTracks: [], subtitleTracks: [],
                    streamKind: .directPlay, streamURL: url)
    }

    /// A title's details: directed by Anna Voss, a drama. `next` is the episode a show's Play starts.
    private func detail(_ item: MediaItem, url: URL? = nil, seconds: TimeInterval = 6000, next: MediaItem? = nil) -> MediaItemDetail {
        MediaItemDetail(item: item, tagline: nil, genres: ["Drama"], studios: [], cast: [],
                        directors: [MediaPerson(id: "d", name: "Anna Voss", role: nil, imageURL: nil, providerID: pid)],
                        writers: [], chapters: [], mediaSources: [source(url, seconds: seconds)], trailerURL: nil,
                        contentRating: nil, nextEpisode: next, collections: [])
    }

    private let byDirector = Facts(directors: [.init(id: "d", name: "Anna Voss")])
    private let byGenre = Facts(genres: ["Drama"])

    private func related(_ entries: [(MediaItem, Facts)]) -> RelatedContent {
        RelatedContent(items: entries.map(\.0), collection: nil,
                       remediaMetadata: Dictionary(entries.map { ($0.0.ref, $0.1) }, uniquingKeysWith: { first, _ in first }))
    }

    private func server(similar: [(MediaItem, Facts)]) -> StubMediaProvider {
        let server = StubMediaProvider(id: pid, kind: .jellyfin)
        server.relatedContent = related(similar)
        return server
    }

    /// The app's player on `item`, playing, with no list. The next title's start is made ready from
    /// the stand-in: its details are `next`'s, its stream has no address.
    private func player(of item: MediaItem, on server: StubMediaProvider, list: PlayQueue<PlaylistEntry>? = nil,
                        clip: URL? = nil, seconds: TimeInterval = 6000, credits: TimeInterval? = nil) -> UniversalPlayerViewModel {
        let file = clip ?? URL(string: "http://media.local/\(item.ref.itemID)")
        let marked = credits.map { [PlaybackMarker(kind: .credits, start: $0, end: seconds - 1)] } ?? []
        let playback = ProviderPlayback(
            provider: server, item: item, detail: detail(item, url: file, seconds: seconds),
            stream: StreamInfo(source: source(file, seconds: seconds), playSessionID: "ps1", trackInfoAvailable: true),
            extras: PlaybackExtras(markers: marked))
        server.streamResult = StreamInfo(source: source(nil), playSessionID: "ps2", trackInfoAvailable: true)
        let player = UniversalPlayerViewModel(providerPlayback: playback, startOffset: nil, playQueue: list)
        player.remediaAlsoLikePatience = .seconds(2)
        if clip == nil { player.reportPlaybackState(.playing) }
        return player
    }

    private func autoplayAsANewInstallHasIt() {
        for key in [AutoplayCountdown.storageKey, AutoplayLimit.storageKey] {
            let stored = UserDefaults.standard.object(forKey: key)
            addTeardownBlock { UserDefaults.standard.set(stored, forKey: key) }
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private func eventually(_ arrived: () -> Bool) async {
        for _ in 0..<150 where !arrived() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    // MARK: - The rule

    /// After a film the pick is a film, never played and not begun, and the first by the related
    /// map's turns: a shared director before a shared genre, whatever the server's order.
    func test_afterAFilm_thePickIsAFilmNeverPlayed_firstByReason() async {
        let film = title("film")
        let server = server(similar: [
            (title("a show", kind: .show), byDirector), (title("played", played: true), byDirector),
            (title("begun", offset: 1200), byDirector), (title("by genre"), byGenre), (title("by director"), byDirector)
        ])
        let lines = Lines()

        let pick = await RemediaAlsoLike.load(after: detail(film), besides: [], from: server, write: lines.write)

        XCTAssertEqual(pick?.title.ref.itemID, "by director")
        XCTAssertEqual(pick?.plays.ref.itemID, "by director", "Play starts the film itself")
        XCTAssertEqual(pick?.why, RemediaRelatedReason.director("Anna Voss").text)
        XCTAssertEqual(server.playbackCalls, [], "a film's own details are in the player: the server was asked for them again")
        XCTAssertEqual(lines.all, ["You may also like: 5 similar, 2 of its kind never played, one offered (director)"])
    }

    /// After a show's last episode the similar titles are the show's, the pick is a show no
    /// episode of which was played, and Play starts the episode that show's own page would.
    func test_afterAShowsLastEpisode_thePickIsAShow_andPlaysItsEpisode() async {
        let episode = title("s2e8", kind: .episode, season: 2, number: 8, show: "the show")
        let first = title("pilot", kind: .episode, season: 1, number: 1, show: "new show")
        let server = server(similar: [
            (title("a film"), byDirector), (title("begun show", kind: .show, episodesPlayed: 3), byDirector),
            (title("new show", kind: .show, episodesPlayed: 0), Facts())
        ])
        let (newShow, oldShow) = (detail(title("new show", kind: .show), next: first), detail(title("the show", kind: .show)))
        server.detailResultFor = { $0.itemID == "new show" ? newShow : oldShow }
        XCTAssertEqual(RemediaAlsoLike.ended(episode)?.ref.itemID, "the show")

        let pick = await RemediaAlsoLike.load(after: detail(episode), besides: [], from: server, write: { _ in })

        XCTAssertEqual(server.relatedKinds, [.show], "the similar titles asked for are the show's")
        XCTAssertEqual(pick?.title.ref.itemID, "new show")
        XCTAssertEqual(pick?.plays.ref.itemID, "pilot")
        XCTAssertNil(pick?.why, "a title the server only calls similar has no line")
    }

    func test_nothingOfItsKindNeverPlayed_isNoPick_andATitleOfferedOrPlayedHereIsNotOfferedAgain() async {
        let film = title("film")
        let lines = Lines()
        let none = await RemediaAlsoLike.load(after: detail(film), besides: [],
                                              from: server(similar: [(title("played", played: true), byDirector)]), write: lines.write)
        XCTAssertNil(none)
        XCTAssertEqual(lines.all, ["You may also like: 1 similar, 0 of its kind never played, none offered"])

        let two = server(similar: [(title("one"), byDirector), (title("two"), byGenre)])
        let second = await RemediaAlsoLike.load(after: detail(film), besides: [title("one").ref], from: two, write: { _ in })
        XCTAssertEqual(second?.title.ref.itemID, "two")
        XCTAssertNil(RemediaAlsoLike.ended(title("a show", kind: .show)), "only a film or an episode has a pick")
    }

    /// A server that cannot say is no pick, and the log names the failure and no title.
    func test_aServerThatFails_isNoPick_andTheLogNamesNoTitle() async {
        let server = server(similar: [(title("Secret Title"), byDirector)])
        server.relatedGate = { throw URLError(.cannotConnectToHost) }
        let lines = Lines()

        let pick = await RemediaAlsoLike.load(after: detail(title("My Film")), besides: [], from: server, write: lines.write)

        XCTAssertNil(pick)
        XCTAssertEqual(lines.all.count, 1)
        XCTAssertTrue(lines.all[0].hasPrefix("You may also like: not read: "), lines.all[0])
        XCTAssertFalse(lines.all[0].contains("Secret") || lines.all[0].contains("My Film"), lines.all[0])
    }

    /// An answer later than the wait is no answer, and its requests are cancelled.
    func test_aLateAnswer_isNoPick() async {
        let server = server(similar: [(title("late"), byDirector)])
        server.relatedGate = { try await Task.sleep(for: .seconds(5)) }
        let lines = Lines()
        let began = ContinuousClock.now
        let film = detail(title("film"))

        let finding = Task { await RemediaAlsoLike.load(after: film, besides: [], from: server, write: lines.write) }
        let pick = await RemediaAlsoLike.settled(finding, within: .milliseconds(100), write: lines.write)

        XCTAssertNil(pick)
        XCTAssertLessThan(ContinuousClock.now - began, .seconds(2), "the wait ran on")
        XCTAssertEqual(lines.all, ["You may also like: late, nothing is offered"])
    }

    // MARK: - The player

    /// A film nothing follows ends on the card: the pick is Up Next's next title, it asks and does
    /// not count down, the film is marked watched, and the page never saw a card being loaded.
    func test_aFilmWithNothingAfterIt_endsOnTheCard_asking_withNoCountdown() async {
        autoplayAsANewInstallHasIt()
        let film = title("film")
        let (wide, still) = (URL(string: "http://media.local/wide.jpg"), URL(string: "http://media.local/still.jpg"))
        let server = server(similar: [(title("pick", backdrop: wide, thumbnail: still), byDirector)])
        server.detailResult = detail(title("pick"))
        let player = player(of: film, on: server)
        var states: [PostVideoState] = []
        let sink = player.$postVideoState.sink { states.append($0) }

        await player.handlePlaybackEnded()
        sink.cancel()

        XCTAssertEqual(states, [.hidden, .showingEpisodeSummary], "a film's lookup shows nothing until its card is there")
        XCTAssertEqual(player.nextEpisode?.ratingKey, "pick")
        XCTAssertEqual(player.remediaAlsoLike?.title.ref.itemID, "pick")
        XCTAssertEqual(player.nextEpisode.flatMap(player.providerThumbnailURL(for:)), wide, "a film's card shows its wide picture")
        // The card counts down to its own end, never to the pick: `RemediaUpNextWait.alsoLikeCountdown` seconds.
        XCTAssertEqual(player.countdownSeconds, RemediaUpNextWait.alsoLikeCountdown)
        XCTAssertEqual(player.countdownTotalSeconds, RemediaUpNextWait.alsoLikeCountdown)
        XCTAssertFalse(player.isCountdownPaused)
        XCTAssertEqual(server.markedPlayed, [film.ref])
        await player.finishPlayback()   // the film's end, under the card
        XCTAssertFalse(player.shouldDismiss, "the player closed under the card")
        XCTAssertEqual(player.metadata.ratingKey, "film", "the pick was started by itself")
        player.cancelCountdown()
    }

    /// With no pick a film ends as it always did: no card, and the player closes.
    func test_aFilmWithNoPick_endsAsBefore() async {
        let server = server(similar: [(title("played", played: true), byDirector)])
        let player = player(of: title("film"), on: server)
        var states: [PostVideoState] = []
        let sink = player.$postVideoState.sink { states.append($0) }

        await player.handlePlaybackEnded()   // a film runs the end funnel twice: at its credits, then at its end
        await player.finishPlayback()
        sink.cancel()

        XCTAssertEqual(states, [.hidden])
        XCTAssertNil(player.nextEpisode)
        XCTAssertNil(player.remediaAlsoLike)
        XCTAssertTrue(player.shouldDismiss)
        XCTAssertEqual(server.relatedKinds, [.movie], "a film with no pick was asked for one twice")
    }

    /// A list keeps its own next entry, and its last entry is followed by nothing: the server is
    /// not asked for similar titles at all.
    func test_aFilmOfAList_isFollowedByItsNextEntry_andItsLastByNothing() async throws {
        let (one, two) = (title("one"), title("two"))
        let entries = [one, two].map { PlaylistEntry(entryID: "pl-\($0.ref.itemID)", item: $0) }
        let server = server(similar: [(title("pick"), byDirector)])
        server.detailResult = detail(two)
        let first = player(of: one, on: server, list: try XCTUnwrap(PlayQueue(entries: entries, startingAt: 0)))
        await first.handlePlaybackEnded()
        first.cancelCountdown()
        XCTAssertEqual(first.nextEpisode?.ratingKey, "two")
        XCTAssertNil(first.remediaAlsoLike)

        let last = player(of: two, on: server, list: try XCTUnwrap(PlayQueue(entries: entries, startingAt: 1)))
        await last.finishPlayback()
        XCTAssertNil(last.nextEpisode)
        XCTAssertTrue(last.shouldDismiss)
        XCTAssertEqual(server.relatedKinds, [], "a list's title was asked for a pick")
    }

    /// An episode with an episode after it is as it was. A show's last episode ends on the card,
    /// with another show's episode.
    func test_anEpisodeWithANextEpisode_isAsBefore_andAShowsLastEpisode_endsOnAnotherShowsEpisode() async {
        autoplayAsANewInstallHasIt()
        let (seventh, eighth) = (title("e7", kind: .episode, season: 1, number: 7), title("e8", kind: .episode, season: 1, number: 8))
        let pilot = title("pilot", kind: .episode, season: 1, number: 1, show: "new show")
        let server = server(similar: [(title("new show", kind: .show), byDirector)])
        server.childrenByParent["show-s1"] = [seventh, eighth]
        let details = ["new show": detail(title("new show", kind: .show), next: pilot), "show": detail(title("show", kind: .show)),
                       "pilot": detail(pilot), "e8": detail(eighth)]
        server.detailResultFor = { ref in
            guard let found = details[ref.itemID] else { throw MediaProviderError.notFound }
            return found
        }
        let middle = player(of: seventh, on: server)
        await middle.handlePlaybackEnded()
        XCTAssertEqual(middle.nextEpisode?.ratingKey, "e8")
        XCTAssertNil(middle.remediaAlsoLike)
        XCTAssertGreaterThan(middle.countdownSeconds, 0, "a next episode counts down, as before")
        middle.cancelCountdown()
        XCTAssertEqual(server.relatedKinds, [])

        let last = player(of: eighth, on: server)
        await last.handlePlaybackEnded()
        XCTAssertEqual(last.postVideoState, .showingEpisodeSummary)
        XCTAssertEqual(last.nextEpisode?.ratingKey, "pilot")
        XCTAssertEqual(last.remediaAlsoLike?.title.ref.itemID, "new show")
        XCTAssertEqual(last.countdownSeconds, RemediaUpNextWait.alsoLikeCountdown, "the card counts down to its own end")
        // Put away, the card is gone for good: no pill, and the episode's end closes the player.
        last.closePostVideo(byViewer: false)
        XCTAssertFalse(last.upNextCollapsed, "a put-away card left a pill")
        XCTAssertEqual(last.postVideoState, .hidden)
        XCTAssertEqual(last.countdownSeconds, 0)
        await last.finishPlayback()
        XCTAssertEqual(last.postVideoState, .hidden, "the card came back at the episode's end")
        XCTAssertTrue(last.shouldDismiss)
    }

    /// Dismiss, or Back, on the card while the film plays puts it away for good: no pill, no second lookup, no
    /// card at the film's end, and the player closes there as it does for a title nothing follows.
    func test_dismissedWhileTheFilmPlays_theCardIsGoneForGood_noPill_noSecondLookup_andTheEndClosesThePlayer() async {
        autoplayAsANewInstallHasIt()
        let server = server(similar: [(title("pick"), byDirector)])
        server.detailResult = detail(title("pick"))
        let player = player(of: title("film"), on: server)
        await player.handlePlaybackEnded()
        XCTAssertEqual(player.postVideoState, .showingEpisodeSummary)

        player.closePostVideo()   // Dismiss or Back

        XCTAssertFalse(player.upNextCollapsed, "a dismissed card left a pill")
        XCTAssertFalse(player.showsSkipPill)
        XCTAssertEqual(player.postVideoState, .hidden)
        XCTAssertNil(player.nextEpisode)
        XCTAssertEqual(player.countdownSeconds, 0, "the countdown went on after the card was put away")
        XCTAssertFalse(player.shouldDismiss, "the film closed while it still plays")
        // Back at the credits (a seek back, then forward) and at the end: nothing comes back.
        await player.handlePlaybackEnded()
        XCTAssertEqual(player.postVideoState, .hidden, "the card came back at the credits")
        await player.finishPlayback()   // the film's end
        XCTAssertEqual(player.postVideoState, .hidden, "the card came back at the film's end")
        XCTAssertTrue(player.shouldDismiss, "the film ended with its card gone and the player stayed open")
        XCTAssertEqual(server.relatedKinds, [.movie], "the server was asked more than once for one film")
    }

    /// The card counts down and goes away by itself, starting nothing, and does not return for the rest of the
    /// item. Over a film that is still playing the player stays open.
    func test_theCardCountsDown_thenGoesAway_startingNothing_andDoesNotReturn() async {
        autoplayAsANewInstallHasIt()
        RemediaUpNextWait.alsoLikeCountdown = 2
        addTeardownBlock { RemediaUpNextWait.alsoLikeCountdown = 30 }
        let server = server(similar: [(title("pick"), byDirector)])
        server.detailResult = detail(title("pick"))
        let player = player(of: title("film"), on: server)
        addTeardownBlock { @MainActor in player.cancelCountdown() }
        await player.handlePlaybackEnded()
        XCTAssertEqual(player.countdownSeconds, 2)

        await eventually { player.postVideoState == .hidden }
        for _ in 0..<150 where player.postVideoState != .hidden { try? await Task.sleep(for: .milliseconds(30)) }
        XCTAssertEqual(player.postVideoState, .hidden, "the card never went away")
        XCTAssertFalse(player.upNextCollapsed, "the card folded into a pill instead of going")
        XCTAssertNil(player.nextEpisode)
        XCTAssertEqual(player.metadata.ratingKey, "film", "the card's end started the pick")
        XCTAssertFalse(player.shouldDismiss, "the film closed while it still plays")

        await player.handlePlaybackEnded()
        XCTAssertEqual(player.postVideoState, .hidden, "the card returned for the rest of the item")
        await player.finishPlayback()
        XCTAssertTrue(player.shouldDismiss)
        XCTAssertEqual(server.relatedKinds, [.movie])
    }

    /// A title that ends under the counting card: the countdown goes on, and when it ends the card goes and the
    /// player closes, since the title is over.
    func test_aTitleThatEndsUnderTheCountingCard_closesThePlayerWhenTheCountdownEnds() async throws {
        autoplayAsANewInstallHasIt()
        RemediaUpNextWait.alsoLikeCountdown = 8
        addTeardownBlock { RemediaUpNextWait.alsoLikeCountdown = 30 }
        let bundle = Bundle(for: RemediaAlsoLikeTests.self)
        let clip = try XCTUnwrap(bundle.url(forResource: "muted-subtitles", withExtension: "mkv")
            ?? bundle.url(forResource: "muted-subtitles", withExtension: "mkv", subdirectory: "Fixtures"))
        let server = server(similar: [(title("pick"), byDirector)])
        server.detailResult = detail(title("pick"))
        let player = player(of: title("film"), on: server, clip: clip, seconds: 40, credits: 2)
        addTeardownBlock { @MainActor in player.stopPlayback() }
        let start = Task { @MainActor in await player.startPlayback() }
        for _ in 0..<600 where player.postVideoState != .showingEpisodeSummary { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(player.postVideoState, .showingEpisodeSummary, "the credits brought no card")

        await player.seek(to: 38, revealsControls: false, exact: true)
        for _ in 0..<600 where player.playbackState != .ended { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(player.playbackState, .ended, "the film did not reach its end")
        XCTAssertEqual(player.postVideoState, .showingEpisodeSummary, "the card went when the film ended")
        XCTAssertFalse(player.shouldDismiss, "the player closed under the counting card")

        for _ in 0..<400 where !player.shouldDismiss { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(player.shouldDismiss, "the countdown ended over a finished film and the player stayed open")
        XCTAssertEqual(player.postVideoState, .hidden)
        XCTAssertEqual(player.metadata.ratingKey, "film", "the card's end started the pick")
        _ = start
    }

    /// The card's countdown is not the Up Next wait: the glance and the one-minute wait leave it alone, and a
    /// move between its buttons does not stop its countdown.
    func test_theCountingCard_isNotTheUpNextWaitsToAct_andAFocusMoveDoesNotStopIt() async {
        autoplayAsANewInstallHasIt()
        let server = server(similar: [(title("pick"), byDirector)])
        server.detailResult = detail(title("pick"))
        let player = player(of: title("film"), on: server)
        addTeardownBlock { @MainActor in player.cancelCountdown() }
        await player.handlePlaybackEnded()
        XCTAssertFalse(player.remediaUpNextWaits, "the wait for a card that asks acts on the card that counts down")

        let page = PlayerPresenter.makeViewController(viewModel: player)
        page.loadViewIfNeeded()
        func cards(_ view: UIView) -> [PostVideoOverlayView] {
            (view as? PostVideoOverlayView).map { [$0] } ?? view.subviews.flatMap(cards)
        }
        let card = cards(page.view).first
        card?.onUserFocusMove?()
        XCTAssertFalse(player.isCountdownPaused, "a focus move stopped the card's countdown")
        XCTAssertGreaterThan(player.countdownSeconds, 0)
        player.cancelCountdown()   // with no countdown running, the wait would act on an Up Next card that asks
        XCTAssertFalse(player.remediaUpNextWaits, "the glance acts on the card of a title he may also like")
    }

    /// An episode's Up Next is as it was: it counts down and plays the next episode, and Dismiss mid-countdown
    /// stops the countdown, with the card still up.
    func test_aNextEpisodesCard_stillCountsDown_asItDid() async {
        autoplayAsANewInstallHasIt()
        let (seventh, eighth) = (title("e7", kind: .episode, season: 1, number: 7), title("e8", kind: .episode, season: 1, number: 8))
        let server = server(similar: [])
        server.childrenByParent["show-s1"] = [seventh, eighth]
        let (detailOfSeventh, detailOfEighth) = (detail(seventh), detail(eighth))
        server.detailResultFor = { ref in ref.itemID == "e8" ? detailOfEighth : detailOfSeventh }
        let player = player(of: seventh, on: server)
        addTeardownBlock { @MainActor in player.cancelCountdown() }
        await player.handlePlaybackEnded()
        XCTAssertEqual(player.nextEpisode?.ratingKey, "e8")
        XCTAssertEqual(player.countdownSeconds, 5)
        XCTAssertNil(player.remediaAlsoLikeUp)
    }

    /// Play on the card starts the pick as a title of its own: no list, and no pick of the film before.
    func test_playOnThePick_startsIt_andItIsATitleOfItsOwn() async {
        let server = server(similar: [(title("pick"), byDirector)])
        server.detailResult = detail(title("pick"))
        let player = player(of: title("film"), on: server)
        await player.handlePlaybackEnded()

        await player.playNextEpisode()

        XCTAssertEqual(player.metadata.ratingKey, "pick")
        XCTAssertNil(player.playQueue, "the pick left a list behind")
        XCTAssertNil(player.remediaAlsoLike, "the film's pick is still the player's")
        XCTAssertEqual(player.postVideoState, .hidden)
        // The pick ends in turn: the film it came from is not offered back.
        server.relatedContent = related([(title("film"), byDirector)])
        await player.handlePlaybackEnded()
        XCTAssertEqual(server.relatedKinds.count, 2, "the title that started was not asked for a pick of its own")
        XCTAssertNil(player.remediaAlsoLike, "the film that was just watched was offered again")
    }

    /// Skip Credits, or the film's end, while the server is still asked: the film waits for the answer.
    /// With nothing to offer the player then closes, as it did; with a pick the card comes up.
    func test_aFilmFinishedWhileItsPickIsLookedFor_waits_thenCloses_orShowsItsCard() async {
        for offers in [false, true] {
            let server = server(similar: offers ? [(title("pick"), byDirector)] : [])
            server.detailResult = detail(title("pick"))
            let gate = Gate()
            server.relatedGate = { await gate.wait() }
            let player = player(of: title("film"), on: server)
            let credits = Task { @MainActor in await player.handlePlaybackEnded() }
            await eventually { !server.relatedKinds.isEmpty }
            XCTAssertEqual(player.postVideoState, .hidden, "a film's lookup shows nothing")

            await player.finishPlayback()   // as Skip Credits does, and a film's end
            try? await Task.sleep(for: .milliseconds(300))
            XCTAssertFalse(player.shouldDismiss, "the film closed while the server was still asked")

            gate.open()
            await credits.value
            await eventually { player.shouldDismiss || player.postVideoState == .showingEpisodeSummary }
            XCTAssertEqual(player.shouldDismiss, !offers, offers ? "the player closed over a pick" : "nothing came, and the player stayed")
            XCTAssertEqual(player.postVideoState, offers ? .showingEpisodeSummary : .hidden)
            XCTAssertEqual(player.remediaAlsoLikeUp?.title.ref.itemID, offers ? "pick" : nil)
        }
    }

    /// A show's last episode that ends while the server is asked gets its card, with nothing on
    /// screen meanwhile. An episode whose season cannot be read is not known to be the last: no card.
    func test_aLastEpisodeThatEndsWhileItsPickIsLookedFor_getsItsCard_andAnEpisodeOfAnUnreadSeason_none() async {
        let eighth = title("e8", kind: .episode, season: 1, number: 8)
        let pilot = title("pilot", kind: .episode, season: 1, number: 1, show: "new show")
        let server = server(similar: [(title("new show", kind: .show), byDirector)])
        let details = ["new show": detail(title("new show", kind: .show), next: pilot), "show": detail(title("show", kind: .show)),
                       "pilot": detail(pilot)]
        server.detailResultFor = { ref in
            guard let found = details[ref.itemID] else { throw MediaProviderError.notFound }
            return found
        }
        let unread = player(of: eighth, on: server)
        await unread.finishPlayback()
        XCTAssertEqual(server.relatedKinds, [], "an episode whose season was not read was asked for a pick")
        XCTAssertTrue(unread.shouldDismiss)

        server.childrenByParent["show-s1"] = [eighth]
        let gate = Gate()
        server.relatedGate = { await gate.wait() }
        let last = player(of: eighth, on: server)
        let credits = Task { @MainActor in await last.handlePlaybackEnded() }
        await eventually { !server.relatedKinds.isEmpty }
        XCTAssertEqual(last.postVideoState, .hidden, "the card's place is held while the server is asked")
        await last.finishPlayback()
        XCTAssertFalse(last.shouldDismiss, "the episode closed while the server was still asked")

        gate.open()
        await credits.value
        await eventually { last.postVideoState == .showingEpisodeSummary }
        XCTAssertEqual(last.postVideoState, .showingEpisodeSummary, "the episode ended and its card never came")
        XCTAssertEqual(last.nextEpisode?.ratingKey, "pilot")
        XCTAssertFalse(last.shouldDismiss)
    }

    /// A film that reaches its end while the server is asked waits for the answer, and closes when
    /// the answer is that there is nothing. On a real clip in the engine, which is what says a film
    /// is over.
    func test_theFilmEndsWhileItsPickIsLookedFor_itWaits_andClosesWhenNothingComes() async throws {
        let bundle = Bundle(for: RemediaAlsoLikeTests.self)
        let clip = try XCTUnwrap(bundle.url(forResource: "muted-subtitles", withExtension: "mkv")
            ?? bundle.url(forResource: "muted-subtitles", withExtension: "mkv", subdirectory: "Fixtures"))
        let server = server(similar: [])
        let gate = Gate()
        server.relatedGate = { await gate.wait() }
        let player = player(of: title("film"), on: server, clip: clip, seconds: 40, credits: 2)
        player.remediaAlsoLikePatience = .seconds(60)
        addTeardownBlock { @MainActor in
            gate.open()
            player.stopPlayback()
        }
        let start = Task { @MainActor in await player.startPlayback() }
        for _ in 0..<600 where server.relatedKinds.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(server.relatedKinds, [.movie], "the film's credits asked for no pick")
        XCTAssertEqual(player.postVideoState, .hidden, "a film's lookup shows nothing")

        await player.seek(to: 38, revealsControls: false, exact: true)
        for _ in 0..<600 where player.playbackState != .ended { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(player.playbackState, .ended, "the film did not reach its end")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(player.shouldDismiss, "the film closed while the server was still asked")

        gate.open()
        await eventually { player.shouldDismiss }
        XCTAssertTrue(player.shouldDismiss, "nothing came, and the film stayed on its last frame")
        _ = start
    }

    // MARK: - The card

    private func labels(in view: UIView) -> [UILabel] {
        (view as? UILabel).map { [$0] } ?? view.subviews.flatMap(labels)
    }

    private func texts(of card: UIView) -> [String] {
        labels(in: card).filter { !$0.isHidden && $0.superview?.isHidden != true }.compactMap(\.text)
    }

    /// The card of a pick says "You May Also Like", the reason under it, and Play; filled again as
    /// an Up Next card it says Up Next and Play Next.
    func test_theCard_saysYouMayAlsoLike_withTheReasonUnderIt_andPlay() {
        let card = PostVideoOverlayView()
        let next = ProviderPlaybackMetadata.listing(item: title("pick"))
        let why = RemediaRelatedReason.director("Anna Voss").text

        card.configure(nextEpisode: next)
        card.remediaAlsoLike(why)
        card.setCountdown(remaining: 0, total: 0, isPaused: false)
        card.frame = CGRect(x: 0, y: 0, width: 480, height: 700)   // at the card's own width, with the ring beside the heading
        card.layoutIfNeeded()
        var shown = texts(of: card)
        XCTAssertTrue(shown.contains(RemediaAlsoLike.heading), "\(shown)")
        XCTAssertTrue(shown.contains(why), "\(shown)")
        XCTAssertTrue(shown.contains(RemediaAlsoLike.play), "\(shown)")
        XCTAssertFalse(shown.contains(String(localized: "Up Next")), "\(shown)")
        let heading = labels(in: card).first { $0.text == RemediaAlsoLike.heading }
        XCTAssertGreaterThan(heading?.bounds.width ?? 0, 100, "the heading is not drawn")

        // Counting down to its own end, the card shows the ring's count, and still says Play (not Play Now).
        card.configure(nextEpisode: next)
        card.remediaAlsoLike(why)
        card.setCountdown(remaining: 30, total: 30, isPaused: false)
        shown = texts(of: card)
        XCTAssertTrue(shown.contains("30"), "the card shows no count: \(shown)")
        XCTAssertTrue(shown.contains(RemediaAlsoLike.play), "\(shown)")
        XCTAssertFalse(shown.contains(String(localized: "Play Now")), "\(shown)")

        card.configure(nextEpisode: next)
        card.remediaAlsoLike(nil)
        shown = texts(of: card)
        XCTAssertFalse(shown.contains(why), "a pick with no reason has a line: \(shown)")

        card.configure(nextEpisode: next)
        card.setCountdown(remaining: 0, total: 0, isPaused: false)
        shown = texts(of: card)
        XCTAssertTrue(shown.contains(String(localized: "Up Next")), "\(shown)")
        XCTAssertFalse(shown.contains(RemediaAlsoLike.heading), "\(shown)")
        XCTAssertFalse(shown.contains(RemediaAlsoLike.play), "\(shown)")
    }

    /// The player's own page puts the card up for a film that had none, and the card says what it is.
    func test_thePlayersPage_putsTheCardUp_headedYouMayAlsoLike_withItsReason() async throws {
        let server = server(similar: [(title("pick"), byDirector)])
        server.detailResult = detail(title("pick"))
        let player = player(of: title("film"), on: server)
        addTeardownBlock { @MainActor in player.stopPlayback() }
        let page = PlayerPresenter.makeViewController(viewModel: player)
        page.loadViewIfNeeded()
        func cards(_ view: UIView) -> [PostVideoOverlayView] {
            (view as? PostVideoOverlayView).map { [$0] } ?? view.subviews.flatMap(cards)
        }

        await player.handlePlaybackEnded()
        await eventually { cards(page.view).first.map { self.texts(of: $0).contains(RemediaAlsoLike.heading) } == true }

        let card = try XCTUnwrap(cards(page.view).first, "the player put no card up")
        card.superview?.layoutIfNeeded()
        let shown = texts(of: card)
        XCTAssertTrue(shown.contains(RemediaAlsoLike.heading), "\(shown)")
        XCTAssertTrue(shown.contains(RemediaRelatedReason.director("Anna Voss").text), "\(shown)")
        XCTAssertTrue(shown.contains("pick") && shown.contains(RemediaAlsoLike.play), "\(shown)")
        XCTAssertFalse(shown.contains(String(localized: "Up Next")), "\(shown)")
    }

    /// The heading has two lines of the card and no more, in each language the app has: a longer
    /// one would be cut.
    func test_theHeading_fitsItsTwoLines_inEachLanguageTheAppHas() throws {
        let font = UIFont.systemFont(ofSize: 32, weight: .bold)
        for language in Bundle.main.localizations where language != "Base" {
            let words = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            let heading = words.localizedString(forKey: "You May Also Like", value: "You May Also Like", table: nil)
            // The ring that counts the card down stands beside the heading: 72 pt.
            let room = RemediaUpNextCard.width(atMost: 640, padding: 40, gap: 24, words: words) - 80 - 72
            let height = (heading as NSString).boundingRect(
                with: CGSize(width: room, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
                attributes: [.font: font], context: nil).height
            XCTAssertLessThanOrEqual(height, font.lineHeight * 2 + 1, "\(language): \"\(heading)\" needs more than two lines of \(room) pt")
            let longest = heading.split(separator: " ").map { (String($0) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
            XCTAssertLessThanOrEqual(longest, room, "\(language): a word of \"\(heading)\" is wider than the card")
        }
    }
}

/// The lines a lookup wrote.
private final class Lines: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [String] = []
    var all: [String] { lock.withLock { kept } }
    var write: @Sendable (String) -> Void { { line in self.lock.withLock { self.kept.append(line) } } }
}

/// Holds an answer back until it is opened.
private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    func open() { lock.withLock { isOpen = true } }
    /// Until it is opened, ten seconds at most: a test whose code never gets to open it fails, and does not hang the run.
    func wait() async {
        for _ in 0..<500 where !lock.withLock({ isOpen }) { try? await Task.sleep(for: .milliseconds(20)) }
    }
}
