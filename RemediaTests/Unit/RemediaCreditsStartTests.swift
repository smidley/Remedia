import XCTest
@testable import Remedia

/// Where a title's credits start when its server marks none.
final class RemediaCreditsStartTests: XCTestCase {
    private func chapter(_ title: String?, at seconds: Int) -> TitleChapter {
        TitleChapter(id: nil, tag: title, index: nil, startTimeOffset: seconds * 1000, endTimeOffset: nil, thumb: nil)
    }

    func test_aChapterNamedForTheCredits_isWhereTheyStart() {
        let chapters = [chapter("Chapter 1", at: 0), chapter("The Finale", at: 5000), chapter("End Credits", at: 6600)]
        XCTAssertEqual(RemediaMarkers.creditsStart(chapters, duration: 7000), 6600)
        XCTAssertEqual(RemediaMarkers.creditsStart([chapter("Closing credits", at: 6500)], duration: 7000), 6500)
        XCTAssertEqual(RemediaMarkers.creditsStart([chapter("Outro", at: 6500)], duration: 7000), 6500)
    }

    func test_plainChapters_orACreditsChapterEarlyInTheFilm_sayNothing() {
        XCTAssertNil(RemediaMarkers.creditsStart([chapter("Chapter 1", at: 0), chapter("Chapter 24", at: 6600)], duration: 7000))
        XCTAssertNil(RemediaMarkers.creditsStart([chapter("Opening Credits", at: 60)], duration: 7000))
        XCTAssertNil(RemediaMarkers.creditsStart([chapter(nil, at: 6600)], duration: 7000))
        XCTAssertNil(RemediaMarkers.creditsStart([chapter("Opening Credits", at: 0)], duration: 200))
        XCTAssertNil(RemediaMarkers.creditsStart([chapter("End Credits", at: 5)], duration: 200))
        XCTAssertEqual(RemediaMarkers.creditsStart([chapter("End Credits", at: 150), chapter("Credits", at: 170)], duration: 200), 150)
    }

    func test_aFilmWithNoMark_isGuessedThreeMinutesFromItsEnd_andAShortOneIsNot() {
        XCTAssertEqual(RemediaMarkers.guessedCreditsStart(ofAFilmLasting: 6000), 5820)
        XCTAssertNil(RemediaMarkers.guessedCreditsStart(ofAFilmLasting: 600))
    }
}
