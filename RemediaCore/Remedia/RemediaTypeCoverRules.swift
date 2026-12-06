// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaTypeCoverRules.swift
//  Remedia
//
//  The rules of a cover set in type, which a film or a show with no poster wears: what it says,
//  and how muted a colour its backdrop gives it. Each app draws the cover itself.
//

import CoreGraphics
import Foundation

nonisolated enum RemediaTypeCoverRules {
    /// What a cover says, and the picture its colour is taken from.
    struct Words: Equatable, Sendable {
        let title: String
        let year: String?
        let backdrop: URL?
    }

    /// The cover `item` wears should it have no poster: a film's or a show's. No other kind has
    /// one (an episode's tile is its show's poster under the episode's name, and a collection, a
    /// person and music keep the failure card), nor has a title with no name.
    static func words(for item: MediaItem) -> Words? {
        guard item.kind == .movie || item.kind == .show else { return nil }
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        return Words(title: title, year: item.year.flatMap { $0 > 0 ? String($0) : nil }, backdrop: item.artwork.backdrop)
    }

    /// The ground is muted: its backdrop's hue, never vivid.
    static let saturationCap: CGFloat = 0.5
    /// Light enough to stand off the dark page, and dark enough for white letters: on the lightest
    /// ground the title's stand 7.8 to 1 and the year's 4.8 to 1.
    static let brightness: ClosedRange<CGFloat> = 0.2...0.32
    /// The longer side, in pixels, of the copy of a backdrop that is asked for its colour.
    static let sample = 64
    /// The ground of a cover with no backdrop to take a colour from: this grey.
    static let neutralWhite: CGFloat = 0.17

    /// The ground's hue, saturation and brightness for a backdrop that averages to `hue`,
    /// `saturation` and `brightness`: the hue kept, the rest held to the cover's band.
    static func muted(hue: CGFloat, saturation: CGFloat, brightness value: CGFloat)
        -> (hue: CGFloat, saturation: CGFloat, brightness: CGFloat) {
        (hue, min(saturation, saturationCap), min(max(value, brightness.lowerBound), brightness.upperBound))
    }

    /// A picture's average colour, each part from 0 to 1. Nil when it cannot be read. An 8 by 12
    /// drawing of it, averaged: a hundred pixels, whatever the picture's size.
    static func average(of image: CGImage) -> (red: CGFloat, green: CGFloat, blue: CGFloat)? {
        guard image.width > 0, image.height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let width = 8, height = 12
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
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
}
