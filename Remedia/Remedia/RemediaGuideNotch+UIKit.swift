// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideNotch+UIKit.swift
//  Remedia
//
//  The tvOS Guide's window and corner for the notch whose rule is in RemediaCore
//  (`RemediaCore/Remedia/RemediaGuideNotch.swift`).
//

import UIKit

extension RemediaGuideNotch {
    /// Where the Guide's window ends, in the grid's content: a page margin in from the screen's right
    /// edge, where the header over the grid ends.
    static func windowRight(offsetX: CGFloat, width: CGFloat) -> CGFloat {
        offsetX + width - EPGTheme.pageMargin
    }

    /// What shows of a cut card, with the Guide's own corner.
    static func path(showing rect: CGRect) -> CGPath {
        path(showing: rect, corner: EPGTheme.columnCorner)
    }
}
