// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// Machined bezels catch a light along their lower lip. The glass and its contents sit inside it.
class RemediaTimeGlass: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
        isUserInteractionEnabled = false
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), bounds.height > 8 else { return }
        UIColor(white: 0.04, alpha: 1).setFill()
        let rim = UIBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerRadius: 7)
        rim.fill()
        UIColor(white: 0.4, alpha: 0.9).setStroke()
        rim.stroke()
        ctx.saveGState()
        UIBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 4), cornerRadius: 4).addClip()
        let glass = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            UIColor(red: 0.025, green: 0.044, blue: 0.045, alpha: 1).cgColor,
            UIColor(red: 0.067, green: 0.09, blue: 0.087, alpha: 1).cgColor,
            UIColor(red: 0.025, green: 0.038, blue: 0.040, alpha: 1).cgColor] as CFArray, locations: [0, 0.27, 1])!
        ctx.drawLinearGradient(glass, start: .zero, end: CGPoint(x: 0, y: bounds.height), options: [])
        ctx.setFillColor(UIColor.white.withAlphaComponent(0.024).cgColor)
        for y in stride(from: 5, to: bounds.height, by: 4) { ctx.fill(CGRect(x: 0, y: y, width: bounds.width, height: 1)) }
        ctx.restoreGState()
    }
}

final class RemediaTimeNameplate: UIView {
    private let name = String(localized: "Time Machine")

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityLabel = name
        accessibilityTraits = .header
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.85
        layer.shadowOffset = CGSize(width: 0, height: 2)
        layer.shadowRadius = 2
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), bounds.width > 40, bounds.height > 15 else { return }
        let b = bounds.insetBy(dx: 1.5, dy: 1.5)
        let cut: CGFloat = 5
        let plate = UIBezierPath()
        let corners = [CGPoint(x: b.minX + cut, y: b.minY), CGPoint(x: b.maxX - cut, y: b.minY),
                       CGPoint(x: b.maxX, y: b.minY + cut), CGPoint(x: b.maxX, y: b.maxY - cut),
                       CGPoint(x: b.maxX - cut, y: b.maxY), CGPoint(x: b.minX + cut, y: b.maxY),
                       CGPoint(x: b.minX, y: b.maxY - cut), CGPoint(x: b.minX, y: b.minY + cut)]
        plate.move(to: corners[0])
        for corner in corners.dropFirst() { plate.addLine(to: corner) }
        plate.close()
        ctx.saveGState()
        plate.addClip()
        let alloy = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            UIColor(red: 0.29, green: 0.26, blue: 0.21, alpha: 1).cgColor,
            UIColor(red: 0.52, green: 0.47, blue: 0.37, alpha: 1).cgColor,
            UIColor(red: 0.32, green: 0.29, blue: 0.24, alpha: 1).cgColor,
            UIColor(red: 0.24, green: 0.23, blue: 0.21, alpha: 1).cgColor] as CFArray, locations: [0, 0.31, 0.67, 1])!
        ctx.drawLinearGradient(alloy, start: .zero, end: CGPoint(x: b.width * 0.63, y: b.height), options: [.drawsAfterEndLocation])
        for i in 0..<Int(b.height * 3) {
            let x = CGFloat(i * 173 % 509) / 509 * b.width
            let y = CGFloat(i * 101 % 283) / 283 * b.height
            ctx.setFillColor(UIColor(white: i.isMultiple(of: 3) ? 1 : 0, alpha: 0.10).cgColor)
            ctx.fill(CGRect(x: x, y: y, width: b.width * CGFloat(3 + i % 23) / 100, height: 0.52))
        }
        ctx.restoreGState()
        UIColor(white: 0.71, alpha: 0.8).setStroke()
        plate.stroke()
        let inset = UIBezierPath(roundedRect: b.insetBy(dx: 4, dy: 4), cornerRadius: 2)
        UIColor.black.withAlphaComponent(0.55).setStroke()
        inset.stroke()
        for (x, tilt) in [(b.minX + 13, -0.43), (b.maxX - 13, 0.67)] {
            let head = CGRect(x: x - 4, y: b.midY - 4, width: 8, height: 8)
            UIColor(white: 0.16, alpha: 1).setFill()
            ctx.fillEllipse(in: head.insetBy(dx: -1, dy: -1))
            UIColor(white: 0.55, alpha: 1).setFill()
            ctx.fillEllipse(in: head.offsetBy(dx: 0, dy: -0.6))
            ctx.saveGState()
            ctx.translateBy(x: x, y: b.midY)
            ctx.rotate(by: tilt)
            ctx.setFillColor(UIColor(white: 0.1, alpha: 1).cgColor)
            ctx.fill(CGRect(x: -3, y: -0.8, width: 6, height: 1.6))
            ctx.restoreGState()
        }
        let title = name.uppercased(with: .current) as NSString
        let available = max(1, b.width - 54)
        let base = UIFont.monospacedSystemFont(ofSize: b.height * 0.53, weight: .heavy)
        let measured = title.size(withAttributes: [.font: base]).width
        let font = base.withSize(base.pointSize * min(1, available / max(1, measured)))
        let size = title.size(withAttributes: [.font: font])
        let at = CGPoint(x: b.midX - size.width / 2, y: b.midY - size.height / 2)
        title.draw(at: CGPoint(x: at.x, y: at.y + 1.4), withAttributes: [.font: font, .foregroundColor: UIColor(white: 0.85, alpha: 0.9)])
        title.draw(at: at, withAttributes: [.font: font, .foregroundColor: UIColor(white: 0.085, alpha: 1)])
    }
}
