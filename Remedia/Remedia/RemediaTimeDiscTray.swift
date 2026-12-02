// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// The two injection-molded halves share a material. Only the stationary half holds the disc.
final class RemediaTimeDiscTray: UIView {
    let holdsDisc: Bool
    var bluRay = false { didSet { if oldValue != bluRay { setNeedsDisplay() } } }
    private let disc = UIView()
    private let metal = CAGradientLayer()
    private let print = UIImageView()
    private let title = UILabel()
    private let spindle = UIView()
    private lazy var glint = RemediaTimeReflection(on: disc.layer)
    /// The shadow the lid casts on this half's hinge side, over the disc. Only the half that
    /// holds the disc is asked for it.
    private(set) lazy var lidShadow = RemediaTimeLidShadow(on: layer)
    /// The streak of the decade's window colour the disc catches as its lid opens.
    private(set) lazy var discStreak = RemediaTimeDiscStreak(on: disc.layer)

    init(holdsDisc: Bool) {
        self.holdsDisc = holdsDisc
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        guard holdsDisc else { return }
        addSubview(disc)
        disc.clipsToBounds = true
        disc.layer.borderWidth = 1.3
        disc.layer.borderColor = UIColor(white: 0.84, alpha: 0.9).cgColor
        metal.type = .conic
        metal.startPoint = CGPoint(x: 0.5, y: 0.5)
        metal.endPoint = CGPoint(x: 0.5, y: 0)
        metal.colors = [0xcad2d6, 0x827d96, 0xd6c9ab, 0x9dd1cf, 0x4e5968, 0xd5dae1,
                        0x85849e, 0xc1b299, 0x8fb3bf, 0x535d65, 0xcad2d6].map { rgb in
            UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                    blue: CGFloat(rgb & 255) / 255, alpha: 1).cgColor
        }
        disc.layer.addSublayer(metal)
        print.contentMode = .scaleAspectFit
        disc.addSubview(print)
        title.font = .systemFont(ofSize: 17, weight: .bold)
        title.adjustsFontSizeToFitWidth = true
        title.numberOfLines = 2
        title.textAlignment = .center
        title.textColor = UIColor(white: 0.12, alpha: 1)
        disc.addSubview(title)
        disc.addSubview(spindle)
        spindle.layer.borderWidth = 2
        spindle.layer.borderColor = UIColor(white: 0.80, alpha: 0.85).cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    func label(_ name: String, image: UIImage?) {
        title.text = name
        print.image = image
        title.isHidden = image != nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard holdsDisc else { return }
        let size = bounds.width * 0.87
        disc.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        disc.center = CGPoint(x: bounds.midX, y: bounds.height * 0.53)
        disc.layer.cornerRadius = size / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metal.frame = disc.bounds
        glint.layout(in: disc.bounds)
        lidShadow.layout(in: bounds)
        discStreak.layout(in: disc.bounds)
        CATransaction.commit()
        print.frame = disc.bounds.insetBy(dx: 1, dy: 1)
        title.frame = CGRect(x: size * 0.13, y: size * 0.20, width: size * 0.74, height: size * 0.22)
        spindle.frame = disc.bounds.insetBy(dx: size * 0.437, dy: size * 0.437)
        spindle.layer.cornerRadius = spindle.bounds.width / 2
        spindle.backgroundColor = bluRay ? UIColor(red: 0.06, green: 0.29, blue: 0.52, alpha: 1) : .darkGray
    }

    func reflect(since clock: Double, at point: CGPoint, burst: RemediaTimeDamage.Burst) {
        glint.illuminate(since: clock, at: point, gloss: 0.9, burst: burst)
    }

    func stopReflection() { glint.stop() }

    override func draw(_ rect: CGRect) {
        guard bounds.width > 4, bounds.height > 4 else { return }
        let blue = UIColor(red: 0.025, green: 0.37, blue: 0.80, alpha: 0.45)
        let graphite = UIColor(white: 0.115, alpha: 1)
        let outline = UIBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerRadius: 8)
        (bluRay ? blue : graphite).setFill()
        outline.fill()
        (bluRay ? UIColor(red: 0.29, green: 0.68, blue: 1, alpha: 0.82) : UIColor(white: 0.4, alpha: 1)).setStroke()
        outline.lineWidth = 2
        outline.stroke()
        let well = UIBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 6), cornerRadius: 5)
        UIColor(white: 1, alpha: 0.18).setStroke()
        well.stroke()
        if holdsDisc {
            let d = bounds.width * 0.91
            let seat = UIBezierPath(ovalIn: CGRect(x: bounds.midX - d/2, y: bounds.height * 0.53 - d/2, width: d, height: d))
            UIColor(white: 0, alpha: 0.32).setFill()
            seat.fill()
            seat.stroke()
        } else {
            // The booklet clips and perimeter ribs remain on the inside of the opening lid.
            for y in [bounds.height * 0.30, bounds.height * 0.68] {
                let clip = UIBezierPath(roundedRect: CGRect(x: bounds.width * 0.83, y: y, width: bounds.width * 0.12, height: 6), cornerRadius: 3)
                UIColor(white: 0.72, alpha: 0.3).setFill()
                clip.fill()
                clip.stroke()
            }
        }
    }
}
