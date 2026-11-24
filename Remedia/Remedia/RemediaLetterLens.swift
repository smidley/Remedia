// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLetterLens.swift
//  Remedia
//
//  During a fast scroll the library's A to Z strip widens around the letter in focus: just enough
//  to show the letter and its neighbours, and beside the strip, so the posters being passed can
//  still be seen. The lens is a capsule
//  beside the strip and under it, the letter before, the letter and the letter after in a column,
//  the letter large and bright. It stands in for the large letter the page put in the middle of the
//  screen, over the posters. It widens while an Up or Down arrow is held on the letters and folds when
//  it is let go; focus stays on the letter, and the list at it, until Select, Left or Back.
//
//  The lens lies over the edge of the last column of posters and never over a poster's middle, so
//  it keeps no poster from focus (measured: Back lands on a poster under it). It is hidden the
//  moment focus is anywhere but the strip.
//

import UIKit

@MainActor
final class RemediaLetterLens: UIView {

    /// When the lens is wide: while an arrow is held on the letters, from its second step on, or at
    /// once when the hold brought focus from the list (tvOS's fast scroll). A tap is never wide.
    struct Hold: Equatable {
        private(set) var isHeld = false
        private(set) var steps = 0
        private(set) var isWide = false

        mutating func pressed() {
            isHeld = true
            steps = 0
        }

        mutating func released() {
            isHeld = false
            isWide = false
        }

        /// A letter took focus: `fromStrip` from another letter, else from outside the strip.
        /// Returns whether the lens is wide now.
        mutating func moved(fromStrip: Bool) -> Bool {
            guard isHeld else { return isWide }
            steps = fromStrip ? steps + 1 : 2
            isWide = steps >= 2
            return isWide
        }
    }

    /// The letter at `index` of the strip's `letters` and the ones beside it: only the library's
    /// own, so a gap is passed over and nothing stands beyond the first or the last.
    static func around(_ index: Int, in letters: [String]) -> [String?] {
        guard letters.indices.contains(index) else { return [nil, nil, nil] }
        return [letters[safe: index - 1], letters[index], letters[safe: index + 1]]
    }

    // MARK: - On the page

    /// Call where the page puts its strip up, after the strip is in its view.
    static func install(beside strip: LibraryAlphabetBarView) {
        guard let page = strip.superview, lens(of: strip) == nil else { return }
        let lens = RemediaLetterLens(strip: strip)
        page.insertSubview(lens, belowSubview: strip)
    }

    /// Call where the page sees an Up or Down arrow go down (`true`) and come up (`false`).
    static func arrow(held: Bool, beside strip: LibraryAlphabetBarView) {
        guard let lens = lens(of: strip) else { return }
        if held {
            lens.hold.pressed()
        } else {
            lens.hold.released()
            lens.show(wide: false)
        }
    }

    private static func lens(of strip: LibraryAlphabetBarView) -> RemediaLetterLens? {
        strip.superview?.subviews.lazy.compactMap { $0 as? RemediaLetterLens }.first { $0.strip === strip }
    }

    // MARK: - The view

    /// What it shows: the letter before, the letter, the letter after. For tests.
    private(set) var shown: [String?] = [nil, nil, nil]

    private weak var strip: LibraryAlphabetBarView?
    private var hold = Hold()
    private let column = UIView()
    private let labels = [UILabel(), UILabel(), UILabel()]

    /// The column of letters beside the strip, and the capsule's reach under the strip.
    private static let columnWidth: CGFloat = 96
    private static let height: CGFloat = 188
    private static let gap: CGFloat = 4

    init(strip: LibraryAlphabetBarView? = nil) {
        self.strip = strip
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isHidden = true
        alpha = 0
        clipsToBounds = true
        backgroundColor = UIColor(white: 0, alpha: 0.55)
        layer.cornerRadius = 32
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor
        // Rows of their own, so the letter stays level with its letter in the strip when one beside it is missing.
        let rows: [CGFloat] = [44, 76, 44]
        var y = (Self.height - rows.reduce(0, +)) / 2
        for (place, label) in labels.enumerated() {
            let isLetter = place == 1
            label.font = .systemFont(ofSize: isLetter ? 64 : 30, weight: isLetter ? .bold : .semibold)
            label.textColor = .white
            label.alpha = isLetter ? 1 : 0.5
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.frame = CGRect(x: 0, y: y, width: Self.columnWidth, height: rows[place])
            y += rows[place]
            column.addSubview(label)
        }
        addSubview(column)
        NotificationCenter.default.addObserver(self, selector: #selector(focusMoved(_:)),
                                               name: UIFocusSystem.didUpdateNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemediaLetterLens is not Storyboard-backed") }

    @objc private func focusMoved(_ note: Notification) {
        guard let strip, let context = note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext
        else { return }
        guard let next = context.nextFocusedView, next.isDescendant(of: strip),
              let letters = next.superview as? UIStackView,
              let index = letters.arrangedSubviews.firstIndex(of: next) else {
            if !isHidden { hide() }
            return
        }
        let fromStrip = context.previouslyFocusedView?.isDescendant(of: strip) == true
        let wide = hold.moved(fromStrip: fromStrip)
        let titles = letters.arrangedSubviews.map { $0.subviews.lazy.compactMap { $0 as? UILabel }.first?.text ?? "" }
        shown = Self.around(index, in: titles)
        for (label, text) in zip(labels, shown) {
            label.text = text
            label.isHidden = text == nil
        }
        follow(next)
        show(wide: wide)
    }

    /// Beside `letter`, its column to the left of the strip, its capsule reaching under it.
    private var wideFrame = CGRect.zero

    private func follow(_ letter: UIView) {
        guard let strip, let page = superview else { return }
        let centre = letter.convert(letter.bounds, to: page).midY
        let top = min(max(centre - Self.height / 2, page.bounds.minY), page.bounds.maxY - Self.height)
        let reach = strip.frame.maxX - strip.frame.minX + Self.gap
        wideFrame = CGRect(x: strip.frame.minX - Self.columnWidth - Self.gap, y: top,
                           width: Self.columnWidth + Self.gap + reach, height: Self.height)
        // The column stays where its letter is, whatever the capsule's width does.
        column.frame = CGRect(x: 0, y: centre - top - Self.height / 2, width: Self.columnWidth, height: Self.height)
        // Steps with the letter: a held arrow walks about ten letters a second, and a glide trails them.
        if !isHidden { frame.origin.y = top }
    }

    /// Wide: the capsule opens out of the strip to the left. Folded: it closes into the strip and is hidden.
    private func show(wide: Bool) {
        guard let strip else { return }
        let folded = CGRect(x: strip.frame.minX, y: wideFrame.minY, width: wideFrame.maxX - strip.frame.minX,
                            height: wideFrame.height)
        if wide {
            guard isHidden || alpha < 1 else { return }
            if isHidden {
                frame = folded
                isHidden = false
            }
            RemediaMotion.animate(RemediaMotion.quick) {
                self.frame = self.wideFrame
                self.alpha = 1
            }
        } else {
            guard !isHidden else { return }
            RemediaMotion.animate(RemediaMotion.quick, {
                self.frame = folded
                self.alpha = 0
            }, done: { [weak self] in
                guard let self, self.alpha == 0 else { return }
                self.isHidden = true
            })
        }
    }

    private func hide() {
        hold.released()
        layer.removeAllAnimations()
        alpha = 0
        isHidden = true
    }
}
