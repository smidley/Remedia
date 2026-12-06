// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLogoTile+UIKit.swift
//  Remedia
//
//  The tvOS Guide's side of a logo's tile: its colour, the tile kept with the picture, and the
//  view that draws the logo on it. The rule that chooses a tile is in RemediaCore
//  (`RemediaCore/Remedia/RemediaLogoTile.swift`).
//
//  In `EPGGuideView.swift`, three lines of `ChannelColumnView`: the type of its `logo`, the line of
//  `configure` that shows a logo held in memory at once, and the line of its load that asks for the
//  picture.
//

import UIKit
import os

nonisolated extension RemediaLogoTile {
    var colour: UIColor? {
        switch self {
        case .pearl: UIColor(white: Self.pearlGrey, alpha: 1)
        case .charcoal: UIColor(white: Self.charcoalGrey, alpha: 1)
        case .mid: UIColor(white: Self.midGrey, alpha: 1)
        case .own: nil
        }
    }

    // MARK: Kept with the picture

    /// Told, on the thread that chose it, each picture a tile is chosen for. For tests.
    static let whenChosen = OSAllocatedUnfairLock<(@Sendable (UIImage) -> Void)?>(initialState: nil)

    /// What a picture's tile is kept under, on the picture: one address, made once.
    nonisolated(unsafe) private static let key = UnsafeRawPointer(UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1))

    /// The tile chosen for `picture`, once one has been.
    static func kept(with picture: UIImage) -> RemediaLogoTile? {
        (objc_getAssociatedObject(picture, key) as? NSNumber).flatMap { RemediaLogoTile(rawValue: $0.intValue) }
    }

    /// `picture` where a tile has been chosen for it, and nil otherwise: what a box can show in the
    /// pass it is configured in. The Guide drawn again configures every box on screen anew, and a
    /// logo that came back a moment later, with its tile, was a blink at each guide change. A picture
    /// with no tile chosen is waited for, as a logo on its way is: shown at once, it would be given
    /// its tile after.
    static func ready(_ picture: UIImage?) -> UIImage? {
        guard let picture, kept(with: picture) != nil else { return nil }
        return picture
    }

    // ponytail: two boxes that ask for one picture at the same moment, before its tile is kept, each choose it:
    // the same answer, and 432 pixels read twice. A table of the choices under way would stop that, if it showed.
    /// `picture` once its tile is chosen: at once where one has been, and otherwise after the
    /// choosing, which is done off the caller's thread. Nothing is chosen for a caller that no
    /// longer waits: a box that was handed on shows nothing of a picture that comes late.
    static func chosen(_ picture: UIImage?) async -> UIImage? {
        if let picture, kept(with: picture) == nil, !Task.isCancelled { await choose(for: picture) }
        return picture
    }

    @concurrent
    private static func choose(for picture: UIImage) async {
        let choice = picture.cgImage.map(Self.tile(for:)) ?? .own
        objc_setAssociatedObject(picture, key, NSNumber(value: choice.rawValue), .OBJC_ASSOCIATION_RETAIN)
        whenChosen.withLock { $0 }?(picture)
    }
}
/// A channel's logo in the Guide's column: the picture as it came, on the tile kept with it.
final class RemediaChannelLogoView: UIImageView {
    /// How large a picture is drawn on a tile, as a share of the place it has: 3 pt in from the
    /// tile's edge where it fills the 52 pt a logo has over a channel's number.
    static let fit: CGFloat = 0.885
    /// The tile's corner: smaller than the box's own 14, as the tile is smaller than the box.
    static let corner: CGFloat = 8

    /// The tile: in the logo's own superview, under the logo, where the logo's place is. Hidden
    /// while there is none to show.
    let backing = UIView()
    /// What the picture stands on. Nil with no picture, and with one whose tile has not been chosen.
    private(set) var tile: RemediaLogoTile?

    override var image: UIImage? {
        didSet {
            tile = image.flatMap(RemediaLogoTile.kept(with:))
            backing.backgroundColor = tile?.colour
            backing.isHidden = tile?.colour == nil
            // A layout places a view as if it had no transform, so the logo's place, and the tile, stay as they are.
            transform = backing.isHidden ? .identity : CGAffineTransform(scaleX: Self.fit, y: Self.fit)
        }
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        guard let superview else { return backing.removeFromSuperview() }
        backing.isHidden = tile?.colour == nil
        backing.isUserInteractionEnabled = false
        backing.layer.cornerRadius = Self.corner
        backing.layer.cornerCurve = .continuous
        backing.translatesAutoresizingMaskIntoConstraints = false
        superview.insertSubview(backing, belowSubview: self)
        NSLayoutConstraint.activate([
            backing.leadingAnchor.constraint(equalTo: leadingAnchor),
            backing.trailingAnchor.constraint(equalTo: trailingAnchor),
            backing.topAnchor.constraint(equalTo: topAnchor),
            backing.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
}
