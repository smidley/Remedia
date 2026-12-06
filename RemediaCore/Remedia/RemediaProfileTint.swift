// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import CoreGraphics

/// The colour Who's Watching lends its backdrop for a face: the picture's strongest hue, drawn
/// muted. Each pixel's hue counts by how colourful and how bright it is, so a picture's dark
/// background and grey edges count for little.
nonisolated enum RemediaProfileTint {
    /// A colour by hue, saturation and brightness, each 0 to 1, and how much of it shows.
    struct Colour: Hashable, Sendable {
        let hue: Double
        let saturation: Double
        let brightness: Double
        let alpha: Double
    }

    /// nil: the picture has no pixel that shows, or no colour.
    static func tint(of image: CGImage) -> Colour? {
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
        var weights = [Double](repeating: 0, count: bins)
        var shown = 0
        for index in stride(from: 0, to: pixels.count, by: 4) where pixels[index + 3] > 127 {
            let alpha = Double(pixels[index + 3]) / 255
            let (hue, saturation, brightness) = hsb(red: Double(pixels[index]) / 255 / alpha,
                                                    green: Double(pixels[index + 1]) / 255 / alpha,
                                                    blue: Double(pixels[index + 2]) / 255 / alpha)
            weights[Int(hue * Double(bins)) % bins] += saturation * brightness * brightness
            shown += 1
        }
        let colourful = weights.reduce(0, +) / Double(shown)
        // A black-and-white photo has no hue to lend.
        guard shown > 0, colourful >= 0.02 else { return nil }
        // Each hue with its neighbours, so a picture whose colour sits on a bin's edge is not split.
        let smoothed = (0..<bins).map { weights[($0 + bins - 1) % bins] + 2 * weights[$0] + weights[($0 + 1) % bins] }
        let strongest = smoothed.indices.max { smoothed[$0] < smoothed[$1] } ?? 0
        return tint(hue: (Double(strongest) + 0.5) / Double(bins), colourful: colourful)
    }

    /// Every hue at one muted strength, fainter for a picture with little colour in it. The app's
    /// pictures measure 0.2 and up; a grey one under 0.1. Judged in a simulator over the screen's
    /// own glow, which is bright: at half this strength a copper picture's colour did not show.
    static func tint(hue: Double, colourful: Double) -> Colour {
        let strength = 0.85 * min(1, max(0.35, colourful / 0.2))
        return Colour(hue: hue, saturation: 0.7, brightness: 0.7, alpha: strength)
    }

    /// The hue of the two colours an initial's face is drawn on (made from the user's name, the same
    /// at every start), as its wash: an initial is all colour.
    static func initialHue(name: String) -> Double {
        let seed = name.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        return Double(seed % 360) / 360
    }

    /// Hue, saturation and brightness of a colour, each 0 to 1, read the usual way: the hue of the
    /// largest component's sextant, saturation as the spread over the largest, brightness the largest.
    static func hsb(red: Double, green: Double, blue: Double) -> (hue: Double, saturation: Double, brightness: Double) {
        let most = max(red, green, blue), least = min(red, green, blue), spread = most - least
        guard spread > 0 else { return (0, 0, most) }
        var hue: Double
        if most == red {
            hue = (green - blue) / spread
        } else if most == green {
            hue = (blue - red) / spread + 2
        } else {
            hue = (red - green) / spread + 4
        }
        hue /= 6
        if hue < 0 { hue += 1 }
        return (hue, spread / most, most)
    }
}
