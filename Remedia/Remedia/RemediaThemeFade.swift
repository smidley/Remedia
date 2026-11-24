// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaThemeFade.swift
//  Remedia
//
//  Artwork dissolves into a title's theme video, and the video back into the artwork: a smooth
//  fade, not a cut.
//  `ThemeBackdrop`, which the iPhone and Mac apps share, still says whether, when and which clip
//  plays, and still switches its player layer on and off in one step. What moves is the view that
//  hosts the layer, in `RemediaMotion`'s time. A clip that has its sound goes quiet with its picture.
//

import AVFoundation
import UIKit

@MainActor
enum RemediaThemeFade {
    /// One call, where the host view is made. Until a clip has a picture the view shows nothing.
    static func install(in view: ThemeVideoBackdropView) {
        let fade = Fade(view)
        view.alpha = 0
        view.backdrop.layer.actions = ["opacity": fade]
        view.backdrop.remediaFadesOut = { end in fade.leave(then: end) }
    }

    /// Takes the host view out of its page: once its picture has gone, when it is on its way out.
    static func remove(_ view: ThemeVideoBackdropView) {
        guard let fade = view.backdrop.layer.actions?["opacity"] as? Fade, fade.isLeaving else {
            return view.removeFromSuperview()
        }
        fade.removesWhenGone = true
    }
}

/// What the player layer does when its opacity is set. `ThemeBackdrop` sets it to 1 when a clip has
/// its first picture, and to 0 when the clip is let go. The layer follows at once, with none of
/// Core Animation's own quarter second, and the host view makes the motion.
@MainActor
private final class Fade: NSObject, CAAction {
    private weak var view: ThemeVideoBackdropView?
    /// The picture is on its way out, and its clip plays on until it has gone.
    private(set) var isLeaving = false
    var removesWhenGone = false

    init(_ view: ThemeVideoBackdropView) { self.view = view }

    nonisolated func run(forKey event: String, object anObject: Any, arguments dict: [AnyHashable: Any]?) {
        let shows = ((anObject as? CALayer)?.opacity ?? 0) > 0
        MainActor.assumeIsolated {
            guard let view else { return }
            if shows {
                RemediaMotion.animate { view.alpha = 1 }
            } else {
                // The clip is gone from the layer, so there is no picture left to fade.
                view.layer.removeAnimation(forKey: "opacity")
                UIView.performWithoutAnimation { view.alpha = 0 }
            }
        }
    }

    /// `ThemeBackdrop` is about to let its clip go. True when the picture is on screen and so
    /// fades out first: `end` is called once it has, and lets the clip go. A picture nobody can
    /// see has no dissolve to wait for.
    /// A clip's sound goes with its picture: stepped down here, and cut with the picture where
    /// there is no dissolve.
    func leave(then end: @escaping @MainActor () -> Void) -> Bool {
        guard let view, view.alpha > 0, view.window != nil,
              UIApplication.shared.applicationState == .active, !UIAccessibility.isReduceMotionEnabled else { return false }
        isLeaving = true
        // A clip that has its sound (only a press of its preview's sound button gives it one) goes quiet as its picture
        // goes, and is silent a step before the picture has gone. The steps are timed from here, so one
        // that runs late does not push the ones after it.
        // ponytail: six steps, not sample-accurate; an audio mix on the player's item if the steps are heard.
        if let player = view.backdrop.layer.player, !player.isMuted, player.volume > 0 {
            let clock = ContinuousClock(), start = clock.now, full = player.volume
            Task { @MainActor in
                for step in 1...6 {
                    try? await Task.sleep(until: start + .seconds(RemediaMotion.settle * Double(step) / 7), clock: clock)
                    player.volume = full * Float(6 - step) / 6
                }
            }
        }
        RemediaMotion.animate(RemediaMotion.settle, { view.alpha = 0 }, done: { [weak self] in
            self?.left()
            end()
        })
        return true
    }

    private func left() {
        isLeaving = false
        guard removesWhenGone else { return }
        removesWhenGone = false
        // Not when its page has started a clip again in the meantime.
        if let view, !view.backdrop.isActive { view.removeFromSuperview() }
    }
}
