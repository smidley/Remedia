// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLogoTile.swift
//  Remedia
//
//  In the Guide's channel column a logo stands on a tile chosen from the logo itself, so that a
//  channel is told quickly while the Guide is scanned: a dark logo on a clear ground has a pearl
//  grey tile, a light one a charcoal tile, and a full-colour badge keeps its own background. The
//  column's box is a dark panel that is seen through, so the
//  inherited code turned a dark logo white, which is no longer the station's logo, and a logo of
//  dark and light ink lost its dark part there. Here a logo is shown as it came. A logo of dark ink
//  and light ink loses one of them on pearl and on charcoal alike, so it stands on a third tile, mid
//  grey, where both read.
//
//  The tile is chosen once for a picture, on a copy of it 24 by 18, off the caller's thread, and is
//  kept with the picture itself. So for as long as the image cache keeps a picture in memory, a box
//  that shows it again has it and its tile in the pass it is configured in, and a picture the cache
//  reads anew is chosen for anew: a tile is never one that was chosen for other pixels. Only a logo
//  that comes on screen is read at all. Nothing is animated: a tile is there with its logo, and a
//  box with no logo, or one whose logo has not come yet, is as it was.
//
//  The tile takes the place the logo has in its box, and on a tile the logo is drawn a little
//  smaller, inside it, so that ink which fills the picture is not at the tile's edge. The box has
//  no room to spare: the channel's number begins where the logo's place ends. So a tile is as far
//  from the number as an opaque badge that fills that place always was, and as large as one.
//
//  In `EPGGuideView.swift`, three lines of `ChannelColumnView`: the type of its `logo`, the line of
//  `configure` that shows a logo held in memory at once, and the line of its load that asks for the
//  picture. The player's Channels pane draws its logos in a view of its own (`LiveChannelCardView`),
//  and is as it was.
//

import UIKit
import os

/// The tile behind a channel's logo in the Guide.
nonisolated enum RemediaLogoTile: Int, Sendable {
    /// Pearl grey: behind ink that is dark.
    case pearl
    /// Charcoal: behind ink that is light.
    case charcoal
    /// Mid grey: behind a logo of dark ink and light ink, which loses one of them on either of the other two.
    case mid
    /// No tile: the picture is its own ground, as an opaque badge is, or shows nothing.
    case own

    // MARK: The three tiles

    /// How light each tile is, as a grey from 0, black, to 1, white. Pearl stays well under the
    /// white card of the programme in focus (0.96), which is the brightest thing in the Guide.
    static let pearlGrey = 0.82
    static let charcoalGrey = 0.13
    /// The grey on which black ink and white ink read alike, 4.6 to 1 each.
    static let midGrey = 0.46

    var colour: UIColor? {
        switch self {
        case .pearl: UIColor(white: Self.pearlGrey, alpha: 1)
        case .charcoal: UIColor(white: Self.charcoalGrey, alpha: 1)
        case .mid: UIColor(white: Self.midGrey, alpha: 1)
        case .own: nil
        }
    }

    // MARK: The choice

    // ponytail: a badge is told by how much of the picture is ink, and by nothing of its shape. So a badge with
    // rounded corners, or with a clear margin round it, is ink on a clear ground and stands on a tile. Telling
    // one by its outline is the next step, if a real lineup shows that it is wanted.
    /// A picture that is this much ink is opaque. It brings its own ground, as a rectangular badge
    /// does, and no tile shows round it. The inherited rule for a dark logo draws its line at the
    /// same share.
    static let opaque = 0.98

    /// Ink that stands under this against a tile, 2 to 1, is lost on it.
    static let lostUnder = 2.0

    /// A pixel of the copy that is this much ink is solid: the tile does not show at it.
    static let solid = 0.9

    // ponytail: a share of the ink by weight, on a copy 24 by 18. An outline that touches the ink it goes round is
    // blended with it there, and reads as neither ink. Telling such inks apart wants a larger copy.
    /// The share of a logo's ink that is a real part of it. A logo that loses this much on the
    /// better of pearl and charcoal, and less than this on the mid tile, stands on the mid tile.
    /// On logos drawn to try it, a word of four letters or more under a solid mark was 11 to 27%
    /// of the ink, and a dot the size of a letter beside a word 11%.
    static let share = 0.15

    /// The tile for `picture`.
    ///
    /// Ink is what shows of the picture, each pixel by how much of it shows. How well ink reads on
    /// a ground is their contrast, (lighter + 0.05) / (darker + 0.05) of the two luminances, so on
    /// the scale of log(luminance + 0.05) a contrast is a distance. Of pearl and charcoal the
    /// better is the one the ink is further from on that scale, all of it taken together: pearl for
    /// black, charcoal for white, and for a logo of both whichever loses less of it. Ink lighter
    /// than pearl, or darker than charcoal, counts as that tile's own grey: it is lost on that tile,
    /// and no further off than that. Where neither reads better it is charcoal, the nearer to the
    /// dark box a logo stood on before.
    ///
    /// A logo of dark ink and light ink loses one of them on either: white words beside a navy mark
    /// stand 1.5 to 1 on pearl, and black words in a yellow frame 1.3 to 1 on charcoal. Where a real
    /// part of the ink (`share`) is lost on the better of the two, and less than that is lost on
    /// the mid tile, the tile is the mid one. Any other logo keeps the better of the two: one with
    /// a little of the other ink, one whose other ink is shut in by ink that reads, as the letters
    /// inside a badge are, and one that would lose as much on the mid tile, as a logo of red, white
    /// and navy would its red.
    static func tile(for picture: CGImage) -> RemediaLogoTile {
        let (width, height) = (24, 18)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let copy = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                       bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            copy.interpolationQuality = .medium
            copy.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return .own }

        let (darkest, lightest, midway) = (step(light(charcoalGrey)), step(light(pearlGrey)), step(light(midGrey)))
        var ink = 0.0, steps = 0.0
        // Where each pixel's ink stands on that scale, and how much of the pixel is ink. A clear pixel stands nowhere.
        var stands = [Double](repeating: .nan, count: width * height)
        var weight = [Double](repeating: 0, count: width * height)
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] > 0 {
            let alpha = Double(pixels[i + 3])
            // The copy keeps each colour multiplied by how much of the pixel shows: divided, it is the ink's own.
            let luminance = 0.2126 * light(Double(pixels[i]) / alpha) + 0.7152 * light(Double(pixels[i + 1]) / alpha)
                + 0.0722 * light(Double(pixels[i + 2]) / alpha)
            let at = step(luminance)
            stands[i / 4] = at
            weight[i / 4] = alpha
            ink += alpha
            steps += alpha * min(max(at, darkest), lightest)
        }
        guard ink > 0, ink < opaque * Double(width * height) * 255 else { return .own }
        let better: RemediaLogoTile = steps / ink < (darkest + lightest) / 2 ? .pearl : .charcoal
        let lostOnBetter = lost(stands, weight, across: width, on: better == .pearl ? lightest : darkest)
        guard lostOnBetter >= share * ink else { return better }
        return lost(stands, weight, across: width, on: midway) < share * ink ? .mid : better
    }

    /// How much of the ink, by weight, is lost on a tile that stands at `tile` on the scale: the ink
    /// under 2 to 1 against it that stands on the tile. Ink shut in by ink that reads is read
    /// against that ink, whatever the tile is: the letters inside a badge are not lost. So lost ink
    /// counts from wherever the tile shows beside it (at a pixel that is not solid ink, and past the
    /// picture's edge, where the tile goes on), and on through the lost ink that touches it.
    private static func lost(_ stands: [Double], _ weight: [Double], across width: Int, on tile: Double) -> Double {
        let height = stands.count / width
        let reads = log(lostUnder)
        let isLost = stands.map { abs($0 - tile) < reads }
        func shows(_ x: Int, _ y: Int) -> Bool {
            x < 0 || y < 0 || x >= width || y >= height || weight[y * width + x] < solid * 255
        }
        var left = isLost.indices.filter { i in
            let (x, y) = (i % width, i / width)
            return isLost[i] && (shows(x, y) || shows(x - 1, y) || shows(x + 1, y) || shows(x, y - 1) || shows(x, y + 1))
        }
        var reached = Set(left)
        var total = 0.0
        while let i = left.popLast() {
            total += weight[i]
            let (x, y) = (i % width, i / width)
            for (nextX, nextY) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
            where nextX >= 0 && nextY >= 0 && nextX < width && nextY < height {
                let next = nextY * width + nextX
                if isLost[next], reached.insert(next).inserted { left.append(next) }
            }
        }
        return total
    }

    /// The luminance of a grey, by sRGB's curve.
    private static func light(_ grey: Double) -> Double {
        let grey = min(grey, 1)
        return grey <= 0.04045 ? grey / 12.92 : pow((grey + 0.055) / 1.055, 2.4)
    }

    /// Where a luminance stands on the scale a contrast is a distance on.
    private static func step(_ luminance: Double) -> Double { log(luminance + 0.05) }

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
