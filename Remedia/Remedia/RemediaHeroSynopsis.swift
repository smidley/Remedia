// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaHeroSynopsis.swift
//  Remedia
//
//  A top picture's facts line and synopsis wait while its titles are paged through. A
//  press shows the new picture and dots at once and the title as before; the facts line and the
//  synopsis come together once that title is in and no press has followed for `rest`. So five quick
//  presses show only the last title's synopsis. They are hidden by their alpha, never taken out of
//  the layout, so neither the title nor the button row moves when they come.
//

import UIKit

@MainActor
final class RemediaHeroSynopsis {
    /// How long paging rests, once a title is in, before its facts line and synopsis come.
    static let rest = RemediaMotion.settle

    private var page = 0
    private var pending: DispatchWorkItem?

    /// A page changed: `details` are hidden, to VoiceOver too, and a reveal on its way is dropped. Hand what this
    /// returns to `reveal` once the new title is in.
    func hold(_ details: [UIView]) -> Int {
        drop()
        details.forEach {
            $0.layer.removeAllAnimations()
            $0.alpha = 0
            $0.accessibilityElementsHidden = true
        }
        return page
    }

    /// The title of `page` is in: `details` come after `rest`, unless the page has changed by then.
    /// With Reduce Motion they are simply there.
    func reveal(_ details: [UIView], for page: Int) {
        guard page == self.page else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, page == self.page else { return }
            self.pending = nil
            details.forEach { $0.accessibilityElementsHidden = false }
            RemediaMotion.animate { details.forEach { $0.alpha = 1 } }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.rest, execute: work)
    }

    /// The hero is handed its titles anew: `details` show with the slide, as they always did.
    func show(_ details: [UIView]) {
        drop()
        details.forEach {
            $0.alpha = 1
            $0.accessibilityElementsHidden = false
        }
    }

    private func drop() {
        page += 1
        pending?.cancel()
        pending = nil
    }
}
