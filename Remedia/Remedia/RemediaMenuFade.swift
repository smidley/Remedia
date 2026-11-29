// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaMenuFade.swift
//  Remedia
//
//  A menu with more rows than its panel holds is cut at the panel's edge, and a hard cut does not
//  say that rows follow. So its rows fade out toward an edge of the panel exactly while rows lie
//  beyond that edge: at the foot until the last row is in sight, at the top once the first has
//  gone. The fade goes by the list's own scroll offset, which tvOS moves as focus moves, so
//  nothing is animated here. A menu whose rows all fit has no fade, no mask and no object of
//  this kind.
//

import UIKit

@MainActor
final class RemediaMenuFade: NSObject, UIScrollViewDelegate {
    /// The points over which rows go from not shown to shown: two rows, so that the last row in
    /// sight is plainly dimmer than the one before it. At one row its title lost a fifth.
    static let height: CGFloat = 132
    /// How much of the rows has to lie beyond an edge for its fade to be full: half a row, so a
    /// menu that hides one row says so as plainly as one that hides ten.
    static let full: CGFloat = 33

    /// How strong the fade is at each edge, from 0 (none) to 1: as far as rows lie beyond it, up to
    /// `full`. `rows` is the height of the whole list and `panel` of the panel. The list's first
    /// and last `padding` points hold no row, so scrolled out of sight they hide none: tvOS rests
    /// the list a few points short of its end with the last row in focus.
    static func strengths(offset: CGFloat, rows: CGFloat, panel: CGFloat, padding: CGFloat) -> (top: CGFloat, foot: CGFloat) {
        guard rows > panel else { return (0, 0) }
        func strength(_ hidden: CGFloat) -> CGFloat { min(max((hidden - padding) / full, 0), 1) }
        return (strength(offset), strength(rows - panel - offset))
    }

    private let mask = CAGradientLayer()
    private let padding: CGFloat

    /// Fades `list` through a mask on `container`, the view around it, which does not scroll: a
    /// mask on the list itself would move with its rows. Nil, with nothing made, where the rows fit.
    init?(_ list: UIScrollView, in container: UIView, rows: CGFloat, panel: CGSize, padding: CGFloat) {
        guard rows > panel.height else { return nil }
        self.padding = padding
        super.init()
        mask.frame = CGRect(origin: .zero, size: panel)
        mask.locations = [0, Self.height / panel.height, 1 - Self.height / panel.height, 1] as [NSNumber]
        // At once: the list's offset is the fade's clock.
        mask.actions = ["colors": NSNull()]
        show(Self.strengths(offset: 0, rows: rows, panel: panel.height, padding: padding))
        container.layer.mask = mask
        list.delegate = self
    }

    func scrollViewDidScroll(_ list: UIScrollView) {
        show(Self.strengths(offset: list.contentOffset.y, rows: list.contentSize.height,
                            panel: list.bounds.height, padding: padding))
    }

    /// Only a mask's alpha counts: an edge is shown as far as its fade is weak.
    private func show(_ strengths: (top: CGFloat, foot: CGFloat)) {
        let shown = UIColor.black.cgColor
        mask.colors = [UIColor.black.withAlphaComponent(1 - strengths.top).cgColor, shown, shown,
                       UIColor.black.withAlphaComponent(1 - strengths.foot).cgColor]
    }
}
