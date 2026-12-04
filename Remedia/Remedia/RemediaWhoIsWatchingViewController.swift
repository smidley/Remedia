// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaWhoIsWatchingViewController.swift
//  Remedia
//
//  Who's Watching: the title over one row of
//  round faces, each with its name under it, on the first screen's glow. A profile with a PIN has
//  a lock, and asks for it. `RemediaProfileGate` says when the screen is up, and puts it in a
//  window of its own.
//

import UIKit

final class RemediaWhoIsWatchingViewController: UIViewController {
    /// Measured off the drawing, 1920 by 1080.
    private enum Layout {
        static let titleCentreY: CGFloat = 245
        static let faceCentreY: CGFloat = 555
        /// From one face's centre to the next.
        static let pitch: CGFloat = 346
        /// Room at each end of a row that scrolls, so the face in focus is whole there.
        static let margin: CGFloat = 135
        /// The pencil under a face's name, and the room between them.
        static let pencil: CGFloat = 66
        static let pencilGap: CGFloat = 16
    }

    private let gate: RemediaProfileGate
    private let row = UIStackView()
    private let scroller = UIScrollView()
    /// The colour of the face in focus, behind it.
    private let wash = RemediaProfileWash()
    /// The face Select was pressed on, while its PIN is asked or the user is entered.
    private var chosen: String?

    /// One for each saved user, in the order they were added.
    private(set) var faces: [RemediaProfileFace] = []
    /// Under each face while the app has pictures to choose from: Select changes its picture.
    private var pencils: [String: UIButton] = [:]

    init(gate: RemediaProfileGate = .shared) {
        self.gate = gate
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let glow = WelcomeGlowView(frame: view.bounds)
        glow.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(glow)
        wash.frame = view.bounds
        wash.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(wash)

        let title = UILabel()
        title.text = String(localized: "Who\u{2019}s Watching?")
        title.font = .systemFont(ofSize: 72, weight: .bold)
        title.textColor = .white
        title.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(title)

        // The face in focus grows past the row, and a scroll view would cut it.
        scroller.clipsToBounds = false
        scroller.showsHorizontalScrollIndicator = false
        scroller.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroller)
        row.spacing = Layout.pitch - RemediaProfileFace.size
        row.alignment = .top
        row.translatesAutoresizingMaskIntoConstraints = false
        scroller.addSubview(row)

        NSLayoutConstraint.activate([
            title.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            title.centerYAnchor.constraint(equalTo: view.topAnchor, constant: Layout.titleCentreY),
            scroller.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroller.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroller.topAnchor.constraint(equalTo: view.topAnchor, constant: Layout.faceCentreY - RemediaProfileFace.size / 2),
            scroller.heightAnchor.constraint(equalToConstant: RemediaProfileFace.height + Layout.pencilGap + Layout.pencil),
            row.leadingAnchor.constraint(equalTo: scroller.contentLayoutGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: scroller.contentLayoutGuide.trailingAnchor),
            row.topAnchor.constraint(equalTo: scroller.contentLayoutGuide.topAnchor),
            row.bottomAnchor.constraint(equalTo: scroller.contentLayoutGuide.bottomAnchor),
            row.heightAnchor.constraint(equalTo: scroller.frameLayoutGuide.heightAnchor),
        ])

        fill()
        // A picture chosen, a PIN set or taken off, a user added or removed.
        NotificationCenter.default.addObserver(self, selector: #selector(fill), name: RemediaProfiles.changedNotification, object: nil)
        follow()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // A row that fits is centred. One that does not scrolls, with room at its ends.
        let width = CGFloat(faces.count) * Layout.pitch - row.spacing
        let side = max(Layout.margin, (view.bounds.width - width) / 2)
        guard scroller.contentInset.left != side else { return }
        scroller.contentInset = UIEdgeInsets(top: 0, left: side, bottom: 0, right: side)
        scroller.contentOffset.x = -side
        // The row opens on whoever watched last. A scroll view keeps what it shows clear of its
        // insets, so a face it scrolls to stands that far from the screen's edge.
        if let start = startFace {
            scroller.layoutIfNeeded()
            scroller.scrollRectToVisible(start.convert(start.bounds, to: row), animated: false)
        }
    }

    // MARK: - The faces

    @objc private func fill() {
        let profiles = RemediaProfiles.all
        guard profiles.map(\.id) != faces.map(\.userID) else { return zip(faces, profiles).forEach { $0.show($1) } }
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        pencils = [:]
        faces = profiles.map { profile in
            let face = RemediaProfileFace(userID: profile.id)
            face.show(profile)
            face.addAction(UIAction { [weak self, weak face] _ in if let face { self?.select(face) } }, for: .primaryActionTriggered)
            // A picture from the server can land after focus has rested on its face.
            face.onDrawn = { [weak self, weak face] in
                if let self, let face, face.isFocused { self.lightUp(face) }
            }
            let column = UIStackView(arrangedSubviews: [face])
            column.axis = .vertical
            column.alignment = .center
            column.spacing = Layout.pencilGap
            if !RemediaProfilePictures.all.isEmpty {
                let pencil = Self.pencil { [weak self] in self?.changePicture(of: profile.id) }
                pencils[profile.id] = pencil
                column.addArrangedSubview(pencil)
            }
            row.addArrangedSubview(column)
            return face
        }
        scroller.contentInset = .zero   // laid out again for this many faces
        view.setNeedsLayout()
        mark()
        setNeedsFocusUpdate()
    }

    /// Whoever watched last, where focus starts.
    private var startFace: RemediaProfileFace? {
        faces.first { $0.userID == JellyfinSession.account?.userID } ?? faces.first
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        let face = faces.first { $0.userID == entering ?? chosen } ?? startFace
        return face.map { [$0] } ?? super.preferredFocusEnvironments
    }

    // MARK: - The wash

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        // Focus going to a PIN screen or a menu leaves the colour as it is.
        if let face = context.nextFocusedView as? RemediaProfileFace { lightUp(face) }
    }

    private func lightUp(_ face: RemediaProfileFace) {
        wash.rest(on: face.tint) { [weak self, weak face] in
            guard let self, let face else { return .zero }
            return face.convert(CGPoint(x: RemediaProfileFace.size / 2, y: RemediaProfileFace.size / 2), to: self.view)
        }
    }

    // MARK: - The gate's state

    /// Draws the gate's state for as long as the screen lives: somebody being entered has its
    /// face marked and the others stand back, and nothing can be chosen meanwhile.
    private func follow() {
        withObservationTracking { _ = gate.screen } onChange: { [weak self] in
            Task { @MainActor in
                self?.mark()
                self?.follow()
            }
        }
    }

    private var entering: String? {
        if case .entering(let id) = gate.screen { return id }
        return nil
    }

    private func mark() {
        // Going away, the screen fades as it was, with the face of whoever was entered marked.
        guard gate.isUp else { return }
        let entering = entering
        for face in faces {
            face.isMarked = face.userID == entering
            face.isDimmed = entering != nil && face.userID != entering
        }
    }

    // MARK: - Choosing

    /// A PIN or a password asked here takes tvOS's one keyboard from what is under the screen.
    /// The gate is told, and says so when the screen goes (`gaveTheKeyboardBack`).
    override func present(_ viewControllerToPresent: UIViewController, animated flag: Bool, completion: (() -> Void)? = nil) {
        if RemediaProfileHold.keyboards.contains(where: { viewControllerToPresent.isKind(of: $0) }) { gate.tookTheKeyboard = true }
        super.present(viewControllerToPresent, animated: flag, completion: completion)
    }

    /// Select on a face: its PIN first where it has one, then the profile is entered.
    func select(_ face: RemediaProfileFace) {
        guard entering == nil, presentedViewController == nil else { return }
        let userID = face.userID
        chosen = userID
        guard gate.needsPIN(userID) else { return pick(userID) }
        let pad = RemediaPINPadViewController(userID: userID, purpose: .enter) { [weak self] entered in
            if entered { self?.pick(userID) }
        }
        present(pad, animated: true)
    }

    private func pick(_ userID: String) {
        Task {
            switch await gate.picked(userID) {
            case .entered: break
            case .dead: askPassword(of: userID)
            case .refused:
                tell(String(localized: "\(name(of: userID)) Can\u{2019}t Watch Right Now"), String(localized: "The server is not letting this user in at the moment."))
            }
        }
    }

    // MARK: - Changing a picture

    /// The pencil under a face, if it has one.
    func pencil(of face: RemediaProfileFace) -> UIButton? { pencils[face.userID] }

    /// A small round button with a pencil, which takes focus and grows as tvOS's own buttons do.
    private static func pencil(_ action: @escaping () -> Void) -> UIButton {
        var look = UIButton.Configuration.bordered()
        look.image = UIImage(systemName: "pencil")
        look.cornerStyle = .capsule
        let pencil = UIButton(configuration: look, primaryAction: UIAction { _ in action() })
        pencil.accessibilityLabel = String(localized: "Change Picture")
        NSLayoutConstraint.activate([pencil.widthAnchor.constraint(equalToConstant: Layout.pencil),
                                     pencil.heightAnchor.constraint(equalToConstant: Layout.pencil)])
        return pencil
    }

    /// The selector, behind the profile's PIN where it has one. Nobody is entered. A picture
    /// chosen after the PIN was typed is also set on the Jellyfin server; one chosen for a profile
    /// with no PIN stays on this Apple TV, since anybody holding the remote can choose it, unless
    /// it is the one saved user: whoever holds the remote can send it from Settings anyway.
    private func changePicture(of userID: String) {
        guard entering == nil, presentedViewController == nil else { return }
        chosen = userID
        let choose = { [weak self] (typedPIN: Bool) in
            guard let self else { return }
            let sends = typedPIN || RemediaProfiles.all.count == 1
            self.present(RemediaProfilePictureViewController(userID: userID, sends: sends) {}, animated: true)
        }
        guard RemediaProfilePIN.has(userID) else { return choose(false) }
        present(RemediaPINPadViewController(userID: userID, purpose: .enter) { entered in
            if entered { choose(true) }
        }, animated: true)
    }

    private func name(of userID: String) -> String {
        RemediaProfiles.all.first { $0.id == userID }?.account.userName ?? ""
    }

    private func tell(_ title: String, _ message: String) {
        present(ConfirmationPopupViewController(title: title, message: message, confirmTitle: String(localized: "OK"), cancelTitle: nil, onConfirm: {}),
                animated: true)
    }

    /// A sign-in the server has ended (signed out elsewhere, or the user was disabled): the
    /// user's Jellyfin password makes a new one. The password goes to the server once.
    private func askPassword(of userID: String) {
        present(RemediaPINPadViewController.passwordEntry(for: name(of: userID)) { [weak self] password in
            self?.signInAgain(userID, password: password)
        }, animated: true)
    }

    private func signInAgain(_ userID: String, password: String) {
        Task {
            do {
                try await RemediaProfiles.signInAgain(userID, password: password)
                pick(userID)
            } catch {
                tell(String(localized: "Couldn\u{2019}t Sign In"), String(localized: "That password was not accepted."))
            }
        }
    }

    // MARK: - Menu

    /// Menu closes a screen the sidebar opened. At a start it is the system's, which leaves the app.
    private var closes: Bool { gate.screen == .asking(canClose: true) }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        // Both halves of the press are taken here, so the app behind never sees one alone.
        guard closes, presses.contains(where: { $0.type == .menu }) else { return super.pressesBegan(presses, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard closes, presses.contains(where: { $0.type == .menu }) else { return super.pressesEnded(presses, with: event) }
        gate.close()
    }
}

// MARK: - A face

/// A saved user on Who's Watching: its picture, round, with its name under it. The one in
/// focus is larger, with a white ring.
final class RemediaProfileFace: UIButton {
    static let size: CGFloat = 250
    /// The face, and the room its name takes under it.
    static let height: CGFloat = 340
    /// How much the one in focus grows.
    static let grown: CGFloat = 1.14
    private enum Layout {
        static let ring: CGFloat = 6
        static let lock: CGFloat = 66
        /// From the face's centre to the lock's, along each axis: on the face's edge, lower right.
        static let lockOffset: CGFloat = 88
        /// From the face's lower edge to the middle of the name.
        static let nameDrop: CGFloat = 60
        /// How far the name moves down under a face that has grown.
        static let nameShift: CGFloat = 14
    }

    let userID: String
    private(set) var isLocked = false
    /// Chosen, while the user is entered: drawn as the one in focus.
    var isMarked = false { didSet { if isMarked != oldValue { settle() } } }
    /// Standing back while another is entered.
    var isDimmed = false { didSet { alpha = isDimmed ? 0.35 : 1 } }

    private let head = UIView()
    private let disc = RemediaProfileDisc(size: RemediaProfileFace.size)
    private let ring = RemediaProfileFace.ring(around: CGRect(x: 0, y: 0, width: RemediaProfileFace.size, height: RemediaProfileFace.size))
    private let lock = UIImageView(image: UIImage(systemName: "lock.fill"))
    private let lockBadge = UIView()
    private let name = UILabel()

    init(userID: String) {
        self.userID = userID
        super.init(frame: .zero)
        let size = Self.size
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: size), heightAnchor.constraint(equalToConstant: Self.height)])

        head.frame = CGRect(x: 0, y: 0, width: size, height: size)
        head.isUserInteractionEnabled = false
        addSubview(head)

        head.addSubview(ring)
        head.addSubview(disc)

        lockBadge.frame = CGRect(x: 0, y: 0, width: Layout.lock, height: Layout.lock)
        lockBadge.center = CGPoint(x: size / 2 + Layout.lockOffset, y: size / 2 + Layout.lockOffset)
        lockBadge.backgroundColor = UIColor(red: 0.07, green: 0.06, blue: 0.16, alpha: 1)
        lockBadge.layer.cornerRadius = Layout.lock / 2
        lockBadge.layer.borderWidth = 2
        lockBadge.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        lock.tintColor = .white
        lock.contentMode = .scaleAspectFit
        lock.frame = lockBadge.bounds.insetBy(dx: 17, dy: 17)
        lockBadge.addSubview(lock)
        lockBadge.isHidden = true
        head.addSubview(lockBadge)

        // Wider than the face: a long name has the room up to its neighbours'.
        name.frame = CGRect(x: -48, y: size + Layout.nameDrop - 24, width: size + 96, height: 48)
        name.textAlignment = .center
        name.lineBreakMode = .byTruncatingTail
        addSubview(name)
        settle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The white ring of the one in focus, which stands just outside a round picture. Hidden until then.
    static func ring(around face: CGRect) -> UIView {
        let ring = UIView(frame: face.insetBy(dx: -Layout.ring - 4, dy: -Layout.ring - 4))
        ring.layer.cornerRadius = ring.bounds.width / 2
        ring.layer.borderWidth = Layout.ring
        ring.layer.borderColor = UIColor.white.cgColor
        ring.layer.shadowColor = UIColor.white.cgColor
        ring.layer.shadowOpacity = 0.45
        ring.layer.shadowRadius = 18
        ring.layer.shadowOffset = .zero
        // The glow in the ring's own shape, a band and not a disc, so it is not rendered offscreen each frame.
        let band = UIBezierPath(ovalIn: ring.bounds)
        band.append(UIBezierPath(ovalIn: ring.bounds.insetBy(dx: Layout.ring, dy: Layout.ring)).reversing())
        ring.layer.shadowPath = band.cgPath
        ring.alpha = 0
        return ring
    }

    /// What the face is drawn from.
    var shown: RemediaProfilePictures.Face? { disc.face }
    /// The round picture, as it is drawn: what is carried into the closed sidebar once the user is entered.
    var picture: UIView { disc }
    /// The colour the backdrop takes behind the face.
    var tint: UIColor? { disc.tint }
    /// The face has drawn its picture, or given up on one.
    var onDrawn: (() -> Void)? {
        get { disc.onDrawn }
        set { disc.onDrawn = newValue }
    }

    /// Draws a saved user: its picture, its name and its lock.
    func show(_ profile: RemediaProfiles.Profile) {
        let userName = profile.account.userName
        disc.show(profile)
        name.text = userName
        isLocked = RemediaProfilePIN.has(profile.id)
        lockBadge.isHidden = !isLocked
        accessibilityLabel = isLocked ? String(localized: "\(userName), locked") : userName
    }

    // MARK: - Focus

    override var canBecomeFocused: Bool { true }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        guard context.nextFocusedView === self || context.previouslyFocusedView === self else { return }
        RemediaMotion.animate(RemediaMotion.quick) { self.settle() }
    }

    /// The face as it stands now: grown, ringed and with its name in bold while it is in focus or marked.
    private func settle() {
        let lifted = isFocused || isMarked
        head.transform = lifted ? CGAffineTransform(scaleX: Self.grown, y: Self.grown) : .identity
        ring.alpha = lifted ? 1 : 0
        name.transform = lifted ? CGAffineTransform(translationX: 0, y: Layout.nameShift) : .identity
        name.font = .systemFont(ofSize: 34, weight: lifted ? .bold : .regular)
        name.textColor = lifted ? .white : UIColor.white.withAlphaComponent(0.7)
    }
}

// MARK: - A user's picture

/// A user's picture, round: the picture chosen for the user, or the user's picture on the Jellyfin
/// server, or with neither the user's initial on two colours made from the name.
final class RemediaProfileDisc: UIView {
    private let gradient = CAGradientLayer()
    private let initial = UILabel()
    private let picture = UIImageView()
    private var loading: Task<Void, Never>?
    /// What is drawn.
    private(set) var face: RemediaProfilePictures.Face?
    /// The colour of what is drawn, for the backdrop behind it: the picture's, or the initial's.
    private(set) var tint: UIColor?
    var onDrawn: (() -> Void)?

    init(size: CGFloat) {
        super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
        isUserInteractionEnabled = false
        layer.cornerRadius = size / 2
        clipsToBounds = true
        gradient.frame = bounds
        gradient.startPoint = CGPoint(x: 0, y: 0)
        gradient.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(gradient)
        initial.frame = bounds
        initial.textAlignment = .center
        initial.font = .systemFont(ofSize: size * 0.44, weight: .bold)
        initial.textColor = .white
        addSubview(initial)
        picture.frame = bounds
        picture.contentMode = .scaleAspectFill
        addSubview(picture)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ profile: RemediaProfiles.Profile) {
        let name = profile.account.userName
        initial.text = name.first.map { String($0).uppercased() }
        gradient.colors = Self.colours(for: name).map(\.cgColor)
        show(RemediaProfilePictures.face(of: profile))
    }

    func show(_ face: RemediaProfilePictures.Face) {
        guard face != self.face else { return }
        self.face = face
        loading?.cancel()
        draw(nil)
        switch face {
        case .chosen(let chosen): draw(UIImage(contentsOfFile: chosen.url.path))
        case .jellyfin(let url):
            loading = Task { [weak self] in
                let image = await ImageCacheManager.shared.image(for: url, quality: .full)
                guard !Task.isCancelled, let self, self.face == face else { return }
                self.draw(image)
            }
        case .initial: break
        }
    }

    private func draw(_ image: UIImage?) {
        picture.image = image
        // A picture of the app's is round with clear corners: nothing is left showing around it.
        gradient.isHidden = image != nil
        initial.isHidden = image != nil
        // A picture with no colour washes nothing: it does not take the initial's.
        tint = image.map { $0.cgImage.flatMap(RemediaProfileWash.tint(of:)) } ?? initialTint
        onDrawn?()
    }

    /// The hue of the initial's two colours.
    private var initialTint: UIColor? {
        var hue: CGFloat = 0
        guard let first = (gradient.colors as? [CGColor])?.first, UIColor(cgColor: first).getHue(&hue, saturation: nil, brightness: nil, alpha: nil)
        else { return nil }
        return RemediaProfileWash.tint(hue: hue, colourful: 1)
    }

    /// Two colours made from the name, the same at every start.
    static func colours(for name: String) -> [UIColor] {
        let seed = name.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        let hue = CGFloat(seed % 360) / 360
        return [UIColor(hue: hue, saturation: 0.62, brightness: 0.92, alpha: 1),
                UIColor(hue: (hue + 0.09).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.72, alpha: 1)]
    }
}
