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
