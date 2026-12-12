// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import MediaAccessibility
import UIKit

final class RemediaTimeCabin: UIView {
    static let amber = UIColor(red: 1, green: 0.74, blue: 0.40, alpha: 1)
    var decade = 1990
    private let hull = UIImageView(image: UIImage(named: "TimeMachineHull"))
    let viewport = RemediaTimeViewport()
    let jumpSpill = CAGradientLayer()
    private let lamps = [CAGradientLayer(), CAGradientLayer()]

    var phosphor: UIColor { Self.phosphor(of: decade) }

    static func phosphor(of decade: Int) -> UIColor {
        switch decade {
        case ..<1980: .init(red: 0.91, green: 0.67, blue: 0.38, alpha: 1)
        case 1980: .init(red: 0.55, green: 0.84, blue: 0.71, alpha: 1)
        case 1990: .init(red: 0.49, green: 0.83, blue: 0.83, alpha: 1)
        case 2000: .init(red: 0.53, green: 0.70, blue: 0.97, alpha: 1)
        default: .init(red: 0.70, green: 0.69, blue: 0.92, alpha: 1)
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        backgroundColor = UIColor(white: 0.055, alpha: 1)
        addSubview(hull)
        for lamp in lamps {
            lamp.type = .radial
            lamp.startPoint = CGPoint(x: 0.5, y: 0.5)
            lamp.endPoint = CGPoint(x: 1, y: 1)
            lamp.colors = [UIColor.black.cgColor, UIColor(white: 0, alpha: 0.83).cgColor, UIColor.clear.cgColor]
            lamp.locations = [0, 0.32, 1]
            lamp.opacity = 0
            layer.addSublayer(lamp)
        }
        jumpSpill.type = .radial
        jumpSpill.startPoint = CGPoint(x: 0.5, y: 0.5)
        jumpSpill.endPoint = CGPoint(x: 1, y: 1)
        jumpSpill.colors = [UIColor(red: 0.55, green: 0.83, blue: 1, alpha: 0.72).cgColor, UIColor.clear.cgColor]
        jumpSpill.opacity = 0
        layer.addSublayer(jumpSpill)
        addSubview(viewport)
        viewport.onArrival = { [weak self] in self?.reflectFlight(of: $0) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    override func layoutSubviews() {
        super.layoutSubviews()
        hull.frame = bounds
        let w = bounds.width, h = bounds.height
        viewport.frame = CGRect(x: w * 0.286, y: h * 0.047, width: w * 0.467, height: h * 0.206)
        jumpSpill.frame = viewport.frame.insetBy(dx: -w * 0.16, dy: -h * 0.14)
        for (i, lamp) in lamps.enumerated() {
            let center = w * (i == 0 ? 0.14 : 0.86)
            lamp.frame = CGRect(x: center - w * 0.105, y: h * (0.05 - 0.17), width: w * 0.21, height: h * 0.34)
        }
    }

    func powerFailure() {
        guard !UIAccessibility.isReduceMotionEnabled, !MADimFlashingLightsEnabled() else { return }
        for (i, lamp) in lamps.enumerated() {
            let flicker = CAKeyframeAnimation(keyPath: "opacity")
            flicker.values = i == 0 ? [0, 0.12, 0.92, 0.48, 0.83, 0.78, 0] : [0, 0.79, 0.68, 0.21, 0.64, 0.33, 0]
            flicker.keyTimes = [0, 0.14, 0.30, 0.45, 0.67, 0.79, 1]
            flicker.duration = RemediaMotion.timeMachineImpact
            lamp.add(flicker, forKey: "power")
        }
    }

    /// The light of the sky that has just begun to change to `decade`'s reaches the metal round the window a
    /// beat after the sky does (`RemediaMotion.timeMachineRimLag`), in that decade's own colour.
    func reflectFlight(of decade: Int) {
        guard window != nil, !UIAccessibility.isReduceMotionEnabled, !MADimFlashingLightsEnabled() else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        jumpSpill.colors = [Self.phosphor(of: decade).withAlphaComponent(0.72).cgColor, UIColor.clear.cgColor]
        CATransaction.commit()
        let spill = CAKeyframeAnimation(keyPath: "opacity")
        spill.beginTime = jumpSpill.convertTime(CACurrentMediaTime(), from: nil) + RemediaMotion.timeMachineRimLag
        spill.values = [0, 0.15, 0.63, 0.47, 0]
        spill.keyTimes = [0, 0.21, 0.49, 0.66, 1]
        spill.duration = RemediaMotion.timeMachineFlight
        jumpSpill.add(spill, forKey: "flight")
    }

    func flickerPortLamp() {
        guard !UIAccessibility.isReduceMotionEnabled, !MADimFlashingLightsEnabled() else { return }
        let dip = CAKeyframeAnimation(keyPath: "opacity")
        let depth = Double.random(in: 0.56...0.93)
        dip.values = [0, depth * 0.4, depth, depth * 0.30, depth * 0.50, 0]
        dip.keyTimes = [0, 0.13, 0.36, 0.63, 0.77, 1]
        dip.duration = RemediaMotion.timeMachineLampDip
        lamps[0].add(dip, forKey: "power")
    }

    func stop() {
        viewport.settleAtOnce()
        viewport.stop()
        jumpSpill.removeAnimation(forKey: "flight")
        for lamp in lamps { lamp.removeAnimation(forKey: "power") }
    }
}
