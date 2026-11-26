// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaMenuCapsule.swift
//  Remedia
//
//  A menu's highlight is one capsule that glides between neighbouring rows while their text and
//  icons stay where they are. Another arrow press sends it on from where it is, a long jump is
//  made at once, and red is for a destructive row alone.
//
//  Each row keeps its own light icon and title on the glass, and over them an ink: the capsule's
//  colour with the row's icon and title in dark, seen only through the capsule. So at every point
//  of a glide the text under the capsule is dark and the text beside it light, on both rows, and
//  the capsule is red only over a destructive row.
//

import UIKit

@MainActor
enum RemediaMenuCapsule {
    /// Taller than a row's 66 pt pitch, as the system menu's capsule is.
    static let height: CGFloat = 74
    /// How far a row's ink reaches into a row it touches: as far as the capsule resting on it
    /// overhangs that row, so where two rows' inks overlap the split between their colours is never
    /// further than that from the edge between the rows.
    static let overhang: CGFloat = (height - 66) / 2
    /// How far a row's ink reaches toward a divider: half the 17 pt a divider takes, so the inks of
    /// the rows on either side meet in its middle and a capsule crossing it never shows the glass.
    static let acrossADivider: CGFloat = 8.5

    /// A move to a neighbouring row glides; anything else (the menu opening, a long jump) is made at once.
    static func glides(from previous: Int?, to next: Int) -> Bool {
        previous.map { abs($0 - next) == 1 } ?? false
    }

    /// Puts the one capsule on the row of `inks[next]`, from wherever it is now.
    static func move(_ inks: [RemediaMenuInk], to next: Int, from previous: Int?) {
        guard inks.indices.contains(next), let row = inks[next].superview, let list = row.superview else { return }
        list.layoutIfNeeded()
        // Where two rows' inks overlap, the one in front colours the capsule: the row it goes to.
        list.bringSubviewToFront(row)
        // As far over the row as it stands over a row of one line: a row with a second line is taller.
        let capsule = row.frame.insetBy(dx: 0, dy: -overhang)
        if glides(from: previous, to: next) {
            RemediaMotion.animate(RemediaMotion.quick) { inks.forEach { $0.show(capsule, in: list) } }
        } else {
            inks.forEach { $0.show(capsule, in: list, atOnce: true) }
        }
    }
}

/// A row's side of the capsule: the capsule's colour (its `backgroundColor`) and `content`, the
/// row's icon and title drawn for the capsule, all seen only where the capsule is. Hidden from
/// VoiceOver: the row's own title is what is read.
final class RemediaMenuInk: UIView {
    private let lens = UIView()
    private let hole = UIView()
    private let content: UIView
    private var top: NSLayoutConstraint?
    private var bottom: NSLayoutConstraint?

    init(showing content: UIView) {
        self.content = content
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        hole.backgroundColor = .black
        hole.layer.cornerRadius = RemediaMenuCapsule.height / 2
        hole.layer.cornerCurve = .continuous
        lens.addSubview(hole)
        mask = lens
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Lays the ink over `row`, over everything the row has so far, its content where the row's is.
    func cover(_ row: UIView) {
        row.addSubview(self)
        let top = topAnchor.constraint(equalTo: row.topAnchor, constant: -RemediaMenuCapsule.overhang)
        let bottom = bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: RemediaMenuCapsule.overhang)
        (self.top, self.bottom) = (top, bottom)
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: row.leadingAnchor),
            trailingAnchor.constraint(equalTo: row.trailingAnchor),
            top, bottom,
            content.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            content.topAnchor.constraint(equalTo: row.topAnchor),
            content.bottomAnchor.constraint(equalTo: row.bottomAnchor),
        ])
    }

    /// Reaches across a divider above the row, or below it, instead of into the row it touches.
    func reach(dividerAbove: Bool, dividerBelow: Bool) {
        top?.constant = -(dividerAbove ? RemediaMenuCapsule.acrossADivider : RemediaMenuCapsule.overhang)
        bottom?.constant = dividerBelow ? RemediaMenuCapsule.acrossADivider : RemediaMenuCapsule.overhang
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        lens.frame = bounds
    }

    /// Where the capsule is headed, in `space`'s coordinates.
    func capsule(in space: UIView) -> CGRect { convert(hole.frame, to: space) }

    func show(_ capsule: CGRect, in space: UIView, atOnce: Bool = false) {
        let frame = convert(capsule, from: space)
        guard atOnce else { return hole.frame = frame }
        // A glide still on its way would go on drawing the capsule where it was headed.
        hole.layer.removeAllAnimations()
        UIView.performWithoutAnimation { hole.frame = frame }
    }

    /// Whether a glide of the capsule is on its way.
    var isGliding: Bool { !(hole.layer.animationKeys() ?? []).isEmpty }
}
