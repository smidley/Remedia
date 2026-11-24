// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaRelatedMapViews.swift
//  Remedia
//
//  What the related map is drawn with: a poster, the line that joins a poster to the middle with
//  its word, and the words on the left. The page is `RemediaRelatedMapViewController`.
//

import UIKit

/// A poster on the map: the middle title's, or a related title's. Select and Play/Pause are taps,
/// so each fires as the button is let go and a held Play/Pause is left to Who's Watching.
final class RemediaRelatedMapTile: UIView {
    let item: MediaItem
    var onSelect: (() -> Void)?
    var onPlay: (() -> Void)?
    /// The middle title's poster grows less in focus: it is large already.
    var isMiddle = false { didSet { dress() } }

    private let art = UIImageView()
    private let name = UILabel()
    private var loading: Task<Void, Never>?
    private var inFocus = false

    init(item: MediaItem) {
        self.item = item
        super.init(frame: .zero)
        backgroundColor = UIColor(white: 0.12, alpha: 1)
        clipsToBounds = true
        layer.cornerCurve = .continuous
        layer.borderColor = UIColor.white.cgColor
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = item.title

        // A title with no poster, or one that has not come, is its name in letters.
        name.text = item.title
        name.font = .systemFont(ofSize: 24, weight: .semibold)
        name.textColor = .white
        name.textAlignment = .center
        name.numberOfLines = 4
        name.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(name)
        art.contentMode = .scaleAspectFill
        art.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(art)

        for (press, action) in [(UIPress.PressType.select, #selector(selected)), (.playPause, #selector(played))] {
            let tap = UITapGestureRecognizer(target: self, action: action)
            tap.allowedPressTypes = [NSNumber(value: press.rawValue)]
            addGestureRecognizer(tap)
        }
        if let poster = item.artwork.poster {
            art.image = ImageCacheManager.shared.cachedImage(for: poster)
            if art.image == nil {
                loading = Task { @MainActor [weak art] in
                    let image = await ImageCacheManager.shared.image(for: poster)
                    guard !Task.isCancelled else { return }
                    art?.image = image
                }
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    deinit { loading?.cancel() }

    override var canBecomeFocused: Bool { isUserInteractionEnabled }

    override func layoutSubviews() {
        super.layoutSubviews()
        name.frame = bounds.insetBy(dx: 12, dy: 12)
        art.frame = bounds
        layer.cornerRadius = bounds.width * 0.07
    }

    @objc private func selected() { onSelect?() }
    @objc private func played() { onPlay?() }

    override func accessibilityActivate() -> Bool {
        onSelect?()
        return true
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        inFocus = context.nextFocusedView === self
        RemediaMotion.animate(RemediaMotion.quick) { [self] in dress() }
    }

    /// In focus a poster grows a little and wears a white line, as Home's Find something to watch bar does.
    private func dress() {
        let grow: CGFloat = isMiddle ? 1.04 : 1.08
        transform = inFocus ? CGAffineTransform(scaleX: grow, y: grow) : .identity
        layer.borderWidth = inFocus ? RemediaFunnelEntry.focusLine : 0
    }
}

/// The line from a related title's poster to the middle, with the word for why it is there. It takes
/// no focus and no press, and the page keeps every link under its posters: a view over a poster would
/// keep focus from it.
final class RemediaRelatedMapLink: UIView {
    private let line = CAShapeLayer()
    /// The light that runs once from the middle, through the word, to the poster as the line is lit:
    /// the line's own curve the other way round, over the line and under the word.
    private let trace = CAShapeLayer()
    private let pill = UIView()
    private let word = UILabel()

    /// `tile` and `middle` are the two posters' frames at rest, and `end` is how far down the middle's
    /// edge the line ends, as a share of its height.
    init(from tile: CGRect, to middle: CGRect, end: CGFloat, word text: String, in bounds: CGRect) {
        super.init(frame: bounds)
        isUserInteractionEnabled = false
        let left = tile.midX < middle.midX
        let from = CGPoint(x: left ? tile.maxX : tile.minX, y: tile.midY)
        let to = CGPoint(x: left ? middle.minX : middle.maxX, y: middle.minY + middle.height * end)
        let half = (from.x + to.x) / 2
        let path = UIBezierPath()
        path.move(to: from)
        path.addCurve(to: to, controlPoint1: CGPoint(x: half, y: from.y), controlPoint2: CGPoint(x: half, y: to.y))
        for point in [from, to] {
            path.move(to: CGPoint(x: point.x + 4, y: point.y))
            path.addArc(withCenter: point, radius: 4, startAngle: 0, endAngle: .pi * 2, clockwise: true)
        }
        line.path = path.cgPath
        line.fillColor = nil
        line.lineWidth = 2
        layer.addSublayer(line)

        traced = (to, from)
        let back = UIBezierPath()
        back.move(to: to)
        back.addCurve(to: from, controlPoint1: CGPoint(x: half, y: to.y), controlPoint2: CGPoint(x: half, y: from.y))
        trace.path = back.cgPath
        trace.fillColor = nil
        trace.strokeColor = UIColor.white.cgColor
        trace.lineWidth = 5
        trace.lineCap = .round
        trace.shadowColor = UIColor.white.cgColor
        trace.shadowRadius = 6
        trace.shadowOpacity = 0.9
        trace.shadowOffset = .zero
        trace.strokeEnd = 0
        layer.addSublayer(trace)

        word.text = text
        word.font = .systemFont(ofSize: 21, weight: .medium)
        word.textAlignment = .center
        word.adjustsFontSizeToFitWidth = true
        word.minimumScaleFactor = 0.7
        // The word is as wide as it needs, and never wider than the room between the two posters.
        let room = abs(to.x - from.x) - 16
        let width = min(word.intrinsicContentSize.width + 36, room)
        pill.frame = CGRect(x: half - width / 2, y: (from.y + to.y) / 2 - 21, width: width, height: 42)
        pill.layer.cornerRadius = 21
        pill.layer.borderWidth = 1.5
        word.frame = pill.bounds.insetBy(dx: 12, dy: 0)
        pill.addSubview(word)
        addSubview(pill)
        light(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    var text: String? { word.text }
    private(set) var isLit = false
    /// Where the light starts and ends: on the middle's edge, and on the poster's.
    private(set) var traced: (from: CGPoint, to: CGPoint) = (.zero, .zero)
    /// The light on its way along the line, while it runs, and how much of the line it leaves lit (for tests).
    var tracing: CAAnimation? { trace.animation(forKey: RemediaMotion.traceKey) }
    var traceEnd: CGFloat { trace.strokeEnd }

    /// The link of the poster in focus is lit. As it is lit a light runs once along it, and a line that
    /// goes out stops its light, so only the line of the poster in focus now finishes.
    func light(_ on: Bool) {
        if on, !isLit { RemediaMotion.trace(trace) }
        if !on { trace.removeAnimation(forKey: RemediaMotion.traceKey) }
        isLit = on
        line.strokeColor = UIColor.white.withAlphaComponent(on ? 0.8 : 0.28).cgColor
        pill.backgroundColor = on ? .white : UIColor(red: 0.12, green: 0.125, blue: 0.2, alpha: 0.92)
        pill.layer.borderColor = UIColor.white.withAlphaComponent(on ? 1 : 0.22).cgColor
        word.textColor = on ? UIColor(red: 0.04, green: 0.05, blue: 0.11, alpha: 1) : UIColor.white.withAlphaComponent(0.82)
    }
}

/// The words on the left: a small line (Explore, or why a related title is there), the name, the
/// facts and the plot of the title in focus, and under them what the page has to say when it has no
/// related titles to show.
final class RemediaRelatedMapWords: UIView {
    private let over = UILabel()
    private let name = UILabel()
    private let facts = UILabel()
    private let plot = UILabel()
    private let note = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        over.font = .systemFont(ofSize: 21, weight: .semibold)
        over.textColor = UIColor.white.withAlphaComponent(0.72)
        over.numberOfLines = 3   // a reason with a long name
        // The hero's serif, a size down: the panel is narrow.
        let heavy = UIFont.systemFont(ofSize: 62, weight: .heavy)
        name.font = heavy.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: 62) } ?? heavy
        name.textColor = .white
        name.numberOfLines = 3
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.6
        facts.font = .systemFont(ofSize: 24)
        facts.textColor = UIColor.white.withAlphaComponent(0.62)
        facts.numberOfLines = 2
        plot.font = .systemFont(ofSize: 26)
        plot.textColor = UIColor.white.withAlphaComponent(0.86)
        plot.numberOfLines = 6
        note.font = .systemFont(ofSize: 24, weight: .medium)
        note.textColor = UIColor.white.withAlphaComponent(0.72)
        note.numberOfLines = 3
        let stack = UIStackView(arrangedSubviews: [over, name, facts, plot, note])
        stack.axis = .vertical
        stack.spacing = 16
        stack.setCustomSpacing(22, after: facts)
        stack.setCustomSpacing(28, after: plot)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    var overText: String? { over.text }
    var nameText: String? { name.text }
    var factsText: String? { facts.text }
    var plotText: String? { plot.text }
    var noteText: String? { note.isHidden ? nil : note.text }

    /// `over` is drawn in spaced capitals. A line with nothing to say takes no room.
    func show(over line: String, item: MediaItem) {
        over.attributedText = NSAttributedString(string: line.localizedUppercase, attributes: [.kern: 5])
        name.text = item.title
        let said = RemediaRelatedMap.facts(of: item)
        facts.text = said
        facts.isHidden = said.isEmpty
        plot.text = item.overview
        plot.isHidden = (item.overview ?? "").isEmpty
    }

    func say(_ text: String?) {
        note.text = text
        note.isHidden = text == nil
    }
}
