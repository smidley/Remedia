// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// One focus stop for the instrument. Up reaches the cases. Both input transports
/// turn the dial without an extra Select, including from its first and last stops.
final class RemediaTimeDial: UIControl {
    var turn: ((Int) -> Void)?
    var wheelTravel: ((Double) -> Void)?
    var enterYear: (() -> Void)?
    private let wheel = RemediaTimeWheel(target: nil, action: nil)
    private let knob = UIImageView(image: UIImage(named: "TimeMachineRotor"))
    private let bezel = UIView()
    private let graduations = CAShapeLayer()
    private let scaleMarks = CAShapeLayer()
    private let scaleWell = UIView()
    private lazy var glint = RemediaTimeReflection(on: bezel.layer)
    /// The light the knob's knurled rim catches from the cockpit window as it turns.
    private(set) lazy var rimLight = RemediaTimeRimLight(on: bezel.layer)
    private var angle: CGFloat = 0
    private var stopIndex = 0
    private let keypadHint = UILabel()
    private var input: DirectionalInputBinding?
    /// The five stops the well shows and one past each of its edges, where a stop comes in or leaves.
    private let stops = (0..<7).map { _ in UILabel() }
    private var stopsInTime: [Int] = []
    private var exact = false
    /// Where the scale is, in stops: the dial's stop at rest, between two while it travels (`RemediaTimeScale`).
    private(set) var scalePosition: CGFloat = 0
    private var travel: RemediaTimeScale.Travel?
    private var travelBegan: CFTimeInterval = 0
    private var link: CADisplayLink?
    private static let stopSize: CGFloat = 42, restingSize: CGFloat = 28
    private let pointer = UIView()
    override var canBecomeFocused: Bool { !isHidden && isEnabled }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = [.adjustable, .button]
        accessibilityIdentifier = "remedia.time-machine.dial"
        accessibilityLabel = String(localized: "Decade")
        accessibilityHint = String(localized: "Turn the ring or move left or right. Select to enter a year. Move up to browse titles.")
        scaleWell.backgroundColor = UIColor(white: 0.035, alpha: 0.84)
        scaleWell.layer.borderWidth = 1
        scaleWell.layer.borderColor = UIColor(white: 0.45, alpha: 0.6).cgColor
        scaleWell.layer.cornerRadius = 9
        scaleWell.isUserInteractionEnabled = false
        // A stop that comes in or leaves is cut at the well's edge.
        scaleWell.clipsToBounds = true
        addSubview(scaleWell)
        for scale in [graduations, scaleMarks] {
            scale.fillColor = nil
            scale.strokeColor = UIColor(red: 0.85, green: 0.78, blue: 0.64, alpha: 0.85).cgColor
            scale.lineWidth = 1.6
        }
        scaleWell.layer.addSublayer(scaleMarks)
        // Every stop is set at the pointer's size and drawn smaller away from it, so one can grow as it arrives.
        for stop in stops {
            stop.font = .monospacedDigitSystemFont(ofSize: Self.stopSize, weight: .bold)
            stop.textAlignment = .center
            scaleWell.addSubview(stop)
        }
        pointer.backgroundColor = RemediaTimeCabin.amber
        addSubview(pointer)
        bezel.isUserInteractionEnabled = false
        bezel.backgroundColor = UIColor(white: 0.10, alpha: 1)
        bezel.clipsToBounds = true
        bezel.layer.borderWidth = 3
        bezel.layer.borderColor = UIColor(white: 0.40, alpha: 1).cgColor
        addSubview(bezel)
        bezel.layer.addSublayer(graduations)
        bezel.addSubview(knob)
        // Both lights lie over the knob, the rim's over the window's reflection, whichever is used first.
        _ = glint
        _ = rimLight
        knob.contentMode = .scaleAspectFit
        keypadHint.text = String(localized: "Enter year")
        keypadHint.font = .systemFont(ofSize: 21, weight: .medium)
        keypadHint.textAlignment = .center
        keypadHint.textColor = RemediaTimeCabin.amber
        addSubview(keypadHint)
        layer.cornerRadius = 12
        input = DirectionalInputBinding(view: self, directions: [.left, .right],
            onTap: { [weak self] in self?.turn?($0 == .left ? -1 : 1) },
            swipeGate: { [weak self] _ in self?.isFocused == true })
        for swipe in gestureRecognizers ?? [] where swipe is UISwipeGestureRecognizer { swipe.require(toFail: wheel) }
        wheel.rotate = { [weak self] _, delta, steps in
            guard let self else { return }
            if !UIAccessibility.isReduceMotionEnabled { aim(at: angle + CGFloat(delta) * 2 * .pi, animated: false) }
            if steps != 0 { turn?(steps) } else { wheelTravel?(delta) }
        }
        wheel.addTarget(self, action: #selector(wheelFinished))
        addGestureRecognizer(wheel)
        let select = UITapGestureRecognizer(target: self, action: #selector(openKeypad))
        select.allowedTouchTypes = []
        select.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        addGestureRecognizer(select)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    @objc private func openKeypad() { enterYear?() }
    override func accessibilityActivate() -> Bool { openKeypad(); return true }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        if isFocused, wheel.state == .began || wheel.state == .changed { return false }
        return super.shouldUpdateFocus(in: context)
    }

    @objc private func wheelFinished() {
        if wheel.state == .ended || wheel.state == .cancelled { settleOnStop() }
    }

    private func settleOnStop() {
        let difference = CGFloat(stopIndex) * .pi / 4 - angle
        let nearest = angle + atan2(sin(difference), cos(difference))
        if abs(nearest - angle) > 0.001 { aim(at: nearest, animated: !UIAccessibility.isReduceMotionEnabled) }
    }

    private func aim(at next: CGFloat, animated: Bool) {
        let shown = knob.layer.presentation()?.value(forKeyPath: "transform.rotation.z") as? CGFloat ?? angle
        let start = angle + atan2(sin(shown - angle), cos(shown - angle))
        angle = next
        knob.layer.removeAnimation(forKey: "detent")
        knob.layer.setValue(next, forKeyPath: "transform.rotation.z")
        // A dial in no window is never drawn, so its knob never settles: nothing to follow there.
        defer { if window != nil { rimLight.follow(knob.layer) } }
        guard animated else { return }
        let motion = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        motion.values = [start, next + (next - start) * 0.045, next]
        motion.keyTimes = [0, 0.79, 1]
        motion.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        motion.duration = RemediaMotion.settle
        knob.layer.add(motion, forKey: "detent")
    }

    func reflect(since clock: Double, burst: RemediaTimeDamage.Burst = .impact) { glint.illuminate(since: clock, at: CGPoint(x: 0.13, y: 0.85), gloss: 1.12, burst: burst) }
    func stopReflection() { glint.stop() }

    func show(_ stopsInTime: [Int], at index: Int, exact: Bool) {
        accessibilityLabel = exact ? String(localized: "Year") : String(localized: "Decade")
        stopIndex = index
        if wheel.state != .changed, wheel.state != .began { settleOnStop() }
        // The scale goes on from wherever it is. With nowhere to come from (its first stops, or years
        // where decades stood) it runs in over a few stops, from the side its former stop lies on.
        var from = scalePosition
        if stopsInTime != self.stopsInTime {
            let former = self.stopsInTime[safe: Int(scalePosition.rounded())] ?? .min
            from = CGFloat(index) + (former <= stopsInTime[safe: index] ?? 0 ? -RemediaTimeScale.runIn : RemediaTimeScale.runIn)
        }
        self.stopsInTime = stopsInTime
        self.exact = exact
        accessibilityValue = stopsInTime[safe: index].map(title)
        link?.invalidate()
        link = nil
        travel = RemediaTimeScale.travel(from: from, to: CGFloat(index), reduced: RemediaMotion.isReduced() || window == nil)
        guard travel != nil else { return place(at: CGFloat(index)) }
        place(at: from)
        travelBegan = CACurrentMediaTime()
        // The link keeps the dial only until the scale is at rest, which is at most a run's length away.
        let link = CADisplayLink(target: self, selector: #selector(travelOn))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func title(_ stop: Int) -> String { exact ? String(stop) : LibraryFilter.decadeTitle(stop) }

    /// A dial that leaves its window is at rest on its stop: nothing keeps turning it off screen.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { rimLight.stop() }
        guard window == nil, link != nil else { return }
        link?.invalidate()
        link = nil
        travel = nil
        place(at: CGFloat(stopIndex))
    }

    @objc private func travelOn(_ link: CADisplayLink) {
        let elapsed = link.targetTimestamp - travelBegan
        guard let travel, elapsed < travel.duration else {
            link.invalidate()
            self.link = nil
            travel = nil
            return place(at: CGFloat(stopIndex))
        }
        let next = travel.position(at: elapsed)
        let frame = max(link.targetTimestamp - link.timestamp, 1.0 / 120)
        place(at: next, streak: RemediaTimeScale.streak(atStopsPerSecond: abs(next - scalePosition) / CGFloat(frame)))
    }

    /// Draws the scale at `position`: each stop where it stands, as large and as amber as it is near the
    /// pointer, and the ruler's marks moved with them. A scale that runs fast is drawn dimmer and drawn
    /// out along its way, as `streak` says.
    private func place(at position: CGFloat, streak: CGFloat = 0) {
        scalePosition = position
        let face = scaleWell.bounds, pitch = face.width / 5
        guard pitch > 0 else { return }
        let nearest = Int(position.rounded()), small = Self.restingSize / Self.stopSize
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (slot, label) in stops.enumerated() {
            let stop = nearest + slot - 3
            let weight = RemediaTimeScale.emphasis(of: stop, at: position)
            let size = small + (1 - small) * weight
            label.text = stopsInTime[safe: stop].map(title)
            label.textColor = weight >= 1 ? RemediaTimeCabin.amber : UIColor(red: 0.72 + 0.28 * weight, green: 0.72 + 0.02 * weight, blue: 0.72 - 0.32 * weight, alpha: 1)
            label.alpha = 1 - streak * 0.5
            label.center = CGPoint(x: face.midX + RemediaTimeScale.offset(of: stop, at: position, pitch: pitch), y: 13 + face.height * 0.26)
            label.transform = CGAffineTransform(scaleX: size * (1 + streak * 0.5), y: size)
        }
        scaleMarks.setAffineTransform(CGAffineTransform(translationX: RemediaTimeScale.rulerShift(at: position, pitch: pitch, period: pitch / 2), y: 0))
        scaleMarks.opacity = Float(1 - streak * 0.5)
        CATransaction.commit()
    }

    override func accessibilityIncrement() { turn?(1) }
    override func accessibilityDecrement() { turn?(-1) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.height, 204)
        bezel.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        bezel.layer.cornerRadius = side / 2
        bezel.center = CGPoint(x: side * 0.56, y: bounds.midY)
        knob.bounds = bezel.bounds.insetBy(dx: side * 0.085, dy: side * 0.085)
        knob.center = CGPoint(x: side / 2, y: side / 2)
        let ring = UIBezierPath()
        for i in 0..<64 {
            let a = CGFloat(i) * .pi / 32
            let dx = sin(a), dy = -cos(a), r = side * 0.47
            let inner = r - side * (i.isMultiple(of: 8) ? 0.052 : 0.024)
            ring.move(to: CGPoint(x: side / 2 + inner * dx, y: side / 2 + inner * dy))
            ring.addLine(to: CGPoint(x: side / 2 + r * dx, y: side / 2 + r * dy))
        }
        graduations.path = ring.cgPath
        glint.layout(in: bezel.bounds)
        rimLight.layout(in: bezel.bounds)
        let left = bezel.frame.maxX + 38
        scaleWell.frame = CGRect(x: left, y: bounds.height * 0.34, width: bounds.width - left, height: bounds.height * 0.66)
        let face = scaleWell.frame
        let ruler = UIBezierPath()
        // Eight marks make the pattern, and a stop is two patterns wide: one more pattern past the
        // right edge lets the marks move with the stops by less than a pattern and still fill the well.
        for i in 0...88 {
            let x = face.width * CGFloat(i) / 80
            ruler.move(to: CGPoint(x: x, y: 4))
            ruler.addLine(to: CGPoint(x: x, y: i.isMultiple(of: 8) ? 17 : i.isMultiple(of: 4) ? 12 : 8))
        }
        scaleMarks.path = ruler.cgPath
        for stop in stops {
            stop.transform = .identity
            stop.bounds = CGRect(x: 0, y: 0, width: face.width / 5, height: face.height * 0.52)
        }
        place(at: scalePosition)
        keypadHint.frame = CGRect(x: face.midX - 140, y: face.maxY - face.height * 0.38, width: 280, height: face.height * 0.31)
        pointer.frame = CGRect(x: face.midX - 2, y: face.minY, width: 4, height: 13)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let edge = isFocused ? RemediaTimeCabin.amber : UIColor(white: 0.45, alpha: 0.6)
        scaleWell.layer.borderColor = edge.cgColor
        scaleWell.layer.borderWidth = isFocused ? 2 : 1
        bezel.layer.borderColor = edge.cgColor
    }
}
