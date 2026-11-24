// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaTrackRowFormat.swift
//  Remedia
//
//  Where a track's format stands in its row of the player's audio and subtitle lists:
//  at the row's trailing edge, on the language's line, a badge for each of its words ("Dolby
//  Digital", "5.1"; "SRT"), in the look of the app's own badges (`PlayerInfoBadgeView`, the Info
//  card's): outlined letters, and no picture. The line under the language is then left to what
//  tells the track from another of its language, and a row with nothing to tell apart is one line.
//
//  A menu is 450 pt wide, which leaves a row's words 318 pt. Badges that have no room there beside
//  their language ("Unknown Language" beside any Dolby format) stand under it, on a line of their
//  own, and the row is taller by that line. So neither is cut: a first line is cut only where it is
//  wider than the row itself, as it always was.
//

import UIKit

/// A track's format as its row labels it: a badge for each of its words, in the colour the row
/// hands it. To VoiceOver it is one element, which says the words once.
final class RemediaTrackFormatLabel: UIStackView {
    /// The app's own badge, which the Info card sets beside a line of this list's size: letters of
    /// 15 pt bold in a box 22 pt high, 7 pt clear of its sides, with an outline of 2 pt and corners of 5.
    private static let font = UIFont.systemFont(ofSize: 15, weight: .bold)
    private static let between: CGFloat = 8

    private static func badgeWidth(_ word: String) -> CGFloat {
        ceil((word as NSString).size(withAttributes: [.font: font]).width) + 14
    }

    /// How wide the badges of `format` stand together.
    static func width(of format: [String]) -> CGFloat {
        format.map(badgeWidth).reduce(0, +) + between * CGFloat(max(format.count - 1, 0))
    }

    /// The badges' letters and outlines. Their row hands it its second line's colour, at rest and in focus.
    var textColor: UIColor = CardTrackListView.Metrics.secondaryColor {
        didSet { wear() }
    }

    /// Shows `format`, a badge for each of its words.
    func say(_ format: [String]) {
        axis = .horizontal
        spacing = Self.between
        isAccessibilityElement = true
        accessibilityLabel = format.joined(separator: " ")
        for word in format {
            let badge = UILabel()
            badge.text = word
            badge.font = Self.font
            badge.textAlignment = .center
            badge.layer.borderWidth = 2
            badge.layer.cornerRadius = 5
            badge.isAccessibilityElement = false
            addArrangedSubview(badge)
            // A box of its word's own width: nothing in the row can squeeze a badge.
            NSLayoutConstraint.activate([
                badge.widthAnchor.constraint(equalToConstant: Self.badgeWidth(word)),
                badge.heightAnchor.constraint(equalToConstant: 22),
            ])
        }
        wear()
    }

    private func wear() {
        for case let badge as UILabel in arrangedSubviews {
            badge.textColor = textColor
            badge.layer.borderColor = textColor.cgColor
        }
    }
}

enum RemediaTrackRowFormat {
    /// The least room between a language and its format.
    static let gap: CGFloat = 16
    /// The badges' line under a language: how much further down a second line then stands.
    static let line: CGFloat = 30

    /// Whether `format`'s badges have room on the line of `language`, `gap` clear of it. Measured, in a
    /// list as wide as a menu shows one: `CardTrackListView.menuWidth`, in the film player and in Live
    /// TV's alike (`PlayerRailPanelView.present`).
    static func fits(_ format: [String], beside language: String) -> Bool {
        typealias M = CardTrackListView.Metrics
        let room = CardTrackListView.menuWidth - 2 * M.rowInset - M.titleX - M.checkColumnX
        let title = ceil((language as NSString).size(withAttributes: [.font: M.titleFont]).width)
        return title + gap + RemediaTrackFormatLabel.width(of: format) <= room
    }

    /// Adds `label`, showing `format`, to a row's `content`, and its constraints to the row's own
    /// `constraints`, which the row activates next. A row with no format gets no label.
    ///
    /// Badges that have room beside `title` stand at the row's trailing edge, on its line. Badges that
    /// have none stand under it, where it starts, on a line of their own, and `detail`, the row's
    /// second line, stands under them. Three of the row's own constraints give way for that: its
    /// height, where its title stands, and where its second line does.
    // ponytail: a badge wider than the row itself (a codec's name of some 35 letters, which FFmpeg has
    // none of) runs past the row's end under its language; cut its word in the middle if one turns up.
    static func place(_ label: RemediaTrackFormatLabel, saying format: [String], in content: UIView, beside title: UILabel,
                      over detail: UILabel, among constraints: inout [NSLayoutConstraint]) {
        guard !format.isEmpty else { return }
        typealias M = CardTrackListView.Metrics
        label.say(format)
        label.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(label)
        guard !fits(format, beside: title.text ?? ""), let row = content.superview else {
            constraints += [
                label.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -M.checkColumnX),
                label.centerYAnchor.constraint(equalTo: title.centerYAnchor),
                label.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: gap),
            ]
            return
        }
        // A row is laid out for one line, its title in its middle, or for two: its title 13 pt down and
        // its second line 45. With its badges under its title it is laid out for two, the badges in the
        // middle of where a second line stands, and a second line of its own stands a line further down.
        let hasDetail = !detail.isHidden
        constraints.removeAll { constraint in
            (constraint.firstItem === row && constraint.firstAttribute == .height)
                || (constraint.firstItem === title && [.top, .centerY].contains(constraint.firstAttribute))
                || (constraint.firstItem === detail && constraint.firstAttribute == .top)
        }
        constraints += [
            row.heightAnchor.constraint(equalToConstant: M.twoLineRowHeight + (hasDetail ? line : 0)),
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: 13),
            label.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            label.centerYAnchor.constraint(equalTo: content.topAnchor, constant: 45 + 14),
        ]
        if hasDetail { constraints.append(detail.topAnchor.constraint(equalTo: content.topAnchor, constant: 45 + line)) }
    }
}

extension CardTrackListView.Row {
    /// A track's row, from its three parts: the language as the row's title, what tells the track
    /// apart as its second line, and its format's badges.
    init(_ parts: RemediaTrackRow, trackId: Int?, isSelected: Bool) {
        self.init(title: parts.language, subtitle: parts.detail, trackId: trackId, isSelected: isSelected, format: parts.format)
    }
}
