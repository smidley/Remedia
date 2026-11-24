// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import MediaAccessibility
import UIKit

/// Exhaust jets rise from the broken pipe and louvers. A separate, gravity-driven shower
/// of hot metal leaves the wiring in two bursts, with the white head leading its cooling tail.
final class RemediaTimeDamage: UIView {
    enum Burst { case impact, cable, vent }
    private let jets = CAReplicatorLayer()
    private static let cloud: CGImage? = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 128, height: 128)
        return UIGraphicsImageRenderer(size: size, format: format).image { r in
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let billow = CGGradient(colorsSpace: colorSpace, colors: [
                UIColor(red: 0.84, green: 0.88, blue: 0.86, alpha: 0.56).cgColor,
                UIColor(red: 0.52, green: 0.60, blue: 0.63, alpha: 0.28).cgColor,
                UIColor(white: 0.35, alpha: 0).cgColor] as CFArray, locations: [0, 0.46, 1])!
            for i in 0..<19 {
                let angle = CGFloat(i) * 2.40
                let radius = 5 + CGFloat(i % 7) * 4
                let p = CGPoint(x: 64 + cos(angle) * radius, y: 64 + sin(angle) * radius * 0.82)
                r.cgContext.drawRadialGradient(billow, startCenter: p, startRadius: 0, endCenter: p,
                                               endRadius: 16 + CGFloat(i % 4) * 6, options: [])
            }
        }.cgImage
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    func ignite(at clock: Double, burst: Burst = .impact) {
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { removeFromSuperview(); return }
        let duration = RemediaMotion.timeMachineImpact
        let scale = bounds.width / 1920
        let cable = CGPoint(x: bounds.width * 0.072, y: bounds.height * 0.765)
        let vent = CGPoint(x: bounds.width * 0.965, y: bounds.height * 0.715)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in self?.removeFromSuperview() }
        // The brushed deck below the vents reflects the very same particle trajectories.
        jets.frame = bounds
        jets.instanceCount = 2
        let squash: CGFloat = 0.36
        jets.instanceTransform = CATransform3DScale(CATransform3DMakeTranslation(0, bounds.height * 0.766 * (1 + squash), 0), 1, -squash, 1)
        jets.instanceAlphaOffset = -0.76
        layer.addSublayer(jets)
        if burst != .cable {
            exhaust(at: vent, direction: -1, scale: scale * (burst == .impact ? 1 : 0.86), clock: clock, delay: 0.14)
        }
        if burst != .vent {
            exhaust(at: cable, direction: 1, scale: scale * 0.75, clock: clock, delay: 0.22)
        }
        if !MADimFlashingLightsEnabled() {
            if burst != .vent { sparks(at: cable, direction: 1, scale: scale, clock: clock, delay: 0.23, count: burst == .impact ? 34 : 14) }
            if burst != .cable { sparks(at: vent, direction: -1, scale: scale * 0.8, clock: clock, delay: 0.41, count: burst == .impact ? 19 : 8) }
        }
        // Keep still-living particles visible after the ports have shut.
        let lifetime = CABasicAnimation(keyPath: "opacity")
        lifetime.fromValue = 1
        lifetime.toValue = 1
        lifetime.duration = duration
        layer.add(lifetime, forKey: "pressure")
        CATransaction.commit()
    }

    private func exhaust(at point: CGPoint, direction: CGFloat, scale: CGFloat, clock: Double, delay: Double) {
        let port = CAEmitterLayer()
        port.beginTime = clock
        port.seed = direction < 0 ? 73 : 149
        port.emitterPosition = point
        port.emitterShape = .line
        port.emitterSize = CGSize(width: 11 * scale, height: 5 * scale)
        port.renderMode = .oldestFirst
        port.emitterCells = [false, true].map { fast in
            let puff = CAEmitterCell()
            puff.contents = Self.cloud
            puff.beginTime = delay * RemediaMotion.timeMachineImpact
            puff.duration = fast ? RemediaMotion.settle : RemediaMotion.settle * 2.1
            puff.birthRate = fast ? 32 : 22
            puff.lifetime = Float(RemediaMotion.settle) * (fast ? 2.9 : 4.5)
            puff.lifetimeRange = 0.15
            puff.velocity = scale * (fast ? 380 : 205)
            puff.velocityRange = scale * 54
            puff.emissionLongitude = direction > 0 ? -.pi * 0.17 : -.pi * 0.82
            puff.emissionRange = fast ? 0.16 : 0.34
            puff.xAcceleration = -direction * scale * 93
            puff.yAcceleration = -scale * (fast ? 82 : 123)
            puff.scale = scale * (fast ? 0.12 : 0.30)
            puff.scaleRange = 0.06 * scale
            puff.scaleSpeed = scale * (fast ? 0.57 : 1.04)
            puff.spinRange = 1.35
            puff.alphaSpeed = fast ? -0.95 : -0.59
            puff.color = UIColor(white: fast ? 1 : 0.9, alpha: fast ? 0.90 : 0.75).cgColor
            return puff
        }
        jets.addSublayer(port)
    }

    private func sparks(at source: CGPoint, direction: CGFloat, scale: CGFloat, clock: Double, delay: Double, count: Int) {
        for i in 0..<count {
            let trail = CAGradientLayer()
            let seed = CGFloat((i * 67 + 13) % 101) / 100
            let angle = CGFloat((i * 37 + 11) % 97) / 96
            let distance = scale * (100 + 275 * seed)
            let up = scale * (30 + 210 * angle)
            let width = scale * (8 + 21 * seed)
            trail.bounds = CGRect(x: 0, y: 0, width: width, height: scale * (1.6 + seed * 1.8))
            trail.anchorPoint = CGPoint(x: 1, y: 0.5)
            trail.startPoint = CGPoint(x: 0, y: 0.5)
            trail.endPoint = CGPoint(x: 1, y: 0.5)
            trail.colors = [UIColor.clear.cgColor, UIColor.systemOrange.cgColor, UIColor(white: 1, alpha: 1).cgColor]
            trail.locations = [0, 0.73, 1]
            trail.opacity = 0
            jets.addSublayer(trail)
            let arc = CGMutablePath()
            arc.move(to: source)
            arc.addQuadCurve(to: CGPoint(x: source.x + direction * distance, y: source.y + scale * (50 + 65 * seed)),
                             control: CGPoint(x: source.x + direction * distance * 0.54, y: source.y - up * 2))
            let travel = CAKeyframeAnimation(keyPath: "position")
            travel.path = arc
            travel.calculationMode = .paced
            travel.rotationMode = .rotateAuto
            let cool = CAKeyframeAnimation(keyPath: "opacity")
            cool.values = [0, 1, 0.94, 0]
            cool.keyTimes = [0, 0.045, 0.62, 1]
            let burn = CAAnimationGroup()
            let length = RemediaMotion.settle * (1.4 + Double(seed) * 1.9)
            travel.duration = length
            cool.duration = length
            burn.animations = [travel, cool]
            burn.duration = length
            burn.beginTime = clock + RemediaMotion.timeMachineImpact * delay + Double(i % 9) * RemediaMotion.quick / 6
            trail.add(burn, forKey: "arc")
        }
    }
}
