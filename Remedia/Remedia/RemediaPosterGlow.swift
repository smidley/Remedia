// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPosterGlow.swift
//  Remedia
//
//  A focused poster casts a little of its cover's colour onto the shelf.
//  A faint oval under the cover's bottom edge, in the toned-down colour of the whole
//  cover: a poster's lower part is most often its dark billing block, which casts nothing.
//  tvOS's lift is at once; the light comes once focus has rested, and goes at once when focus
//  leaves, so a sweep along a row leaves no trail. The artwork is not touched.
//

import UIKit
import TVUIKit

@MainActor
enum RemediaPosterGlow {
    /// The light is low in saturation: reflected, never painted.
    static let saturationCap: CGFloat = 0.45
    /// A pale cover casts no bright white.
    static let brightnessCap: CGFloat = 0.8
    /// How strong the light is at the middle of its oval.
    static let strength: CGFloat = 0.75
    /// The colour of the light off a cover that averages to these.
    static func tone(red: CGFloat, green: CGFloat, blue: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: red, green: green, blue: blue, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        // Lifted a little, so a cover of middling brightness still reads on the dark page.
        return UIColor(hue: h, saturation: min(s * 0.7, saturationCap), brightness: min(b * 1.4, brightnessCap), alpha: 1)
    }

    /// The light off `cover`: its average colour, toned. Nil when it cannot be read.
    static func colour(of cover: UIImage) -> UIColor? {
        // Read again each time focus rests: a hundred pixels, and nothing kept that holds a cover.
        average(of: cover).map { tone(red: $0.red, green: $0.green, blue: $0.blue) }
    }

    /// A picture's average colour, each part from 0 to 1. Nil when it cannot be read. A cover set in
    /// type takes its ground from a backdrop's (`RemediaTypeCover`).
    static func average(of picture: UIImage) -> (red: CGFloat, green: CGFloat, blue: CGFloat)? {
        guard let image = picture.cgImage, image.width > 0, image.height > 0 else { return nil }
        // An 8 by 12 drawing of it, averaged: a hundred pixels, whatever the picture's size.
        let width = 8, height = 12
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var sum = (r: 0.0, g: 0.0, b: 0.0)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            sum.r += Double(pixels[i]); sum.g += Double(pixels[i + 1]); sum.b += Double(pixels[i + 2])
        }
        let count = Double(width * height) * 255
        return (CGFloat(sum.r / count), CGFloat(sum.g / count), CGFloat(sum.b / count))
    }

    /// The oval of light. It sits under the poster, so only its lower half shows below the cover.
    final class View: UIView {
        override class var layerClass: AnyClass { CAGradientLayer.self }
        private var gradient: CAGradientLayer { layer as! CAGradientLayer }
        private var waiting: Task<Void, Never>?
        /// True from the moment the light is on its way in until it is let go.
        private(set) var isShowing = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            alpha = 0
            gradient.type = .radial
            gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 1)
        }

        required init?(coder: NSCoder) { fatalError() }

        /// Focus has come: once it has rested, the light fades in. Nil, no light.
        func show(_ colour: UIColor?) {
            hide()
            guard let colour else { return }
            gradient.colors = [colour.withAlphaComponent(RemediaPosterGlow.strength).cgColor,
                               colour.withAlphaComponent(0).cgColor]
            waiting = Task { [weak self] in
                try? await Task.sleep(for: .seconds(RemediaMotion.quick))
                guard let self, !Task.isCancelled else { return }
                self.waiting = nil
                self.isShowing = true
                RemediaMotion.animate(RemediaMotion.settle) { self.alpha = 1 }
            }
        }

        /// Focus has gone: the light goes at once.
        func hide() {
            waiting?.cancel()
            waiting = nil
            isShowing = false
            layer.removeAllAnimations()
            alpha = 0
        }
    }
}

extension RemediaPosterGlow {
    /// Puts `glow` under `poster`'s cover, its middle a little below where the cover's bottom edge
    /// rests in focus, so the lower half of the oval shows on the shelf.
    static func place(_ glow: View, under poster: TVPosterView, in content: UIView) {
        glow.translatesAutoresizingMaskIntoConstraints = false
        content.insertSubview(glow, at: 0)
        let art = poster.imageView
        NSLayoutConstraint.activate([
            glow.centerXAnchor.constraint(equalTo: art.centerXAnchor),
            glow.centerYAnchor.constraint(equalTo: art.bottomAnchor, constant: MediaRowMetrics.poster.growth.height / 2),
            glow.widthAnchor.constraint(equalTo: art.widthAnchor, multiplier: 1.2),
            // Its lower half, some 32 pt, fits the 40 pt between two rows of a library's grid.
            glow.heightAnchor.constraint(equalToConstant: 64)
        ])
    }
}
