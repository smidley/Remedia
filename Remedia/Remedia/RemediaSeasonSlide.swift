// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeasonSlide.swift
//  Remedia
//
//  Changing season on a show's page puts the episode rail at the new season and slides it in
//  a few points, in the direction of travel, as it fades in: a later season comes from the
//  right, an earlier one from the left. Only the rail's own scroller moves; the artwork, the
//  heading and the season pills stay.
//

import UIKit

@MainActor
enum RemediaSeasonSlide {
    /// How far the rail starts from its place.
    static let distance: CGFloat = 14
    /// How dim it starts. Not 0: a view at alpha 0 cannot take focus, and Down may come at once.
    static let dimmest: CGFloat = 0.3

    /// Where a slide in `direction` (+1 later season, -1 earlier) starts, from where the rail is now
    /// (`x` and `alpha` as it shows now), so a second change of season goes on from there.
    static func start(direction: Int, x: CGFloat, alpha: CGFloat) -> (x: CGFloat, alpha: CGFloat) {
        let from = x + CGFloat(direction) * distance
        return (min(max(from, -distance), distance), min(alpha, dimmest))
    }

    /// Slides `scroller` in; nothing with direction 0 or Reduce Motion on, where it is simply there.
    static func run(on scroller: UIScrollView, direction: Int) {
        guard direction != 0 else { return }
        let shown = scroller.layer.presentation()
        let from = start(direction: direction, x: shown?.affineTransform().tx ?? scroller.transform.tx,
                         alpha: CGFloat(shown?.opacity ?? Float(scroller.alpha)))
        scroller.layer.removeAllAnimations()
        guard !RemediaMotion.isReduced() else {
            scroller.transform = .identity
            scroller.alpha = 1
            return
        }
        scroller.transform = CGAffineTransform(translationX: from.x, y: 0)
        scroller.alpha = from.alpha
        // Not `RemediaMotion.animate`: it begins from the presentation layer, which has not yet taken the start.
        UIView.animate(withDuration: RemediaMotion.settle, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            scroller.transform = .identity
            scroller.alpha = 1
        }
    }
}
