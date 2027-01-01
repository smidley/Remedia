// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia

final class RemediaDescribedSearchTests: XCTestCase {
    private let films = [
        RemediaDescribedSearch.Entry(title: "The Harbour Job", body: "A crew plans a heist and escapes the city in three tiny cars. heist getaway"),
        RemediaDescribedSearch.Entry(title: "Quiet Orchard", body: "A family keeps an orchard going through one hard winter."),
        RemediaDescribedSearch.Entry(title: "The Long Heist", body: "An old thief plans one last robbery of a bank."),
        RemediaDescribedSearch.Entry(title: "Night Shift", body: "A nurse works nights at a city hospital."),
    ]

    func test_aDescription_findsTheFilmWhoseWordsItHolds_best() {
        let words = RemediaDescribedSearch.words("what's the movie where they escape in tiny cars after a heist")
        XCTAssertEqual(RemediaDescribedSearch.ranked(words, in: films, minimum: 2, limit: 12), [0])
    }

    func test_fillerWords_andWordEndings_doNotCount() {
        XCTAssertEqual(RemediaDescribedSearch.words("That movie where the thieves are planning robberies"),
                       RemediaDescribedSearch.words("thieve plans robbery"))
    }

    func test_oneWordInCommon_isNotEnough() {
        let words = RemediaDescribedSearch.words("a heist in the desert with camels")
        XCTAssertEqual(RemediaDescribedSearch.ranked(words, in: films, minimum: 2, limit: 12), [])
    }

    func test_aDescription_isThreeWordsOrMore() {
        XCTAssertFalse(RemediaDescribedSearch.isDescription("the office"))
        XCTAssertTrue(RemediaDescribedSearch.isDescription("office party episode"))
    }

    func test_aShowNamedInTheSentence_isFound_theLongestName() {
        let shows = ["Office", "The Office Annex", "You", "Quiet Orchard"]
        XCTAssertEqual(RemediaDescribedSearch.show(in: "the office annex where someone yells", among: shows), 1)
        XCTAssertEqual(RemediaDescribedSearch.show(in: "that one in the office where you see", among: shows), 0)
        XCTAssertNil(RemediaDescribedSearch.show(in: "a film about officers", among: shows))
    }

    func test_theShowsOwnName_isNotAWordToMatch() {
        XCTAssertEqual(RemediaDescribedSearch.words("the office michael yells", without: "The Office"),
                       RemediaDescribedSearch.words("michael yells"))
    }

    // MARK: Find a Line

    private func cue(_ id: Int, _ start: TimeInterval, _ text: String) -> SubtitleCue {
        SubtitleCue(id: id, startTime: start, endTime: start + 2, text: text)
    }

    func test_rememberedWords_findTheirLine_evenAcrossTwoCues() {
        let cues = [cue(0, 10, "Good morning."), cue(1, 20, "No! God!"), cue(2, 22, "No, God, please, no!"),
                    cue(3, 60, "Please sit down.")]
        XCTAssertEqual(RemediaLineSearch.lines(matching: "no god please no", in: cues).first?.time, 22)
        XCTAssertEqual(RemediaLineSearch.lines(matching: "god no god", in: cues).first?.time, 20)
        XCTAssertEqual(RemediaLineSearch.lines(matching: "sit down please", in: cues).map(\.time), [60])
        XCTAssertTrue(RemediaLineSearch.lines(matching: "flying elephants", in: cues).isEmpty)
        XCTAssertTrue(RemediaLineSearch.lines(matching: "  ", in: cues).isEmpty)
    }
}

@MainActor
final class RemediaDescribedRowsTests: XCTestCase {
    private func item(_ id: String, _ kind: MediaKind, _ title: String, _ overview: String) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: "srv", itemID: id), kind: kind, title: title, sortTitle: nil,
                  overview: overview, year: 2020, runtime: 1800, parentRef: nil, grandparentRef: nil,
                  episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil), parentArtwork: nil,
                  grandparentArtwork: nil)
    }

    private func title(_ item: MediaItem, tags: [String] = []) -> RemediaNetworkTitle {
        RemediaNetworkTitle(item: item, studios: [], added: nil, rating: nil, tags: tags)
    }

    func test_aSentence_givesTheFilmsItDescribes_andTheNamedShowsEpisodes() async {
        let films = [title(item("f1", .movie, "The Harbour Job", "A crew escapes in tiny cars."), tags: ["heist"]),
                     title(item("s1", .show, "The Depot", "Life in a parcel depot."))]
        var asked: [String] = []
        let found = await RemediaDescribedRows.found("the depot where Tobias comes back", titles: { films }, episodes: { show in
            asked.append(show.title)
            return [self.item("e1", .episode, "The Plan", "Marta frames Tobias, who has just come back."),
                    self.item("e2", .episode, "Stock Take", "Everyone counts boxes.")]
        })
        XCTAssertEqual(asked, ["The Depot"])
        XCTAssertEqual(found.showName, "The Depot")
        XCTAssertEqual(found.episodes.map(\.title), ["The Plan"])
        XCTAssertFalse(found.pending)

        let heist = await RemediaDescribedRows.found("a heist with tiny cars", titles: { films }, episodes: { _ in [] })
        XCTAssertEqual(heist.described.map(\.title), ["The Harbour Job"])
        XCTAssertNil(heist.showName)
    }

    func test_theRows_followTheNameMatches_andReplaceNoResults() {
        var found = RemediaDescribedRows.Found(query: "q")
        found.described = [item("f1", .movie, "The Harbour Job", ""), item("f2", .movie, "Quiet Orchard", "")]
        found.showName = "The Depot"
        found.episodes = [item("e1", .episode, "The Plan", "")]
        let alone = RemediaDescribedRows.sections([.searchState()], with: found, for: "q", failed: false)
        XCTAssertEqual(alone.map(\.title), ["Episodes of The Depot", "Matches by Description"])
        let named = HomeSectionData.searchGrid(id: .searchGroup("titles"), title: "Movies & TV", items: [found.described[0]])
        let after = RemediaDescribedRows.sections([named], with: found, for: "q", failed: false)
        XCTAssertEqual(after.map(\.title), ["Movies & TV", "Episodes of The Depot", "Matches by Description"])
        XCTAssertEqual(after.last?.items.map(\.title), ["Quiet Orchard"])
        XCTAssertEqual(RemediaDescribedRows.sections([named], with: found, for: "another", failed: false).count, 1)
    }

    func test_aTitleSpelledWithSymbols_isFoundByItsLetters() async {
        let films = [title(item("f1", .movie, "Ri¢h Harvest", "")),
                     title(item("f2", .movie, "Ca$h for the Harvest", "")),
                     title(item("f3", .movie, "Rich Soil", "A rich harvest, richly told."))]
        func spelled(_ query: String) async -> [String] {
            await RemediaDescribedRows.found(query, titles: { films }, episodes: { _ in [] }).spelled.map(\.title)
        }
        let whole = await spelled("rich harvest"), started = await spelled("ric"), cash = await spelled("cash")
        XCTAssertEqual(whole, ["Ri¢h Harvest"])
        XCTAssertEqual(started, ["Ri¢h Harvest"])   // a title with no symbol is the server's to find
        XCTAssertEqual(cash, ["Ca$h for the Harvest"])
    }

    func test_aSpelledTitle_joinsTheNameMatches_once() {
        var found = RemediaDescribedRows.Found(query: "q")
        found.spelled = [item("f1", .movie, "Ri¢h Harvest", "")]
        XCTAssertEqual(RemediaDescribedRows.sections([.searchState()], with: found, for: "q", failed: false).map(\.title), ["Movies & TV"])
        let named = HomeSectionData.searchGrid(id: .searchGroup("titles"), title: "Movies & TV",
                                               items: [item("f3", .movie, "Rich Soil", "")])
        let joined = RemediaDescribedRows.sections([named], with: found, for: "q", failed: false)
        XCTAssertEqual(joined.map { $0.items.map(\.title) }, [["Rich Soil", "Ri¢h Harvest"]])
        let already = RemediaDescribedRows.sections(joined, with: found, for: "q", failed: false)
        XCTAssertEqual(already.map { $0.items.count }, [2])
    }

    func test_theLibraryIsRead_forANameToo_andASentencesRowsAreKept() {
        XCTAssertTrue(RemediaDescribedRows.waiting("rich", failed: false).pending)
        XCTAssertFalse(RemediaDescribedRows.waiting("the depot party", failed: true).pending)
        // The same sentence asked again keeps its rows while it is worked out anew.
        var held = RemediaDescribedRows.Found(query: "the depot party")
        held.described = [item("f1", .movie, "The Harbour Job", "")]
        XCTAssertEqual(RemediaDescribedRows.waiting("the depot party", after: held, failed: false).described.count, 1)
        XCTAssertEqual(RemediaDescribedRows.waiting("another long sentence", after: held, failed: false).described.count, 0)
    }
}

@MainActor
final class RemediaFindLineTests: XCTestCase {
    private func server(_ fake: FakeJellyfinServer) -> JellyfinProvider {
        JellyfinProvider(serverID: "find-line", displayName: "NAS", userID: "viewer",
                         client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture", transport: fake.transport))
    }

    func test_theLinesOfATitle_comeFromItsTextSubtitles() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("Items/f1", body: #"{"Id":"f1","MediaSources":[{"Id":"src","MediaStreams":[{"Index":0,"Type":"Video"},{"Index":2,"Type":"Subtitle","Codec":"pgssub","Language":"eng","IsTextSubtitleStream":false},{"Index":3,"Type":"Subtitle","Codec":"subrip","Language":"eng","IsTextSubtitleStream":true,"IsForced":true},{"Index":4,"Type":"Subtitle","Codec":"subrip","Language":"eng","IsTextSubtitleStream":true}]}]}"#)
        fake.respond("Videos/f1/src/Subtitles/4/Stream.srt", body: "1\n00:12:04,000 --> 00:12:06,000\nNo! God!\n")
        let found = try await server(fake).remediaSubtitleLines(of: .init(providerID: "find-line", itemID: "f1"), preferred: ["en-US"])
        XCTAssertEqual(found?.sourceID, "src")
        XCTAssertEqual(found?.cues.map(\.text), ["No! God!"])
    }

    func test_aTitleWithPictureSubtitlesAlone_hasNoLines() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("Items/f2", body: #"{"Id":"f2","MediaSources":[{"Id":"src","MediaStreams":[{"Index":2,"Type":"Subtitle","Codec":"pgssub","IsTextSubtitleStream":false}]}]}"#)
        let found = try await server(fake).remediaSubtitleLines(of: .init(providerID: "find-line", itemID: "f2"))
        XCTAssertNil(found)
    }

    func test_aVersionWithTextSubtitles_isReadWhenTheFirstHasNone() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("Items/f3", body: #"{"Id":"f3","MediaSources":[{"Id":"pictures","MediaStreams":[{"Index":2,"Type":"Subtitle","IsTextSubtitleStream":false}]},{"Id":"words","MediaStreams":[{"Index":1,"Type":"Subtitle","IsTextSubtitleStream":true}]}]}"#)
        fake.respond("Videos/f3/words/Subtitles/1/Stream.srt", body: "1\n00:00:01,000 --> 00:00:02,000\nHello\n")
        let found = try await server(fake).remediaSubtitleLines(of: .init(providerID: "find-line", itemID: "f3"))
        XCTAssertEqual(found?.sourceID, "words")
    }

    func test_theList_saysWhenEachLineIs_andWhatIsWrong() {
        var played: [TimeInterval] = []
        var again = 0
        let found = RemediaFindLine.list(.lines([.init(time: 724, text: String(repeating: "word ", count: 30))]),
                                         play: { played.append($0) }, again: { again += 1 })
        XCTAssertNil(found.note)
        XCTAssertEqual(found.rows.first?.first?.detail, "12:04")
        XCTAssertLessThan(found.rows.first?.first?.title.count ?? 100, 50)
        found.rows.first?.first?.handler()
        XCTAssertEqual(played, [724])
        let none = RemediaFindLine.list(.lines([]), play: { _ in }, again: { again += 1 })
        XCTAssertNotNil(none.note)
        none.rows.first?.first?.handler()
        XCTAssertEqual(again, 1)
        XCTAssertNotNil(RemediaFindLine.list(.noSubtitles, play: { _ in }, again: {}).note)
        XCTAssertNotNil(RemediaFindLine.list(.failed, play: { _ in }, again: {}).note)
    }

    // tvOS has one keyboard: a text entry over Search takes it from the Search keys.
    func test_aTextEntryThatCloses_givesTheKeyboardBack_toItsWindow() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let given = XCTNSNotificationExpectation(name: RemediaProfileGate.gaveTheKeyboardBack, object: window)
        let entry = TextEntryViewController(title: "Find a Line", initialText: "", onCommit: { _ in })
        await withCheckedContinuation { done in
            window.rootViewController?.present(entry, animated: false) { done.resume() }
        }
        // From the screen under it: the system keyboard may be presented over the entry.
        window.rootViewController?.dismiss(animated: false)
        await fulfillment(of: [given], timeout: 3)
    }
}
