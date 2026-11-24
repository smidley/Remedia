// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPlusMark.swift
//  Remedia
//
//  The small mark on the poster of a title the library does not have. Such a title is in a
//  row only while Seerr is connected, and opens a page where it can be asked for. A plus says it
//  can be; a clock says it has been, so that nobody thinks a title already requested has to be
//  requested again. A clock, as Seerr itself marks a request on its way: a tick would read as a
//  title that is there.
//
//  Two lines marked "Remedia:" in PosterCell show the mark and take it off.
//

import UIKit

@MainActor
enum RemediaPlusMark {
    /// Marks the mark's view.
    static let id = "remedia.plus"
    fileprivate static let side: CGFloat = 30

    /// Shows `item`'s mark first in a poster's top right column: for a title the library does
    /// not have. Hides it for any other, and for nil. Its view is made the first time a poster
    /// needs one.
    static func show(for item: MediaItem?, in column: UIStackView) {
        let mark = column.arrangedSubviews.lazy.compactMap { $0 as? Mark }.first
        guard let item, item.isMetadataOnly else {
            mark?.show(nil)
            return
        }
        (mark ?? made(in: column)).show(item)
    }

    private static func made(in column: UIStackView) -> Mark {
        let mark = Mark()
        column.insertArrangedSubview(mark, at: 0)
        return mark
    }
}

/// The circle and its glyph. It follows a request made from the app: the rows are made of
/// Seerr's lists, which are minutes old by then.
private final class Mark: UIView {
    private let glyph = UIImageView()
    /// The title the mark is for, while it shows.
    private var ref: MediaItemRef?

    init() {
        // A plain view is the circle: an image view of a symbol is laid out by the symbol's own
        // alignment rect, and comes out 28 pt tall for 30 asked.
        super.init(frame: .zero)
        accessibilityIdentifier = RemediaPlusMark.id
        isAccessibilityElement = true
        backgroundColor = UIColor(white: 0, alpha: 0.55)
        layer.cornerRadius = RemediaPlusMark.side / 2
        glyph.tintColor = .white
        glyph.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glyph)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: RemediaPlusMark.side),
                                     heightAnchor.constraint(equalToConstant: RemediaPlusMark.side),
                                     glyph.centerXAnchor.constraint(equalTo: centerXAnchor),
                                     glyph.centerYAnchor.constraint(equalTo: centerYAnchor)])
        NotificationCenter.default.addObserver(self, selector: #selector(asked(_:)),
                                               name: RemediaSeerrSource.askedNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ item: MediaItem?) {
        ref = item?.ref
        isHidden = item == nil
        guard let item else { return }
        draw(requested: item.isRequested == true || RemediaSeerrSource.shared.wasAsked(item.ref))
    }

    private func draw(requested: Bool) {
        glyph.image = UIImage(systemName: requested ? "clock" : "plus",
                              withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .bold))
        accessibilityLabel = requested ? String(localized: "Requested") : String(localized: "Not in your library")
    }

    @objc private func asked(_ note: Notification) {
        guard let ref, note.object as? MediaItemRef == ref else { return }
        draw(requested: true)
    }
}
