// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaShortlistViewController.swift
//  Remedia
//
//  The Shortlist: the titles a viewer set aside, side by side, each with its picture, what it
//  takes and when it would end if it were started now. Reached from the Shortlist bar on Home, which
//  is there only while the list holds a title (`RemediaFunnelEntry`).
//
//  Select plays a title, as it does on the Find something to watch picks, and holding Select offers
//  More Info and Remove, as it does on any tile. A title watched elsewhere leaves by itself
//  (`RemediaShortlist.refresh`), and the page, which hears the list change, draws the rest again.
//  The finish times count from now, so they are written again every half minute.
//
//  The rules, and what is kept, are `RemediaShortlist`'s. This file is the page, and the two places a
//  title is set aside from: the long-press menu and the More list of a title's own page.
//

import UIKit

@MainActor
final class RemediaShortlistViewController: UIViewController, MenuBackHandling {
    private var server: JellyfinProvider
    private var titles: [MediaItem] = []
    private var cards: [(item: MediaItem, view: RemediaFunnelChoiceView)] = []
    private var refreshing: Task<Void, Never>?
    private var clock: Task<Void, Never>?
    private var heard: NSObjectProtocol?

    private let heading = UILabel()
    private let explanation = UILabel()
    private let scroll = UIScrollView()
    private let content = UIStackView()
    private weak var preferred: UIView?

    static let cardWidth: CGFloat = 520
    static let gap: CGFloat = 36

    init(server: JellyfinProvider) {
        self.server = server
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    deinit {
        refreshing?.cancel()
        clock?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.045, blue: 0.075, alpha: 1)
        view.accessibilityIdentifier = "remedia.shortlist"
        heading.text = String(localized: "Shortlist")
        heading.font = .systemFont(ofSize: 48, weight: .bold)
        heading.textColor = .white
        heading.textAlignment = .center
        explanation.text = String(localized: "Hold Select on a title to remove it or see more.")
        explanation.font = .systemFont(ofSize: 26)
        explanation.textColor = .lightGray
        explanation.textAlignment = .center
        explanation.numberOfLines = 2
        scroll.showsHorizontalScrollIndicator = false
        scroll.clipsToBounds = false
        content.axis = .horizontal
        content.spacing = Self.gap
        content.alignment = .fill
        for child in [heading, explanation, scroll] as [UIView] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: safe.topAnchor, constant: 45),
            heading.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 70),
            heading.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -70),
            explanation.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 20),
            explanation.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            explanation.trailingAnchor.constraint(equalTo: heading.trailingAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 25),
            scroll.heightAnchor.constraint(equalToConstant: 500),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            content.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
        ])
        titles = RemediaShortlist.titles()
        build()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard checkUser() else { return }
        MenuPressInterceptor.register(self)
        heard = NotificationCenter.default.addObserver(forName: HomeRowSettings.changedNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        // The finish times count from now: they move on with the clock.
        clock = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                self?.tick()
            }
        }
        // The list may have changed while this page was not listening (behind the player): draw what it is now.
        reload()
        guard !titles.isEmpty else { return close("the list is empty as the page appears") }
        refresh()
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        MenuPressInterceptor.resign(self)
        if let heard { NotificationCenter.default.removeObserver(heard) }
        heard = nil
        clock?.cancel()
        if isBeingDismissed || presentingViewController == nil { refreshing?.cancel() }
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if let preferred { return [preferred] }
        return super.preferredFocusEnvironments
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Up to three cards stand in the middle; more scroll, from the left margin.
        let count = CGFloat(max(cards.count, 1))
        let width = count * Self.cardWidth + (count - 1) * Self.gap
        let inset = max(80, (view.bounds.width - width) / 2)
        if scroll.contentInset.left != inset {
            scroll.contentInset = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
            scroll.contentOffset = CGPoint(x: -inset, y: 0)
        }
    }

    func handleMenuBack() -> Bool {
        guard presentedViewController == nil, viewIfLoaded?.window?.isKeyWindow == true,
              let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem as? UIView,
              focused.isDescendant(of: view) else { return false }
        close("Menu")
        return true
    }

    /// Closes this page, and anything presented over it with it: asked of the page itself, a dismissal
    /// would close only what is over it. The log says why, in words and counts.
    private func close(_ why: String) {
        RemediaShortlist.note("Shortlist page: closed, \(why) (\(titles.count) titles on the page)")
        refreshing?.cancel()
        (presentingViewController ?? self).dismiss(animated: false)
    }

    /// Whether the page is still for whoever is watching. The registry is brought in line again at a read or a
    /// return to the app, and the same user's sign-in is then a new provider object: that is still this user's
    /// page, and it goes on with the new one. Another user, or no sign-in, is not.
    @discardableResult
    private func checkUser() -> Bool {
        guard let now = RemediaNetworkStore.signedIn else {
            close("nobody is signed in")
            return false
        }
        if now === server { return true }
        guard now.id == server.id, now.userID == server.userID else {
            close("another user is watching")
            return false
        }
        server = now
        return true
    }

    // MARK: - What the page shows

    /// The server is asked which titles were watched or are gone; the list it leaves is drawn when it is
    /// written (`reload`).
    private func refresh() {
        refreshing?.cancel()
        refreshing = Task { @MainActor [server] in await RemediaShortlist.refresh(from: server) }
    }

    /// The list changed: draw it again, with focus on the card that took the place of the one in focus. An
    /// empty list closes the page: there is nothing left to show, and the bar on Home goes with it.
    private func reload() {
        guard checkUser() else { return }
        let list = RemediaShortlist.titles()
        guard list != titles else { return }
        let placeInFocus = cards.firstIndex { $0.view.isFocused } ?? 0
        titles = list
        guard !list.isEmpty else { return close("the list is empty after a read") }
        build(focusing: min(placeInFocus, list.count - 1))
    }

    private func build(focusing index: Int = 0) {
        RemediaMotion.swap(in: view) { [self] in
            content.arrangedSubviews.forEach { $0.removeFromSuperview() }
            cards = []
            preferred = nil
            for item in titles {
                let resumes = item.kind == .movie && item.watchProgress != nil
                let card = RemediaFunnelChoiceView(
                    title: item.title, subtitle: line(for: item),
                    picture: item.artwork.backdrop ?? item.artwork.poster,
                    action: resumes ? String(localized: "Resume") : String(localized: "Play"),
                    held: { [weak self] card in self?.offerMenu(for: item, from: card) }) { [weak self] in
                        self?.play(item)
                    }
                card.widthAnchor.constraint(equalToConstant: Self.cardWidth).isActive = true
                content.addArrangedSubview(card)
                cards.append((item, card))
            }
            if cards.indices.contains(index) { preferred = cards[index].view }
            view.setNeedsLayout()
        }
        view.layoutIfNeeded()
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    /// "1 hr 52 min left · Ends at 9:40 PM" for a title with a runtime, counted from where Play would start it,
    /// and what it is for one without (a show, or a film whose server gave no length).
    private func line(for item: MediaItem) -> String {
        if let finish = RemediaShortlist.finishLine(for: item, now: Date()) { return finish }
        let kind = item.kind == .show ? String(localized: "Show") : String(localized: "Movie")
        return item.year.map { "\(kind) · \($0)" } ?? kind
    }

    private func tick() {
        for card in cards { card.view.setSubtitle(line(for: card.item)) }
    }

    // MARK: - What a card does

    private func play(_ item: MediaItem) {
        guard checkUser(), presentedViewController == nil else { return }
        ProviderPlayer.play(item, fromBeginning: false, from: self, onDismiss: { [weak self] in
            // It may be watched now: the server says so, and the list is drawn again from its answer.
            self?.refresh()
            self?.tick()
        })
    }

    private func offerMenu(for item: MediaItem, from card: UIView) {
        guard checkUser(), presentedViewController == nil else { return }
        let more = TileMenuAction(title: "More Info", systemImage: "info.circle") { [weak self] in
            guard let self else { return }
            let page = PreviewCarouselViewController(items: [item], selectedIndex: 0, sourceFrame: .zero, sourceTarget: nil,
                                                     standaloneDetail: true, onDismiss: { _ in })
            self.present(page, animated: !UIAccessibility.isReduceMotionEnabled)
        }
        let remove = TileMenuAction(title: "Remove from Shortlist", systemImage: "bookmark.slash") {
            RemediaShortlist.toggle(item)
        }
        present(TileMenuPopupViewController(sections: [[more, remove]], sourceFrame: card.convert(card.bounds, to: nil)), animated: false)
    }
}

// MARK: - Where a title is set aside from

@MainActor
enum RemediaShortlistMenu {
    /// "Add to Shortlist", or "Remove from Shortlist" for a title that is on it. A film or a show is set aside as it
    /// is; an episode or a season in a result is set aside as its show (`provider` is the server it is of, which is asked
    /// for the show). nil for anything else. The long-press menu and the More list of a title's page offer it, and both
    /// say what a press will do.
    static func action(for item: MediaItem, provider: (any MediaProvider)? = nil) -> TileMenuAction? {
        if let show = RemediaShortlist.showRef(of: item) {
            guard let server = provider as? JellyfinProvider else { return nil }
            let on = RemediaShortlist.contains(show: show)
            return TileMenuAction(title: on ? "Remove from Shortlist" : "Add to Shortlist",
                                  systemImage: on ? "bookmark.slash" : "bookmark") {
                if on { RemediaShortlist.remove(show: show) }
                else { Task { @MainActor in await RemediaShortlist.setAside(show: show, from: server) } }
            }
        }
        guard RemediaShortlist.offers(item) else { return nil }
        let on = RemediaShortlist.contains(item)
        guard on || RemediaShortlist.canAdd(item) else { return nil }
        return TileMenuAction(title: on ? "Remove from Shortlist" : "Add to Shortlist",
                              systemImage: on ? "bookmark.slash" : "bookmark") {
            RemediaShortlist.toggle(item)
        }
    }

    /// A title's page gains a round button, which `RemediaDetailRow` lists behind More as Add to Shortlist or Remove
    /// from Shortlist by the glyph it shows. `make` is the page's own maker of a round button.
    static func addButton(to row: UIStackView, for item: MediaItem, make: (String) -> FocusableActionButton) {
        guard RemediaShortlist.offers(item), RemediaShortlist.contains(item) || RemediaShortlist.canAdd(item) else { return }
        let button = make(glyph(on: RemediaShortlist.contains(item)))
        button.accessibilityLabel = label(on: RemediaShortlist.contains(item))
        button.onPrimaryAction = { [weak button] in
            let on = RemediaShortlist.toggle(item)
            MediaDetailChromeView.setCircleIcon(button, glyph(on: on))
            button?.accessibilityLabel = label(on: on)
        }
        row.addArrangedSubview(button)
    }

    static func glyph(on: Bool) -> String { on ? "bookmark.fill" : "bookmark" }

    private static func label(on: Bool) -> String {
        on ? String(localized: "Remove from Shortlist") : String(localized: "Add to Shortlist")
    }
}
