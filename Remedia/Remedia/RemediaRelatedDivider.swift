// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaRelatedDivider.swift
//  Remedia
//
//  The line between a title's collections and the titles related to it, in the Related row of
//  its page. The row is the page's shelf of posters, at its own pitch. The line stands in the
//  gap between two posters, so no poster moves for it. While the collection before it has focus,
//  whose covers come out into that gap, the line is away.
//

import UIKit

@MainActor
enum RemediaRelatedDivider {
    static let id = "remedia.related.divider"

    /// Puts the line after the first `place` posters of a shelf of posters, or takes it away for
    /// nil. `overshoot` is what the shelf was given at its left. Call it each time the shelf is
    /// filled in: the cell is used again for other rows.
    static func place(in shelf: ShelfRowCell, after place: Int?, overshoot: CGFloat, captionHeight: CGFloat = 0) {
        guard let tiles = shelf.rowCollectionView else { return }
        let standing = tiles.subviews.compactMap { $0 as? Line }.first
        guard let place else {
            standing?.removeFromSuperview()
            return
        }
        let line = standing ?? Line()
        line.captionHeight = captionHeight
        line.before = place - 1
        line.setNeedsLayout()
        if line.superview == nil { tiles.addSubview(line) }
        // Midway in the gap before poster `place`. The row's own height is not known yet when a
        // shelf is filled in, so the line is as tall as the row and draws its stroke in its middle.
        let kind = ShelfRowCell.TileKind.poster
        let middle = kind.leading + overshoot + CGFloat(place) * kind.pitch - kind.gap / 2
        line.frame = CGRect(x: middle - Line.width / 2, y: 0, width: Line.width, height: tiles.bounds.height)
        line.followFocus()
    }

    /// One hairline, level with the posters and half their height. It scrolls with the posters,
    /// and is never a stop for focus.
    private final class Line: UIView {
        /// The line's own weight. The line between the cast and the crew is another, and
        /// `RemediaCrewDividerCell.width` is the width of that line's place.
        static let width: CGFloat = 2
        private let stroke = UIView()
        var captionHeight: CGFloat = 0
        /// The place of the poster before the line, counted from the row's first: the last collection's.
        var before = 0
        /// Whether that poster has focus, as last asked.
        private var covered = false
        /// The wait before the line comes back.
        private var returning: Task<Void, Never>?

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            autoresizingMask = .flexibleHeight
            stroke.accessibilityIdentifier = RemediaRelatedDivider.id
            stroke.isUserInteractionEnabled = false
            stroke.backgroundColor = UIColor.white.withAlphaComponent(0.18)
            stroke.layer.cornerRadius = Self.width / 2
            addSubview(stroke)
            NotificationCenter.default.addObserver(self, selector: #selector(followFocus(_:)), name: UIFocusSystem.didUpdateNotification, object: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("RemediaRelatedDivider.Line is not Storyboard-backed") }

        /// A collection's poster in focus stands on covers that come out into the gap after it
        /// (`RemediaCollectionFan`), which is where the line stands. So the line is away while the
        /// poster before it has focus. When focus has left, the covers fold back on tvOS's own
        /// clock, in a little under `RemediaMotion.quick`: the line waits that long, then comes
        /// back. Asked at each focus move, and when the line is placed: a row filled in again under
        /// focus tells of no move. The line is not drawn under the posters instead: half of it
        /// would show beside a leaning cover.
        @objc func followFocus(_: Notification? = nil) {
            let covered = (superview as? UICollectionView).flatMap(TileLongPress.focusedCell(in:))?.item == before
            guard covered != self.covered else { return }
            self.covered = covered
            returning?.cancel()
            returning = nil
            guard !covered else { return RemediaMotion.animate(RemediaMotion.quick) { self.alpha = 0 } }
            returning = Task { [weak self] in
                try? await Task.sleep(for: .seconds(RemediaMotion.quick))
                guard let self, !Task.isCancelled else { return }
                RemediaMotion.animate(RemediaMotion.quick) { self.alpha = 1 }
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let height = MediaRowMetrics.poster.art.height / 2
            stroke.frame = CGRect(x: 0, y: (bounds.height - captionHeight - height) / 2, width: Self.width, height: height)
        }
    }
}
