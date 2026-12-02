// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import MediaAccessibility
import UIKit

/// Takes one property of `layer` to `target` as `RemediaTimeCaseCell` takes a case's lid or its tape to
/// their places (its `move`): from wherever the property is now, over `RemediaMotion.timeMachineCaseOpen`,
/// on the same curve. Asked for in the same pass as the case's own move, it begins with it and is in step
/// with it at every moment, so a focus move that turns back midway turns both back from where they are.
/// A property that is at `target` already is left alone, with whatever is taking it there: a layout pass
/// cuts no move short. Not `animated`, or with Reduce Motion on, the property is simply there.
private func take<Layer: CALayer, Value: Equatable>(_ layer: Layer, _ property: ReferenceWritableKeyPath<Layer, Value>,
                                                    _ key: String, to target: Value, animated: Bool) {
    take(layer, property, key, to: target, same: ==, animated: animated)
}

/// `take`, for a value that says whether it is `same` as another in its own way (a layer's transform).
private func take<Layer: CALayer, Value>(_ layer: Layer, _ property: ReferenceWritableKeyPath<Layer, Value>, _ key: String,
                                         to target: Value, same: (Value, Value) -> Bool, animated: Bool) {
    guard !same(layer[keyPath: property], target) else { return }
    let current = layer.presentation()?[keyPath: property] ?? layer[keyPath: property]
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer[keyPath: property] = target
    layer.removeAnimation(forKey: key)
    if animated, !RemediaMotion.isReduced() {
        let move = CABasicAnimation(keyPath: key)
        move.fromValue = current
        move.toValue = target
        move.duration = RemediaMotion.timeMachineCaseOpen
        move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(move, forKey: key)
    }
    CATransaction.commit()
}

/// The shadow a disc case's lid casts on the hinge side of its tray. Under a shut lid none is
/// drawn: a Blu-ray's lid is clear plastic, a shadow under it would show through, and a case at rest on
/// the shelf looks as it did. As the lid lifts, its shadow comes over the tray, and as the lid swings
/// clear it narrows toward the hinge and gathers to what an open lid casts there. It is drawn on the tray
/// itself, over the disc and inside the tray's own outline, so it never reaches past its tray, and under
/// an open lid it leaves the middle of the disc, where its art is read, clear.
final class RemediaTimeLidShadow {
    /// How far the shadow reaches across the tray from the hinge, in parts of the tray's width, and how
    /// much of an open lid's shadow is drawn, with the lid `opening` of the way open: 0 shut, 1 as far as
    /// a held case opens. Both are straight lines in `opening`, as the lid's own turn is, so on the lid's
    /// clock the shadow is at every moment the shadow of the lid as it then stands.
    static func cast(opening: CGFloat) -> (reach: CGFloat, strength: Float) {
        let far = min(max(opening, 0), 1)
        return (1 - 0.64 * far, Float(far))
    }

    /// An open lid's shadow: darkest at the hinge, which is the tray's left edge, and gone at the end of
    /// its reach.
    let layer = CAGradientLayer()

    init(on tray: CALayer) {
        layer.colors = ([0.37, 0.2, 0.07, 0] as [CGFloat]).map { UIColor.black.withAlphaComponent($0).cgColor }
        layer.locations = [0, 0.35, 0.7, 1]
        layer.startPoint = CGPoint(x: 0, y: 0.5)
        layer.cornerRadius = 8
        layer.masksToBounds = true
        tray.addSublayer(layer)
        lid(opened: 0, animated: false)
    }

    /// Lays the shadow over the tray's body as it is drawn in `tray`, a point inside it, which is what
    /// cuts it. (A tray with no size yet is given no inset: inset past its middle, a rectangle is null.)
    func layout(in tray: CGRect) { layer.frame = tray.insetBy(dx: min(1, tray.width / 2), dy: min(1, tray.height / 2)) }

    /// The lid stands `opened` of the way open, or is on its way there, and the shadow with it.
    func lid(opened: CGFloat, animated: Bool) {
        let cast = Self.cast(opening: opened)
        take(layer, \.endPoint, "endPoint", to: CGPoint(x: cast.reach, y: 0.5), animated: animated)
        take(layer, \.opacity, "opacity", to: cast.strength, animated: animated)
    }

    /// The case is handed on to another film: nothing is left on its way.
    func stop() { layer.removeAllAnimations() }
}

/// The light in a tape's reel window. The clear plastic over the reel has a finish the
/// cardboard sleeve has not: a narrow reflection. As the tape slides out of its sleeve the reflection
/// passes up the window that comes out, in step with the slide, and rests on it where the tape stops; a
/// tape that slides back takes it back the same way. It is part of the tape and cut to the window, so it
/// shows on the plastic alone and goes under the sleeve with the tape. The reels do not turn.
final class RemediaTimeReelLight {
    /// Whether the reflection passes across the window as the tape slides. With Reduce Motion or Dim
    /// Flashing Lights it does not: it lies where it rests, as a part of the window. A test says so here.
    static var sweeps: () -> Bool = { !RemediaMotion.isReduced() && !MADimFlashingLightsEnabled() }

    /// The reel window that comes out from under the sleeve, in a box the size of the tape: the lower of
    /// the picture's two, the only one the slide uncovers. Measured on the picture (`TimeMachineTape`, 270
    /// by 476) just inside the window's rim, which is straight at its top and sides and bowed at its foot.
    static func window(in tape: CGRect) -> CGPath {
        let left = tape.minX + tape.width * 0.224, right = tape.minX + tape.width * 0.680
        let top = tape.minY + tape.height * 0.748, foot = tape.minY + tape.height * 0.942
        let bow = tape.minY + tape.height * 0.970, corner = tape.width * 0.018
        let path = CGMutablePath()
        path.move(to: CGPoint(x: left, y: foot))
        path.addArc(tangent1End: CGPoint(x: left, y: top), tangent2End: CGPoint(x: right, y: top), radius: corner)
        path.addArc(tangent1End: CGPoint(x: right, y: top), tangent2End: CGPoint(x: right, y: foot), radius: corner)
        path.addLine(to: CGPoint(x: right, y: foot))
        // Through both lower corners, and lowest, at `bow`, halfway between them.
        path.addQuadCurve(to: CGPoint(x: left, y: foot), control: CGPoint(x: (left + right) / 2, y: 2 * bow - foot))
        path.closeSubpath()
        return path
    }

    /// Where the middle of the reflection lies with the tape `slide` of the way out of its sleeve (0 in,
    /// 1 out), in parts of the tape's height from its top. With the tape in it lies past the window's
    /// foot. As the tape comes out it moves up the window, a straight line in `slide` as the slide itself
    /// is, and it rests under the reel's hub, on the dark of the wound tape.
    static func place(slide: CGFloat) -> CGFloat { 1.02 - 0.17 * min(max(slide, 0), 1) }

    /// How wide the reflection is, in parts of the tape's height, and how it leans across the window.
    private static let width: CGFloat = 0.04, lean: CGFloat = -0.2

    /// The window's sheet of plastic: what is drawn on it is cut to the window.
    private let pane = CALayer()
    /// The reflection: a narrow band of light, soft at both its edges.
    let glint = CAGradientLayer()

    init(on tape: CALayer) {
        pane.mask = CAShapeLayer()
        glint.colors = ([0, 0.5, 0] as [CGFloat]).map { UIColor.white.withAlphaComponent($0).cgColor }
        glint.setAffineTransform(CGAffineTransform(rotationAngle: Self.lean))
        pane.addSublayer(glint)
        tape.addSublayer(pane)
    }

    /// Lays the window's plastic over the tape, whose box in its own coordinates is `tape`.
    func layout(in tape: CGRect) {
        pane.frame = tape
        (pane.mask as? CAShapeLayer)?.path = Self.window(in: pane.bounds)
        glint.bounds = CGRect(x: 0, y: 0, width: pane.bounds.width, height: pane.bounds.height * Self.width)
    }

    /// The tape is `slide` of the way out of its sleeve, or is on its way there, and the reflection with it.
    func tape(out slide: CGFloat, animated: Bool) {
        let sweeps = Self.sweeps()
        let window = (pane.mask as? CAShapeLayer)?.path?.boundingBoxOfPath ?? .zero
        take(glint, \.position, "position",
             to: CGPoint(x: window.midX, y: pane.bounds.height * Self.place(slide: sweeps ? slide : 1)),
             animated: animated && sweeps)
    }

    /// The case is handed on to another film: nothing is left on its way.
    func stop() { glint.removeAllAnimations() }
}

/// The light a disc catches as its case opens: one muted streak of the decade's window colour on the
/// disc's mirror ring, the clear band between the centre hole and the printed label. It turns across the
/// ring with the lid, in step with it, and comes as the lid lifts, so a lid that turns back midway takes
/// it back from where it is. Under a shut lid it is not drawn. It keeps to the disc's lower half: where
/// a disc has no picture, its title is printed on the upper half.
final class RemediaTimeDiscStreak {
    /// Where the streak points, clockwise from the top of the disc, and how strong it is, with the lid
    /// `opening` of the way open: 0 shut, 1 as far as a held case opens. Straight lines in `opening`, as
    /// the lid's own turn is, so on the lid's clock the streak is at every moment the lid's.
    static func cast(opening: CGFloat) -> (angle: CGFloat, strength: Float) {
        let far = min(max(opening, 0), 1)
        return (2.1 + 2 * far, Float(0.4 * far))
    }

    /// The mirror ring of a disc drawn in `disc`, in parts of its width: clear of the spindle that fills
    /// the hole (to 0.063, with its rim), and inside the line where a disc's printed label begins.
    static func surface(in disc: CGRect) -> CGPath {
        let middle = CGPoint(x: disc.midX, y: disc.midY), path = CGMutablePath()
        // The two rims wind opposite ways, so the ring is the surface under either fill rule.
        for (radius, turn, clockwise) in [(disc.width * 0.17, 2 * CGFloat.pi, false), (disc.width * 0.085, -2 * CGFloat.pi, true)] {
            path.move(to: CGPoint(x: middle.x + radius, y: middle.y))
            path.addArc(center: middle, radius: radius, startAngle: 0, endAngle: turn, clockwise: clockwise)
            path.closeSubpath()
        }
        return path
    }

    /// The decade's window colour, muted: the hue of its sky, with little of its colour and bright, as
    /// light on silver is.
    static func colour(decade: Int) -> UIColor? {
        if let kept = colours[decade] { return kept }
        guard let sky = RemediaTimeSky(decade: decade).still.flatMap(RemediaPosterGlow.average(of:)) else { return nil }
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(red: sky.red, green: sky.green, blue: sky.blue, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let colour = UIColor(hue: hue, saturation: min(saturation, 0.4), brightness: 0.92, alpha: 1)
        colours[decade] = colour
        return colour
    }

    private static var colours: [Int: UIColor] = [:]

    /// The streak: a narrow wedge of light from the disc's middle, pointing at the top of the disc until
    /// it is turned, cut to the mirror ring.
    let layer = CAGradientLayer()

    init(on disc: CALayer) {
        layer.type = .conic
        layer.startPoint = CGPoint(x: 0.5, y: 0.5)
        layer.endPoint = CGPoint(x: 0.5, y: 0)
        layer.locations = [0, 0.045, 0.955, 1]
        layer.mask = CAShapeLayer()
        disc.addSublayer(layer)
        decade(2000)
        lid(opened: 0, animated: false)
    }

    /// Lays the streak over the disc drawn in `disc`. Its bounds and place, not its frame: it is turned.
    func layout(in disc: CGRect) {
        layer.bounds = CGRect(origin: .zero, size: disc.size)
        layer.position = CGPoint(x: disc.midX, y: disc.midY)
        (layer.mask as? CAShapeLayer)?.path = Self.surface(in: layer.bounds)
    }

    /// The case is of `decade`'s films: its window's colour is the one the disc catches.
    func decade(_ decade: Int) {
        let colour = Self.colour(decade: decade) ?? .white, clear = colour.withAlphaComponent(0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.colors = [colour, clear, clear, colour].map(\.cgColor)
        CATransaction.commit()
    }

    /// The lid stands `opened` of the way open, or is on its way there, and the streak with it. With
    /// Reduce Motion it is simply where it settles.
    func lid(opened: CGFloat, animated: Bool) {
        let cast = Self.cast(opening: opened)
        take(layer, \.transform, "transform", to: CATransform3DMakeRotation(cast.angle, 0, 0, 1),
             same: CATransform3DEqualToTransform, animated: animated)
        take(layer, \.opacity, "opacity", to: cast.strength, animated: animated)
    }

    /// The case is handed on to another film: nothing is left on its way.
    func stop() { layer.removeAllAnimations() }
}
