// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
import UIKit
@testable import Remedia

/// The letters of a result's title that the typed query matches, read as the Search page reads a name.
@MainActor
final class RemediaSearchEmphasisTests: XCTestCase {
    private func matched(_ title: String, _ query: String) -> [String] {
        RemediaSearchEmphasis.ranges(in: title, query: query).map { (title as NSString).substring(with: $0) }
    }

    func test_theQuery_isFoundAtTheStart_inAWord_andAnywhere() {
        XCTAssertEqual(matched("Alien", "alien"), ["Alien"])
        XCTAssertEqual(matched("Aliens", "alien"), ["Alien"])
        XCTAssertEqual(matched("Alien: Covenant", "ALIEN"), ["Alien"])
        XCTAssertEqual(matched("The Alien Within", "alien"), ["Alien"])
        XCTAssertEqual(matched("Nochristmas", "christmas"), ["christmas"])
    }

    func test_accentsAndPunctuation_matchAsTheSearchReadsThem_andTheTitleKeepsItsOwnLetters() {
        XCTAssertEqual(matched("Amélie", "amelie"), ["Amélie"])
        XCTAssertEqual(matched("Ocean's Eleven", "oceans"), ["Ocean's"])
        XCTAssertEqual(matched("Alien: Covenant", "alien cov"), ["Alien: Cov"])
        XCTAssertEqual(matched("Spider-Man: Homecoming", "spider man"), ["Spider-Man"])
    }

    func test_noMatch_anEmptyQuery_andAnEmptyTitle_emphasizeNothing() {
        XCTAssertEqual(matched("Prometheus", "alien"), [])
        XCTAssertEqual(matched("Alien", ""), [])
        XCTAssertEqual(matched("Alien", "  "), [])
        XCTAssertEqual(matched("", "alien"), [])
    }

    func test_everyPlaceTheQueryStands_isEmphasized() {
        XCTAssertEqual(matched("Alien vs. Alien", "alien"), ["Alien", "Alien"])
    }

    func test_theTitle_keepsItsFontAndColour_andOnlyTheMatchIsHeavier() {
        let font = UIFont.systemFont(ofSize: 24, weight: .bold)
        let text = RemediaSearchTitle.text("Aliens", matching: "alien", font: font, color: .white)
        func weight(at index: Int) -> CGFloat {
            let used = text.attribute(.font, at: index, effectiveRange: nil) as? UIFont
            let traits = used?.fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
            return traits?[.weight] as? CGFloat ?? 0
        }
        XCTAssertEqual(text.string, "Aliens")
        XCTAssertGreaterThan(weight(at: 0), weight(at: 5))
        XCTAssertEqual((text.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)?.pointSize, 24)
        XCTAssertEqual(text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor, .white)
        XCTAssertEqual(text.attribute(.foregroundColor, at: 5, effectiveRange: nil) as? UIColor, .white)
    }

    func test_aSearchCard_emphasizesItsTitle_andAReusedCardDoesNot() {
        let cell = EpisodeCollectionCell(frame: CGRect(origin: .zero, size: EpisodeCollectionCell.searchTile.frame))
        let episode = JellyfinFixtures.mediaItem("Aliens Among Us", kind: .episode, providerID: "jellyfin:a")
        cell.configure(searchResult: episode, query: "alien")
        XCTAssertEqual(cell.emphasizedTitleText, ["Alien"])
        cell.configure(searchResult: episode, query: "zzz")
        XCTAssertEqual(cell.emphasizedTitleText, [])
        cell.prepareForReuse()
        cell.configure(episode: episode, showSeasonPrefix: false)
        XCTAssertEqual(cell.emphasizedTitleText, [])
    }
}
