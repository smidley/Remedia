// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPairingViewController.swift
//  Remedia
//
//  Setting up from a phone: the screen shows a QR code and its number, and asks before the
//  Apple TV connects with what a phone sent. It draws whatever state its session is in; the
//  session decides what happens. A session outlives its screens, so nothing the session held
//  before this screen appeared is drawn or acted on.
//

import CoreImage
import UIKit

final class RemediaPairingViewController: UIViewController {
    typealias State = RemediaPairingSession.State

    var onConnected: (() -> Void)?     // signed in: whoever presented it leaves the first screen
    var onSetUpHere: (() -> Void)?     // Set Up Here Instead
    var onClosed: (() -> Void)?        // it left the screen

    private let session: RemediaPairingSession
    /// True from `viewDidAppear` to `viewDidDisappear`: only then is a state drawn and acted on.
    private var inFront = false
    private var told = false           // onConnected was called
    private var closing = false        // the screen asked to be dismissed

    private let tile = UIView()
    private let picture = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let number = UILabel()
    private let header = UILabel()
    private let goodUntil = UILabel()
    private let line = UILabel()
    private let row = UIStackView()
    private var shownLink: String?

    private lazy var setUpHere = button(String(localized: "Set Up Here Instead")) { [weak self] in self?.onSetUpHere?() }
    private lazy var newCode = button(String(localized: "Show a New Code")) { [weak self] in self?.session.newCode() }
    private lazy var lookAgain = button(String(localized: "Look Again")) { [weak self] in self?.session.lookAgain() }
    private lazy var tryAgain = button(String(localized: "Try Again")) { [weak self] in
        guard let self else { return }
        if session.state == .unavailable { session.openAgain() } else { session.connectAgain() }
    }
    private lazy var connecting: UIButton = {
        let busy = self.button(String(localized: "Connecting…")) {}
        busy.configuration?.showsActivityIndicator = true
        return busy
    }()

    init(session: RemediaPairingSession) {
        self.session = session
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        row.arrangedSubviews.first { !$0.isHidden }.map { [$0 as UIFocusEnvironment] } ?? []
    }

    // MARK: the code

    /// A QR code of `text`, drawn sharp at `side` points.
    static func qr(of text: String, side: CGFloat) -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let code = filter.outputImage, code.extent.width > 0 else { return nil }
        let scale = max(UITraitCollection.current.displayScale, 1)
        let pixels = (side * scale).rounded()
        let k = pixels / code.extent.width
        let sharp = code.samplingNearest().transformed(by: CGAffineTransform(scaleX: k, y: k))
        guard let image = CIContext().createCGImage(sharp, from: CGRect(x: 0, y: 0, width: pixels, height: pixels)) else { return nil }
        return UIImage(cgImage: image, scale: scale, orientation: .up)
    }

    /// The question's two rows: a label in one column and what was sent in the other.
    static func detail(server: String, user: String) -> UIView {
        let names = [String(localized: "Server"), String(localized: "User")]
        let font = UIFont.systemFont(ofSize: 24)
        // The label column is as wide as the wider label, so a value always starts past it.
        let column = names.map { ($0 as NSString).size(withAttributes: [.font: font]).width.rounded(.up) }.max() ?? 0
        let rows: [UIView] = zip(names, [server, user]).map { name, value in
            let label = UILabel()
            label.text = name
            label.font = font
            label.textColor = .white.withAlphaComponent(0.6)
            let shown = UILabel()
            shown.text = value
            shown.font = .systemFont(ofSize: 24, weight: .semibold)
            shown.textColor = .white
            shown.numberOfLines = 0
            shown.textAlignment = .natural
            // Stacked marks in a name are letters to the rules, and must not draw over the other line.
            shown.clipsToBounds = true
            let row = UIView()
            for view in [label, shown] {
                view.translatesAutoresizingMaskIntoConstraints = false
                row.addSubview(view)
            }
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: row.leadingAnchor),
                label.widthAnchor.constraint(equalToConstant: column),
                label.topAnchor.constraint(equalTo: row.topAnchor),
                label.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor),
                shown.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 16),
                shown.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                shown.topAnchor.constraint(equalTo: row.topAnchor),
                shown.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            ])
            row.isAccessibilityElement = true
            row.accessibilityLabel = name
            row.accessibilityValue = value
            return row
        }
        let stack = UIStackView(arrangedSubviews: rows)
        stack.axis = .vertical
        stack.spacing = 12
        return stack
    }

    // MARK: the screen

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.065, blue: 0.12, alpha: 1)

        tile.backgroundColor = .white
        tile.layer.cornerRadius = 28
        tile.layer.cornerCurve = .continuous
        tile.accessibilityLabel = String(localized: "QR code. Point a phone's camera at it to set up this Apple TV.")
        picture.contentMode = .scaleAspectFit
        picture.layer.magnificationFilter = .nearest
        spinner.color = .darkGray
        spinner.hidesWhenStopped = true
        for view in [picture, spinner] {
            view.translatesAutoresizingMaskIntoConstraints = false
            tile.addSubview(view)
        }

        let title = label(String(localized: "Set Up with Your Phone"), size: 48, weight: .bold)
        let lines = [String(localized: "Point your phone's camera at the code."),
                     String(localized: "Fill in your server, or send the page to whoever runs it."),
                     String(localized: "This Apple TV does the rest.")]
        let steps = UIStackView(arrangedSubviews: lines.enumerated().map { index, text in
            let count = label("\(index + 1)", size: 29, weight: .semibold, alpha: 0.85)
            // Digits of one width, never squeezed by the wrapping words: the three steps' words start at one edge.
            count.font = .monospacedDigitSystemFont(ofSize: 29, weight: .semibold)
            count.setContentHuggingPriority(.required, for: .horizontal)
            count.setContentCompressionResistancePriority(.required, for: .horizontal)
            let words = label(text, size: 29, alpha: 0.85)
            words.numberOfLines = 0
            let step = UIStackView(arrangedSubviews: [count, words])
            step.spacing = 16
            step.alignment = .firstBaseline
            return step
        })
        steps.axis = .vertical
        steps.spacing = 14

        header.text = String(localized: "This Apple TV").localizedUppercase
        header.font = .systemFont(ofSize: 22, weight: .semibold)
        header.textColor = .white.withAlphaComponent(0.6)
        number.font = .monospacedDigitSystemFont(ofSize: 72, weight: .bold)
        number.textColor = .white
        goodUntil.font = .systemFont(ofSize: 25)
        goodUntil.textColor = .white.withAlphaComponent(0.6)
        line.font = .systemFont(ofSize: 26)
        line.textColor = .white
        line.numberOfLines = 3

        let column = UIStackView(arrangedSubviews: [title, steps, header, number, goodUntil, line])
        column.axis = .vertical
        column.alignment = .fill
        column.spacing = 24
        column.setCustomSpacing(36, after: steps)
        column.setCustomSpacing(4, after: header)
        column.setCustomSpacing(8, after: number)

        row.axis = .horizontal
        row.spacing = 24
        row.alignment = .center
        for button in [setUpHere, newCode, lookAgain, tryAgain, connecting] {
            button.isHidden = true
            row.addArrangedSubview(button)
        }

        let block = UIView()
        for view in [block, tile, column, row] { view.translatesAutoresizingMaskIntoConstraints = false }
        view.addSubview(block)
        for view in [tile, column, row] { block.addSubview(view) }
        let under = row.topAnchor.constraint(equalTo: tile.bottomAnchor, constant: 40)
        // Below the labels' own resistance to being squeezed: words that need room push the row down.
        under.priority = .defaultLow
        NSLayoutConstraint.activate([
            block.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            block.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            tile.topAnchor.constraint(equalTo: block.topAnchor),
            tile.leadingAnchor.constraint(equalTo: block.leadingAnchor),
            tile.widthAnchor.constraint(equalToConstant: 624),
            tile.heightAnchor.constraint(equalToConstant: 624),
            picture.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            picture.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
            picture.widthAnchor.constraint(equalToConstant: 552),
            picture.heightAnchor.constraint(equalToConstant: 552),
            spinner.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: tile.centerYAnchor),

            column.leadingAnchor.constraint(equalTo: tile.trailingAnchor, constant: 80),
            column.widthAnchor.constraint(equalToConstant: 760),
            column.trailingAnchor.constraint(equalTo: block.trailingAnchor),
            // From its top, at the code's own top edge: its words stand still while the number comes and goes.
            column.topAnchor.constraint(equalTo: picture.topAnchor),

            // 40 under the lower of the tile and the column.
            row.topAnchor.constraint(greaterThanOrEqualTo: tile.bottomAnchor, constant: 40),
            row.topAnchor.constraint(greaterThanOrEqualTo: column.bottomAnchor, constant: 40),
            under,
            row.leadingAnchor.constraint(equalTo: tile.leadingAnchor),
            row.trailingAnchor.constraint(lessThanOrEqualTo: block.trailingAnchor),
            row.bottomAnchor.constraint(equalTo: block.bottomAnchor),
        ])

        // Until the session is told the screen is in front, the screen shows it opening.
        render(.opening)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        inFront = true
        session.onChange = { [weak self] state in self?.changed(to: state) }
        session.appear()
        // Also when appear() changed nothing: a sign-in under way is no change of state.
        changed(to: session.state)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        inFront = false
        session.leave()
        stayAwake(false)
        if isBeingDismissed { onClosed?() }
    }

    private func changed(to state: State) {
        guard inFront else { return }
        let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem as? UIView
        RemediaMotion.swap(in: view) { self.render(state) }
        if let focused, row.arrangedSubviews.contains(focused), focused.isHidden {
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
        }
        stayAwake({ if case .code(let shown) = state { shown.looking } else { false } }())
        act(on: state)
    }

    /// What the screen shows in `state`: the tile, the words and the row of buttons.
    private func render(_ state: State) {
        var buttons: [UIButton] = [setUpHere]
        var words: String?
        var code: RemediaPairingSession.Shown?
        var spinning = false
        switch state {
        case .opening:
            spinning = true
        case .unavailable:
            words = String(localized: "Setting up with a phone isn't available right now.")
            buttons = [tryAgain, setUpHere]
        case .code(let shown):
            code = shown
            words = shown.note.map(Self.words) ?? (shown.looking
                ? String(localized: "Waiting for your phone…")
                : String(localized: "Stopped looking. Choose Look Again once the page has been sent."))
            buttons = [setUpHere, newCode]
            if shown.retry { buttons.append(tryAgain) }
            if !shown.looking { buttons.append(lookAgain) }
        case .gone(let retry, let note):
            words = note.map(Self.words) ?? String(localized: "This code is no longer good.")
            buttons = [newCode, setUpHere]
            if retry { buttons.append(tryAgain) }
        case .connecting:
            buttons = [connecting]
        case .idle, .question, .connected, .declined:
            break
        }

        // A tile with nothing in it is drawn faint, and is read out only while it holds a code.
        tile.alpha = code != nil || spinning ? 1 : 0.08
        tile.isAccessibilityElement = code != nil
        if spinning { spinner.startAnimating() } else { spinner.stopAnimating() }
        if let code {
            if shownLink != code.link { picture.image = Self.qr(of: code.link, side: 552); shownLink = code.link }
            number.text = code.number
            number.accessibilityLabel = code.number.map(String.init).joined(separator: " ")
            let when = code.deadline.formatted(.dateTime.weekday(.wide).hour().minute())
            goodUntil.text = String(localized: "Good until \(when)")
        } else {
            picture.image = nil
            shownLink = nil
        }
        if let words, line.text != words {
            UIAccessibility.post(notification: .announcement, argument: words)
        }
        line.text = words
        // Only a change: a stack view counts each isHidden set inside an animation, so a repeat sticks.
        func hide(_ view: UIView, _ hidden: Bool) { if view.isHidden != hidden { view.isHidden = hidden } }
        for view in [header, number, goodUntil] { hide(view, code == nil) }
        hide(line, words == nil)
        for button in row.arrangedSubviews { hide(button, !buttons.contains { $0 === button }) }
        for (index, button) in buttons.enumerated() where row.arrangedSubviews.firstIndex(of: button) != index {
            row.insertArrangedSubview(button, at: index)
        }
    }

    /// What a state asks of the screen beyond drawing it, each once.
    private func act(on state: State) {
        switch state {
        case .question(let setup) where presentedViewController == nil:
            let question = ConfirmationPopupViewController(
                title: String(localized: "Connect This Apple TV?"),
                message: String(localized: "Connect only if you were expecting this."),
                confirmTitle: String(localized: "Connect"), cancelTitle: nil,
                alternateTitle: String(localized: "Don't Connect"),
                onAlternate: { [weak self] in self?.session.decline() },
                width: 1040,
                onConfirm: { [weak self] in self?.session.connect() },
                onCancel: { [weak self] in
                    self?.session.setAside()
                    self?.close()
                })
            question.detail = Self.detail(server: setup.serverLine, user: setup.username)
            present(question, animated: true)
        case .connected where !told:
            told = true
            onConnected?()
        case .declined:
            close()
        default:
            break
        }
    }

    /// The screen that turned the idle timer off. The flag is the whole app's: a screen that is
    /// leaving late does not turn it back on under another screen that still looks.
    private static weak var awake: RemediaPairingViewController?

    private func stayAwake(_ looking: Bool) {
        if looking { Self.awake = self } else if Self.awake === self { Self.awake = nil } else if Self.awake != nil { return }
        UIApplication.shared.isIdleTimerDisabled = looking
    }

    private func close() {
        guard !closing else { return }
        closing = true
        presentingViewController?.dismiss(animated: true)
    }

    private static func words(_ note: RemediaPairingSession.Note) -> String {
        switch note {
        case .unreadable: String(localized: "What was sent couldn't be read. Send it again from the page.")
        case .failed(let words): words
        }
    }

    private func label(_ text: String, size: CGFloat, weight: UIFont.Weight = .regular, alpha: CGFloat = 1) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = .white.withAlphaComponent(alpha)
        return label
    }

    private func button(_ title: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(configuration: .glass())
        button.configuration?.title = title
        button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
        return button
    }
}
