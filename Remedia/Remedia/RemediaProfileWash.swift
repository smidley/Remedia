// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfileWash.swift
//  Remedia
//
//  Who's Watching lends the backdrop the colour of the face in focus: copper behind the phoenix,
//  teal behind the sea turtle. A broad, muted light behind the face, once focus has rested on it;
//  the far side of the screen stays dark.
//

import UIKit

final class RemediaProfileWash: UIView {
    /// How long focus rests on a face before its colour comes. A face focus only passes paints nothing.
    var rest = RemediaMotion.settle
    /// The colour that has settled, or is settling.
    private(set) var shown: UIColor?

    /// Two lights, crossfaded: the one that shows and the one that comes.
    private var lights = [RemediaWashLight(), RemediaWashLight()]
    private var waiting: Task<Void, Never>?

    /// Measured off the drawing, 1920 by 1080: wide enough to reach the faces
    /// beside, and gone before the far side.
    private static let light = CGSize(width: 2400, height: 1700)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for light in lights {
            light.isUserInteractionEnabled = false
            light.gradient.type = .radial
            light.gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
            light.gradient.endPoint = CGPoint(x: 1, y: 1)
            light.gradient.locations = [0, 0.4, 1]
            light.alpha = 0
            addSubview(light)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Focus is on a face of `colour`. Once it has rested there, its colour fades in, centred where
    /// the face is by then (a row that scrolls has moved it), and the one before fades out.
    func rest(on colour: UIColor?, at centre: @escaping @MainActor () -> CGPoint) {
        waiting?.cancel()
        waiting = Task { [weak self, rest] in
            try? await Task.sleep(for: .seconds(rest))
            guard !Task.isCancelled else { return }
            self?.settle(colour, at: centre())
        }
    }

    private func settle(_ colour: UIColor?, at centre: CGPoint) {
        guard colour != shown || lights[0].center != centre else { return }
        shown = colour
        let (going, coming) = (lights[0], lights[1])
        lights.reverse()
        UIView.performWithoutAnimation {
            coming.bounds = CGRect(origin: .zero, size: Self.light)
            coming.center = centre
            coming.gradient.colors = colour.map { colour in
                [colour, colour.withAlphaComponent(colour.cgColor.alpha * 0.45), colour.withAlphaComponent(0)].map(\.cgColor)
            }
        }
        RemediaMotion.animate {
            coming.alpha = colour == nil ? 0 : 1
            going.alpha = 0
        }
    }

    // MARK: - The colour

    /// The wash for a picture: its strongest hue, drawn muted. Each pixel's hue counts by how
    /// colourful and how bright it is, so a picture's dark background and grey edges count for
    /// little. nil: the picture has no pixel that shows, or no colour.
    static func tint(of image: CGImage) -> UIColor? {
        let side = 32
        // The context owns its pixels, which are read while it lives.
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let pixels = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: side * side * 4)

        let bins = 36
        var weights = [CGFloat](repeating: 0, count: bins)
        var shown = 0
        for index in stride(from: 0, to: pixels.count, by: 4) where pixels[index + 3] > 127 {
            let alpha = CGFloat(pixels[index + 3]) / 255
            let colour = UIColor(red: CGFloat(pixels[index]) / 255 / alpha, green: CGFloat(pixels[index + 1]) / 255 / alpha,
                                 blue: CGFloat(pixels[index + 2]) / 255 / alpha, alpha: 1)
            var (hue, saturation, brightness): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
            colour.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
            weights[Int(hue * CGFloat(bins)) % bins] += saturation * brightness * brightness
            shown += 1
        }
        let colourful = weights.reduce(0, +) / CGFloat(shown)
        // A black-and-white photo has no hue to lend.
        guard shown > 0, colourful >= 0.02 else { return nil }
        // Each hue with its neighbours, so a picture whose colour sits on a bin's edge is not split.
        let smoothed = (0..<bins).map { weights[($0 + bins - 1) % bins] + 2 * weights[$0] + weights[($0 + 1) % bins] }
        let strongest = smoothed.indices.max { smoothed[$0] < smoothed[$1] } ?? 0
        return tint(hue: (CGFloat(strongest) + 0.5) / CGFloat(bins), colourful: colourful)
    }

    /// Every hue at one muted strength, fainter for a picture with little colour in it. The app's
    /// pictures measure 0.2 and up; a grey one under 0.1. Judged in a simulator over the screen's
    /// own glow, which is bright: at half this strength the phoenix's copper did not show.
    static func tint(hue: CGFloat, colourful: CGFloat) -> UIColor {
        let strength = 0.85 * min(1, max(0.35, colourful / 0.2))
        return UIColor(hue: hue, saturation: 0.7, brightness: 0.7, alpha: strength)
    }

}

/// One light: a radial gradient, faded by its view's alpha.
private final class RemediaWashLight: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    var gradient: CAGradientLayer { layer as! CAGradientLayer }
}
