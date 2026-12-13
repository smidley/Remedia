//
//  RemediaHeroLogoRules.swift
//  Remedia
//
//  How the Home hero sizes a title's logo and where it deepens the picture behind it. Pure
//  functions over small pixel copies, so they are tested without a screen:
//  `RemediaLogoInk` measures the visible lettering, `RemediaLogoLayout` sizes the logo from it,
//  `RemediaLogoContrast` says how much black pale lettering needs over a bright backdrop, and
//  `RemediaHeroScrim` is the scrim the hero already lays over every backdrop, so the contrast is
//  worked out on what is seen and not on the bare picture.
//

import CoreGraphics
import Foundation

// MARK: - The lettering of a logo

/// The visible lettering of a logo, measured on a small copy of its picture.
nonisolated struct RemediaLogoInk: Equatable, Sendable {
    /// The solid lettering's bounds, as fractions of the picture (0 to 1, origin top left).
    var letters: CGRect
    /// Everything that shows at all, a soft shadow too, the same way.
    var extent: CGRect
    /// How much of the lettering's box the lettering fills, 0 to 1: thin script is low, bold type high.
    var coverage: Double
    /// How bright the lettering is, as linear relative luminance (0 black, 1 white).
    var luminance: Double

    /// A pixel is lettering from this share of the picture's strongest alpha, and shows from the second.
    static let solidShare = 0.35
    static let visibleShare = 0.04

    /// `pixels` is premultiplied RGBA at 8 bits, row by row from the top. Nil when nothing shows.
    static func measure(pixels: [UInt8], width: Int, height: Int) -> RemediaLogoInk? {
        guard width > 0, height > 0, pixels.count >= width * height * 4 else { return nil }
        var peak = 0
        for i in stride(from: 3, to: width * height * 4, by: 4) where Int(pixels[i]) > peak { peak = Int(pixels[i]) }
        guard peak >= 16 else { return nil }
        let solid = max(1, Int((Double(peak) * solidShare).rounded(.up)))
        let visible = max(1, Int((Double(peak) * visibleShare).rounded(.up)))

        var letters = Box(), extent = Box()
        for y in 0..<height {
            for x in 0..<width {
                let a = Int(pixels[(y * width + x) * 4 + 3])
                if a >= visible { extent.add(x, y) }
                if a >= solid { letters.add(x, y) }
            }
        }
        guard let lettersRect = letters.rect, let extentRect = extent.rect else { return nil }

        var fill = 0.0, weight = 0.0, light = 0.0
        for y in Int(lettersRect.minY)..<Int(lettersRect.maxY) {
            for x in Int(lettersRect.minX)..<Int(lettersRect.maxX) {
                let i = (y * width + x) * 4
                let a = Int(pixels[i + 3])
                fill += min(1, Double(a) / Double(peak))
                guard a >= solid else { continue }
                // Premultiplied: divide the alpha out before the colour is judged.
                let alpha = Double(a) / 255
                let r = remediaLinear(Double(pixels[i]) / 255 / alpha), g = remediaLinear(Double(pixels[i + 1]) / 255 / alpha), b = remediaLinear(Double(pixels[i + 2]) / 255 / alpha)
                light += (0.2126 * r + 0.7152 * g + 0.0722 * b) * alpha
                weight += alpha
            }
        }
        let area = lettersRect.width * lettersRect.height
        let w = Double(width), h = Double(height)
        func unit(_ r: CGRect) -> CGRect { CGRect(x: r.minX / w, y: r.minY / h, width: r.width / w, height: r.height / h) }
        return RemediaLogoInk(letters: unit(lettersRect), extent: unit(extentRect), coverage: min(1, fill / area),
                              luminance: weight > 0 ? min(1, light / weight) : 0)
    }

    private struct Box {
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
        mutating func add(_ x: Int, _ y: Int) { minX = min(minX, x); minY = min(minY, y); maxX = max(maxX, x); maxY = max(maxY, y) }
        var rect: CGRect? { maxX < 0 ? nil : CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1) }
    }
}

/// sRGB (0 to 1) to linear light.
nonisolated func remediaLinear(_ c: Double) -> Double {
    let v = min(1, max(0, c))
    return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
}

// MARK: - The size of a logo

/// A logo cut down to what shows and sized by its lettering, not by its picture: a wide wordmark and a compact
/// stacked one then read about as large, and a picture with wide transparent margins is no smaller for them.
nonisolated struct RemediaLogoLayout: Equatable, Sendable {
    /// What to keep of the picture, in its pixels: everything that shows.
    var crop: CGRect
    /// The points the cropped picture is shown at.
    var size: CGSize

    struct Limits: Sendable {
        var maxWidth: CGFloat
        var maxHeight: CGFloat
        /// The geometric mean of the lettering's width and height, in points, for lettering of the usual weight.
        var prominence: CGFloat
    }

    /// The hero's text column is 720 pt wide, the old frame 520 by 180: only a wide wordmark gets more width.
    static let hero = Limits(maxWidth: 640, maxHeight: 180, prominence: 190)

    /// Delicate lettering earns a little more size and bold lettering a little less, so the weight on screen is alike.
    /// ponytail: a power law on ink coverage; a rule that measures stroke width would tell script from a light face.
    static func weight(coverage: Double) -> CGFloat {
        CGFloat(min(1.25, max(0.85, pow(0.3 / max(coverage, 0.02), 0.25))))
    }

    static func fit(_ ink: RemediaLogoInk, pixels: CGSize, limits: Limits = hero) -> RemediaLogoLayout? {
        let lw = ink.letters.width * pixels.width, lh = ink.letters.height * pixels.height
        guard lw >= 1, lh >= 1 else { return nil }
        let aspect = lw / lh
        let prominence = limits.prominence * weight(coverage: ink.coverage)
        let w = prominence * aspect.squareRoot()
        let bounds = CGRect(origin: .zero, size: pixels)
        let crop = CGRect(x: ink.extent.minX * pixels.width, y: ink.extent.minY * pixels.height,
                          width: ink.extent.width * pixels.width, height: ink.extent.height * pixels.height).integral.intersection(bounds)
        guard !crop.isNull, crop.width >= 1, crop.height >= 1 else { return nil }
        // What is shown is the crop, a soft shadow included, so it is the crop that has to fit the frame.
        let scale = min(w / lw, limits.maxWidth / crop.width, limits.maxHeight / crop.height)
        return RemediaLogoLayout(crop: crop, size: CGSize(width: crop.width * scale, height: crop.height * scale))
    }
}

// MARK: - Contrast

/// How much black pale lettering needs behind it, where the picture is bright.
nonisolated enum RemediaLogoContrast {
    /// The ratio the lettering should reach against what is behind it: above the 3 to 1 that large lettering is held to, since the shade is soft and thins out towards the ends of a wide logo.
    static let target = 4.0
    /// The most black laid behind a logo.
    static let most = 0.4
    /// Lettering darker than this is left alone: black behind it would only hurt.
    static let pale = 0.35

    /// The alpha of black, laid over a backdrop of linear luminance `behind` (as the display blends it, see `blendExponent`), that brings lettering of `letters` up
    /// to the target ratio. Zero where the lettering is dark, darker than the backdrop, or already stands out.
    static func darkening(letters: Double, behind: Double) -> Double {
        guard letters >= pale, letters > behind, behind > 0 else { return 0 }
        let ratio = (letters + 0.05) / (behind + 0.05)
        guard ratio < target else { return 0 }
        let wanted = (letters + 0.05) / target - 0.05
        return min(most, max(0, 1 - pow(wanted / behind, 1 / blendExponent)))
    }

    /// Black is laid over encoded (gamma) colour, so alpha `a` of it leaves (1 - a) of each encoded value and about
    /// (1 - a)^2.4 of the linear luminance.
    static let blendExponent = 2.4

    /// A region of the screen (fractions of it) as a region of a picture shown across it aspect-fill, which cuts the
    /// picture where its shape is not the screen's.
    static func imageRegion(of region: CGRect, imageAspect: CGFloat, viewAspect: CGFloat) -> CGRect {
        if imageAspect > viewAspect {
            let visible = viewAspect / imageAspect
            return CGRect(x: 0.5 + (region.minX - 0.5) * visible, y: region.minY, width: region.width * visible, height: region.height)
        }
        let visible = imageAspect / viewAspect
        return CGRect(x: region.minX, y: 0.5 + (region.minY - 0.5) * visible, width: region.width, height: region.height * visible)
    }

    /// How bright the backdrop is where the lettering lies: the 80th percentile of its linear luminance, since
    /// pale lettering is hurt by the bright places and not by the mean. `pixels` is opaque RGBA, 8 bits, top row
    /// first, and `attenuation` is the black laid over it at a point of the picture (0 to 1 in each direction).
    static func brightness(pixels: [UInt8], width: Int, height: Int, attenuation: (CGPoint) -> Double = { _ in 0 }) -> Double {
        guard width > 0, height > 0, pixels.count >= width * height * 4 else { return 0 }
        var values: [Double] = []
        values.reserveCapacity(width * height)
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let l = 0.2126 * remediaLinear(Double(pixels[i]) / 255) + 0.7152 * remediaLinear(Double(pixels[i + 1]) / 255) + 0.0722 * remediaLinear(Double(pixels[i + 2]) / 255)
                let seen = attenuation(CGPoint(x: (Double(x) + 0.5) / Double(width), y: (Double(y) + 0.5) / Double(height)))
                values.append(l * pow(1 - seen, blendExponent))
            }
        }
        values.sort()
        return values[min(values.count - 1, Int(Double(values.count) * 0.8))]
    }
}

// MARK: - The scrim the hero lays over every backdrop

/// The black the Apple TV app's home hero lays over a backdrop: three gradients, the same on every picture. The
/// hero draws them (`HeroBackdropView`) and the contrast rule reads them, from this one list.
nonisolated enum RemediaHeroScrim {
    struct Layer: Sendable {
        var radial: Bool
        var start: CGPoint
        var end: CGPoint
        var alphas: [Double]
        var locations: [Double]?
    }

    static let layers: [Layer] = [
        Layer(radial: false, start: CGPoint(x: 0, y: 0.6), end: CGPoint(x: 0.41, y: 0.5), alphas: [0.14, 0], locations: nil),
        Layer(radial: false, start: CGPoint(x: 0.5, y: 0), end: CGPoint(x: 0.5, y: 1),
              alphas: [0, 0, 0.02, 0.07, 0.14, 0.21, 0.28, 0.34], locations: [0, 0.64, 0.71, 0.78, 0.84, 0.91, 0.95, 1.0]),
        Layer(radial: true, start: CGPoint(x: 0.6671875, y: 0), end: CGPoint(x: 1.7270833, y: 1.8842593),
              alphas: [0, 0.04, 0.15, 0.30, 0.33, 0.49, 0.67, 0.85, 1.0], locations: [0, 0.19, 0.36, 0.51, 0.53, 0.65, 0.77, 0.89, 1.0])
    ]

    /// The black over a point of the hero, 0 to 1 in each direction from the top left: the three layers composed.
    static func alpha(at p: CGPoint) -> Double {
        1 - layers.reduce(1.0) { $0 * (1 - alpha(of: $1, at: p)) }
    }

    static func alpha(of layer: Layer, at p: CGPoint) -> Double {
        let dx = Double(layer.end.x - layer.start.x), dy = Double(layer.end.y - layer.start.y)
        let px = Double(p.x - layer.start.x), py = Double(p.y - layer.start.y)
        let t: Double
        if layer.radial {
            t = ((px / dx) * (px / dx) + (py / dy) * (py / dy)).squareRoot()
        } else {
            t = (px * dx + py * dy) / (dx * dx + dy * dy)
        }
        let stops = layer.locations ?? layer.alphas.indices.map { Double($0) / Double(max(1, layer.alphas.count - 1)) }
        let clamped = min(1, max(0, t))
        guard let upper = stops.firstIndex(where: { $0 >= clamped }) else { return layer.alphas.last ?? 0 }
        guard upper > 0, stops[upper] > stops[upper - 1] else { return layer.alphas[upper] }
        let f = (clamped - stops[upper - 1]) / (stops[upper] - stops[upper - 1])
        return layer.alphas[upper - 1] + (layer.alphas[upper] - layer.alphas[upper - 1]) * f
    }
}
