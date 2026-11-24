// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCloudOffer.swift
//  Remedia
//
//  A new Apple TV takes the Jellyfin sign-in its owner already has in iCloud. The switch for
//  iCloud Sync is in Settings, which opens only after a sign-in, so before this card a new Apple
//  TV never reached it and signed in by hand.
//
//  When the Welcome screen opens with nobody signed in and iCloud Sync off, it looks in iCloud
//  (`RemediaCloud.signInOnOffer`, which changes nothing). A sign-in found there is offered on a
//  card of its own, in front of the Jellyfin card. Pressing it asks the server once whether it
//  takes the sign-in, signs in, puts the sign-in on the sync's books as one taken from iCloud,
//  switches iCloud Sync on and leaves the Welcome screen. Nothing in iCloud, a sign-in that was
//  signed out of on this Apple TV, or an Apple TV where Remedia was signed in before (by its mark,
//  or by a sign-in an older build left in its Keychain, or by iCloud Sync being on there): the
//  screen is as it was. This card is the one way a sign-in comes out of iCloud: no look of the
//  sync takes one by itself (`SyncedAccountKind.remediaJellyfin`).
//
//  Three marked lines in `SetupLandingViewController`: the property, the line that makes this in
//  `viewDidLoad`, and the first line of `preferredFocusEnvironments`.
//

import UIKit

@MainActor
final class RemediaCloudOffer {
    /// How the server is asked whether it takes the sign-in. A test hands it a server of its own.
    static var transport: JellyfinClient.Transport = { try await URLSession.shared.data(for: $0) }
    /// How long the server may stay silent after a press: a request's own minute is too long to sit before a card.
    static let patience: TimeInterval = 10

    private weak var landing: SetupLandingViewController?
    private weak var cards: UIStackView?
    private weak var subtitle: UILabel?
    private let card: UIButton
    /// The line under the cards: what taking the offer does, and how a try went.
    private let line = UILabel()
    private var signIn: RemediaCloud.SignIn?
    private var subtitleWas: String?
    private var asking = false
    // Written on the main actor only; deinit reads it once nothing else holds the offer.
    nonisolated(unsafe) private var signInsElsewhere: NSObjectProtocol?

    init(on landing: SetupLandingViewController, card: UIButton, cards: UIStackView, subtitle: UILabel) {
        self.landing = landing
        self.card = card
        self.cards = cards
        self.subtitle = subtitle
        line.font = .systemFont(ofSize: 25)
        line.textColor = UIColor.white.withAlphaComponent(0.6)
        line.translatesAutoresizingMaskIntoConstraints = false
        card.addAction(UIAction { [weak self] _ in self?.take() }, for: .primaryActionTriggered)
        // A sign-in made through the Jellyfin card leaves the offer nothing to do.
        signInsElsewhere = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.asking, JellyfinSession.account != nil else { return }
                self.withdraw()
                self.line.removeFromSuperview()
            }
        }
        Task { [weak self] in
            guard let found = await RemediaCloud.signInOnOffer() else { return }
            self?.offer(found)
        }
    }

    deinit {
        if let signInsElsewhere { NotificationCenter.default.removeObserver(signInsElsewhere) }
    }

    /// Where focus starts while a sign-in is offered.
    var focus: UIButton? { signIn == nil ? nil : card }

    private func offer(_ found: RemediaCloud.SignIn) {
        guard signIn == nil, JellyfinSession.account == nil, let landing, let cards, let subtitle else { return }
        signIn = found
        var prompt = AttributedString(String(localized: "Sign In as \(found.account.userName)"))
        prompt.font = .systemFont(ofSize: 25, weight: .medium)
        card.configuration?.attributedSubtitle = prompt
        subtitleWas = subtitle.text
        subtitle.text = String(localized: "Your sign-in to \(found.account.serverName) is in iCloud.")
        cards.insertArrangedSubview(card, at: 0)
        say(String(localized: "Signing in from iCloud turns on iCloud Sync for this Apple TV."))
        // The Jellyfin card makes room at once, and the offer and its line come in beside it. Laid
        // out inside the animation, a view that is new would fly in from the corner.
        UIView.performWithoutAnimation { landing.view.layoutIfNeeded() }
        card.alpha = 0
        line.alpha = 0
        RemediaMotion.animate { [card, line] in
            card.alpha = 1
            line.alpha = 1
        }
        landing.setNeedsFocusUpdate()
        landing.updateFocusIfNeeded()
    }

    private func take() {
        guard let signIn, !asking else { return }
        asking = true
        say(String(localized: "Signing In…"))
        let patience = Self.patience
        // Held until the server has answered: a sign-in the app keeps goes on the sync's books
        // (`took`) whether or not the screen is still there. A server silent for ten seconds ends it.
        Task {
            let outcome = await JellyfinSession.adopt(account: signIn.account, token: signIn.token) { request in
                var request = request
                request.timeoutInterval = patience
                return try await Self.transport(request)
            }
            self.took(outcome, with: signIn)
        }
    }

    private func took(_ outcome: AdoptOutcome, with signIn: RemediaCloud.SignIn) {
        let taking = "iCloud sign-in to offer: "
        switch outcome {
        case .adopted:
            // `asking` stays set: the screen is on its way out, and is left as it is until it has gone.
            RemediaSyncReport.note(taking + "taken")
            // Before the switch goes on and a look is made: the sign-in is iCloud's own, dated as
            // iCloud dated it. Unbooked, it would count as made here just now: a sign-out of this
            // Apple TV alone would end the token the others use, and a removal made on every device
            // since the card was drawn would be written over.
            RemediaCloud.sync.remediaTook(signIn.entry)
            if !RemediaCloud.sync.isEnabled { RemediaCloud.sync.setEnabled(true) }
            landing?.onDone?()
        case .refused:
            asking = false
            RemediaSyncReport.note(taking + "the server would not take it")
            // Pressed again it would fail again: the Jellyfin card is what is left.
            withdraw()
            say(String(localized: "That sign-in no longer works. Sign in to your Jellyfin server."))
        case .unavailable:
            asking = false
            RemediaSyncReport.note(taking + "the server did not answer")
            say(String(localized: "Couldn't reach the server."))
        }
    }

    private func withdraw() {
        guard signIn != nil else { return }
        signIn = nil
        cards?.removeArrangedSubview(card)
        card.removeFromSuperview()
        if let subtitleWas { subtitle?.text = subtitleWas }
        landing?.setNeedsFocusUpdate()
        landing?.updateFocusIfNeeded()
    }

    private func say(_ words: String) {
        line.text = words
        guard line.superview == nil, let landing, let cards else { return }
        landing.view.addSubview(line)
        NSLayoutConstraint.activate([
            line.centerXAnchor.constraint(equalTo: landing.view.centerXAnchor),
            line.topAnchor.constraint(equalTo: cards.bottomAnchor, constant: 40)
        ])
    }
}
