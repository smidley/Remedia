// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfileRow.swift
//  Remedia
//
//  The sidebar's top row, in focus. On its own the row has no capsule: in focus its picture grows by
//  four points and its name brightens. The row of the page that is open keeps its own faint
//  capsule meanwhile, which then read as the row in focus. Remedia lights the profile row in focus
//  as any row in focus is lit, and while it is, no other row is lit.
//

import UIKit

@MainActor
enum RemediaProfileRow {
    /// The capsule behind the profile row in focus. It is in the sidebar's card, under the list:
    /// the row's picture stands close under the list's top, so a capsule as tall as a row's and
    /// centred on the picture starts above the list, which would cut it.
    final class Capsule: UIView {
        /// The colour of the row's second line at rest, as the sidebar set it.
        fileprivate var captionAtRest: UIColor?
    }

    /// Lights the profile row, or puts it out. Called last where the sidebar has dressed the row,
    /// so what the sidebar set for a row out of focus stands. `colors` are those of any row in focus,
    /// `centre` is how far under the row's top its picture's middle is, `height` a row's capsule's.
    static func light(_ row: UICollectionViewCell, _ lit: Bool, as colors: (background: UIColor, content: UIColor),
                      name: UILabel, caption: UILabel, icon: UIView, centre: CGFloat, height: CGFloat) {
        guard let list = row.superview as? UICollectionView, let card = list.superview else { return }
        let capsule = card.subviews.lazy.compactMap { $0 as? Capsule }.first ?? {
            let made = Capsule()
            made.isUserInteractionEnabled = false
            made.isHidden = true
            card.insertSubview(made, belowSubview: list)
            return made
        }()
        let was = !capsule.isHidden
        capsule.captionAtRest = capsule.captionAtRest ?? caption.textColor
        if lit {
            name.textColor = colors.content
            caption.textColor = colors.content.withAlphaComponent(0.6)
            icon.tintColor = colors.content
        } else {
            caption.textColor = capsule.captionAtRest
        }
        guard lit != was else { return }
        // It is there, and gone, at once, outside the focus move's animation: a capsule that faded
        // out behind the move would read as a second row in focus.
        UIView.performWithoutAnimation {
            // The list stands at its top while its first row is in focus.
            capsule.frame = CGRect(x: list.frame.minX + row.frame.minX, y: list.frame.minY + row.frame.minY + centre - height / 2,
                                   width: row.frame.width, height: height)
            capsule.layer.cornerRadius = height / 2
            capsule.backgroundColor = colors.background
            capsule.isHidden = !lit
            for case let other as ShellSidebarRowCell in list.visibleCells { other.remediaRepaint() }
        }
    }

    /// Whether the profile row of `row`'s sidebar is lit.
    static func isLit(beside row: UICollectionViewCell) -> Bool {
        row.superview?.superview?.subviews.contains { ($0 as? Capsule)?.isHidden == false } == true
    }
}
