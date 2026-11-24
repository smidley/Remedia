// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import MediaAccessibility
import UIKit

/// The destination readout uses seven-segment glass. Unlit segments remain faintly visible.
/// A segment a year change switches off fades into the glass; one it lights is lit at once.
final class RemediaTimeDisplay: UIView {
    var showsDecade = true { didSet { setNeedsDisplay() } }
    var number: Int? {
        didSet {
            setNeedsDisplay()
            if number != oldValue { glowAfter(oldValue) }
        }
    }
    var phosphor = RemediaTimeCabin.amber { didSet { setNeedsDisplay() } }

    /// Reduce Motion or Dim Flashing Lights: a change shows at once. Tests replace it.
    static var quiet: () -> Bool = { RemediaMotion.isReduced() || MADimFlashingLightsEnabled() }
    static let fadeKey = "remedia.afterglow"
    private static let unlit: CGFloat = 0.085

    /// The segments, digit by digit, that the latest change switched off and that glow now.
    private(set) var glowing: [Int] = []
    /// Only the latest step's segments glow, so a fast spin leaves no ghost digit.
    let glow = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        glow.opacity = 0
        glow.shadowOffset = .zero
        glow.shadowOpacity = 0.45
        layer.addSublayer(glow)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Each digit's lit segments, left to right; a dash's middle bar for no number.
    static func masks(of number: Int?) -> [Int] {
        (number.map(String.init) ?? "----").map { $0.wholeNumberValue.map { digits[$0] } ?? 0x40 }
    }

    /// The segments, digit by digit, lit in `old` and dark in `new`. The first number shown darkens nothing.
    static func darkened(from old: Int?, to new: Int?) -> [Int] {
        let after = masks(of: new)
        guard old != nil else { return after.map { _ in 0 } }
        let before = masks(of: old)
        return after.indices.map { $0 < before.count ? before[$0] & ~after[$0] : 0 }
    }

    private func glowAfter(_ old: Int?) {
        glow.removeAnimation(forKey: Self.fadeKey)
        glow.opacity = 0
        let gone = Self.darkened(from: old, to: number)
        guard window != nil, !Self.quiet(), gone.contains(where: { $0 != 0 }) else {
            glowing = gone.map { _ in 0 }
            return
        }
        glowing = gone
        let scale = min(bounds.height / 153, bounds.width / 402)
        let path = CGMutablePath()
        for (place, mask) in gone.enumerated() {
            for (bit, bar) in Self.bars.enumerated() where mask & (1 << bit) != 0 {
                let at = CGAffineTransform(scaleX: scale, y: scale)
                    .translatedBy(x: 15 + CGFloat(place) * 80 + bar.0, y: 12 + bar.1)
                    .rotated(by: bar.2)
                path.addPath(Self.segment, transform: at)
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.frame = bounds
        glow.path = path
        // Over the unlit segment drawn beneath, so at nothing the glass is as it always was.
        glow.fillColor = phosphor.withAlphaComponent(1 - Self.unlit).cgColor
        glow.shadowColor = phosphor.cgColor
        glow.shadowRadius = 2.5 * scale
        CATransaction.commit()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = RemediaMotion.timeMachineAfterglow
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        glow.add(fade, forKey: Self.fadeKey)
    }

    // Top, upper right, lower right, bottom, lower left, upper left, middle.
    private static let digits: [Int] = [0x3f, 0x06, 0x5b, 0x4f, 0x66, 0x6d, 0x7d, 0x07, 0x7f, 0x6f]
    private static let bars: [(CGFloat, CGFloat, CGFloat)] = [
        (10, 6, 0), (62, 10, .pi / 2), (62, 66, .pi / 2), (10, 122, 0),
        (6, 66, .pi / 2), (6, 10, .pi / 2), (10, 64, 0)
    ]
    private static let segment: CGPath = {
        let path = CGMutablePath()
        path.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: 5, y: -5), CGPoint(x: 44, y: -5),
                                CGPoint(x: 49, y: 0), CGPoint(x: 44, y: 5), CGPoint(x: 5, y: 5)])
        path.closeSubpath()
        return path
    }()

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let scale = min(bounds.height / 153, bounds.width / 402)
        ctx.scaleBy(x: scale, y: scale)
        let plate = CGRect(x: 0, y: 0, width: 400, height: 151)
        let bezel = UIBezierPath(roundedRect: plate.insetBy(dx: 1, dy: 1), cornerRadius: 12)
        UIColor(red: 0.027, green: 0.041, blue: 0.041, alpha: 1).setFill()
        bezel.fill()
        UIColor(white: 0.42, alpha: 0.9).setStroke()
        bezel.lineWidth = 2.5
        bezel.stroke()
        let gasket = UIBezierPath(roundedRect: plate.insetBy(dx: 5, dy: 5), cornerRadius: 9)
        UIColor.black.setStroke()
        gasket.lineWidth = 4
        gasket.stroke()
        ctx.translateBy(x: 15, y: 12)
        for mask in Self.masks(of: number) {
            for (bit, bar) in Self.bars.enumerated() {
                ctx.saveGState()
                ctx.translateBy(x: bar.0, y: bar.1)
                ctx.rotate(by: bar.2)
                let lit = mask & (1 << bit) != 0
                if lit { ctx.setShadow(offset: .zero, blur: 5, color: phosphor.withAlphaComponent(0.45).cgColor) }
                ctx.setFillColor(phosphor.withAlphaComponent(lit ? 1 : Self.unlit).cgColor)
                ctx.addPath(Self.segment)
                ctx.fillPath()
                ctx.restoreGState()
            }
            ctx.translateBy(x: 80, y: 0)
        }
        if number != nil, showsDecade {
            ("s" as NSString).draw(at: CGPoint(x: 3, y: 65), withAttributes: [
                .font: UIFont.monospacedSystemFont(ofSize: 51, weight: .bold), .foregroundColor: phosphor
            ])
        }
    }
}
