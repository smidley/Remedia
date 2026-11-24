// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNewTitleCardView.swift
//  Remedia
//
//  The card in the corner for a title added while the app is open: a small card at the top
//  right, with the title's picture, NEW, its name and one line. It stays six seconds, and there
//  is nothing to press: the remote stays where it is.
//
//  A card is a window of its own over the app's page and under Who's Watching. It can never be
//  the key window and takes no press, so focus and the remote stay where they are: the page
//  under it works as if the card were not there. Cards come one at a time. A film, an episode or
//  a channel that starts, and Who's Watching, have the screen to themselves: the card on screen
//  goes at once, and the ones that had no turn yet wait until a page is back. So does every card
//  while a channel plays in the Guide's corner, which is where a card stands.
//
//  It comes and goes in `RemediaMotion.settle`. How long it stays is `RemediaNewTitleCard.stay`.
//

import UIKit

@MainActor
final class RemediaNewTitleCardPresenter {
    static let shared = RemediaNewTitleCardPresenter()

    /// Whether a card may be on screen now.
    var mayShow: () -> Bool = {
        RemediaNewTitleCardPresenter.mayShow(
            switchedOn: RemediaNewTitleCards.isSwitchedOn, mayLook: RemediaNewTitlesLook.shared.mayLook(),
            signedIn: RemediaNewTitlesLook.shared.server() != nil,
            cornerPlays: RemediaNewTitleCardPresenter.picturePlays(under: RemediaNewTitlesLook.appsPage()?.view))
    }
    var stay: Duration = RemediaNewTitleCard.stay
    /// A card's picture. It is read before the card comes, so the card does not come empty.
    var picture: @MainActor (URL) async -> UIImage? = { await ImageCacheManager.shared.image(for: $0) }
    /// The scene the app's page is in.
    var scene: () -> UIWindowScene? = {
        RemediaNewTitlesLook.appsPage()?.view.window?.windowScene
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    /// The cards that wait for their turn, and the one on screen.
    private(set) var waiting: [RemediaNewTitleCard] = []
    private(set) var window: RemediaNewTitleCardWindow?
    private var turn: Task<Void, Never>?

    /// How long a card waits for its picture. A picture that takes longer is not waited for:
    /// the card comes without it, and the cards behind it are not held up.
    var patience: Duration = RemediaNewTitleCard.patience
    /// How often a card on screen asks whether it still may be there.
    private static let glance: Duration = .milliseconds(250)

    /// A card may be on screen while the cards are switched on, a look may be taken (the app in
    /// front, nobody asked who is watching, no film, episode or channel on screen), a Jellyfin
    /// server is signed in, and no channel plays in the Guide's corner.
    static func mayShow(switchedOn: Bool, mayLook: Bool, signedIn: Bool, cornerPlays: Bool) -> Bool {
        switchedOn && mayLook && signedIn && !cornerPlays
    }

    /// Whether the picture of the channel that plays in the Guide's corner is shown somewhere
    /// under `root`. The Guide keeps a channel playing at its top right after Back, and hides
    /// that picture when none plays. A card stands at the top right too: it would cover it.
    static func picturePlays(under root: UIView?) -> Bool {
        guard let root, !root.isHidden, root.alpha > 0 else { return false }
        if root is LiveMiniPlayerView { return true }
        return root.subviews.contains { picturePlays(under: $0) }
    }

    /// Shows `cards` one after another, after any that wait already. No more than
    /// `RemediaNewTitleCard.most` wait: the oldest give way. Handed none, it gives the cards
    /// that wait their turn: the ones a film, Who's Watching or the Guide's corner held back.
    func show(_ cards: [RemediaNewTitleCard]) {
        waiting = Array((waiting + cards).suffix(RemediaNewTitleCard.most))
        guard turn == nil, !waiting.isEmpty else { return }
        turn = Task { [weak self] in await self?.run() }
    }

    /// Takes the card on screen away, and the ones waiting: they were another user's, or the
    /// app has left the front.
    func clear() {
        waiting = []
        turn?.cancel()
        turn = nil
        window?.isHidden = true
        window = nil
    }

    private func run() async {
        // While a film, Who's Watching or the channel in the Guide's corner has the screen the
        // cards wait where they are: they have their turn when they are next told to show.
        while mayShow(), let card = waiting.first {
            let image = await picture(of: card)
            guard !Task.isCancelled else { return }
            // A film can have started while the picture was read.
            guard mayShow(), let scene = scene() else { break }
            // Newer cards came meanwhile, and this one gave way to them.
            guard waiting.first == card else { continue }
            waiting.removeFirst()
            let window = RemediaNewTitleCardWindow(card, picture: image, in: scene)
            self.window = window
            window.card.arrive()
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: "\(window.card.label.text ?? ""), \(card.name), \(card.line)")
            }
            let leaves = ContinuousClock.now + stay
            while ContinuousClock.now < leaves, mayShow() {
                guard (try? await Task.sleep(for: min(Self.glance, leaves - ContinuousClock.now))) != nil else { return }
            }
            // A film or Who's Watching took the screen: the card is gone at once, with no fade
            // over it. It was seen, and does not come back. The ones behind it wait.
            guard mayShow() else {
                window.isHidden = true
                self.window = nil
                break
            }
            await withCheckedContinuation { gone in window.leave { gone.resume() } }
            guard !Task.isCancelled else { return }
            window.isHidden = true
            self.window = nil
        }
        turn = nil
    }

    private func picture(of card: RemediaNewTitleCard) async -> UIImage? {
        guard let url = card.picture else { return nil }
        let read = picture
        let reading = Task { await read(url) }
        let patience = patience
        return await RemediaSeerrLists.first(reading, before: Task { try? await Task.sleep(for: patience) }) ?? nil
    }
}

/// A card's window: over the app's page, under Who's Watching (`.normal + 1`), never key.
final class RemediaNewTitleCardWindow: UIWindow {
    let card: RemediaNewTitleCardView

    /// Where a card sits: on the page's own side margin, under the top edge's safe area.
    static let fromTheRight: CGFloat = MediaRowMetrics.rowLeading
    static let fromTheTop: CGFloat = 60
    /// Room around the card inside its window, for its shadow and for the way it slides in.
    private static let room: CGFloat = 72

    override var canBecomeKey: Bool { false }

    init(_ shown: RemediaNewTitleCard, picture: UIImage?, in scene: UIWindowScene) {
        card = RemediaNewTitleCardView(shown, picture: picture)
        super.init(windowScene: scene)
        let screen = scene.screen.bounds
        let size = RemediaNewTitleCardView.size
        let place = CGRect(x: screen.maxX - Self.fromTheRight - size.width, y: Self.fromTheTop, width: size.width, height: size.height)
        frame = place.insetBy(dx: -Self.room, dy: -Self.room)
        windowLevel = .normal + 0.5
        isUserInteractionEnabled = false
        backgroundColor = .clear
        let root = UIViewController()
        root.view.backgroundColor = .clear
        rootViewController = root
        card.frame = CGRect(origin: CGPoint(x: Self.room, y: Self.room), size: size)
        root.view.addSubview(card)
        isHidden = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// The card fades away; `done` runs when it has, or when it was cut short.
    func leave(done: @escaping () -> Void) { card.leave(done: done) }
}

/// The card itself: the title's picture, NEW, its name and one line, on dark glass.
final class RemediaNewTitleCardView: UIView {
    static let size = CGSize(width: 540, height: 132)
    private static let pictureSize = CGSize(width: 192, height: 108)
    private static let radius: CGFloat = 28
    /// How far to the right a card starts from where it rests.
    private static let slide: CGFloat = 24

    /// Everything that fades as the card comes and goes. The glass under it does not take an
    /// alpha: a blur is faded by its effect.
    let content = UIView()
    let picture = UIImageView()
    let label = UILabel()
    let name = UILabel()
    let line = UILabel()
    private let glass = UIVisualEffectView(effect: nil)
    private let shade = UIView()

    init(_ card: RemediaNewTitleCard, picture image: UIImage?) {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        let bounds = CGRect(origin: .zero, size: Self.size)

        shade.frame = bounds
        shade.layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: Self.radius).cgPath
        shade.layer.shadowColor = UIColor.black.cgColor
        shade.layer.shadowOpacity = 0.55
        shade.layer.shadowRadius = 25
        shade.layer.shadowOffset = CGSize(width: 0, height: 18)
        addSubview(shade)

        glass.frame = bounds
        glass.layer.cornerRadius = Self.radius
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        addSubview(glass)

        content.frame = bounds
        content.backgroundColor = UIColor(red: 30 / 255, green: 30 / 255, blue: 34 / 255, alpha: 0.78)
        content.layer.cornerRadius = Self.radius
        content.layer.cornerCurve = .continuous
        content.layer.borderWidth = 1
        content.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        glass.contentView.addSubview(content)

        picture.image = image
        picture.isHidden = image == nil
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = 14
        picture.layer.cornerCurve = .continuous

        label.attributedText = NSAttributedString(string: String(localized: "NEW"), attributes: [
            .kern: 2, .font: UIFont.systemFont(ofSize: 15, weight: .bold), .foregroundColor: UIColor.white.withAlphaComponent(0.6),
        ])
        name.text = card.name
        name.font = .systemFont(ofSize: 27, weight: .semibold)
        name.textColor = .white
        line.text = card.line
        line.font = .systemFont(ofSize: 20)
        line.textColor = UIColor.white.withAlphaComponent(0.7)

        let words = UIStackView(arrangedSubviews: [label, name, line])
        words.axis = .vertical
        words.alignment = .leading
        words.setCustomSpacing(6, after: label)
        words.setCustomSpacing(4, after: name)
        // A card with no picture has no box for one: a hidden box of a fixed width in the row
        // would be laid out against the row's own way of hiding it.
        let row = UIStackView(arrangedSubviews: image == nil ? [words] : [picture, words])
        row.alignment = .center
        row.spacing = 22
        row.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(row)
        // With no picture the words start at the card's own margin, twice the picture's.
        var held = [
            row.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: image == nil ? 24 : 12),
            row.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -20),
            row.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ]
        if image != nil {
            held += [picture.widthAnchor.constraint(equalToConstant: Self.pictureSize.width),
                     picture.heightAnchor.constraint(equalToConstant: Self.pictureSize.height)]
        }
        NSLayoutConstraint.activate(held)
        layoutIfNeeded()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// The card comes: from a little to the right, out of nothing.
    func arrive() {
        (content.alpha, shade.alpha, glass.effect) = (0, 0, nil)
        transform = CGAffineTransform(translationX: Self.slide, y: 0)
        RemediaMotion.animate { [self] in
            (content.alpha, shade.alpha, glass.effect) = (1, 1, UIBlurEffect(style: .dark))
            transform = .identity
        }
    }

    /// The card goes, where it is. `done` runs when it has gone, or was cut short.
    func leave(done: @escaping () -> Void) {
        RemediaMotion.animate(RemediaMotion.settle, { [self] in
            (content.alpha, shade.alpha, glass.effect) = (0, 0, nil)
        }, done: done)
    }
}
