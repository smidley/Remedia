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
//  The question names every server the setup names. It is asked on the card's back: once a setup
//  arrives, the card that held the code turns over in place, and focus moves to Connect. A tick on
//  the back says the sign-in succeeded; a sign-in that fails turns the card back to the code, with
//  what went wrong. With Reduce Motion the card's face is changed in place. Once somebody is signed
//  in, a Seerr or a Live TV source the Apple TV could not add is said on a card, before the screen is left.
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

    /// The card: the code on its face, the question on its back.
    let card = UIView()
    private let tile = UIView()
    var qrFace: UIView { tile }
    let cardBack = UIView()
    /// Shown on the back once the sign-in has succeeded.
    let tick = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
    private let backStack = UIStackView()
    private var backRows: UIView?
    private lazy var connectPill = PopupPillButton(title: String(localized: "Connect"), destructive: false) { [weak self] in
        self?.session.connect()
    }
    private lazy var declinePill = PopupPillButton(title: String(localized: "Don't Connect"), destructive: false) { [weak self] in
        self?.session.decline()
    }
    /// The back's foot: Connect and Don't Connect while it asks, the tick once the sign-in has succeeded.
    private lazy var foot = UIStackView(arrangedSubviews: [connectPill, declinePill, tick])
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
        if !cardBack.isHidden, !connectPill.isHidden { return [connectPill] }
        return row.arrangedSubviews.first { !$0.isHidden }.map { [$0 as UIFocusEnvironment] } ?? []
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

    /// The question's card, and what its title, its message and its buttons leave for the rows.
    static let questionWidth: CGFloat = 1040
    private static let rowsRoom = CGSize(width: questionWidth - 2 * PreviewCarouselGeometry.expandedChromeInset, height: 520)
    private static let rowGap: CGFloat = 12

    /// The type the question's rows are set in: the question's own 24 points, and smaller only as far
    /// as rows as long as the rules allow need to stand whole on the card. What is asked about is never cut.
    static func rowType(for lines: [(String, String)], in rowsRoom: CGSize = rowsRoom) -> CGFloat {
        let sizes: [CGFloat] = [24, 20, 17, 14, 12]
        return sizes.first { size in
            let column = labelColumn(of: lines, size: size)
            let room = CGSize(width: rowsRoom.width - column - 16, height: .greatestFiniteMagnitude)
            let font = UIFont.systemFont(ofSize: size, weight: .semibold)
            let heights = lines.map { line in
                (line.1 as NSString).boundingRect(with: room, options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                  attributes: [.font: font], context: nil).height.rounded(.up)
            }
            return heights.reduce(0, +) + rowGap * CGFloat(max(lines.count - 1, 0)) <= rowsRoom.height
        } ?? 12
    }

    /// As wide as the widest label, so a value always starts past it.
    private static func labelColumn(of lines: [(String, String)], size: CGFloat) -> CGFloat {
        lines.map { ($0.0 as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size)]).width.rounded(.up) }.max() ?? 0
    }

    /// The question's rows: a label in one column and what was sent in the other. The server and
    /// the user always, and a row each for a Seerr and a Live TV source the setup names.
    static func detail(of setup: RemediaPairing.Setup, in room: CGSize = rowsRoom) -> UIView {
        var lines = [(String(localized: "Server"), setup.serverLine), (String(localized: "User"), setup.username)]
        // A brand's name, the same in every language.
        if let seerr = setup.seerrLine { lines.append(("Seerr", seerr)) }
        if let liveTV = setup.liveTV {
            lines.append((String(localized: "Live TV"), liveTV.username.isEmpty
                ? liveTV.serverLine : String(localized: "\(liveTV.serverLine) as \(liveTV.username)")))
        }
        let size = rowType(for: lines, in: room)
        let font = UIFont.systemFont(ofSize: size)
        let column = labelColumn(of: lines, size: size)
        let rows: [UIView] = lines.map { name, value in
            let label = UILabel()
            label.text = name
            label.font = font
            label.textColor = .white.withAlphaComponent(0.6)
            let shown = UILabel()
            shown.text = value
            shown.font = .systemFont(ofSize: size, weight: .semibold)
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
        stack.spacing = rowGap
        return stack
    }

    /// A card that names what a setup named and the Apple TV could not add, with one button, which
    /// Menu answers too. Nil when everything was added.
    static func notice(of missed: [RemediaPairingSession.Part], then: @escaping () -> Void) -> UIViewController? {
        let title: String
        switch (missed.contains(.seerr), missed.contains(.liveTV)) {
        case (true, true): title = String(localized: "Seerr and Live TV Weren't Added")
        case (true, false): title = String(localized: "Seerr Wasn't Connected")
        case (false, true): title = String(localized: "Live TV Wasn't Added")
        case (false, false): return nil
        }
        return ConfirmationPopupViewController(
            title: title, message: String(localized: "This Apple TV is signed in to Jellyfin. Add the rest in Settings."),
            confirmTitle: String(localized: "OK"), cancelTitle: nil, onConfirm: then, onCancel: then)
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
        buildBack()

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
        for view in [block, card, tile, cardBack, column, row] { view.translatesAutoresizingMaskIntoConstraints = false }
        view.addSubview(block)
        for view in [card, column, row] { block.addSubview(view) }
        // The back is as tall as the face, and grows downward only for rows as long as the rules allow.
        for view in [tile, cardBack] { card.addSubview(view) }
        let under = row.topAnchor.constraint(equalTo: tile.bottomAnchor, constant: 40)
        // Below the labels' own resistance to being squeezed: words that need room push the row down.
        under.priority = .defaultLow
        NSLayoutConstraint.activate([
            block.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            block.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            card.topAnchor.constraint(equalTo: block.topAnchor),
            card.leadingAnchor.constraint(equalTo: block.leadingAnchor),
            card.widthAnchor.constraint(equalToConstant: 624),
            card.heightAnchor.constraint(equalToConstant: 624),
            tile.topAnchor.constraint(equalTo: card.topAnchor),
            tile.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            tile.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            tile.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            cardBack.topAnchor.constraint(equalTo: card.topAnchor),
            cardBack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            cardBack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            cardBack.heightAnchor.constraint(greaterThanOrEqualTo: card.heightAnchor),
            // As tall as the face, and taller only as far as its words need.
            { let face = cardBack.heightAnchor.constraint(equalTo: card.heightAnchor); face.priority = .defaultLow - 1; return face }(),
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
            // As tall as a button with none shown: the card stands still while the question takes the row's buttons.
            row.heightAnchor.constraint(greaterThanOrEqualTo: setUpHere.heightAnchor),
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
        let turned = turn(for: state)
        // Focus on something that went away (a row button, or Connect once pressed) moves on.
        let gone = focused.map { sequence(first: $0, next: \.superview).contains { $0.isHidden } } ?? false
        if turned || gone {
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
        }
        if turned { UIAccessibility.post(notification: .screenChanged, argument: cardBack.isHidden ? nil : cardBack) }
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
        case .question, .connected, .declined:
            // The card's back holds the buttons, and on the way out nothing else takes a press.
            buttons = []
        case .idle:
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
        // An empty row takes no room from the card's back that may grow over it, and no focus from its buttons.
        hide(row, buttons.isEmpty)
        for (index, button) in buttons.enumerated() where row.arrangedSubviews.firstIndex(of: button) != index {
            row.insertArrangedSubview(button, at: index)
        }
    }

    /// What a state asks of the screen beyond drawing it, each once.
    private func act(on state: State) {
        switch state {
        case .connected where !told:
            told = true
            guard !cardBack.isHidden else { return leaveConnected() }
            // The tick on the card's back, seen for a moment before the screen goes.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(RemediaMotion.settle * 2))
                // Menu may have closed the screen meanwhile: whoever presented it then takes what was missed.
                guard let self, view.window != nil, !isBeingDismissed else { return }
                leaveConnected()
            }
        case .declined:
            close()
        default:
            break
        }
    }

    /// What the setup named and was not added is said before the screen is left. A screen that is
    /// on its way out leaves it to whoever presented it.
    private func leaveConnected() {
        if presentedViewController == nil, !isBeingDismissed,
           let notice = Self.notice(of: session.takeMissed(), then: { [weak self] in self?.onConnected?() }) {
            present(notice, animated: true)
        } else {
            onConnected?()
        }
    }

    // MARK: the card's back

    /// The back's room for the question's rows: its width inside the padding, and what its title,
    /// its message and its buttons leave of the face's height.
    private static let backPad: CGFloat = 40
    private static let backRoom = CGSize(width: 624 - 2 * backPad, height: 300)

    private func buildBack() {
        cardBack.backgroundColor = UIColor(white: 1, alpha: 0.1)
        cardBack.layer.cornerRadius = 28
        cardBack.layer.cornerCurve = .continuous
        cardBack.isHidden = true
        let title = label(String(localized: "Connect This Apple TV?"), size: 34, weight: .bold)
        title.numberOfLines = 2
        let message = label(String(localized: "Connect only if you were expecting this."), size: 24, alpha: 0.7)
        message.numberOfLines = 0
        foot.axis = .vertical
        foot.spacing = 16
        tick.tintColor = .white
        tick.contentMode = .scaleAspectFit
        tick.isHidden = true
        tick.isAccessibilityElement = true
        tick.accessibilityLabel = String(localized: "Connected")
        tick.heightAnchor.constraint(equalToConstant: 96).isActive = true
        backStack.axis = .vertical
        backStack.spacing = 24
        for view in [title, message, foot] { backStack.addArrangedSubview(view) }
        backStack.translatesAutoresizingMaskIntoConstraints = false
        cardBack.addSubview(backStack)
        let pad = Self.backPad
        NSLayoutConstraint.activate([
            backStack.topAnchor.constraint(equalTo: cardBack.topAnchor, constant: pad),
            backStack.leadingAnchor.constraint(equalTo: cardBack.leadingAnchor, constant: pad),
            backStack.trailingAnchor.constraint(equalTo: cardBack.trailingAnchor, constant: -pad),
            backStack.bottomAnchor.constraint(lessThanOrEqualTo: cardBack.bottomAnchor, constant: -pad),
        ])
    }

    /// Turns the card over for a question, and back to the code where no question waits: a sign-in
    /// under way, or done, keeps whichever side shows. True when it turned.
    private func turn(for state: State) -> Bool {
        let back: Bool
        switch state {
        case .question(let setup):
            backRows?.removeFromSuperview()
            let rows = Self.detail(of: setup, in: Self.backRoom)
            backStack.insertArrangedSubview(rows, at: 2)
            backRows = rows
            back = true
        case .connecting, .connected, .declined:
            back = !cardBack.isHidden
        default:
            back = false
        }
        let asking = back && { if case .question = state { true } else { false } }()
        for pill in [connectPill, declinePill] where pill.isHidden == asking { pill.isHidden = !asking }
        let done = back && state == .connected
        if tick.isHidden == done { tick.isHidden = !done }
        guard back == cardBack.isHidden else { return false }
        let faces = {
            self.cardBack.isHidden = !back
            self.tile.isHidden = back
        }
        if RemediaMotion.isReduced() || view.window == nil {
            faces()
        } else {
            UIView.transition(with: card, duration: RemediaMotion.settle,
                              options: [back ? .transitionFlipFromRight : .transitionFlipFromLeft, .allowAnimatedContent],
                              animations: faces)
        }
        return true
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
        case .unreadable: String(localized: "What was sent couldn't be used. Show a new code and send it again.")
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
