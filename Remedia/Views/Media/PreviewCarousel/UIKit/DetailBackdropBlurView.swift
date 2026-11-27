// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//  The blur over a detail page's backdrop while the page is in its rows. Its strength is the
//  alpha of the effect view's mask: alpha on an effect view itself artifacts.

import UIKit

final class DetailBackdropBlurView: UIView {
    // Pinned dark: `.regular` follows the system appearance and turns into a white frost under Light.
    private let effectView = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let effectMask = UIView()
    private var lastProgress: CGFloat?

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isHidden = true
        effectView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(effectView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("DetailBackdropBlurView is not Storyboard-backed") }

    override func layoutSubviews() {
        super.layoutSubviews()
        if effectMask.frame != effectView.bounds { applyMask() }
    }

    /// 0 is no blur, and the view is hidden; 1 is the whole blur.
    func update(progress: CGFloat) {
        let p = max(0, min(1, progress))
        guard p != lastProgress || effectMask.frame != effectView.bounds else { return }
        lastProgress = p
        isHidden = p == 0
        effectMask.backgroundColor = UIColor.white.withAlphaComponent(p)
        applyMask()
    }

    private func applyMask() {
        effectMask.frame = effectView.bounds
        // UIKit copies effect-view masks, so reassign after changing their fill or bounds.
        effectView.mask = effectMask
    }
}
