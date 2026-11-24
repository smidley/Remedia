// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaScrubUnfold.swift
//  Remedia
//
//  The box of the scrub picture unfolds upward from the needle when a scrub's first picture comes.
//  Once open it keeps its size, and each later picture of the scrub is put in it at once.
//
//  The bar as built (`PlayerProgressBarView`) put the box up with the scrub itself, empty until a
//  picture came, and for a title with no pictures empty all through the scrub. Here there is no box
//  until the scrub has a picture. The first one opens it: the box grows from a twentieth of its size
//  at the needle's tip to its own size, over `RemediaMotion.settle`, easing out. Every later picture
//  of the scrub is simply put in it, and nothing moves: however fast the scrub goes, either way, the
//  unfold is not begun again. Once the scrub is over the box is shut, and the next scrub's first
//  picture unfolds it anew.
//
//  The box unfolds about the needle's tip, which is inside the box's own frame wherever the scrub is,
//  so at a title's start and end the box grows within the place it ends in: inside the bar, which both
//  players hold inside the screen's safe area. The needle and the chapter's caption are placed as they
//  were (the caption by `RemediaChapterCaption`, from the box's frame as it ends).
//
//  With Reduce Motion on, or with the bar off screen, the first picture's box is simply there.
//  A picture that lands after the scrub is over raises nothing.
//

import UIKit

@MainActor
final class RemediaScrubUnfold {
    /// How large the box is as its unfold begins, against its own size.
    static let folded: CGFloat = 0.05

    /// Whether this scrub's box is open: its first picture has come.
    private(set) var isOpen = false
    /// How many times a box has unfolded, for the tests.
    private(set) var unfolds = 0

    /// A picture of the scrub is in `box`. The first opens the box from `tip`, the needle's tip in the
    /// box's superview. Any later picture of the scrub changes nothing.
    func pictureCame(to box: UIView, tip: CGPoint) {
        guard !isOpen else { return }
        isOpen = true
        unfolds += 1
        // A box shut in the middle of its last unfold starts this one afresh.
        box.layer.removeAnimation(forKey: "transform")
        guard box.window != nil, !RemediaMotion.isReduced() else {
            UIView.performWithoutAnimation {
                box.transform = .identity
                box.alpha = 1
            }
            return
        }
        let dx = tip.x - box.center.x, dy = tip.y - box.center.y
        UIView.performWithoutAnimation {
            box.transform = CGAffineTransform(translationX: dx, y: dy)
                .scaledBy(x: Self.folded, y: Self.folded)
                .translatedBy(x: -dx, y: -dy)
            box.alpha = 0
        }
        RemediaMotion.animate(RemediaMotion.settle) {
            box.transform = .identity
            box.alpha = 1
        }
    }

    /// The scrub is over: the box is shut, and the next scrub's first picture unfolds it anew.
    func close(_ box: UIView) {
        guard isOpen else { return }
        isOpen = false
        UIView.performWithoutAnimation { box.transform = .identity }
    }
}
