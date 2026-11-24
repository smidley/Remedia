// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPairingOffer.swift
//  Remedia
//
//  The first screen's card for setting up from a phone. Where it is offered and nobody is signed
//  in, a card stands after the Jellyfin card. Its line says what pairing keeps: nothing yet, a code
//  that waits for a phone, or a setup that arrived and waits to be connected, which takes focus.
//  Choosing it opens the screen with the code; a sign-in from there leaves the first screen, and
//  Set Up Here Instead closes it and opens the other way in.
//
//  With none of its screens up the card follows the session itself: a look when the app comes to
//  the front, a sign-in that lands after its screen was closed, and a sign-in made another way,
//  which takes the card away and deletes what pairing kept. Its own sign-in that lands while another
//  screen stands over the first screen has the first screen draw its cards again, and stay.
//
//  Three marked lines in `SetupLandingViewController`: the property, the line that makes this in
//  `viewDidLoad`, and the first line of `preferredFocusEnvironments`.
//

import UIKit

@MainActor
final class RemediaPairingOffer {
    /// Whether the first screen offers setting up from a phone: the switch, or a walk's own service. A test replaces it.
    static var isOffered: () -> Bool = { RemediaScope.pairing || RemediaPairing.walkSite != nil }
    /// The session a card works with. A test hands it one of its own.
    static var makeSession: () -> RemediaPairingSession = { RemediaPairingSession() }

    private weak var landing: UIViewController?
    private weak var cards: UIStackView?
    private let card: UIButton
    private let setUpHere: () -> Void
    private let refresh: () -> Void
    private let done: () -> Void
    /// One session for the card's life: every screen it opens is handed this one.
    private let session: RemediaPairingSession?
    /// One of its screens is up. Kept here: inside `viewDidDisappear` UIKit may still name the closing screen as presented.
    private var screenUp = false
    private weak var screen: RemediaPairingViewController?
    private var ready = false
    private var looking = false
    private var left = false
    // Written on the main actor only; deinit reads them once nothing else holds the offer.
    nonisolated(unsafe) private var comesToTheFront: NSObjectProtocol?
    nonisolated(unsafe) private var signInsElsewhere: NSObjectProtocol?

    init(on landing: UIViewController, card: UIButton, cards: UIStackView,
         setUpHere: @escaping () -> Void, refresh: @escaping () -> Void = {}, done: @escaping () -> Void) {
        self.landing = landing
        self.cards = cards
        self.card = card
        self.setUpHere = setUpHere
        self.refresh = refresh
        self.done = done
        guard Self.isOffered(), JellyfinSession.account == nil else {
            session = nil
            return
        }
        let session = Self.makeSession()
        self.session = session
        cards.addArrangedSubview(card)
        card.addAction(UIAction { [weak self] _ in self?.open() }, for: .primaryActionTriggered)
        hear(session)
        comesToTheFront = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        // Posted for every change of the settings: only a sign-in counts.
        signInsElsewhere = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard JellyfinSession.account != nil else { return }
                self?.settle()
            }
        }
        settle()
        look()
    }

    deinit {
        if let comesToTheFront { NotificationCenter.default.removeObserver(comesToTheFront) }
        if let signInsElsewhere { NotificationCenter.default.removeObserver(signInsElsewhere) }
    }

    /// The card, while a setup waits to be connected: where focus starts then. Read from what the card last
    /// read: UIKit asks as often as it likes, and the session's standing reads the Keychain.
    var focus: UIButton? { ready && card.superview != nil ? card : nil }

    /// With none of its screens up, the card hears the session. A screen takes this over while it is up.
    private func hear(_ session: RemediaPairingSession) {
        session.onChange = { [weak self] _ in self?.settle() }
    }

    /// Everything the card shows and does, from where the session and the sign-in stand.
    private func settle() {
        guard let session, !screenUp, !left, let landing else { return }
        if session.state == .connected {
            left = true
            let presented = landing.presentedViewController
            guard presented != nil, presented !== screen else { return done() }
            // Another screen stands over the first screen, which stays: its cards say who is signed in,
            // and Start Watching leaves it.
            refresh()
        }
        if JellyfinSession.account != nil {
            // Once: the notice comes for every write to the settings, and each focus request would move focus back.
            guard card.superview != nil else { return }
            cards?.removeArrangedSubview(card)
            card.removeFromSuperview()
            ready = false
            RemediaPairingSession.forget()
            landing.setNeedsFocusUpdate()
            landing.updateFocusIfNeeded()
            return
        }
        let standing = session.standing
        let words = switch standing {
        case .nothing: String(localized: "Set Up with Your Phone")
        case .waiting: String(localized: "Waiting for Setup")
        case .ready: String(localized: "Ready to Connect")
        }
        say(words)
        let wasReady = ready
        ready = standing == .ready
        if ready, !wasReady {
            landing.setNeedsFocusUpdate()
            landing.updateFocusIfNeeded()
        }
    }

    private func say(_ words: String) {
        var line = AttributedString(words)
        line.font = .systemFont(ofSize: 25, weight: .medium)
        card.configuration?.attributedSubtitle = line
    }

    /// One look at a time, and none while one of its screens is up.
    private func look() {
        guard let session, !looking, !screenUp else { return }
        looking = true
        Task { [weak self] in
            await session.peek()
            guard let self else { return }
            looking = false
            settle()
        }
    }

    /// Only while nothing is presented over the first screen, so two screens never stand over one session.
    private func open() {
        guard let session, let landing, !screenUp, landing.presentedViewController == nil else { return }
        let screen = RemediaPairingViewController(session: session)
        screen.modalPresentationStyle = .fullScreen
        // The card leaves the first screen once the screen has closed: it goes by the session's state, so a
        // sign-in that lands after Menu closed the screen leaves it too.
        screen.onConnected = { [weak screen] in screen?.dismiss(animated: true) }
        screen.onSetUpHere = { [weak self, weak screen] in
            screen?.dismiss(animated: true) { self?.setUpHere() }
        }
        screen.onClosed = { [weak self] in
            guard let self, let session = self.session else { return }
            screenUp = false
            hear(session)
            settle()
        }
        screenUp = true
        self.screen = screen
        landing.present(screen, animated: true)
    }
}
