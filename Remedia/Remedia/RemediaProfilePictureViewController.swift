// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfilePictureViewController.swift
//  Remedia
//
//  Where a profile's picture is chosen: every picture in the app, round, nine across, three rows
//  to a screen and the rest a scroll away. The first place is the user's own face, which gives a
//  choice back. It opens from Who's Watching (hold Select on a face) and when a user is added.
//  A picture is also set as the user's picture on the Jellyfin server, where whoever opened the
//  selector says the choice is the user's own (`sends`).
//

import UIKit

final class RemediaProfilePictureViewController: UIViewController, UIScrollViewDelegate {
    static let across = 9
    /// The rows a screen holds whole. Under them the next row shows its top.
    static let rowsOnScreen = 3

    /// Measured off the drawing, 1920 by 1080.
    private enum Layout {
        static let titleCentreY: CGFloat = 145
        static let nameCentreY: CGFloat = 210
        static let firstRowCentreY: CGFloat = 385
        static let pitch = CGSize(width: 200, height: 220)
        /// The room between two rows.
        static var gap: CGFloat { pitch.height - RemediaProfilePictureChoice.size }
        /// The points over which the grid's upper edge goes from nothing shown to all of it. Once the
        /// grid has scrolled, the foot of the row above stands in them: it says there are rows above.
        static let softEdge: CGFloat = 25
    }

    /// The places. tvOS scrolls it as focus moves; the title and the name over it stay.
    let grid = UIScrollView()
    /// The row at the top of the screen's rows, where the grid rests.
    private var topRow = 0
    private let userID: String
    /// A picture chosen here is also set as the user's picture on the Jellyfin server. Whoever
    /// opens the selector says so, and only where the person choosing gave the profile's PIN or
    /// has just signed in as the user. Without it a picture stays on
    /// this Apple TV, and the server is asked nothing. A sign-in shows who is choosing. A PIN
    /// shows only that the PIN is known: Settings lets a user without limits set the first PIN
    /// of any saved profile, with nothing asked. So it keeps out whoever only holds the remote on
    /// Who's Watching, and not somebody who has Settings.
    let sends: Bool
    private let done: () -> Void
    private var finished = false
    /// What the server says of taking a picture from this user, asked as the selector opens.
    /// nil: it has not answered yet, or was not asked, since nothing is to be sent.
    private(set) var standing: RemediaProfiles.PictureStanding?
    /// The question that answers `standing`, asked once.
    private var asking: Task<RemediaProfiles.PictureStanding, Never>?
    /// A picture chosen before the server answered, waiting for its word.
    private var waiting = false
    /// The user's own face, then every picture in the app.
    private(set) var choices: [RemediaProfilePictureChoice] = []

    /// `done` is told once, when the selector has closed, whether or not a picture was chosen.
    init(userID: String, sends: Bool = false, done: @escaping () -> Void) {
        self.userID = userID
        self.sends = sends
        self.done = done
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let glow = WelcomeGlowView(frame: view.bounds)
        glow.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(glow)

        func line(_ text: String, size: CGFloat, weight: UIFont.Weight, alpha: CGFloat, centreY: CGFloat) {
            let label = UILabel(frame: CGRect(x: 0, y: centreY - size, width: view.bounds.width, height: size * 2))
            label.text = text
            label.font = .systemFont(ofSize: size, weight: weight)
            label.textColor = UIColor.white.withAlphaComponent(alpha)
            label.textAlignment = .center
            view.addSubview(label)
        }
        guard let profile = RemediaProfiles.all.first(where: { $0.id == userID }) else { return }
        // The title and the name are under the grid's view. Where the hint meets the name's
        // descenders it is drawn over them, faintly. Over the grid's view they would lie on the row
        // above the top one, and tvOS can refuse focus to a place another view lies on. Not tried:
        // they have always been under it.
        line(String(localized: "Choose a Picture"), size: 72, weight: .bold, alpha: 1, centreY: Layout.titleCentreY)
        line(profile.account.userName, size: 34, weight: .regular, alpha: 0.6, centreY: Layout.nameCentreY)

        let inUse = RemediaProfilePictures.picture(named: profile.picture)
        let places: [RemediaProfilePictures.Picture?] = [nil] + RemediaProfilePictures.all.map(Optional.some)
        let size = RemediaProfilePictureChoice.size
        /// From the top of a row to the foot of the last of `rows` rows.
        func height(of rows: Int) -> CGFloat { CGFloat(rows) * Layout.pitch.height - Layout.gap }

        // The grid shows through an upper edge that is soft, under the name. The edge ends where
        // the row over the top one ends, once that row has scrolled away: so that row's foot shows
        // through the edge, faded, and nothing else of it. The glow of a place in focus in the top
        // row reaches further than the gap between two rows, and fades out across the edge: cut
        // at a line, it showed the line.
        let over = Layout.gap + Layout.softEdge
        let top = Layout.firstRowCentreY - size / 2 - over
        let shown = UIView(frame: CGRect(x: 0, y: top, width: view.bounds.width, height: view.bounds.height - top))
        let edge = CAGradientLayer()
        edge.frame = shown.bounds
        edge.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
        edge.startPoint = CGPoint(x: 0.5, y: 0)
        edge.endPoint = CGPoint(x: 0.5, y: Layout.softEdge / shown.bounds.height)
        shown.layer.mask = edge
        view.addSubview(shown)

        // The insets are the room over the first row and under the screen's last one: between
        // them the grid can stand with any row first, each row where the drawing has it.
        grid.frame = shown.bounds
        grid.clipsToBounds = false
        grid.contentInsetAdjustmentBehavior = .never
        grid.showsVerticalScrollIndicator = false
        grid.delegate = self
        grid.contentInset = UIEdgeInsets(top: over, left: 0, bottom: grid.bounds.height - over - height(of: Self.rowsOnScreen), right: 0)
        grid.contentSize = CGSize(width: grid.bounds.width, height: height(of: (places.count + Self.across - 1) / Self.across))
        shown.addSubview(grid)

        let left = view.bounds.midX - CGFloat(Self.across - 1) / 2 * Layout.pitch.width
        choices = places.enumerated().map { place, picture in
            let choice = RemediaProfilePictureChoice(picture, of: profile)
            choice.center = CGPoint(x: left + CGFloat(place % Self.across) * Layout.pitch.width,
                                    y: size / 2 + CGFloat(place / Self.across) * Layout.pitch.height)
            choice.isInUse = picture == inUse
            choice.addAction(UIAction { [weak self, weak choice] _ in if let choice { self?.choose(choice) } }, for: .primaryActionTriggered)
            grid.addSubview(choice)
            return choice
        }
        // tvOS moves focus straight down or not at all, and the last row is seldom full: Down
        // from over its empty end lands on its last place.
        if let last = choices.last, choices.count % Self.across != 0 {
            let end = UIFocusGuide()
            grid.addLayoutGuide(end)
            end.preferredFocusEnvironments = [last]
            NSLayoutConstraint.activate([
                end.leadingAnchor.constraint(equalTo: last.trailingAnchor),
                end.trailingAnchor.constraint(equalTo: grid.frameLayoutGuide.trailingAnchor),
                end.topAnchor.constraint(equalTo: last.topAnchor),
                end.bottomAnchor.constraint(equalTo: last.bottomAnchor),
            ])
        }
        // It opens with the picture in use on screen, where focus starts.
        grid.contentOffset.y = rest(showing: (choices.firstIndex(where: \.isInUse) ?? 0) / Self.across)
    }

    /// Where the grid rests with `row` on screen: on whole rows, and no further from where it
    /// rested than that takes.
    private func rest(showing row: Int) -> CGFloat {
        topRow = min(max(topRow, row - (Self.rowsOnScreen - 1)), row)
        return CGFloat(topRow) * Layout.pitch.height - grid.contentInset.top
    }

    /// tvOS scrolls the grid as focus moves, and says here where it means to stop: with the place
    /// in focus well inside the grid's edges, which leaves a row cut under the name. It stops on
    /// whole rows instead. Focus has moved by the time this is asked.
    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard let place = UIFocusSystem.focusSystem(for: scrollView)?.focusedItem as? RemediaProfilePictureChoice,
              let at = choices.firstIndex(of: place) else { return }
        targetContentOffset.pointee.y = rest(showing: at / Self.across)
    }

    /// A tick stands at its place's foot, and the foot of the row over the top one shows through
    /// the soft edge: there the tick of the picture in use showed as half a white disc under the
    /// name. So a tick goes as its place's foot comes to where the edge ends, over the gap between
    /// two rows. It follows the grid: nothing here is timed.
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        for place in choices {
            let foot = place.frame.maxY - scrollView.contentOffset.y
            place.tick.alpha = min(max((foot - Layout.softEdge) / Layout.gap, 0), 1)
        }
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        choices.first(where: \.isInUse).map { [$0] } ?? super.preferredFocusEnvironments
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Asked as the selector opens, so that it is known by the time a picture is chosen. Where
        // nothing is to be sent, nothing depends on the answer, and the server is not asked.
        guard sends else { return }
        Task { [weak self] in await self?.ask() }
    }

    /// What the server says of taking a picture from this user: asked the first time, then known.
    @discardableResult
    private func ask() async -> RemediaProfiles.PictureStanding {
        if let standing { return standing }
        let asking = asking ?? Task { [userID] in await RemediaProfiles.pictureStanding(of: userID) }
        self.asking = asking
        let said = await asking.value
        standing = said
        return said
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Menu closes the selector, as it closes any page presented over another, and changes nothing.
        if isBeingDismissed { finish() }
    }

    /// Select on a place: that picture is the user's from now on, or with the first place none is.
    /// Where the selector `sends`, a picture is also set as the user's picture on the Jellyfin
    /// server. Where the user has one there that the app did not put there, a card asks first,
    /// and opens on Replace on Jellyfin: the server keeps no copy of a picture that is replaced.
    /// Where it does not, the picture stays on this Apple TV: the one opener that does not say
    /// it sends is Who's Watching, for a profile with no PIN.
    func choose(_ choice: RemediaProfilePictureChoice) {
        guard !finished else { return }
        guard let picture = choice.picture, let profile = RemediaProfiles.all.first(where: { $0.id == userID }) else {
            // The user's own face: nothing is sent, and nothing is taken off the server.
            RemediaProfiles.setPicture(nil, for: userID)
            return finish()
        }
        // Remedia: a choice made before the server answered waits for its word, so a picture of the
        // user's own there is asked about. Unasked, the upload dropped it with nothing on screen,
        // as it did for a user added on a second Apple TV.
        if sends, standing == nil {
            guard !waiting else { return }
            waiting = true
            Task { [weak self] in
                guard let self else { return }
                await ask()
                waiting = false
                choose(choice)
            }
            return
        }
        switch sends ? RemediaProfiles.picturePlan(standing, of: profile) : .local("the profile has no PIN") {
        case .send: keep(picture, sends: true)
        case .local(let why): keep(picture, onlyHere: why)
        case .ask(let tag):
            let name = profile.account.userName
            let card = ConfirmationPopupViewController(
                title: String(localized: "Replace \(name)\u{2019}s Picture on Jellyfin?"),
                message: String(localized: "\(name) already has a picture on the Jellyfin server. Replacing it changes it everywhere \(name) signs in. The old one cannot be brought back."),
                confirmTitle: String(localized: "Replace on Jellyfin"),
                cancelTitle: String(localized: "This Apple TV Only"),
                // Wider than the card's own 840: its buttons hold their words in every language (the Greek ones are the longest).
                width: 1040,
                onConfirm: { [weak self] in self?.keep(picture, sends: true, replacing: tag) },
                onCancel: { [weak self] in self?.keep(picture, onlyHere: "as chosen") })
            // Opens on Replace on Jellyfin. Menu still leaves it alone.
            present(card, animated: true)
        }
    }

    /// The picture is the user's on this Apple TV, the selector closes, and where it `sends` the
    /// picture goes to the server behind it. `onlyHere`: it stays on the Apple TV, and why, for
    /// the log. Once: a card that is answered twice hands over both answers (measured), and the
    /// first to arrive is the one heard.
    private func keep(_ picture: RemediaProfilePictures.Picture, sends: Bool = false, replacing: String? = nil, onlyHere why: String? = nil) {
        guard !finished else { return }
        if let why { RemediaProfiles.pictureNote("Profile picture: kept on the Apple TV only, " + why) }
        RemediaProfiles.setPicture(picture.name, for: userID, sends: sends, replacing: replacing)
        finish()
        if sends { Task { [userID] in await RemediaProfilePictures.send(for: userID) } }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        // The selector is gone before what follows begins.
        if let under = presentingViewController, !isBeingDismissed {
            under.dismiss(animated: true) { [done] in done() }
        } else {
            done()
        }
    }
}

// MARK: - A place

/// A place in the selector: a picture, or the user's own face. The one in focus is larger, with
/// a white ring, and the one in use has a tick.
final class RemediaProfilePictureChoice: UIButton {
    static let size: CGFloat = 170
    private enum Layout {
        static let tick: CGFloat = 46
        /// From the place's centre to the tick's, along each axis: on its edge, lower right.
        static let tickOffset: CGFloat = 60
    }

    /// nil: the user's own face, which is the Jellyfin picture or the initial.
    let picture: RemediaProfilePictures.Picture?
    var isInUse = false { didSet { tick.isHidden = !isInUse } }

    private let head = UIView()
    private let ring = RemediaProfileFace.ring(around: CGRect(x: 0, y: 0, width: RemediaProfilePictureChoice.size, height: RemediaProfilePictureChoice.size))
    /// The selector fades it as the place leaves under the name.
    fileprivate let tick = UIView()

    init(_ picture: RemediaProfilePictures.Picture?, of profile: RemediaProfiles.Profile) {
        self.picture = picture
        let size = Self.size
        super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
        head.frame = bounds
        head.isUserInteractionEnabled = false
        addSubview(head)
        head.addSubview(ring)

        let disc = RemediaProfileDisc(size: size)
        if let picture {
            disc.show(.chosen(picture))
            accessibilityLabel = picture.spoken
        } else {
            // The face the user has with nothing chosen.
            var own = profile
            own.picture = nil
            disc.show(own)
            accessibilityLabel = profile.pictureTag == nil ? String(localized: "No Picture") : String(localized: "Jellyfin Picture")
        }
        head.addSubview(disc)

        tick.frame = CGRect(x: 0, y: 0, width: Layout.tick, height: Layout.tick)
        tick.center = CGPoint(x: size / 2 + Layout.tickOffset, y: size / 2 + Layout.tickOffset)
        tick.backgroundColor = .white
        tick.layer.cornerRadius = Layout.tick / 2
        let mark = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .heavy)))
        mark.tintColor = UIColor(red: 0.07, green: 0.06, blue: 0.16, alpha: 1)
        mark.contentMode = .center
        mark.frame = tick.bounds
        tick.addSubview(mark)
        tick.isHidden = true
        head.addSubview(tick)
        settle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var canBecomeFocused: Bool { true }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        guard context.nextFocusedView === self || context.previouslyFocusedView === self else { return }
        // The one in focus stands over its neighbours.
        if isFocused { superview?.bringSubviewToFront(self) }
        RemediaMotion.animate(RemediaMotion.quick) { self.settle() }
    }

    private func settle() {
        head.transform = isFocused ? CGAffineTransform(scaleX: RemediaProfileFace.grown, y: RemediaProfileFace.grown) : .identity
        ring.alpha = isFocused ? 1 : 0
    }
}
