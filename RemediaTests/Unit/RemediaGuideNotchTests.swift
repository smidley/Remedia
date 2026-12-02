// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideNotchTests.swift
//  RemediaTests
//
//  A programme that runs on past the Guide's window is cut where the window ends, with a small
//  inward notch at that cut, so a long film reads as going on. A programme that ends inside the
//  window, or exactly at its edge, keeps its rounded corners. Scrolling the end into view takes
//  the notch away, and scrolling back brings it back.
//
//  The tests ask no network: the grid's layout is handed rows of places made here, and a cell is
//  handed the attributes the layout makes.
//

import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaGuideNotchTests: XCTestCase {

    // MARK: - The rule

    func test_aProgrammeThatRunsPastTheWindow_isCutThere() {
        let frame = CGRect(x: 1000, y: 0, width: 1000, height: 86)
        XCTAssertEqual(RemediaGuideNotch.cut(frame: frame, windowRight: 1800), 200)
    }

    func test_aProgrammeThatEndsExactlyAtTheWindowsEdge_isNotCut() {
        let frame = CGRect(x: 1000, y: 0, width: 800, height: 86)
        XCTAssertEqual(RemediaGuideNotch.cut(frame: frame, windowRight: 1800), 0)
    }

    func test_aProgrammeThatEndsInsideTheWindow_isNotCut() {
        let frame = CGRect(x: 1000, y: 0, width: 400, height: 86)
        XCTAssertEqual(RemediaGuideNotch.cut(frame: frame, windowRight: 1800), 0)
    }

    func test_theWindowEndsAPageMarginInFromTheScreensRightEdge() {
        XCTAssertEqual(RemediaGuideNotch.windowRight(offsetX: 300, width: 1920),
                       300 + 1920 - EPGTheme.pageMargin)
    }

    // MARK: - The layout

    private let film = EPGLayout.Span(x: 0, width: 3000)   // a long film from the timeline's start

    private func grid() -> (UICollectionView, EPGLayout) {
        let layout = EPGLayout()
        let cv = UICollectionView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), collectionViewLayout: layout)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        layout.configure(rows: [[film, EPGLayout.Span(x: 3000, width: 225)]], channelCount: 1,
                         totalMinutes: 600, timelineStart: start, now: start)
        return (cv, layout)
    }

    private func cut(_ layout: EPGLayout, item: Int = 0) -> CGFloat {
        (layout.layoutAttributesForItem(at: IndexPath(item: item, section: 0)) as? EPGCellAttributes)?.remediaRightCut ?? -1
    }

    func test_scrollingAFilmsEndIntoView_takesTheCutAway_andScrollingBack_bringsItBack() {
        let (cv, layout) = grid()
        XCTAssertGreaterThan(cut(layout), 0, "the film runs on past the window")

        cv.contentOffset = CGPoint(x: 2000, y: 0)   // the film's end, 2996, is inside the window now
        XCTAssertEqual(cut(layout), 0)

        cv.contentOffset = .zero
        XCTAssertGreaterThan(cut(layout), 0)
    }

    func test_theCut_isWhereTheWindowEnds() {
        let (cv, layout) = grid()
        cv.contentOffset = CGPoint(x: 500, y: 0)
        let frame = layout.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))!.frame
        XCTAssertEqual(frame.maxX - cut(layout), 500 + 1920 - EPGTheme.pageMargin, accuracy: 0.01)
    }

    // MARK: - The cell

    private func cell(cut: CGFloat) -> ProgramCellView {
        let cell = ProgramCellView(frame: CGRect(x: 0, y: 0, width: 600, height: 86))
        cell.transparent = true
        let attrs = EPGCellAttributes(forCellWith: IndexPath(item: 0, section: 0))
        attrs.frame = cell.frame
        attrs.remediaRightCut = cut
        cell.apply(attrs)
        cell.layoutIfNeeded()
        return cell
    }

    private func mask(_ cell: ProgramCellView) -> CGPath? { (cell.contentView.layer.mask as? CAShapeLayer)?.path }

    func test_aCutCell_showsANotchAtItsCut_andKeepsTheRestOfItsEdge() throws {
        let c = cell(cut: 100)   // shows 0...500
        let path = try XCTUnwrap(mask(c))
        let edge: CGFloat = 500
        XCTAssertFalse(path.contains(CGPoint(x: edge - 2, y: 43)), "the notch bites in at the middle of the cut")
        XCTAssertTrue(path.contains(CGPoint(x: edge - RemediaGuideNotch.depth - 2, y: 43)), "but no deeper than its depth")
        XCTAssertTrue(path.contains(CGPoint(x: edge - 2, y: 3)), "the cut's top end is square, not rounded away")
        XCTAssertTrue(path.contains(CGPoint(x: edge - 2, y: 83)))
        XCTAssertFalse(path.contains(CGPoint(x: edge + 0.5, y: 43)), "nothing shows past the cut, at the notch either")
        XCTAssertEqual(path.boundingBoxOfPath.maxX, edge, accuracy: 0.01, "the shape ends at the cut")
    }

    func test_aNotchInAShapeShorterOrNarrowerThanIt_showsNothingOutsideTheShape() {
        for rect in [CGRect(x: 0, y: 70, width: 400, height: 16),     // mostly under the ruler
                     CGRect(x: 380, y: 0, width: 6, height: 86)] {    // nearly all past the cut
            let path = RemediaGuideNotch.path(showing: rect)
            let box = path.boundingBoxOfPath
            XCTAssertGreaterThanOrEqual(box.minX, rect.minX - 0.01)
            XCTAssertGreaterThanOrEqual(box.minY, rect.minY - 0.01)
            XCTAssertLessThanOrEqual(box.maxX, rect.maxX + 0.01)
            XCTAssertLessThanOrEqual(box.maxY, rect.maxY + 0.01)
        }
    }

    func test_aCellThatIsNotCut_hasItsRoundedCornersAndNoNotch() {
        let c = cell(cut: 0)
        XCTAssertNil(mask(c), "with no cut at all the card's own corners stand")
    }

    func test_aCutCell_keepsItsTitleClearOfTheNotch() throws {
        let c = cell(cut: 100)
        let program = UnifiedProgram(id: "p", channelId: "c",
                                     title: String(repeating: "A Very Long Programme Title ", count: 6),
                                     startTime: Date(), endTime: Date().addingTimeInterval(7200))
        c.configure(program)
        c.layoutIfNeeded()
        let stack = try XCTUnwrap(stacks(in: c.contentView).first)
        let frame = stack.convert(stack.bounds, to: c.contentView)
        XCTAssertLessThanOrEqual(frame.maxX, 500 - RemediaGuideNotch.depth)
    }

    private func stacks(in view: UIView) -> [UIStackView] {
        view.subviews.flatMap { sub -> [UIStackView] in
            if let s = sub as? UIStackView, s.axis == .vertical { return [s] }
            return stacks(in: sub)
        }
    }
}
