// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import MediaAccessibility
import UIKit

/// The light the Time Machine dial's knurled rim catches from the cockpit window as the knob turns.
///
/// The window does not move, so the light stands where the window is (up and to the right of the dial), leans
/// a little the way the knob turns, and grows brighter and longer with the turn's speed. Its strength rises and
/// falls as the knob's teeth pass under it, which is what ties it to the knob's own angle: a slow turn twinkles
/// slowly, a quick one fast, and a reversed one runs the other way. A knob at rest catches nothing. With Reduce
/// Motion or Dim Flashing Lights the rim keeps one still highlight instead.
enum RemediaTimeGlint {
    /// Where the light falls, in radians clockwise from twelve o'clock; how wide it is; how bright on the rim
    /// (0 to 1); and how bright its spill on the panel just outside the rim.
    struct Light: Equatable { var center, span, strength, spill: CGFloat }

    /// The cockpit window's direction from the dial, clockwise from twelve o'clock: measured from the hull's
    /// window frame and the dial's place on a 1920 by 1080 screen.
    static let window: CGFloat = 0.8
    /// How far the light leans from the window at most, the way the knob turns.
    static let furthestLean: CGFloat = 0.22
    /// Below this speed, in radians a second, the knob counts as still.
    static let rest: CGFloat = 0.15
    /// The speed at which the light is as bright as it gets.
    static let fullSpeed: CGFloat = 6
    /// The teeth round the knob's rim (counted on the rotor picture).
    static let teeth = 96
    /// The highlight the rim keeps when nothing may move.
    static let still = Light(center: window, span: 0.4, strength: 0.5, spill: 0.05)
    /// Whether the light keeps still. A test replaces it.
    static var quiet: () -> Bool = { RemediaMotion.isReduced() || MADimFlashingLightsEnabled() }

    /// The light for a knob at `angle` (radians, clockwise) turning at `speed` (radians a second, clockwise
    /// positive), drawn once each `frame` seconds, or nil for a knob at rest. The teeth's flicker fades out where
    /// more than half a tooth passes in one frame: sampled that coarsely it would strobe, or seem to run backwards.
    static func light(at angle: CGFloat, turning speed: CGFloat, frame: CGFloat = 1.0 / 60) -> Light? {
        guard abs(speed) >= rest else { return nil }
        let pace = min(1, (abs(speed) - rest) / (fullSpeed - rest))
        let depth = 0.35 * max(0, 1 - CGFloat(teeth) * abs(speed) * frame / .pi)
        let teethUnder = 1 - depth + depth * cos(CGFloat(teeth) * angle)
        let strength = pace.squareRoot() * teethUnder
        let lean = max(-furthestLean, min(furthestLean, speed * 0.05))
        return Light(center: window + lean, span: 0.25 + 0.25 * pace, strength: strength, spill: strength * 0.12)
    }
}

/// Draws `RemediaTimeGlint`'s light on the dial's bezel: a bright arc on the knob's knurled rim, and a faint one
/// on the panel just outside it, both inside the bezel, so the scale and the year readout are never lit. It
/// follows the knob's own drawn rotation on a display link while the knob moves, and goes once it is still.
/// Its layers take no touch and no focus.
final class RemediaTimeRimLight: NSObject {
    /// The rim's light now: 0 when none shows. For tests.
    private(set) var strength: CGFloat = 0

    private let rim = CAGradientLayer()
    private let spill = CAGradientLayer()
    private let rimRing = CAShapeLayer()
    private let spillRing = CAShapeLayer()
    private weak var knob: CALayer?
    private var link: CADisplayLink?
    private var lastAngle: CGFloat = 0
    private var lastTime: CFTimeInterval = 0
    private var speed: CGFloat = 0
    private var lastWasDrawn = false
    /// How quickly the measured speed is followed, in seconds: smooths the display link's jitter.
    private let smoothing: CGFloat = 0.06

    init(on surface: CALayer) {
        super.init()
        for (layer, ring) in [(rim, rimRing), (spill, spillRing)] {
            layer.type = .conic
            layer.startPoint = CGPoint(x: 0.5, y: 0.5)
            layer.endPoint = CGPoint(x: 0.5, y: 0)
            layer.opacity = 0
            layer.actions = ["opacity": NSNull(), "transform": NSNull(), "colors": NSNull(), "locations": NSNull()]
            ring.fillRule = .evenOdd
            layer.mask = ring
            surface.addSublayer(layer)
        }
    }

    func layout(in bounds: CGRect) {
        let side = min(bounds.width, bounds.height)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        func ring(_ inner: CGFloat, _ outer: CGFloat) -> CGPath {
            let path = UIBezierPath(arcCenter: .zero, radius: outer * side, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
            path.append(UIBezierPath(arcCenter: .zero, radius: inner * side, startAngle: 0, endAngle: 2 * .pi, clockwise: true))
            path.apply(CGAffineTransform(translationX: side / 2, y: side / 2))
            return path.cgPath
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, mask, inner, outer) in [(rim, rimRing, 0.386, 0.415), (spill, spillRing, 0.415, 0.5)] as [(CALayer, CAShapeLayer, CGFloat, CGFloat)] {
            layer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            layer.position = center
            mask.frame = layer.bounds
            mask.path = ring(inner, outer)
        }
        CATransaction.commit()
        if RemediaTimeGlint.quiet() { draw(RemediaTimeGlint.still) }
    }

    /// Watches `knob` from now on: called each time the knob is aimed.
    func follow(_ knob: CALayer) {
        self.knob = knob
        guard !RemediaTimeGlint.quiet() else { stop(); draw(RemediaTimeGlint.still); return }
        guard link == nil else { return }
        lastAngle = angle(of: knob)
        lastWasDrawn = knob.presentation() != nil
        lastTime = CACurrentMediaTime()
        speed = 0
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Stops following and takes the light away (or leaves the still highlight).
    func stop() {
        link?.invalidate()
        link = nil
        speed = 0
        draw(RemediaTimeGlint.quiet() ? RemediaTimeGlint.still : nil)
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let knob, !RemediaTimeGlint.quiet() else { stop(); return }
        let now = CACurrentMediaTime()
        let dt = max(1.0 / 240, now - lastTime)
        let angle = angle(of: knob)
        // Until the knob has been drawn once its model angle stands in for the drawn one, which then jumps
        // back to where the motion starts: that step is no turn.
        let drawn = knob.presentation() != nil
        defer { lastWasDrawn = drawn }
        let turned = lastWasDrawn ? atan2(sin(angle - lastAngle), cos(angle - lastAngle)) : 0
        speed += (turned / CGFloat(dt) - speed) * min(1, CGFloat(dt) / smoothing)
        lastAngle = angle
        lastTime = now
        let light = RemediaTimeGlint.light(at: angle, turning: speed, frame: CGFloat(link.duration))
        draw(light)
        if light == nil, knob.animation(forKey: "detent") == nil, abs(turned) < 0.0001 { stop() }
    }

    private func angle(of knob: CALayer) -> CGFloat {
        let layer = knob.presentation() ?? knob
        // Read through NSNumber: Core Animation can hand back a Float, which `as? CGFloat` refuses.
        return CGFloat((layer.value(forKeyPath: "transform.rotation.z") as? NSNumber)?.doubleValue ?? 0)
    }

    private func draw(_ light: RemediaTimeGlint.Light?) {
        strength = light?.strength ?? 0
        guard let light else { rim.opacity = 0; spill.opacity = 0; return }
        let half = light.span / 2 / (2 * .pi)
        let warm = UIColor(red: 1, green: 0.97, blue: 0.88, alpha: 1)
        let colors = [warm, warm.withAlphaComponent(0.55), warm.withAlphaComponent(0), warm.withAlphaComponent(0), warm.withAlphaComponent(0.55), warm].map(\.cgColor)
        let locations = [0, half * 0.55, half, 1 - half, 1 - half * 0.55, 1].map { NSNumber(value: Double($0)) }
        let turn = CATransform3DMakeRotation(light.center, 0, 0, 1)
        for (layer, opacity) in [(rim, light.strength), (spill, light.spill)] {
            layer.colors = colors
            layer.locations = locations
            layer.transform = turn
            layer.opacity = Float(opacity)
        }
    }
}
