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

    func test_aName_asksNothing() {
        XCTAssertFalse(RemediaDescribedRows.waiting("the depot", failed: false).pending)
        XCTAssertTrue(RemediaDescribedRows.waiting("the depot party", failed: false).pending)
        XCTAssertFalse(RemediaDescribedRows.waiting("the depot party", failed: true).pending)
    }
}
