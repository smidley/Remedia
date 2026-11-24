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
    private var angle: CGFloat = 0
    private var stopIndex = 0
    private let keypadHint = UILabel()
    private var input: DirectionalInputBinding?
    private let stack = UIStackView()
    private let stops = (0..<5).map { _ in UILabel() }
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
        addSubview(scaleWell)
        for scale in [graduations, scaleMarks] {
            scale.fillColor = nil
            scale.strokeColor = UIColor(red: 0.85, green: 0.78, blue: 0.64, alpha: 0.85).cgColor
            scale.lineWidth = 1.6
        }
        scaleWell.layer.addSublayer(scaleMarks)
        stack.alignment = .center
        stack.distribution = .fillEqually
        stack.isUserInteractionEnabled = false
        addSubview(stack)
        for (i, stop) in stops.enumerated() {
            stop.font = .monospacedDigitSystemFont(ofSize: i == 2 ? 42 : 28, weight: i == 2 ? .bold : .medium)
            stop.textAlignment = .center
            stop.textColor = i == 2 ? RemediaTimeCabin.amber : UIColor(white: 0.72, alpha: 1)
            stack.addArrangedSubview(stop)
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
        for (position, label) in stops.enumerated() {
            let neighbor = index + position - 2
            label.text = stopsInTime[safe: neighbor].map { exact ? String($0) : LibraryFilter.decadeTitle($0) }
        }
        accessibilityValue = stops[2].text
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
        let left = bezel.frame.maxX + 38
        scaleWell.frame = CGRect(x: left, y: bounds.height * 0.34, width: bounds.width - left, height: bounds.height * 0.66)
        let face = scaleWell.frame
        let ruler = UIBezierPath()
        for i in 1..<80 {
            let x = face.width * CGFloat(i) / 80
            ruler.move(to: CGPoint(x: x, y: 4))
            ruler.addLine(to: CGPoint(x: x, y: i.isMultiple(of: 8) ? 17 : i.isMultiple(of: 4) ? 12 : 8))
        }
        scaleMarks.path = ruler.cgPath
        stack.frame = CGRect(x: face.minX + 10, y: face.minY + 13, width: face.width - 20, height: face.height * 0.52)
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
