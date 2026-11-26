// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeasonChoiceViewController.swift
//  Remedia
//
//  The list a request's Choose Seasons… opens: a series' seasons on the app's popup card, each
//  with where it stands. A season Seerr takes a request for has a tick to set and clear with
//  Select, and says how many episodes it has. One that is in the library, partly there or asked
//  for already says so, and is not to tick. Under the list, Cancel and a button that names what is
//  ticked: Request Season 3, Request 2 Seasons.
//
//  It opens on the first season that can be asked for, never on its Request button: the press
//  that opened it, repeated, clears a tick and sets it again, and sends nothing. Every row takes
//  focus, also one that is not to tick, so a long list scrolls to its end with either kind of
//  remote. Menu closes it. What is ticked is told at each change, so whoever opened the list
//  can open it again as it was left.
//

import UIKit

final class RemediaSeasonChoiceViewController: UIViewController {
    /// A row is this high, and at most this many are on screen at once. A longer list scrolls,
    /// and shows half a row more so that it reads as longer.
    private enum Metrics {
        static let rowHeight: CGFloat = 62
        static let rowGap: CGFloat = 8
        static let mostRows = 7
        static let cardWidth: CGFloat = 840
        static let cancelWidth: CGFloat = 240
    }

    private let choice: RemediaRequest.Choice
    private var chosen: Set<Int>
    private(set) var rows: [Row] = []
    private(set) var requestButton: PopupPillButton!

    init(choice: RemediaRequest.Choice) {
        self.choice = choice
        chosen = choice.chosen
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.4)

        // The card of the app's Yes/No popup (`ConfirmationPopupViewController`), so the two read as one family.
        let effect: UIVisualEffect
        if #available(tvOS 26.0, *) { effect = UIGlassEffect() } else { effect = UIBlurEffect(style: .regular) }
        let card = UIVisualEffectView(effect: effect)
        card.translatesAutoresizingMaskIntoConstraints = false
        card.layer.cornerRadius = 38
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        view.addSubview(card)

        let title = label(String(localized: "Choose Seasons"), size: 34, weight: .bold, color: .white)
        let name = label(choice.name, size: 24, weight: .regular, color: .white.withAlphaComponent(0.85))

        rows = choice.seasons.map { season in
            let row = Row(season: season, isOn: chosen.contains(season.number))
            row.onPress = { [weak self, weak row] in
                guard let self, let row, season.state == .open else { return }
                row.isOn.toggle()
                if row.isOn { chosen.insert(season.number) } else { chosen.remove(season.number) }
                choice.onChange(chosen)
                drawRequest()
            }
            return row
        }
        let list = UIStackView(arrangedSubviews: rows)
        list.axis = .vertical
        list.spacing = Metrics.rowGap
        list.translatesAutoresizingMaskIntoConstraints = false
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(list)

        requestButton = PopupPillButton(title: "", destructive: false) { [weak self] in
            guard let self, !chosen.isEmpty else { return }
            let numbers = chosen.sorted()
            dismiss(animated: true) { [choice] in choice.onRequest(numbers) }
        }
        let cancel = PopupPillButton(title: String(localized: "Cancel"), destructive: false) { [weak self] in
            self?.dismiss(animated: true)
        }
        let buttons = UIStackView(arrangedSubviews: [cancel, requestButton])
        buttons.axis = .horizontal
        buttons.spacing = 24
        drawRequest()

        let stack = UIStackView(arrangedSubviews: [title, name, scroll, buttons])
        stack.axis = .vertical
        stack.spacing = 18
        stack.setCustomSpacing(30, after: name)
        stack.setCustomSpacing(36, after: scroll)
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(stack)

        let shown = rows.count > Metrics.mostRows ? CGFloat(Metrics.mostRows) + 0.5 : CGFloat(rows.count)
        let pad = PreviewCarouselGeometry.expandedChromeInset
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: Metrics.cardWidth),
            stack.topAnchor.constraint(equalTo: card.contentView.topAnchor, constant: pad),
            stack.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: pad),
            stack.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -pad),
            stack.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor, constant: -pad),
            list.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            list.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            list.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            list.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            scroll.heightAnchor.constraint(equalToConstant: shown * Metrics.rowHeight + max(0, (shown - 1).rounded(.up)) * Metrics.rowGap),
            buttons.heightAnchor.constraint(equalToConstant: 72),
            // Cancel is a short word in every language, and "Request 12 Seasons" a long one in most.
            cancel.widthAnchor.constraint(equalToConstant: Metrics.cancelWidth),
        ] + rows.map { $0.heightAnchor.constraint(equalToConstant: Metrics.rowHeight) })

        // Menu closes the list (the rows and the buttons own Select).
        let menu = UITapGestureRecognizer(target: self, action: #selector(menuPressed))
        menu.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
        view.addGestureRecognizer(menu)
    }

    @objc private func menuPressed() { dismiss(animated: true) }

    /// The Request button names what is ticked. With nothing ticked it asks for nothing, and takes no focus.
    private func drawRequest() {
        requestButton.setTitle(NSAttributedString(string: RemediaRequest.confirm(choosing: chosen)))
        requestButton.isUserInteractionEnabled = !chosen.isEmpty
        requestButton.alpha = chosen.isEmpty ? 0.4 : 1
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        [rows.first { $0.season.state == .open } ?? rows.first].compactMap { $0 }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    private func label(_ text: String, size: CGFloat, weight: UIFont.Weight, color: UIColor) -> UILabel {
        let label = UILabel()
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.textAlignment = .center
        label.text = text
        return label
    }

    // MARK: - A season's row

    /// One season: its tick, its name, and where it stands. Select is its own, through a press recognizer.
    final class Row: UIView {
        let season: RemediaSeerrSeason
        var isOn: Bool { didSet { draw() } }
        var onPress: () -> Void = {}

        private let tick = UIImageView()
        private let name = UILabel()
        private let stands = UILabel()

        override var canBecomeFocused: Bool { true }

        init(season: RemediaSeerrSeason, isOn: Bool) {
            self.season = season
            self.isOn = isOn && season.state == .open
            super.init(frame: .zero)
            translatesAutoresizingMaskIntoConstraints = false
            layer.cornerRadius = 18
            layer.cornerCurve = .continuous

            name.font = .systemFont(ofSize: 26, weight: .medium)
            name.text = String(localized: "Season \(season.number)")
            stands.font = .systemFont(ofSize: 22, weight: .medium)
            stands.text = switch season.state {
            case .open: String(localized: "\(season.episodes) episodes")
            case .requested: String(localized: "Requested")
            case .partly: String(localized: "Partly in your library")
            case .there: String(localized: "In your library")
            }
            stands.setContentCompressionResistancePriority(.required, for: .horizontal)
            tick.contentMode = .scaleAspectFit
            let content = UIStackView(arrangedSubviews: [tick, name, UIView(), stands])
            content.axis = .horizontal
            content.alignment = .center
            content.spacing = 18
            content.translatesAutoresizingMaskIntoConstraints = false
            addSubview(content)
            NSLayoutConstraint.activate([
                content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
                content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -22),
                content.centerYAnchor.constraint(equalTo: centerYAnchor),
                tick.widthAnchor.constraint(equalToConstant: 32),
                tick.heightAnchor.constraint(equalToConstant: 32),
            ])

            let select = UITapGestureRecognizer(target: self, action: #selector(pressed))
            select.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
            addGestureRecognizer(select)
            isAccessibilityElement = true
            draw()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        /// Select on the row.
        func press() { onPress() }

        @objc private func pressed() { press() }

        private func draw() {
            let canAsk = season.state == .open
            // A season that is not to tick has no circle: the word at its end says why.
            tick.image = canAsk ? UIImage(systemName: isOn ? "checkmark.circle.fill" : "circle") : nil
            let ink: UIColor = isFocused ? .black : .white
            backgroundColor = isFocused ? .white : .clear
            // Dimmer than a season to tick, and still read on the white of focus (5.7 to 1 there).
            let dim: CGFloat = isFocused ? 0.6 : 0.42
            name.textColor = ink.withAlphaComponent(canAsk ? 1 : dim)
            stands.textColor = ink.withAlphaComponent(canAsk ? max(0.55, dim) : dim)
            tick.tintColor = ink.withAlphaComponent(isOn ? 1 : 0.55)
            accessibilityLabel = [name.text, stands.text].compactMap { $0 }.joined(separator: ", ")
            accessibilityTraits = canAsk ? (isOn ? [.button, .selected] : .button) : [.button, .notEnabled]
        }

        override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
            coordinator.addCoordinatedAnimations({ self.draw() }, completion: nil)
        }
    }
}
