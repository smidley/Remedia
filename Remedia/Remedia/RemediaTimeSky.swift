// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// One shared atlas supplies both the idle image and the shader. From 1880 to 2040
/// every decade has its own plate. Other dates revisit the stars from a different framing.
struct RemediaTimeSky: Equatable {
    static let atlas = UIImage(named: "TimeMachineSkies")?.cgImage
    let decade: Int

    private var crop: CGRect {
        guard let atlas = Self.atlas else { return .zero }
        let offset = decade / 10 - 188
        let slot = (offset % 17 + 17) % 17
        let w = CGFloat(atlas.width / 4), h = CGFloat(atlas.height / 5)
        let tile = CGRect(x: CGFloat(slot % 4) * w, y: CGFloat(slot / 4) * h, width: w, height: h)
        guard !(0..<17).contains(offset) else { return tile }
        let frame = CGFloat((decade / 10) % 73) / 73
        return CGRect(x: tile.minX + floor(w * 0.23 * frame), y: tile.minY + floor(h * 0.23 * (1 - frame)),
                      width: floor(w * 0.77), height: floor(h * 0.77))
    }

    var still: UIImage? {
        Self.atlas?.cropping(to: crop).map { UIImage(cgImage: $0) }
    }

    /// Aspect-fill rectangle in atlas UVs, inset by half a texel so adjacent skies never bleed.
    func projection(aspect: Float) -> SIMD4<Float> {
        guard let atlas = Self.atlas else { return .zero }
        let tile = crop
        let w = min(tile.width, tile.height * CGFloat(aspect))
        let h = min(tile.height, tile.width / CGFloat(aspect))
        let aw = CGFloat(atlas.width), ah = CGFloat(atlas.height)
        return SIMD4(Float((tile.midX - w / 2 + 0.5) / aw), Float((tile.midY - h / 2 + 0.5) / ah),
                     Float((w - 1) / aw), Float((h - 1) / ah))
    }
}
