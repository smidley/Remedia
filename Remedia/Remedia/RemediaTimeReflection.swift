// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import MediaAccessibility
import UIKit

/// Highlights in each surface's own coordinates. Both ports and their reflections use the
/// same impact clock, so an object arriving midway through a burst catches only its tail.
final class RemediaTimeReflection {
    private let amber = CAGradientLayer()
    private let mist = CAGradientLayer()
    private let overhead = CAGradientLayer()

    init(on surface: CALayer) {
        for (layer, color) in [(amber, UIColor(red: 1, green: 0.57, blue: 0.20, alpha: 1)),
                               (mist, UIColor(red: 0.73, green: 0.87, blue: 0.92, alpha: 1)),
                               (overhead, UIColor(red: 0.99, green: 0.75, blue: 0.44, alpha: 1))] {
            layer.colors = [color.cgColor, color.withAlphaComponent(0.47).cgColor, color.withAlphaComponent(0).cgColor]
            layer.locations = [0, 0.30, 1]
            layer.opacity = 0
            surface.addSublayer(layer)
        }
    }

    func layout(in bounds: CGRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in [amber, mist, overhead] { l.frame = bounds }
        CATransaction.commit()
    }

    func stop() {
        for l in [amber, mist, overhead] { l.removeAnimation(forKey: "light") }
    }

    func illuminate(since start: Double, at point: CGPoint, gloss: Double, burst: RemediaTimeDamage.Burst = .impact) {
        let duration = RemediaMotion.timeMachineImpact
        guard CACurrentMediaTime() < start + duration, !UIAccessibility.isReduceMotionEnabled else { return }
        let left = burst == .cable || (burst == .impact && point.x < 0.5)
        let proximity = max(0.10, 1 - hypot(Double(point.x - (left ? 0.072 : 0.965)) * 1.5,
                                              Double(point.y - 0.74) * 1.15))
        func light(_ layer: CAGradientLayer, values: [Double], times: [NSNumber], gain: Double) {
            let pulse = CAKeyframeAnimation(keyPath: "opacity")
            pulse.keyTimes = times
            pulse.values = values.map { $0 * gain * gloss }
            pulse.beginTime = layer.convertTime(start, from: nil)
            pulse.duration = duration
            layer.add(pulse, forKey: "light")
        }
        let x: CGFloat = left ? 0 : 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        amber.startPoint = CGPoint(x: x, y: 1); amber.endPoint = CGPoint(x: 1 - x, y: 0.13)
        mist.startPoint = CGPoint(x: x, y: 0.92); mist.endPoint = CGPoint(x: 1 - x, y: 0.55)
        overhead.startPoint = CGPoint(x: 1 - x, y: 0); overhead.endPoint = CGPoint(x: x, y: 0.8)
        CATransaction.commit()
        let delay = left ? 0.22 : 0.40
        if !MADimFlashingLightsEnabled() {
            light(amber, values: [0,0,0.69,0.38,0.57,0,0], times: [0,NSNumber(value: delay),NSNumber(value: delay+0.07),
                  NSNumber(value: delay+0.14),NSNumber(value: delay+0.23),NSNumber(value: delay+0.39),1], gain: proximity)
            if burst == .impact { light(overhead, values: [0,0.32,0.07,0.25,0.13,0], times: [0,0.14,0.30,0.45,0.67,1], gain: 0.6) }
        }
        light(mist, values: [0,0,0.03,0.30,0.17,0], times: [0,0.16,0.26,0.45,0.68,1], gain: proximity)
    }
}
