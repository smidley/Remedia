// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSearchPages.swift
//  Remedia
//
//  The Search tab's page, under tvOS's search keys: Discover's page while nothing is typed, and
//  the search page from two letters on. Search and Discover are one page, top picture and all.
//
//  It stands where the search page stood, as the results page of the search controller in
//  `SearchContainerViewController`, and answers what that file reads on its results page, by the
//  same names. Only the page that shows has its view here. So Discover's page is out of the
//  window while results show, and its top picture, which moves on only in a window, stays put.
//
//  tvOS tells a results page that it appeared once, when the tab first opens, and never again
//  (seen in the simulator, tvOS 27.2). What does happen each time the tab comes and goes is that
//  this page's view joins a window and leaves it. So the two pages are told by that, by hand.
//

import Combine
import UIKit

@MainActor
final class RemediaSearchPages: UIViewController {
    /// The search page: the results, and Recently Searched where there is no Discover.
    let search = HomeViewController(mode: .search)
    /// Discover's page, shown while fewer than two letters are typed. nil with no Jellyfin sign-in.
    private(set) var rest: HomeViewController?
    /// The one of the two whose view is in this page's.
    private(set) var showing: HomeViewController

    /// How long the view is out of every window before the showing page is told it has gone.
    /// While the search controller sets up, tvOS takes the view out and puts it back within 0.35 s.
    static let gone: TimeInterval = 0.5

    /// Behind the keys, over a top picture.
    let blur = RemediaSearchBlur()
    /// The showing page's list, watched for where the blur goes.
    private var watching: [NSKeyValueObservation] = []

    /// The text last typed.
    private var text = ""
    /// The tab was left for another, and has not been back since.
    private var leftTab = false
    /// From the tab's return until focus is in a page of it again: the row focus was last in is
    /// the one he left, and no row for the tab's hand-off to go back to.
    private var forgetsRow = false
    /// The list of the page at rest, while its own memory of the tile that had focus is off.
    private weak var forgetful: UICollectionView?
    /// Whether the showing page was last told that it appeared. A page is never told the same twice running.
    private var told = false
    private var leaving: Task<Void, Never>?
    /// tvOS asked the app for a search (`RemediaSiri`).
    private var asked: AnyCancellable?

    init() {
        rest = RemediaDiscover.page()
        showing = rest ?? search
        super.init(nibName: nil, bundle: nil)
        for page in [search, rest].compactMap({ $0 }) { adopt(page) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Says when it joins a window and when it leaves one.
    private final class Root: UIView {
        var moved: (() -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            moved?()
        }
    }

    override func loadView() {
        let root = Root()
        root.moved = { [weak self] in self?.windowChanged() }
        view = root
    }

    override var shouldAutomaticallyForwardAppearanceMethods: Bool { false }

    override func viewDidLoad() {
        super.viewDidLoad()
        // The first letter reaches the search page while Discover's shows, and a search page whose
        // view was never loaded stops the app on it.
        search.loadViewIfNeeded()
        blur.translatesAutoresizingMaskIntoConstraints = false   // by constraints: they hold whatever its transform
        view.addSubview(blur)
        NSLayoutConstraint.activate([
            blur.topAnchor.constraint(equalTo: view.topAnchor),
            blur.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            blur.heightAnchor.constraint(equalToConstant: RemediaSearchBlur.height),
        ])
        place(showing)
        followList()
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardBack(_:)), name: RemediaProfileGate.gaveTheKeyboardBack, object: nil)
        asked = RemediaSiri.searches.sink { [weak self] in self?.typeWordsAsked() }
    }

    /// What tvOS asked the app to search for (`RemediaSiri`) is typed as if on the keys: the field
    /// says the words, and the results are asked for. Only while the tab is on screen: until then
    /// the words wait, and the shell shows the tab.
    private func typeWordsAsked() {
        guard viewIfLoaded?.window != nil, let words = RemediaSiri.takeWords() else { return }
        updateSearchQuery(words)
        onSearchQueryChangedByController?(words)   // the field, which the tab keeps to what its page says
    }

    /// Who's Watching has gone from over a window, after a PIN or a password was asked on it:
    /// this page's window, when the tab is the one on screen. tvOS has one keyboard. That PIN or
    /// password, in a window of its own, took it from the keys over this page, and tvOS hosts a
    /// keyboard again only when its own host appears: the keys were gone until the tab was left
    /// and come back to (measured, tvOS 27.2; the sidebar's top row did it in builds 16 to 18).
    /// The host is the search controller's other page, so that one is told it went and appeared.
    /// The keys are then back on their letters, with their text.
    @objc private func keyboardBack(_ note: Notification) {
        guard let window = viewIfLoaded?.window, note.object as? UIWindow === window else { return }
        for host in parent?.children ?? [] where host !== self {
            host.beginAppearanceTransition(false, animated: false)
            host.endAppearanceTransition()
            host.beginAppearanceTransition(true, animated: false)
            host.endAppearanceTransition()
        }
    }

    /// The keys have come or gone, or changed their height.
    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        placeBlur()
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] { [showing] }

    // MARK: - What SearchContainerViewController reads on its results page

    var onSearchQueryChangedByController: ((String) -> Void)? {
        get { search.onSearchQueryChangedByController }
        set { search.onSearchQueryChangedByController = newValue }
    }


    func updateSearchQuery(_ raw: String) {
        loadViewIfNeeded()
        text = raw
        // The page first, then the text: the search page puts itself at its top for a new text, and
        // out of the window it has no keys over it to start its first row under.
        show(page(for: raw))
        search.updateSearchQuery(raw)
    }

    func submitSearch() { search.submitSearch() }
    func consumeEngineMovedFocus() -> Bool { showing.consumeEngineMovedFocus() }
    var focusedSectionForHandoff: Int? { showing.focusedSectionForHandoff }
    var lastFocusedSection: Int? { forgetsRow ? nil : showing.lastFocusedSection }
    func focusRow(_ target: Int) -> Bool { showing.focusRow(target) }
    func aimFocusAtTopRow() { showing.aimFocusAtTopRow() }

    /// The tab's hand-off animates its page to the top while it opens the keys again, counting on
    /// focus having left the list. With Search chosen in the sidebar from a row far down of the
    /// page at rest it had not: tvOS took the row passing by, and the page stopped one row up
    /// (seen in the simulator). So the page at rest goes there at once, as when the tab comes back.
    func animateToContentTop() {
        if showing === rest { restAtTop() } else { showing.animateToContentTop() }
    }

    /// The tab is being left for another (`SearchContainerViewController.viewWillDisappear`). It
    /// comes back as it opens, on its keys, and they are on screen only at the page's top: so
    /// once it is back, the page at rest is put there. Not said while a title's page or the
    /// player covers the tab: under those he keeps his place.
    ///
    /// The shell also takes the tab off and puts it back once as it first opens: SwiftUI's
    /// round trip of the sidebar's choice selects the tab before for a moment (seen in the
    /// simulator). The page is at its top then, so putting it there changes nothing.
    func tabLeft() { leftTab = true }

    /// Focus is in a page of the tab again: the row it is in is the one the tab's hand-off reads,
    /// and the list remembers its tile again, as `HomeViewController` has its grid do after a
    /// letter jump.
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        guard context.nextFocusedView?.isDescendant(of: view) == true else { return }
        forgetsRow = false
        forgetful?.remembersLastFocusedIndexPath = true
        forgetful = nil
    }

    /// Puts the page at rest back at its top with focus outside it, as it opens, where the keys
    /// the tab opens on are on screen. Three things would take him back to the row he left: the
    /// page's scroll; the row the tab's hand-off reads for an Up press; and the list's own memory
    /// of the tile that had focus. The list keeps that tile's row alive off the screen and sends
    /// the next move into the list there, scrolling back to it (seen in the simulator: Down from
    /// the keys landed on the row he had left). Switching the memory off and on again does not
    /// empty it, so it stays off until focus is in the page (`didUpdateFocus`).
    private func restAtTop() {
        guard let rest else { return }
        rest.aimFocusAtTopRow()
        if let list = rest.contentScrollView(for: .top) as? UICollectionView, list.remembersLastFocusedIndexPath {
            list.remembersLastFocusedIndexPath = false
            forgetful = list
        }
        forgetsRow = true
    }

    /// The top picture is drawn behind the keys, from the top of the screen, so tvOS takes the
    /// page to lie above them as well as under them: Up on the keys went to Play (seen in the
    /// simulator). The page is under the keys, and no move up enters it. tvOS asks this of its
    /// own moves only: a move the tab's hand-off asks for is not put to the page.
    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        let entersPage = context.nextFocusedView?.isDescendant(of: view) == true
            && context.previouslyFocusedView?.isDescendant(of: view) != true
        return Self.takesFocus(movingUp: context.focusHeading.contains(.up), intoThePage: entersPage)
            && super.shouldUpdateFocus(in: context)
    }

    static func takesFocus(movingUp: Bool, intoThePage: Bool) -> Bool { !(movingUp && intoThePage) }

    /// The search page cannot be trusted to scroll itself to the row in focus. Discover's
    /// page does (seen in the simulator), and this call would move it a second time.
    func revealFocusedRowIfNeeded() {
        if showing === search { search.revealFocusedRowIfNeeded() }
    }

    // MARK: - The two pages

    private func page(for text: String) -> HomeViewController {
        let letters = text.trimmingCharacters(in: .whitespacesAndNewlines).count
        return letters >= HomeViewController.searchMinQueryLength ? search : rest ?? search
    }

    private func adopt(_ page: HomeViewController) {
        addChild(page)
        page.didMove(toParent: self)
    }

    /// In a window the page is laid out at once, as a page made a window's root is. Its list has to
    /// have drawn the rows it holds before they change: a list that learns of fewer rows before its
    /// first layout stops the app (UIKit: "Invalid section definition").
    private func place(_ page: HomeViewController) {
        page.view.frame = view.bounds
        page.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.insertSubview(page.view, belowSubview: blur)
        if view.window != nil { page.view.layoutIfNeeded() }
    }

    /// tvOS moves its keys by the scroll view its results page names, and the blur goes where
    /// that list is scrolled to.
    private func followList() {
        let list = showing.contentScrollView(for: .top)
        setContentScrollView(list, for: .top)
        watching = list.map { list in
            [list.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.placeBlur() } },
             list.observe(\.contentInset) { [weak self] _, _ in MainActor.assumeIsolated { self?.placeBlur() } }]
        } ?? []
        placeBlur()
    }

    /// The blur shows over Discover's top picture, which its list has no room over
    /// (`RemediaDiscover.topInset`), and goes up with the keys as the page scrolls. Once the keys
    /// are off the screen it is gone: its foot would be a faint band along the top.
    private func placeBlur() {
        guard isViewLoaded, showing === rest, let list = rest?.contentScrollView(for: .top), list.contentInset.top == 0 else {
            blur.isHidden = true
            return
        }
        let keys = view.safeAreaInsets.top
        let scrolled = min(max(list.contentOffset.y, 0), keys)
        blur.transform = CGAffineTransform(translationX: 0, y: -scrolled)
        blur.isHidden = scrolled >= keys
    }

    /// Puts `page` where the showing one is. On screen, the one that goes is told it has gone and
    /// the one that comes that it appeared, so each stops and starts as it does on a tab of its own.
    private func show(_ page: HomeViewController) {
        guard page !== showing else { return }
        if told { showing.beginAppearanceTransition(false, animated: false) }
        showing.view.removeFromSuperview()
        if told { showing.endAppearanceTransition() }
        showing = page
        if told { page.beginAppearanceTransition(true, animated: false) }
        place(page)
        if told {
            // Back from the results is no return to the tab: Discover's page asks the server nothing.
            RemediaDiscover.quietReturn = page === rest
            page.endAppearanceTransition()
            RemediaDiscover.quietReturn = false
        }
        followList()
    }

    /// Tells the showing page that it appeared, or that it has gone.
    private func tell(appeared: Bool) {
        guard appeared != told else { return }
        told = appeared
        showing.beginAppearanceTransition(appeared, animated: false)
        showing.endAppearanceTransition()
    }

    private func windowChanged() {
        leaving?.cancel()
        leaving = nil
        guard view.window != nil else {
            leaving = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Self.gone))
                guard !Task.isCancelled else { return }
                self?.tell(appeared: false)
            }
            return
        }
        // The shell builds the tab once and keeps it: a Jellyfin sign-in may have come or gone since.
        if rest == nil, let page = RemediaDiscover.page() {
            adopt(page)
            rest = page
        } else if let old = rest, !RemediaDiscover.isOffered {
            rest = nil
            show(search)
            old.willMove(toParent: nil)
            old.removeFromParent()
        }
        show(page(for: text))
        showing.view.layoutIfNeeded()   // see `place`: the page may have been put here before there was a window
        if leftTab {
            leftTab = false
            if showing === rest { restAtTop() }
        }
        tell(appeared: true)
        typeWordsAsked()
    }
}

/// The soft blur behind tvOS's search keys, over Discover's top picture,
/// so the letters are easier to read over a busy picture. tvOS's own dark
/// blur, whole behind the keys and fading out under them.
final class RemediaSearchBlur: UIView {
    static let height: CGFloat = 330
    /// How far down it is whole. From there it fades out, to nothing at its foot.
    static let whole = 0.62

    private final class Fade: UIView {
        override class var layerClass: AnyClass { CAGradientLayer.self }
    }

    private let glass = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let fade = Fade()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        addSubview(glass)
        let gradient = fade.layer as! CAGradientLayer
        gradient.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        gradient.locations = [0, NSNumber(value: Self.whole), 1]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The mask is the blur's own. UIKit's documentation says a mask on a view above a visual
    /// effect view makes the effect fail, and that the effect view masks with a copy of the view
    /// it is given: so the mask is sized first and given again each time the blur's size is
    /// known. Sized while the view had no width, it hid the blur altogether (seen in the simulator).
    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        fade.frame = glass.bounds
        glass.mask = fade
    }
}
