// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCardShade.swift
//  Remedia
//
//  A Continue Watching card's picture, shaded under its line where the picture is too bright for
//  the line's white letters: the line has to be read against bright artwork too.
//
//  Measured first, on the card the app's own compositor makes of an all-white still: under the
//  line the picture is about 88% white (the compositor's gradient is 7% black at the seam and 19%
//  at the card's foot), so the white letters of a card in focus stand 1.3 to 1 above it, where
//  text is asked to stand 4.5 to 1. A shadow cast by the letters alone does not get there: their
//  strokes are thin, and in a drawn model it stayed under 2 to 1.
//
//  So the card's picture lays black under the line: as much as it takes for white letters to
//  stand `contrast` to 1 on the brightest stretch under the line, and none where they already do.
//  A card of dark or middling artwork is shown as the compositor made it. The shade fades in over
//  one line's height above the line and is whole from there down. Nothing is animated: the shade
//  is there with the picture.
//

import UIKit

enum RemediaCardShade {
    /// How far white letters stand above what they are read on, at least: what is asked of text.
    static let contrast = 4.5
    /// The height of the strip the line is read on, about the bar's mid-line: the line height of
    /// its 20 pt letters.
    static let lineHeight: CGFloat = 24
    /// How many stretches the strip is cut into, side by side. The brightest decides: the line's
    /// letters can stand on any of them.
    static let stretches = 8

    /// The strip of a card's picture that the line is read on, in unit coordinates of the picture
    /// with the origin at its top left. `size` is the picture's, in points.
    static func strip(of size: CGSize) -> CGRect {
        let top = size.height - MediaProgressInfoBar.centerFromBottom - lineHeight / 2
        return CGRect(x: MediaProgressInfoBar.leadingInset / size.width, y: top / size.height,
                      width: 1 - 2 * MediaProgressInfoBar.leadingInset / size.width, height: lineHeight / size.height)
    }

    /// The luminance, 0 for black to 1 for white, of the brightest stretch of `strip` in `picture`.
    /// Nil when the strip is not in the picture, or is narrower than its stretches.
    static func luminance(under strip: CGRect, of picture: CGImage) -> Double? {
        let whole = CGSize(width: picture.width, height: picture.height)
        let part = CGRect(x: strip.minX * whole.width, y: strip.minY * whole.height,
                          width: strip.width * whole.width, height: strip.height * whole.height).integral
        guard let cut = picture.cropping(to: part), cut.width >= stretches, cut.height > 0,
              let canvas = ContinueWatchingCardCompositor.bitmap(width: cut.width, height: cut.height),
              let data = canvas.data
        else { return nil }
        canvas.draw(cut, in: CGRect(x: 0, y: 0, width: cut.width, height: cut.height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var sums = [Double](repeating: 0, count: stretches), counts = [Int](repeating: 0, count: stretches)
        for row in 0..<cut.height {
            let start = row * canvas.bytesPerRow
            for column in 0..<cut.width {
                let pixel = start + column * 4, stretch = column * stretches / cut.width
                sums[stretch] += 0.2126 * linear[Int(bytes[pixel])] + 0.7152 * linear[Int(bytes[pixel + 1])]
                    + 0.0722 * linear[Int(bytes[pixel + 2])]
                counts[stretch] += 1
            }
        }
        return zip(sums, counts).map { $0 / Double($1) }.max()
    }

    /// How much black under the line makes white letters stand `contrast` to 1 on a ground of
    /// `luminance`. None where they already do.
    static func alpha(underLuminance luminance: Double) -> Double {
        let clear = 1.05 / contrast - 0.05   // the luminance white stands `contrast` to 1 on
        return luminance > clear ? 1 - grey(clear) / grey(luminance) : 0
    }

    /// The 256 levels of a colour's part as linear light (sRGB's curve).
    private static let linear: [Double] = (0...255).map { level in
        let value = Double(level) / 255
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    /// The grey, 0 to 1, of a luminance: the curve the other way. Black over a picture scales its greys.
    private static func grey(_ luminance: Double) -> Double {
        luminance <= 0.0031308 ? luminance * 12.92 : 1.055 * pow(luminance, 1 / 2.4) - 0.055
    }
}

/// The picture of a Continue Watching card: the compositor's bitmap, shaded under the line where
/// the line could not be read on it.
final class RemediaCardPictureView: UIImageView {
    private let shade = Shade()

    override var image: UIImage? {
        didSet { layShade() }
    }

    private func layShade() {
        guard let image, let picture = image.cgImage, image.size.width > 0, image.size.height > 0 else {
            shade.isHidden = true
            return
        }
        let strip = RemediaCardShade.strip(of: image.size)
        // ponytail: measured on the main thread each time a picture is set (a strip of some 36,000
        // pixels of a picture that is decoded already); the card cache's queue, if a profile shows it.
        let black = RemediaCardShade.luminance(under: strip, of: picture).map { RemediaCardShade.alpha(underLuminance: $0) } ?? 0
        shade.isHidden = black <= 0
        guard black > 0 else { return }
        if shade.superview == nil {
            shade.frame = bounds
            shade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(shade)
        }
        shade.lay(black: black, from: max(0, strip.minY - strip.height), wholeFrom: strip.minY)
    }

    /// Black over the picture: none above `from`, all of it from `wholeFrom` down, both as parts of the height.
    private final class Shade: UIView {
        override class var layerClass: AnyClass { CAGradientLayer.self }

        func lay(black alpha: Double, from: CGFloat, wholeFrom: CGFloat) {
            guard let gradient = layer as? CAGradientLayer else { return }
            let black = UIColor.black.withAlphaComponent(alpha).cgColor
            // Set with no action of the layer's own: the shade is there with its picture.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            gradient.colors = [UIColor.black.withAlphaComponent(0).cgColor, black, black]
            gradient.locations = [NSNumber(value: Double(from)), NSNumber(value: Double(wholeFrom)), 1]
            CATransaction.commit()
        }
    }
}
