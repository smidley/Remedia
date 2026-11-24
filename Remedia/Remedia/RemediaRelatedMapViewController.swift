// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaRelatedMapViewController.swift
//  Remedia
//
//  The related map. One film or show in the middle, up to six related titles round it, each joined
//  to it by a line with the word for why it is there; on the left, the name, facts and plot of the
//  title in focus. Select on a related title makes it the middle, Select on the middle opens its
//  page, Play/Pause plays the title in focus, and Menu goes back one title and then closes the map.
//  Home, a button under the middle, leaves the map for the Home screen from any title. The moves
//  between titles are smooth animations.
//
//  The rules are `RemediaRelatedMap` (`RemediaCore/Remedia/`). Nothing here outlives the page.
//

import Combine
import UIKit

@MainActor
final class RemediaRelatedMapViewController: UIViewController, MenuBackHandling {
    typealias Loaded = RemediaRelatedMap.Loaded

    /// A related title on the page: its poster, its line and why it is there.
    struct Placed {
        let tile: RemediaRelatedMapTile
        let link: RemediaRelatedMapLink
        let why: RemediaRelatedMap.Why
    }

    /// Where the middle's poster stands, on tvOS's 1920 by 1080 screen.
    static let middleFrame = CGRect(x: 950, y: 250, width: 386, height: 579)
    /// Where the related titles stand, in the order they are filled (the two beside the middle first,
    /// so two titles are a pair and not a corner), and how far down the middle's edge each one's line ends.
    static let slots: [(frame: CGRect, end: CGFloat)] = [
        (CGRect(x: 500, y: 390, width: 200, height: 300), 0.5), (CGRect(x: 1586, y: 390, width: 200, height: 300), 0.5),
        (CGRect(x: 560, y: 60, width: 200, height: 300), 0.22), (CGRect(x: 1526, y: 60, width: 200, height: 300), 0.22),
        (CGRect(x: 560, y: 720, width: 200, height: 300), 0.78), (CGRect(x: 1526, y: 720, width: 200, height: 300), 0.78)
    ]

    private let load: (MediaItem) async throws -> Loaded
    private let isCurrentUser: () -> Bool
    private let returnsToPage: Bool
    /// The titles that have been the middle, the one that is now last. Menu goes back along it.
    private(set) var trail: [MediaItem]
    /// What the server said of each title that was the middle, for this visit only.
    private var kept: [MediaItemRef: Loaded] = [:]
    private(set) var middle: RemediaRelatedMapTile
    private(set) var around: [Placed] = []
    let words = RemediaRelatedMapWords()
    private let links = UIView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private var request: Task<Void, Never>?
    private var generation = 0
    private var note: String?
    private weak var inFocus: RemediaRelatedMapTile?
    /// Left and Right from the middle lead to the title beside it. Left to itself, tvOS takes the upper
    /// one, which stands nearer the middle (seen in a walk). On only while the middle is in focus, so a
    /// move from a related title towards the middle still reaches the middle.
    let beside = [UIFocusGuide(), UIFocusGuide()]
    /// Home: one press leaves the map for the Home screen, where Menu takes a press for each title of
    /// the trail. It stands under the middle, where Down from the middle finds it, over no poster's
    /// frame, and focus never starts on it.
    private(set) lazy var home: PopupPillButton = PopupPillButton(title: String(localized: "Home"), destructive: false) { [weak self] in
        self?.goHome()
    }
    /// Down from the foot of a column of related titles leads to Home: nothing stands under a lower poster
    /// for tvOS to find. On only while a related title is in focus.
    let below = [UIFocusGuide(), UIFocusGuide()]
    /// Tells the shell that Home was asked for (`TVSidebarView`): whatever is open over it closes, and it
    /// shows its Home tab.
    static let homeAsked = PassthroughSubject<Void, Never>()
    private var hasAppeared = false
    /// UIKit has told the page that it is on screen (for tests, which act only after that).
    private(set) var didAppear = false
    private var isLeaving = false

    /// `returnsToPage`: the map was opened from `start`'s own page, so Select on `start` in the middle
    /// closes the map back onto that page. `isCurrentUser` says whether the sign-in the map was opened
    /// under is still the app's.
    init(start: MediaItem, returnsToPage: Bool, load: @escaping (MediaItem) async throws -> Loaded,
         isCurrentUser: @escaping () -> Bool) {
        self.load = load
        self.isCurrentUser = isCurrentUser
        self.returnsToPage = returnsToPage
        trail = [start]
        middle = RemediaRelatedMapTile(item: start)
        super.init(nibName: nil, bundle: nil)
        // Over the page it was opened from, which shows through as the map comes and goes. In its
        // place, whatever lay under that page (Home) showed through the map's first frames.
        modalPresentationStyle = .overFullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    deinit { request?.cancel() }

    // MARK: - The way in

    static let glyph = "point.3.connected.trianglepath.dotted"

    /// A film or a show of a Jellyfin server has a map.
    static func isOffered(for item: MediaItem) -> Bool {
        (item.kind == .movie || item.kind == .show)
            && MediaProviderRegistry.shared.provider(for: item.ref.providerID)?.kind == .jellyfin
    }

    /// The title page's row gains a round button for the map, which `RemediaDetailRow` lists behind More
    /// as Explore Related. `make` is the page's own maker of a round button.
    static func addButton(to row: UIStackView, for item: MediaItem, make: (String) -> FocusableActionButton,
                          host: @escaping () -> UIViewController?) {
        guard isOffered(for: item) else { return }
        let button = make(glyph)
        button.accessibilityLabel = String(localized: "Explore Related")
        button.onPrimaryAction = {
            guard let host = host() else { return }
            open(for: item, from: host)
        }
        row.addArrangedSubview(button)
    }

    static func open(for item: MediaItem, from host: UIViewController) {
        guard isOffered(for: item), let server = MediaProviderRegistry.shared.provider(for: item.ref.providerID) else { return }
        let map = RemediaRelatedMapViewController(start: item, returnsToPage: true, load: { title in
            try await RemediaRelatedMap.load(around: title, from: server)
        }, isCurrentUser: {
            // Each sign-in is a provider of its own: two users of one server have one id.
            RemediaLinks.isSameSignIn(server, MediaProviderRegistry.shared.provider(for: item.ref.providerID))
        })
        host.topmostPresented.present(map, animated: false)
    }

    // MARK: - The page

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.024, green: 0.027, blue: 0.059, alpha: 1)
        view.accessibilityIdentifier = "remedia.relatedMap"
        // A soft light behind the middle, as in the mockup.
        let glow = CAGradientLayer()
        glow.type = .radial
        glow.colors = [UIColor(red: 0.133, green: 0.102, blue: 0.267, alpha: 1).cgColor,
                       UIColor(red: 0.043, green: 0.051, blue: 0.11, alpha: 1).cgColor, view.backgroundColor!.cgColor]
        glow.locations = [0, 0.6, 1]
        glow.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        glow.startPoint = CGPoint(x: Self.middleFrame.midX / 1920, y: 0.5)
        glow.endPoint = CGPoint(x: (Self.middleFrame.midX + 900) / 1920, y: 0.5 + 700 / 1080)
        view.layer.addSublayer(glow)

        // The lines go under every poster: a view over a poster would keep focus from it.
        links.frame = glow.frame
        links.isUserInteractionEnabled = false
        view.addSubview(links)
        words.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(words)
        spinner.center = CGPoint(x: Self.middleFrame.midX, y: Self.middleFrame.maxY + 70)
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            words.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 80),
            words.widthAnchor.constraint(equalToConstant: 380),
            words.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            words.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor, constant: -120)
        ])
        // Each guide fills the room between the middle and the nearest poster on its side.
        let inner = (left: Self.slots.map(\.frame.maxX).filter { $0 < Self.middleFrame.minX }.max() ?? 0,
                     right: Self.slots.map(\.frame.minX).filter { $0 > Self.middleFrame.maxX }.min() ?? 1920)
        for (guide, slot) in zip(beside, Self.slots) {
            view.addLayoutGuide(guide)
            let left = slot.frame.midX < Self.middleFrame.midX
            let from = left ? inner.left + 20 : Self.middleFrame.maxX + 10
            let to = left ? Self.middleFrame.minX - 10 : inner.right - 20
            NSLayoutConstraint.activate([
                guide.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: from),
                guide.widthAnchor.constraint(equalToConstant: to - from),
                guide.topAnchor.constraint(equalTo: view.topAnchor, constant: Self.middleFrame.minY),
                guide.heightAnchor.constraint(equalToConstant: Self.middleFrame.height)
            ])
        }
        // Home stands under the middle, its foot level with the lower posters' foot, clear of every poster
        // in focus. It goes on after the lines' view: a view over the button would keep focus from it.
        let foot = Self.slots.map(\.frame.maxY).max() ?? Self.middleFrame.maxY
        home.isAccessibilityElement = true
        home.accessibilityTraits = .button
        home.accessibilityLabel = String(localized: "Home")
        view.addSubview(home)
        NSLayoutConstraint.activate([
            home.centerXAnchor.constraint(equalTo: view.leadingAnchor, constant: Self.middleFrame.midX),
            home.bottomAnchor.constraint(equalTo: view.topAnchor, constant: foot)
        ])
        // Each guide lies under a lower poster's place, clear of that poster in focus. With no poster
        // there, the title beside the middle is the one over it.
        for (guide, slot) in zip(below, Self.slots.suffix(2)) {
            view.addLayoutGuide(guide)
            guide.preferredFocusEnvironments = [home]
            NSLayoutConstraint.activate([
                guide.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: slot.frame.minX),
                guide.widthAnchor.constraint(equalToConstant: slot.frame.width),
                guide.topAnchor.constraint(equalTo: view.topAnchor, constant: slot.frame.maxY + 20),
                guide.heightAnchor.constraint(equalToConstant: 20)
            ])
        }
        wire(middle)
        middle.isMiddle = true
        middle.frame = Self.middleFrame
        view.addSubview(middle)
        show(middle.item, moving: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // The map is put up at once, and comes in by itself.
        guard !hasAppeared else { return }
        hasAppeared = true
        view.alpha = 0
        RemediaMotion.animate { [self] in view.alpha = 1 }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard checkUser() else { return }
        MenuPressInterceptor.register(self)
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        didAppear = true
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        MenuPressInterceptor.resign(self)
        if isBeingDismissed || presentingViewController == nil {
            generation += 1
            request?.cancel()
        }
    }

    /// The title focus was on, while it is still on the page (coming back from the player); else the middle.
    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if let inFocus, around.contains(where: { $0.tile === inFocus }) { return [inFocus] }
        return [middle]
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        focused(context.nextFocusedView as? RemediaRelatedMapTile)
    }

    /// Focus is on `tile`: the words on the left become that title's, and its line is lit.
    func focused(_ tile: RemediaRelatedMapTile?) {
        inFocus = tile
        describe()
    }

    func handleMenuBack() -> Bool {
        guard presentedViewController == nil, viewIfLoaded?.window?.isKeyWindow == true,
              let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem as? UIView,
              focused.isDescendant(of: view) else { return false }
        if !isLeaving { back() }
        return true
    }

    /// Menu: the title that was the middle before, and from the first title the page the map came from.
    func back() {
        guard checkUser() else { return }
        guard trail.count > 1 else { return close() }
        trail.removeLast()
        let item = trail[trail.count - 1]
        show(item, moving: around.first { $0.tile.item.ref == item.ref }?.tile)
    }

    /// Home: from wherever the trail has got to, the map leaves with everything it was opened over, and
    /// the app shows its Home tab. The shell does both (`TVSidebarView`), the way a link replaces what is
    /// open. Not as a sign-in that has gone, when the map leaves as at any other press, nor from a map on
    /// its way out.
    func goHome() {
        guard !isLeaving, checkUser() else { return }
        Self.homeAsked.send()
    }

    /// The map leaves, with whatever is open over it: asked to dismiss, a page with another over it
    /// dismisses only that one. It fades out, onto the page it came from, unless it has to go `atOnce`.
    private func close(atOnce: Bool = false) {
        generation += 1
        request?.cancel()
        guard !isLeaving || atOnce else { return }
        isLeaving = true
        let presenter = presentingViewController ?? self
        guard !atOnce, presentedViewController == nil else { return presenter.dismiss(animated: false) }
        RemediaMotion.animate(RemediaMotion.quick, { [self] in view.alpha = 0 },
                              done: { presenter.dismiss(animated: false) })
    }

    /// The titles are what the server lists for whoever opened the map. With another sign-in the map
    /// leaves, and an answer that was on its way is not drawn.
    @discardableResult
    private func checkUser() -> Bool {
        guard isCurrentUser() else {
            around.forEach { $0.tile.removeFromSuperview(); $0.link.removeFromSuperview() }
            around = []
            kept = [:]
            close(atOnce: true)
            return false
        }
        return true
    }

    // MARK: - A title in the middle

    private func wire(_ tile: RemediaRelatedMapTile) {
        tile.onSelect = { [weak self, weak tile] in
            guard let self, let tile else { return }
            self.chose(tile)
        }
        tile.onPlay = { [weak self, weak tile] in
            guard let self, let tile, !self.isLeaving, self.checkUser(), self.presentedViewController == nil else { return }
            ProviderPlayer.play(tile.item, fromBeginning: false, from: self, onDismiss: nil)
        }
    }

    /// Select: a related title becomes the middle, and the middle opens its page.
    func chose(_ tile: RemediaRelatedMapTile) {
        guard !isLeaving, checkUser(), presentedViewController == nil else { return }
        if tile === middle {
            // Opened from this title's own page, the map closes back onto it, however far the trail
            // has gone: a second copy of the page over the map would be a longer way to the same place.
            if returnsToPage, tile.item.ref == trail[0].ref { return close() }
            let page = PreviewCarouselViewController(items: [kept[tile.item.ref]?.detail.item ?? tile.item], selectedIndex: 0,
                                                     sourceFrame: .zero, sourceTarget: nil, standaloneDetail: true,
                                                     onDismiss: { _ in })
            present(page, animated: !UIAccessibility.isReduceMotionEnabled)
        } else if around.contains(where: { $0.tile === tile }) {
            trail.append(tile.item)
            show(tile.item, moving: tile)
        }
    }

    /// Makes `item` the middle. `chosen` is its poster when it is on the page already, which glides to
    /// the middle; otherwise the middle's poster gives way to a new one. What stood round the old
    /// middle leaves, and `item`'s own related titles are placed when the server has said them.
    private func show(_ item: MediaItem, moving chosen: RemediaRelatedMapTile?) {
        generation += 1
        let asked = generation
        request?.cancel()
        spinner.stopAnimating()
        note = nil

        let old = middle
        let next: RemediaRelatedMapTile
        if let chosen {
            next = chosen
        } else if old.item.ref == item.ref {
            next = old
        } else {
            next = RemediaRelatedMapTile(item: item)
            wire(next)
            next.frame = Self.middleFrame
            next.alpha = 0
            view.addSubview(next)
        }
        var leaving: [UIView] = around.map { $0.link }
        leaving += around.map { $0.tile }.filter { $0 !== next } as [UIView]
        if old !== next { leaving.append(old) }
        around = []
        // A poster that is leaving takes no press and no focus.
        leaving.forEach { $0.isUserInteractionEnabled = false }
        middle = next
        view.bringSubviewToFront(next)
        RemediaMotion.animate {
            next.alpha = 1
            next.isMiddle = true
            next.bounds.size = Self.middleFrame.size
            next.center = CGPoint(x: Self.middleFrame.midX, y: Self.middleFrame.midY)
            next.layoutIfNeeded()
        }
        next.accessibilityLabel = item.title
        // Focus stays on a poster that moved, and goes to the middle from one that is leaving, before
        // that one is taken off the page: with Reduce Motion on it is taken off at once.
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
        RemediaMotion.animate(RemediaMotion.quick, { leaving.forEach { $0.alpha = 0 } },
                              done: { leaving.forEach { $0.removeFromSuperview() } })
        describe()

        if let loaded = kept[item.ref] { return place(loaded) }
        spinner.startAnimating()
        request = Task { @MainActor [weak self, load] in
            do {
                let loaded = try await load(item)
                guard let self, !Task.isCancelled, asked == self.generation, self.checkUser() else { return }
                self.kept[item.ref] = loaded
                self.place(loaded)
            } catch {
                guard let self, !Task.isCancelled, asked == self.generation, self.checkUser() else { return }
                self.spinner.stopAnimating()
                self.note = String(localized: "Couldn't load related titles.")
                self.describe()
            }
        }
    }

    /// The middle's related titles come out from behind it, each to its place.
    private func place(_ loaded: Loaded) {
        spinner.stopAnimating()
        let home = CGPoint(x: Self.middleFrame.midX, y: Self.middleFrame.midY)
        for (neighbour, slot) in zip(loaded.neighbours, Self.slots) {
            let tile = RemediaRelatedMapTile(item: neighbour.item)
            wire(tile)
            tile.accessibilityLabel = "\(neighbour.item.title), \(neighbour.why.sentence)"
            tile.bounds.size = CGSize(width: slot.frame.width * 0.6, height: slot.frame.height * 0.6)
            tile.center = home
            tile.alpha = 0
            view.insertSubview(tile, belowSubview: middle)
            let link = RemediaRelatedMapLink(from: slot.frame, to: Self.middleFrame, end: slot.end,
                                             word: neighbour.why.word, in: links.bounds)
            link.alpha = 0
            links.addSubview(link)
            around.append(Placed(tile: tile, link: link, why: neighbour.why))
        }
        let placed = around
        RemediaMotion.animate {
            for (entry, slot) in zip(placed, Self.slots) {
                entry.tile.bounds.size = slot.frame.size
                entry.tile.center = CGPoint(x: slot.frame.midX, y: slot.frame.midY)
                entry.tile.alpha = 1
                entry.tile.layoutIfNeeded()
                entry.link.alpha = 1
            }
        }
        note = loaded.neighbours.isEmpty ? String(localized: "Nothing related yet.") : nil
        describe()
    }

    /// The words on the left are the title's in focus, and its line is lit.
    private func describe() {
        let focused = around.first { $0.tile === inFocus }
        RemediaMotion.swap(in: words) { [self] in
            if let focused {
                words.show(over: focused.why.sentence, item: focused.tile.item)
                words.say(nil)
            } else {
                words.show(over: String(localized: "Explore"), item: kept[middle.item.ref]?.detail.item ?? middle.item)
                words.say(note)
            }
        }
        let placed = around
        RemediaMotion.animate(RemediaMotion.quick) { placed.forEach { $0.link.light($0.tile === focused?.tile) } }
        for (index, guide) in beside.enumerated() {
            guide.preferredFocusEnvironments = around.indices.contains(index) ? [around[index].tile] : []
            guide.isEnabled = inFocus === middle && around.indices.contains(index)
        }
        // From the middle Home is tvOS's own move, and from Home nothing leads back to it.
        below.forEach { $0.isEnabled = focused != nil }
    }
}
