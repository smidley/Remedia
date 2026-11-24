// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaRequestMark.swift
//  Remedia
//
//  The mark on the Request button, on the page of a title the library does not have: a plus, and
//  a clock once the title is asked for. A request Seerr takes turns the plus into the clock
//  where it stands, a small face drawn round it, and the clock stays beside the button's
//  word. A clock, as on such a title's poster (`RemediaPlusMark`): a tick would read as a
//  title that is there.
//
//  Both are the mark's own drawing, so that the one can become the other where it stands. The
//  plus is two strokes that cross at the mark's middle. As a clock each stroke has drawn back
//  along itself to a hand, the upright one to twelve and the level one to three, inside a face
//  round the same middle. Nothing turns, and the middle never moves.
//
//  The mark stands in the button's icon, as large as it, and takes the icon's tint, which the
//  button changes with focus. `RemediaRequest` says what it shows.
//

import UIKit

final class RemediaRequestMark: UIView {
    nonisolated enum Shows { case plus, clock }

    /// A stroke, from one end to the other.
    nonisolated struct Stroke: Equatable {
        let from: CGPoint
        let to: CGPoint
    }

    /// What is drawn in a box: the two strokes, and the face's middle, its radius and the line's width.
    nonisolated struct Drawing: Equatable {
        let upright: Stroke
        let level: Stroke
        let middle: CGPoint
        let radius: CGFloat
        let line: CGFloat
    }

    /// Lengths as parts of the mark's side. By the numbers, beside the symbols they stand in for:
    /// not seen on a TV. Tune them here.
    private enum Part {
        /// Half a stroke of the plus.
        static let arm: CGFloat = 0.36
        /// The clock's hands, to twelve and to three.
        static let longHand: CGFloat = 0.25
        static let shortHand: CGFloat = 0.19
        static let radius: CGFloat = 0.4
        static let line: CGFloat = 0.1
    }

    /// The mark in `box`, as a plus or as a clock. A stroke's two ends are the same two ends in both:
    /// as a clock the upright stroke's lower end and the level stroke's left end have come to the
    /// middle, and the other two have drawn in.
    static func drawing(of shows: Shows, in box: CGRect) -> Drawing {
        let side = min(box.width, box.height), middle = CGPoint(x: box.midX, y: box.midY)
        /// A point `across` to the right of the middle and `up` above it, in parts of the side.
        func point(_ across: CGFloat, _ up: CGFloat) -> CGPoint {
            CGPoint(x: middle.x + side * across, y: middle.y - side * up)
        }
        let upright: Stroke, level: Stroke
        switch shows {
        case .plus:
            upright = Stroke(from: point(0, Part.arm), to: point(0, -Part.arm))
            level = Stroke(from: point(-Part.arm, 0), to: point(Part.arm, 0))
        case .clock:
            upright = Stroke(from: point(0, Part.longHand), to: middle)
            level = Stroke(from: middle, to: point(Part.shortHand, 0))
        }
        return Drawing(upright: upright, level: level, middle: middle, radius: side * Part.radius, line: side * Part.line)
    }

    /// A stroke as a layer draws it.
    static func path(of stroke: Stroke) -> CGPath {
        let path = UIBezierPath()
        path.move(to: stroke.from)
        path.addLine(to: stroke.to)
        return path.cgPath
    }

    /// The key the change from plus to clock runs under, on each of the three layers.
    static let morphKey = "remedia.request.morph"

    private(set) var shows = Shows.plus
    /// The two strokes and the face. Not private, so that a test can read what each draws and
    /// whether it is changing.
    let upright = CAShapeLayer(), level = CAShapeLayer(), face = CAShapeLayer()

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        for shape in [face, upright, level] {
            shape.fillColor = nil
            shape.lineCap = .round
            layer.addSublayer(shape)
        }
        // A ring has no ends, and one not begun shows nothing.
        face.lineCap = .butt
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemediaRequestMark is not Storyboard-backed") }

    /// A mark in `icon`, as large as it. The icon's tint is the mark's colour. An icon has one mark:
    /// asked for again, it is the one that stands there, never a second over it.
    static func stand(in icon: UIView) -> RemediaRequestMark {
        if let standing = icon.subviews.compactMap({ $0 as? RemediaRequestMark }).first { return standing }
        let mark = RemediaRequestMark()
        mark.translatesAutoresizingMaskIntoConstraints = false
        icon.addSubview(mark)
        NSLayoutConstraint.activate([mark.leadingAnchor.constraint(equalTo: icon.leadingAnchor),
                                     mark.trailingAnchor.constraint(equalTo: icon.trailingAnchor),
                                     mark.topAnchor.constraint(equalTo: icon.topAnchor),
                                     mark.bottomAnchor.constraint(equalTo: icon.bottomAnchor)])
        return mark
    }

    /// Shows the plus or the clock. `morphing`: a plus becomes the clock where it stands, its strokes
    /// drawing back to the hands while the face is drawn round them, in `RemediaMotion.settle` on
    /// the one curve. With Reduce Motion on, or off screen, the clock is simply there.
    func show(_ next: Shows, morphing: Bool = false) {
        guard next != shows else { return }
        let before = Self.drawing(of: shows, in: bounds)
        shows = next
        place()
        for shape in [upright, level, face] { shape.removeAnimation(forKey: Self.morphKey) }
        guard morphing, next == .clock, window != nil, !bounds.isEmpty, !RemediaMotion.isReduced() else { return }
        /// `shape` goes from `start` to what it now draws.
        func run(_ shape: CAShapeLayer, _ keyPath: String, from start: Any) {
            let change = CABasicAnimation(keyPath: keyPath)
            change.fromValue = start
            change.duration = RemediaMotion.settle
            change.timingFunction = CAMediaTimingFunction(name: .easeOut)
            shape.add(change, forKey: Self.morphKey)
        }
        run(upright, "path", from: Self.path(of: before.upright))
        run(level, "path", from: Self.path(of: before.level))
        run(face, "strokeEnd", from: 0)
    }

    /// Draws what the mark shows, in its bounds and in its tint, at once: with none of Core
    /// Animation's own fades in between, so the mark changes colour with focus as a symbol does.
    private func place() {
        let drawing = Self.drawing(of: shows, in: bounds)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for shape in [face, upright, level] {
            shape.frame = bounds
            shape.lineWidth = drawing.line
            shape.strokeColor = tintColor.cgColor
        }
        upright.path = Self.path(of: drawing.upright)
        level.path = Self.path(of: drawing.level)
        // From twelve, the way a clock's hands go.
        face.path = UIBezierPath(arcCenter: drawing.middle, radius: drawing.radius, startAngle: -.pi / 2,
                                 endAngle: .pi * 1.5, clockwise: true).cgPath
        face.strokeEnd = shows == .clock ? 1 : 0
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        place()
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        place()
    }
}
