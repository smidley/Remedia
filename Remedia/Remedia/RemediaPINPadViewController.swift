// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPINPadViewController.swift
//  Remedia
//
//  The screen a profile's 4-digit PIN is typed on. A PIN has to be typable from a user's phone,
//  not with the remote alone. The digits are typed on tvOS's own
//  digit entry (`TVDigitEntryViewController`), which this screen holds, with the user's face over
//  it and Forgot PIN under it. tvOS brings its keyboard up on an iPhone for a text field, and its
//  digit entry keeps one, so the digits can be typed with the remote or on a phone. A screen's own
//  buttons, which the pad's keys were, no phone can reach. It asks for a PIN on Who's Watching,
//  and sets or changes one from Settings. The rules are `RemediaProfilePIN`'s.
//
//  Measured in the simulator, tvOS 27.2. The entry hands its four digits over a turn of the main
//  queue after the fourth is typed, and again for every key pressed while it is full. So four
//  digits count only while the entry still holds them (`filled`), and the entry is emptied at
//  once when they are judged: a clear with tvOS's animation leaves it full for half a second.
//  How the digits arrived does not matter, key by key or all at once. And while the entry is on
//  screen, tvOS brings no keyboard up for any other field: the field takes the keyboard, and none
//  is shown. So the entry is a page inside this one, which leaves it for as long as the
//  password's keyboard is up.
//

import TVUIKit
import UIKit

final class RemediaPINPadViewController: UIViewController {
    enum Purpose {
        /// The profile's PIN, to open it. Forgot PIN takes the user's Jellyfin password instead.
        case enter
        /// A new PIN, typed twice.
        case set
        /// The current PIN, then a new one typed twice.
        case change
    }

    private enum Step: Equatable {
        case current
        case choose
        case again(String)
    }

    /// Where the face and Forgot PIN stand, on a screen of 1920 by 1080. tvOS centres its own
    /// part: the name at 257, the digits from 465 to 645, its keys to 823 (measured, tvOS 27.2).
    private enum Layout {
        static let face: CGFloat = 150
        static let faceCentreY: CGFloat = 150
        static let forgot = CGSize(width: 320, height: 70)
        static let forgotTop: CGFloat = 880
    }

    private let userID: String
    private let purpose: Purpose
    private let done: (Bool) -> Void
    private var step: Step
    private var finished = false
    private var tick: Timer?
    /// tvOS's own digit entry: the name, the line under it, the four digits and their keys.
    private let digits = TVDigitEntryViewController()
    /// Forgot PIN, where the screen opens a profile. It is away while the digit entry is.
    private var forgotButton: UIButton?
    /// Whether the entry has once handed four digits over while it held them. That it keeps a
    /// text field to read is how tvOS 27.2 builds it, and no promise of its interface: until it
    /// is seen to, every four digits handed over are judged.
    private var holds = false
    private(set) var checking = false   // a Forgot PIN password is with the server: one at a time

    /// The clock the wait after wrong PINs goes by. A test's own.
    var now: () -> Date = Date.init
    /// The line under the name: what to type, or why not yet.
    private(set) var message = "" { didSet { digits.promptText = message } }

    /// `done` is told once: true when the PIN was given (or set), false when the screen was left.
    init(userID: String, purpose: Purpose, done: @escaping (Bool) -> Void) {
        self.userID = userID
        self.purpose = purpose
        self.done = done
        step = purpose == .set ? .choose : .current
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .crossDissolve
        digits.isSecureDigitEntry = true
        digits.numberOfDigits = 4
        digits.titleText = profile?.account.userName
        digits.entryCompletionHandler = { [weak self] pin in self?.filled(pin) }
        prompt()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var profile: RemediaProfiles.Profile? { RemediaProfiles.all.first { $0.id == userID } }

    override func viewDidLoad() {
        super.viewDidLoad()
        let glow = WelcomeGlowView(frame: view.bounds)
        glow.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(glow)
        showDigits()

        let face = RemediaProfileDisc(size: Layout.face)
        face.center = CGPoint(x: view.bounds.midX, y: Layout.faceCentreY)
        if let profile { face.show(profile) }
        view.addSubview(face)

        guard purpose == .enter else { return }
        var look = UIButton.Configuration.plain()
        look.title = String(localized: "Forgot PIN")
        let forgot = UIButton(configuration: look, primaryAction: UIAction { [weak self] _ in self?.askPassword() })
        forgot.frame = CGRect(origin: CGPoint(x: view.bounds.midX - Layout.forgot.width / 2, y: Layout.forgotTop), size: Layout.forgot)
        view.addSubview(forgot)
        forgotButton = forgot
    }

    /// Focus starts on the digit entry's keys, as it does on tvOS's own screen.
    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        digits.parent == nil ? super.preferredFocusEnvironments : [digits]
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        tick?.invalidate()
        // Menu closes the screen, as it closes any page presented over another.
        if isBeingDismissed { finish(false) }
    }

    // MARK: - tvOS's digit entry

    /// Puts the digit entry on the screen: over the backdrop, under the face and Forgot PIN.
    private func showDigits() {
        guard digits.parent == nil else { return }
        addChild(digits)
        digits.view.frame = view.bounds
        digits.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        digits.view.backgroundColor = .clear
        view.insertSubview(digits.view, at: 1)
        digits.didMove(toParent: self)
        forgotButton?.isHidden = false
    }

    private func hideDigits() {
        forgotButton?.isHidden = true
        digits.willMove(toParent: nil)
        digits.view.removeFromSuperview()
        digits.removeFromParent()
    }

    // MARK: - Four digits

    /// The entry is full: tvOS says so a turn after the fourth digit, and again for every key
    /// pressed while it stays full. Four digits count while the entry still holds them. Handed
    /// over again after they were judged, they find it empty, and are not judged twice.
    private func filled(_ pin: String) {
        if Self.field(in: digits.view)?.text == pin { holds = true } else if holds { return }
        given(pin)
    }

    /// The text field under `view`: the digit entry keeps its digits in one.
    private static func field(in view: UIView) -> UITextField? {
        (view as? UITextField) ?? view.subviews.lazy.compactMap { field(in: $0) }.first
    }

    private func given(_ pin: String) {
        // The entry is emptied at once for what is typed next: a key pressed while it is still
        // full would hand the same four digits over again.
        defer { digits.clearEntry(animated: false) }
        switch step {
        case .current:
            // Nothing is taken while the screen waits after wrong PINs.
            guard !waits() else { return }
            if tick != nil { counted() }   // the wait is over: the line asks for the PIN again
            guard RemediaProfilePIN.check(pin, for: userID, now: now()) else {
                // The line says so: the emptied boxes are all else a wrong PIN shows.
                if !waits() { message = String(localized: "Wrong PIN. Try again") }
                return
            }
            guard purpose == .change else { return finish(true) }
            step = .choose
            prompt()
        case .choose:
            step = .again(pin)
            prompt()
        case .again(let first):
            guard pin == first else {
                step = .choose
                message = String(localized: "Those did not match. Choose a PIN")
                return
            }
            RemediaProfilePIN.set(pin, for: userID)
            finish(true)
        }
    }

    private func prompt() {
        switch step {
        case .current: message = purpose == .enter ? String(localized: "Enter your PIN") : String(localized: "Enter the current PIN")
        case .choose: message = String(localized: "Choose a PIN")
        case .again: message = String(localized: "Enter it again")
        }
    }

    /// Whether the screen is waiting after wrong PINs. While it is, the line says for how long.
    private func waits() -> Bool {
        guard let wait = RemediaProfilePIN.wait(for: userID, now: now()) else { return false }
        let seconds = Int(wait.rounded(.up))
        message = seconds == 1 ? String(localized: "Try again in 1 second") : String(localized: "Try again in \(seconds) seconds")
        if tick == nil {
            tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.counted() }
            }
        }
        return true
    }

    private func counted() {
        guard !waits() else { return }
        tick?.invalidate()
        tick = nil
        prompt()
    }

    private func finish(_ entered: Bool) {
        guard !finished else { return }
        finished = true
        tick?.invalidate()
        // The screen is gone before what follows begins: another page can then be shown at once.
        if let under = presentingViewController, !isBeingDismissed {
            under.dismiss(animated: true) { [done] in done(entered) }
        } else {
            done(entered)
        }
    }

    // MARK: - Forgot PIN

    /// Forgot PIN: the keyboard for the user's Jellyfin password. tvOS brings none up while its
    /// digit entry is on screen, so the entry leaves this screen until the keyboard has closed:
    /// the face and the backdrop stay, under the keyboard.
    private func askPassword() {
        // Nothing is asked while the screen waits after wrong tries.
        guard !waits(), !checking else { return }
        digits.clearEntry(animated: false)   // digits typed before this are not the start of a PIN
        hideDigits()
        present(Self.passwordEntry(for: profile?.account.userName ?? "", onCommit: { [weak self] password in
            self?.showDigits()
            self?.message = String(localized: "Checking\u{2026}")
            Task { await self?.forgot(password: password) }
        }, onCancel: { [weak self] in self?.showDigits() }), animated: false)
    }

    /// The keyboard a user's Jellyfin password is typed on. tvOS shows the field's name over
    /// its keyboard and nothing else, so the name says whose password is asked.
    static func passwordEntry(for name: String, onCommit: @escaping (String) -> Void, onCancel: (() -> Void)? = nil) -> TextEntryViewController {
        TextEntryViewController(title: String(localized: "Jellyfin Password for \(name)"), initialText: "", isSecure: true,
                                contentType: .password, onCommit: onCommit, onCancel: onCancel)
    }

    /// The user's Jellyfin password in place of a forgotten PIN. The server checks it and gives
    /// a new sign-in, which replaces the saved one. Then the PIN is taken off, and the screen is done.
    /// An empty password is not sent: a user with none would make the PIN worth nothing. A password
    /// the server does not take counts as a wrong PIN toward the wait.
    private func forgot(password: String) async {
        guard !waits(), !checking else { return }
        guard !password.isEmpty else {
            message = String(localized: "Enter the Jellyfin password.")
            return
        }
        checking = true
        defer { checking = false }
        do {
            try await RemediaProfiles.signInAgain(userID, password: password)
        } catch {
            RemediaProfilePIN.missed(for: userID, now: now())
            if !waits() { message = String(localized: "That password was not accepted.") }
            return
        }
        RemediaProfilePIN.set(nil, for: userID)
        finish(true)
    }
}
