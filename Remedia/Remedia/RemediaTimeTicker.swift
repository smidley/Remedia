// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// Two copies on one compositor-driven belt form a continuous LED message without a display link.
final class RemediaTimeTicker: RemediaTimeGlass {
    private let aperture = UIView()
    private let belt = UIView()
    private let message = UILabel()
    private let repeatMessage = UILabel()
    private var isTitle = false
    private var active = false
    private var lastWidth: CGFloat = 0
    private(set) var text: String?
    private static let ink: UIColor = {
        let tile = UIGraphicsImageRenderer(size: CGSize(width: 3, height: 3)).image { r in
            UIColor(red: 0.78, green: 0.41, blue: 0.12, alpha: 1).setFill()
            r.fill(CGRect(x: 0, y: 0, width: 3, height: 3))
            UIColor(red: 1, green: 0.80, blue: 0.48, alpha: 1).setFill()
            r.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 2.45, height: 2.45))
        }
        return UIColor(patternImage: tile)
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "remedia.time-machine.title-display"
        aperture.clipsToBounds = true
        addSubview(aperture)
        aperture.addSubview(belt)
        for label in [message, repeatMessage] {
            label.font = .monospacedSystemFont(ofSize: 27, weight: .bold)
            label.textColor = Self.ink
            label.lineBreakMode = .byClipping
            belt.addSubview(label)
        }
    }

    func show(_ value: String, scrolling: Bool = false) {
        guard text != value || isTitle != scrolling else { return }
        text = value
        isTitle = scrolling
        accessibilityLabel = value
        message.text = value.uppercased(with: .current)
        repeatMessage.text = message.text
        restart()
    }

    func setActive(_ value: Bool) {
        active = value
        restart()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        restart()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        aperture.frame = bounds.insetBy(dx: 17, dy: 4)
        if aperture.bounds.width != lastWidth || belt.bounds.height != aperture.bounds.height { restart() }
    }

    private func restart() {
        belt.layer.removeAnimation(forKey: "message")
        let size = aperture.bounds.size
        lastWidth = size.width
        guard size.width > 0, size.height > 0 else { return }
        let moving = isTitle && active && window != nil && !UIAccessibility.isReduceMotionEnabled
        repeatMessage.isHidden = !moving
        let natural = ceil(((message.text ?? "") as NSString).size(withAttributes: [.font: message.font!]).width)
        let width = moving ? max(1, natural) : size.width
        let gap: CGFloat = 42
        let distance = max(width + gap, size.width)
        message.numberOfLines = moving ? 1 : 2
        message.adjustsFontSizeToFitWidth = !moving
        message.minimumScaleFactor = 0.65
        message.lineBreakMode = moving ? .byClipping : .byTruncatingTail
        message.frame = CGRect(x: 0, y: 0, width: width, height: size.height)
        repeatMessage.frame = message.frame.offsetBy(dx: distance, dy: 0)
        belt.frame = CGRect(x: 0, y: 0, width: moving ? distance + width : width, height: size.height)
        guard moving else { return }
        let pause = RemediaMotion.timeMachineTickerPause
        let lap = pause + TimeInterval(distance / RemediaMotion.timeMachineTickerSpeed)
        let crawl = CAKeyframeAnimation(keyPath: "transform.translation.x")
        crawl.values = [0, 0, -distance]
        crawl.keyTimes = [0, NSNumber(value: pause / lap), 1]
        crawl.duration = lap
        crawl.repeatCount = .infinity
        belt.layer.add(crawl, forKey: "message")
    }
}

final class RemediaTimeAlmanacDisplay: RemediaTimeGlass {
    private let heading = UILabel()
    private let date = UILabel()
    private let film = UILabel()
    private let note = UILabel()
    private let divider = UIView()
    private let ink = UIColor(red: 0.66, green: 0.82, blue: 0.75, alpha: 1)

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "remedia.time-machine.almanac"
        heading.text = String(localized: "On this day").uppercased(with: .current)
        for label in [heading, date, film, note] {
            addSubview(label)
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.72
        }
        heading.font = .monospacedSystemFont(ofSize: 18, weight: .bold)
        heading.textColor = ink
        date.font = .monospacedSystemFont(ofSize: 23, weight: .medium)
        date.textColor = ink
        film.font = .systemFont(ofSize: 24, weight: .semibold)
        film.textColor = UIColor(red: 0.83, green: 0.90, blue: 0.84, alpha: 1)
        note.font = .systemFont(ofSize: 21, weight: .regular)
        note.textColor = ink
        note.numberOfLines = 2
        divider.backgroundColor = ink.withAlphaComponent(0.4)
        addSubview(divider)
        isHidden = true
    }

    func show(date when: String, movie: String, fact: String?) {
        date.text = when
        film.text = movie
        note.text = fact
        accessibilityLabel = [heading.text, when, movie, fact].compactMap { $0 }.joined(separator: ". ")
        isHidden = false
        setNeedsLayout()
    }

    func clear() {
        date.text = nil
        film.text = nil
        note.text = nil
        accessibilityLabel = nil
        isHidden = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds.insetBy(dx: 20, dy: 6)
        let tag = min(b.width * 0.23, 230)
        heading.frame = CGRect(x: b.minX, y: b.minY, width: tag - 12, height: b.height * 0.45)
        date.frame = CGRect(x: b.minX, y: heading.frame.maxY, width: tag - 12, height: b.height * 0.55)
        divider.frame = CGRect(x: b.minX + tag, y: b.minY + 4, width: 1, height: max(0, b.height - 8))
        let x = divider.frame.maxX + 19
        let titleHeight = note.text == nil ? b.height : b.height * 0.45
        film.frame = CGRect(x: x, y: b.minY, width: max(0, b.maxX - x), height: titleHeight)
        note.frame = CGRect(x: x, y: film.frame.maxY, width: film.bounds.width, height: b.height - titleHeight)
    }
}
