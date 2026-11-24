// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// One frozen sidebar frame shared by the strips. The live cabin is already in place underneath.
final class RemediaTimeJump: UIView {
    private let frameImage: CGImage?
    static let stripCount = 84

    init(departing source: UIView) {
        let screen = source.window ?? source
        let size = screen.bounds.size
        if !size.width.isZero, !size.height.isZero, !UIAccessibility.isReduceMotionEnabled {
            let format = UIGraphicsImageRendererFormat()
            format.scale = min(1, 1920 / size.width)
            format.opaque = true
            frameImage = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
                if !screen.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: false) {
                    screen.layer.render(in: renderer.cgContext)
                }
            }.cgImage
        } else { frameImage = nil }
        super.init(frame: CGRect(origin: .zero, size: size))
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        clipsToBounds = true
        // Cover the first presentation frame, even if UIKit has not committed the strip layers yet.
        layer.contents = frameImage
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    // Independent samples keep broad slabs, hairline slivers and late hangers irregular.
    private static func noise(_ index: Int, salt: Int) -> Double {
        var n = UInt32(index + salt)
        n = (n ^ (n >> 16)) &* 0x7feb352d
        n = (n ^ (n >> 15)) &* 0x846ca68b
        return Double(n ^ (n >> 16)) / Double(UInt32.max)
    }

    static func boundaries(pixelWidth: Int) -> [Int] {
        let count = min(stripCount, pixelWidth)
        guard count > 0 else { return [0] }
        let weights = (0..<count).map { 0.12 + pow(noise($0, salt: 31), 2.4) * 3.8 }
        let stretch = Double(pixelWidth - count) / weights.reduce(0, +)
        var sum = 0.0
        return [0] + weights.enumerated().map { i, weight in
            sum += weight
            return i == count - 1 ? pixelWidth : i + 1 + Int((sum * stretch).rounded())
        }
    }

    static func releaseFraction(_ i: Int) -> Double {
        0.015 + 0.23 * noise(i / 4, salt: 113) + 0.38 * noise(i, salt: 211)
    }

    func ignite() {
        guard let frameImage, !bounds.isEmpty, !UIAccessibility.isReduceMotionEnabled else { removeFromSuperview(); return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in self?.removeFromSuperview() }
        layer.contents = nil
        let edges = Self.boundaries(pixelWidth: frameImage.width)
        let pixels = CGFloat(frameImage.width)
        for i in 0..<(edges.count - 1) {
            let x0 = CGFloat(edges[i]) / pixels
            let x1 = CGFloat(edges[i + 1]) / pixels
            let strip = CALayer()
            strip.anchorPoint = .zero
            strip.bounds.size = CGSize(width: (x1 - x0) * bounds.width, height: bounds.height)
            strip.position = CGPoint(x: x0 * bounds.width, y: bounds.height)
            strip.contents = frameImage
            strip.contentsRect = CGRect(x: x0, y: 0, width: x1 - x0, height: 1)
            layer.addSublayer(strip)
            let start = Self.releaseFraction(i)
            let span = (1 - start) * (0.63 + 0.36 * Self.noise(i, salt: 307))
            let fall = CAKeyframeAnimation(keyPath: "position.y")
            fall.values = [0, 0, bounds.height * 0.055, bounds.height * 0.49, bounds.height, bounds.height]
            fall.keyTimes = [0, NSNumber(value: start), NSNumber(value: start + span * 0.23),
                             NSNumber(value: start + span * 0.62), NSNumber(value: start + span), 1]
            fall.duration = RemediaMotion.timeMachineMelt
            strip.add(fall, forKey: "melt")
        }
        CATransaction.commit()
    }
}
