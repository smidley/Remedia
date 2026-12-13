// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// A large remote target: an answer, or artwork with a title, its reason and Play. Focus stays
/// on the whole card, so reaching one of three results never requires navigating nested buttons.
final class RemediaFunnelChoiceView: UIView {
    private let selected: () -> Void
    /// Hold Select: the shortlist's cards offer More Info and Remove. Handed the card, for where its menu opens from.
    private let held: ((UIView) -> Void)?
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let playLabel = UILabel()
    private let icon = UIImageView()
    /// The mark of the answer a question was given before: small, in the card's corner and in its
    /// own colours. Nothing is laid out against it, so a card that wears it is the card it is without.
    let tick = UIImageView()
    private var imageTask: Task<Void, Never>?

    override var canBecomeFocused: Bool { isUserInteractionEnabled }

    /// In focus a card stays dark. A light rim, a slightly brighter face and a brighter symbol show it,
    /// and the words keep their colours: a white card flashed a large patch of light across a dark screen.
    private static let face = UIColor(white: 0.12, alpha: 1)
    private static let focusedFace = UIColor(white: 0.2, alpha: 1)
    private static let symbol = UIColor(white: 0.6, alpha: 1)
    /// How far the symbol gives under a held Select.
    private static let pressedScale: CGFloat = 0.84

    init(title: String, subtitle: String? = nil, symbol: String? = nil, picture: URL? = nil, chosen: Bool = false,
         action: String = String(localized: "Play"), held: ((UIView) -> Void)? = nil, selected: @escaping () -> Void) {
        self.selected = selected
        self.held = held
        super.init(frame: .zero)
        backgroundColor = Self.face
        layer.borderColor = UIColor.white.cgColor
        layer.cornerRadius = 22
        layer.cornerCurve = .continuous
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = [title, subtitle, symbol == nil ? action : nil].compactMap { $0 }.joined(separator: ", ")

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 16
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 26),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -26),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -20)
        ])
        if let symbol {
            icon.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 54, weight: .regular))
            icon.contentMode = .scaleAspectFit
            icon.tintColor = Self.symbol
            icon.heightAnchor.constraint(equalToConstant: 70).isActive = true
            stack.addArrangedSubview(icon)
        } else {
            let art = UIImageView()
            art.contentMode = .scaleAspectFill
            art.clipsToBounds = true
            art.backgroundColor = UIColor(white: 0.08, alpha: 1)
            art.layer.cornerRadius = 12
            art.heightAnchor.constraint(equalToConstant: 200).isActive = true
            stack.addArrangedSubview(art)
            if let picture {
                art.image = ImageCacheManager.shared.cachedImage(for: picture)
                if art.image == nil {
                    imageTask = Task { @MainActor [weak art] in
                        let image = await ImageCacheManager.shared.image(for: picture)
                        guard !Task.isCancelled else { return }
                        art?.image = image
                    }
                }
            }
        }
        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 32, weight: .semibold)
        titleLabel.numberOfLines = 2
        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.8
        titleLabel.textColor = .white
        stack.addArrangedSubview(titleLabel)
        subtitleLabel.text = subtitle
        subtitleLabel.font = .systemFont(ofSize: 23)
        subtitleLabel.numberOfLines = 2
        subtitleLabel.textAlignment = .center
        subtitleLabel.textColor = .lightGray
        if subtitle != nil { stack.addArrangedSubview(subtitleLabel) }
        if symbol == nil {
            playLabel.text = action
            playLabel.font = .systemFont(ofSize: 25, weight: .semibold)
            playLabel.textAlignment = .center
            playLabel.textColor = .white
            stack.addArrangedSubview(playLabel)
        }
        if chosen {
            // To VoiceOver the answer is selected, under the name it has.
            accessibilityTraits.insert(.selected)
            tick.image = UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 26, weight: .semibold))
            tick.tintColor = .white
            tick.translatesAutoresizingMaskIntoConstraints = false
            addSubview(tick)
            NSLayoutConstraint.activate([
                tick.topAnchor.constraint(equalTo: topAnchor, constant: 24),
                tick.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24)
            ])
        }
        if held != nil {
            // Select fires on release, and never once the hold has claimed the press. Play/Pause is its own press.
            let hold = TileLongPress.makeRecognizer(target: self, action: #selector(holding(_:)))
            addGestureRecognizer(hold)
            addGestureRecognizer(TileLongPress.makeSelectTap(target: self, action: #selector(pressed), yieldingTo: hold))
            let playPause = UITapGestureRecognizer(target: self, action: #selector(pressed))
            playPause.allowedPressTypes = [NSNumber(value: UIPress.PressType.playPause.rawValue)]
            addGestureRecognizer(playPause)
            return
        }
        let tap = UITapGestureRecognizer(target: self, action: #selector(pressed))
        tap.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
            + (symbol == nil ? [NSNumber(value: UIPress.PressType.playPause.rawValue)] : [])
        addGestureRecognizer(tap)
    }

    @objc private func holding(_ hold: UILongPressGestureRecognizer) {
        guard hold.state == .began else { return }
        held?(self)
    }

    /// The line under the title, drawn again: the shortlist's finish times move on with the clock.
    func setSubtitle(_ text: String?) { subtitleLabel.text = text }

    deinit { imageTask?.cancel() }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    /// Select gives the answer at once, and the next question dissolves in. The symbol, which gave under the
    /// held press, springs back over it on a layer of the window's own: the page's dissolve shows the card as it
    /// was when it began, and a layer, unlike a view, covers no card of the next question from focus.
    @objc private func pressed() {
        if icon.image != nil, !RemediaMotion.isReduced(), let window {
            let ghost = CALayer()
            ghost.bounds = icon.bounds
            ghost.position = icon.superview?.convert(icon.center, to: nil) ?? .zero
            ghost.contents = UIGraphicsImageRenderer(bounds: icon.bounds).image { icon.layer.render(in: $0.cgContext) }.cgImage
            ghost.contentsScale = traitCollection.displayScale
            let from = icon.layer.presentation()?.transform ?? icon.layer.transform
            ghost.opacity = 0
            CATransaction.begin()
            CATransaction.setCompletionBlock { ghost.removeFromSuperlayer() }
            let release = CABasicAnimation(keyPath: "transform")
            release.fromValue = NSValue(caTransform3D: from)
            release.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            release.duration = RemediaMotion.quick
            release.timingFunction = CAMediaTimingFunction(name: .easeOut)
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.beginTime = RemediaMotion.quick / 2
            fade.duration = RemediaMotion.quick
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fade.fillMode = .backwards
            let both = CAAnimationGroup()
            both.animations = [release, fade]
            both.duration = fade.beginTime + fade.duration
            ghost.add(both, forKey: "spring")
            window.layer.addSublayer(ghost)
            CATransaction.commit()
            // The page's dissolve starts from what was last drawn: draw the card without its symbol first, or
            // the symbol as pressed would fade out under the one springing back. Transparent, not hidden: a
            // hidden symbol leaves the stack, and the words would jump up into its place.
            icon.alpha = 0
            CATransaction.flush()
        }
        selected()
        icon.alpha = 1
        icon.transform = .identity
    }

    override func accessibilityActivate() -> Bool { selected(); return true }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        super.pressesBegan(presses, with: event)
        guard presses.contains(where: { $0.type == .select }), icon.image != nil, !RemediaMotion.isReduced() else { return }
        RemediaMotion.animate(RemediaMotion.quick) { [icon] in icon.transform = CGAffineTransform(scaleX: Self.pressedScale, y: Self.pressedScale) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        super.pressesEnded(presses, with: event)
        letGo(presses)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        super.pressesCancelled(presses, with: event)
        letGo(presses)
    }

    /// A press that ended without giving the answer: the symbol comes back where it is.
    private func letGo(_ presses: Set<UIPress>) {
        guard presses.contains(where: { $0.type == .select }), icon.transform != .identity else { return }
        RemediaMotion.animate(RemediaMotion.quick) { [icon] in icon.transform = .identity }
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        paint(focused: context.nextFocusedView === self)
    }

    /// The card's look in focus or at rest. The rim is there at once, with or without Reduce Motion.
    func paint(focused: Bool) {
        layer.borderWidth = focused ? RemediaFunnelEntry.focusLine : 0
        if !focused { icon.transform = .identity }
        RemediaMotion.animate(RemediaMotion.quick) { [self] in
            backgroundColor = focused ? Self.focusedFace : Self.face
            icon.tintColor = focused ? .white : Self.symbol
        }
    }
}
