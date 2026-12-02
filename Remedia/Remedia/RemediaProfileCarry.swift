// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// Once a profile is entered from Who's Watching, its face travels from the screen into the
/// closed sidebar's picture, where the app shows who is watching. Nothing travels where that
/// picture is not on screen (the capsule is hidden on some pages, or the sidebar is open). With
/// Reduce Motion the picture is lit for a moment instead.
///
/// The copy lies on Who's Watching's own window, over its fading page: it takes no press and no
/// focus, and it is gone when the motion ends. The app's window has the remote from the start.
enum RemediaProfileCarry {
    /// The closed sidebar's picture (`ShellSidebarViewController`'s `pillAvatar`).
    static weak var face: UIView?
    /// The copy on its way, for the tests.
    private(set) static weak var flying: UIView?
    /// How long the picture stays lit with Reduce Motion.
    static var lit: TimeInterval = RemediaMotion.settle * 3

    /// Carries `source`, a face on Who's Watching's window `over`, into the sidebar's picture.
    static func carry(_ source: UIView?, in over: UIWindow) {
        guard let face, shows(face) else { return }
        guard !RemediaMotion.isReduced() else { return light(face) }
        guard let source, let copy = source.snapshotView(afterScreenUpdates: false) else { return }
        let start = source.convert(source.bounds, to: over)
        let end = face.convert(face.bounds, to: over)
        guard start.width > 0, end.width > 0 else { return }
        copy.frame = start
        copy.isUserInteractionEnabled = false
        copy.accessibilityElementsHidden = true
        over.addSubview(copy)
        flying = copy
        let wasAlpha = face.alpha
        face.alpha = 0
        let scale = end.width / start.width
        RemediaMotion.animate(RemediaMotion.settle, {
            copy.transform = CGAffineTransform(translationX: end.midX - start.midX, y: end.midY - start.midY)
                .scaledBy(x: scale, y: scale)
        }, done: {
            copy.removeFromSuperview()
            face.alpha = wasAlpha
        })
    }

    /// Whether `view` can be seen: in a window that shows, nothing over it hidden or clear, and
    /// some of it on the window.
    static func shows(_ view: UIView) -> Bool {
        guard let window = view.window, !window.isHidden, window.alpha > 0.01 else { return false }
        var alpha: CGFloat = 1
        var next: UIView? = view
        while let v = next {
            if v.isHidden { return false }
            alpha *= v.alpha
            next = v.superview
        }
        guard alpha > 0.01 else { return false }
        return view.convert(view.bounds, to: window).intersects(window.bounds)
    }

    /// The border the picture had before it was lit, and which lighting is the latest: a second
    /// lighting inside the first's time keeps the first's border to put back.
    private static var unlit: (width: CGFloat, color: CGColor?)?
    private static var lighting = 0

    private static func light(_ face: UIView) {
        if unlit == nil { unlit = (face.layer.borderWidth, face.layer.borderColor) }
        lighting += 1
        let this = lighting
        face.layer.borderColor = UIColor.white.cgColor
        face.layer.borderWidth = 4
        DispatchQueue.main.asyncAfter(deadline: .now() + lit) {
            guard this == lighting, let was = unlit else { return }
            face.layer.borderWidth = was.width
            face.layer.borderColor = was.color
            unlit = nil
        }
    }
}
