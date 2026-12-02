// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaScrubOffset.swift
//  Remedia
//
//  While a title is scrubbed, how far the scrub is from where the film is, signed, beside the scrub's
//  time on the seek bar: "−0:35" behind, "+2:10" ahead. The film's place is the scrub's origin tick
//  (`RemediaScrubOrigin`), so the offset keeps its origin as the scrub turns back, changes sign as it
//  crosses it, says nothing on it, and goes with its scrub. Live TV's player draws on the same bar.
//

import UIKit

nonisolated enum RemediaScrubOffset {
    /// Between the scrub's time (or the glyph beside it) and the offset.
    static let gap: CGFloat = 12
    /// A little quieter than the time it stands beside.
    static let color = UIColor.white.withAlphaComponent(0.7)

    /// The offset of `scrub` from `origin`, or nil where the two read alike. Whole seconds, truncated as the
    /// bar's own elapsed time is.
    static func text(from origin: TimeInterval, to scrub: TimeInterval) -> String? {
        guard origin.isFinite, scrub.isFinite else { return nil }
        let seconds = Int(max(0, scrub)) - Int(max(0, origin))
        guard seconds != 0 else { return nil }
        let whole = abs(seconds)
        let hours = whole / 3600, minutes = whole % 3600 / 60, secs = whole % 60
        let sign = seconds < 0 ? "\u{2212}" : "+"
        return sign + (hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs)
                                 : String(format: "%d:%02d", minutes, secs))
    }

    /// Where an offset `width` wide starts: after `trailing`, the row's right edge beside the time, or before
    /// `leading`, its left edge, where the bar ends first. Never off the bar's left.
    static func left(of width: CGFloat, after trailing: CGFloat, before leading: CGFloat, in bar: CGFloat) -> CGFloat {
        let after = trailing + gap
        return after + width <= bar ? after : max(0, leading - gap - width)
    }

    /// The offset's label, in the bar's own type, hidden until a scrub shows it.
    @MainActor static func label() -> UILabel {
        let label = UILabel()
        label.font = .monospacedDigitSystemFont(ofSize: 23, weight: .bold)   // the bar's time
        label.textColor = color
        label.alpha = 0
        // The bar's labels' shadow, so it reads on a bright picture.
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 0.32
        label.layer.shadowRadius = 6
        label.layer.shadowOffset = .zero
        return label
    }

    /// Shows `text` on the row of times at `rowTop`, beside the edges the time and its glyphs reach, and
    /// widens those edges by it, so a label at the bar's end gives way to it. Nil puts it away.
    @MainActor static func place(_ label: UILabel, text: String?, rowTop: CGFloat, in bar: CGFloat,
                                 trailing: inout CGFloat, leading: inout CGFloat) {
        guard let text else {
            label.alpha = 0
            return
        }
        label.text = text
        label.sizeToFit()
        let x = left(of: label.bounds.width, after: trailing, before: leading, in: bar)
        let after = x > trailing
        // One coming in, or changing sides, is placed outright; the bar's animation would slide it
        // across the time. The label's tag keeps the side it stood on.
        let place = { label.frame.origin = CGPoint(x: x, y: rowTop) }
        if label.alpha == 0 || label.tag != (after ? 1 : 2) { UIView.performWithoutAnimation(place) } else { place() }
        label.tag = after ? 1 : 2
        label.alpha = 1
        if after { trailing = label.frame.maxX } else { leading = min(leading, x) }
    }
}
