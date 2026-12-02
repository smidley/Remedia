// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideNotch.swift
//  Remedia
//
//  A programme that runs on past the Guide's window, cut where the window ends with a small notch.
//
//  The grid's rows ran on to the screen's right edge, so a long film that filled the hours on screen
//  showed no end at all, and nothing said it went on. Now the window ends a page margin in from the
//  screen's right edge (`windowRight`), as the header over the grid does, and a programme whose cell
//  runs past that line is cut there: its right side is square, with a small notch bitten into its
//  middle, in focus and at rest alike, so it reads as going on.
//
//  - The rule (`cut`) goes by the cell's frame, which is the programme's place less the gap between
//    cells: a programme that ends exactly at the window's edge, or inside it, shows its whole card
//    with its own rounded corners. So does a programme cut short by the next one's start, since its
//    card ends where the next begins, on screen.
//  - The grid's layout says the cut at every step of a scroll, as it says the cut at the channel
//    column (`leftClip`), so scrolling a film's end into view takes the notch away and scrolling
//    back brings it back, with nothing kept here.
//  - The cell's title and the recording dot keep clear of the cut and the notch.
//
//  In `EPGGuideView.swift`, each marked `// Remedia:`: `remediaRightCut` in `EPGCellAttributes` (with
//  its copy and its comparison), its line in `EPGLayout.layoutAttributesForItem`, and in
//  `ProgramCellView` the cut it keeps, the stack's and the dot's trailing constraints and the mask in
//  `applyClip`.
//

import UIKit

enum RemediaGuideNotch {
    /// How far the notch bites into a cut card, and how tall it is at the cut.
    static let depth: CGFloat = 12
    static let height: CGFloat = 30

    /// Where the Guide's window ends, in the grid's content: a page margin in from the screen's right
    /// edge, where the header over the grid ends.
    static func windowRight(offsetX: CGFloat, width: CGFloat) -> CGFloat {
        offsetX + width - EPGTheme.pageMargin
    }

    /// How much of a cell lies past the window's right edge: none for a card that ends at it or before.
    static func cut(frame: CGRect, windowRight: CGFloat) -> CGFloat {
        min(max(0, frame.maxX - windowRight), frame.width)
    }

    /// What shows of a cut card: `rect` with its left corners rounded and its right side square, with
    /// the notch bitten into its middle. One outline, so nothing shows outside `rect`; the notch and the
    /// corners shrink to fit a shape that is short (under the ruler) or narrow (nearly all cut).
    static func path(showing rect: CGRect) -> CGPath {
        let r = min(EPGTheme.columnCorner, rect.width / 2, rect.height / 2)
        let d = min(depth, max(0, rect.width - r)), h = min(height, rect.height)
        let (x0, y0, x1, y1, mid) = (rect.minX, rect.minY, rect.maxX, rect.maxY, rect.midY)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x0 + r, y: y0))
        path.addLine(to: CGPoint(x: x1, y: y0))
        path.addLine(to: CGPoint(x: x1, y: mid - h / 2))
        path.addLine(to: CGPoint(x: x1 - d, y: mid))
        path.addLine(to: CGPoint(x: x1, y: mid + h / 2))
        path.addLine(to: CGPoint(x: x1, y: y1))
        path.addArc(tangent1End: CGPoint(x: x0, y: y1), tangent2End: CGPoint(x: x0, y: y0), radius: r)
        path.addArc(tangent1End: CGPoint(x: x0, y: y0), tangent2End: CGPoint(x: x1, y: y0), radius: r)
        path.closeSubpath()
        return path
    }
}
