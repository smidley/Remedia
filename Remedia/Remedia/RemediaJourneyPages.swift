// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaJourneyPages.swift
//  Remedia
//
//  Journeys on screen. Two pages of Remedia's own. `RemediaJourneysViewController` lists the journeys
//  the library has, as cards, the ones part way through first; the sidebar's Journeys row opens
//  it. `RemediaJourneyViewController` is one journey: a wide picture, its name and sentence, how
//  far along it is, one Play, and its films in a row, in the order they were made.
//
//  Where the journeys are reached from is a switch (`RemediaJourneyPlace`): a row under Movies
//  in the sidebar, which is where it starts, or a row of cards on the Search page.
//
//  The rules are `RemediaJourneys`. Both pages work from the listing of the library the Moods and
//  Genres rows are made of (`RemediaLibraryListing`), so they ask the server nothing of their own.
//

import Combine
import Observation
import UIKit

/// Where the journeys are reached from: a row under Movies in the sidebar, or a row of cards on
/// the Search page. The Apple TV's, not a user's, and not carried by iCloud.
@MainActor
@Observable
final class RemediaJourneyPlace {
    static let shared = RemediaJourneyPlace()
    nonisolated static let key = "remediaJourneysInSidebar"

    /// Settings, Appearance, Journeys in Sidebar. On unless switched off.
    var inSidebar: Bool {
        didSet {
            guard inSidebar != oldValue else { return }
            defaults.set(inSidebar, forKey: Self.key)
            // The Search page at rest gains its row, or loses it, while it stands drawn.
            NotificationCenter.default.post(name: RemediaGenreStore.changedNotification, object: nil)
        }
    }
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        inSidebar = defaults.object(forKey: Self.key) as? Bool ?? true
    }
}

@MainActor
enum RemediaJourneyPages {
    static let icon = "point.topleft.down.to.point.bottomright.curvepath"
    /// The room under a card for its line of words.
    static let captionHeight: CGFloat = 44

    /// The titles the journeys are made of: the listing of the film and TV libraries the sidebar
    /// shows, as the Moods and Genres rows read it, kept ten minutes and dropped at a watch mark.
    static func listed(of server: JellyfinProvider) async throws -> [RemediaNetworkTitle] {
        let shown = try await RemediaNetworkRow.shownLibraries(of: server)
        return try await RemediaLibraryListing.shared.titles(of: server, in: RemediaNetworkCatalog.libraries(shown, of: server))
    }

    /// Off the main actor: a listing runs to thousands of titles.
    @concurrent
    static func paths(from titles: [RemediaNetworkTitle]) async -> [RemediaJourneys.Path] {
        RemediaJourneys.paths(from: titles)
    }

    /// What stands in a list for a journey, and what its card draws: its name over today's picture of
    /// its films, as a mood's card shows one (`RemediaGenreRow.day`), with a tick once every film is
    /// watched. Of a kind nothing plays. A journey whose films other cards took has no picture, and no
    /// other picture stands in: it could be another card's, and no two journey cards show the same picture.
    static func stand(for path: RemediaJourneys.Path) -> MediaItem {
        let picture = RemediaGenres.picture(of: path.pictures, on: RemediaGenreRow.day())
        return MediaItem(
            ref: MediaItemRef(providerID: "remedia-journeys", itemID: path.journey.key),
            kind: .unknown, title: path.journey.name, sortTitle: nil, overview: nil,
            year: nil, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: path.isComplete, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: picture, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    /// A list of the app's wide cards, each with a line of words under it: a grid four across that
    /// scrolls down, or one row that scrolls sideways.
    static func layout(row: Bool) -> UICollectionViewLayout {
        let tile = RemediaShowCard.tile
        let caption = NSCollectionLayoutSupplementaryItem(
            layoutSize: NSCollectionLayoutSize(widthDimension: .absolute(tile.art.width), heightDimension: .absolute(captionHeight)),
            elementKind: RemediaJourneyCaption.kind,
            containerAnchor: NSCollectionLayoutAnchor(edges: [.bottom], absoluteOffset: CGPoint(x: 0, y: captionHeight)))
        let card = NSCollectionLayoutItem(
            layoutSize: NSCollectionLayoutSize(widthDimension: .absolute(tile.frame.width), heightDimension: .absolute(tile.frame.height)),
            supplementaryItems: [caption])
        let across = row ? 1 : RemediaLibraryList.cardsAcross
        let width = tile.frame.width * CGFloat(across) + tile.gap * CGFloat(across - 1)
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(widthDimension: .absolute(width), heightDimension: .absolute(tile.frame.height + captionHeight)),
            repeatingSubitem: card, count: across)
        group.interItemSpacing = .fixed(tile.gap)
        let section = NSCollectionLayoutSection(group: group)
        section.contentInsetsReference = .none
        section.interGroupSpacing = row ? tile.gap : 36
        section.contentInsets = NSDirectionalEdgeInsets(top: 20, leading: tile.leading, bottom: 60, trailing: tile.leading)
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        configuration.scrollDirection = row ? .horizontal : .vertical
        return UICollectionViewCompositionalLayout(section: section, configuration: configuration)
    }

    /// A list for either page, with the app's wide card and the line under it registered.
    static func list(row: Bool) -> UICollectionView {
        let list = RemediaJourneyList(frame: .zero, collectionViewLayout: layout(row: row))
        list.backgroundColor = .clear
        list.clipsToBounds = false
        list.remembersLastFocusedIndexPath = true
        list.translatesAutoresizingMaskIntoConstraints = false
        list.register(RemediaShowCardCell.self, forCellWithReuseIdentifier: RemediaShowCardCell.reuseID)
        list.register(RemediaJourneyCaption.self, forSupplementaryViewOfKind: RemediaJourneyCaption.kind,
                      withReuseIdentifier: RemediaJourneyCaption.kind)
        return list
    }

    static func serif(_ size: CGFloat) -> UIFont {
        let heavy = UIFont.systemFont(ofSize: size, weight: .bold)
        return heavy.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? heavy
    }

    /// Whether nothing stands over `page` in its window: no page of its own over it, and its window
    /// the one the remote is in (Who's Watching is a window of its own).
    static func isInFront(_ page: UIViewController) -> Bool {
        page.presentedViewController == nil && page.viewIfLoaded?.window?.isKeyWindow == true
    }

    /// Tells a page of a watch mark, but of none while a film plays. The player marks a title watched at
    /// its credits while it is still up, and its last watch mark follows its stop (`RemediaServerReads`):
    /// behind a film the library is not read.
    /// Whether a player is on top of, or over, a page. The app's own answer unless a test gives another.
    static var playerUp: (UIViewController?) -> Bool = { RemediaNewTitlesLook.playerIsUp(over: $0) }

    static func watchMarks(over page: UIViewController, _ marked: @escaping () -> Void) -> AnyCancellable {
        let center = NotificationCenter.default
        var playing = false
        return center.publisher(for: .watchStateChanged)
            .merge(with: center.publisher(for: .playbackStarted), center.publisher(for: .playbackStopped))
            .receive(on: DispatchQueue.main)
            .sink { [weak page] note in
                switch note.name {
                case .playbackStarted: playing = true
                case .playbackStopped: playing = false
                default:
                    // A player that went without saying it stopped holds nothing back.
                    if playing, !playerUp(page) { playing = false }
                    if !playing { marked() }
                }
            }
    }
}

/// A list of cards whose remembered place is gone prefers what its delegate prefers, or its first card on
/// screen. Left alone, tvOS has such a list prefer nothing and gives focus to the list itself, so nothing
/// on screen is in focus (the Time Machine's shelf met that: `RemediaTimeShelf`).
private final class RemediaJourneyList: UICollectionView {
    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        let remembered = super.preferredFocusEnvironments
        guard remembered.isEmpty else { return remembered }
        let place = delegate?.indexPathForPreferredFocusedView?(in: self) ?? indexPathsForVisibleItems.min()
        return place.flatMap { cellForItem(at: $0) }.map { [$0] } ?? []
    }
}

/// The line of words under a card: how far along a journey is, or the year a film was made.
final class RemediaJourneyCaption: UICollectionReusableView {
    static let kind = "RemediaJourneyCaption"
    let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        label.font = .systemFont(ofSize: 22, weight: .medium)
        label.textColor = UIColor.white.withAlphaComponent(0.7)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 8),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }
}

// MARK: - Every journey

/// The journeys the library has, as cards: the page the sidebar's Journeys row opens.
@MainActor
final class RemediaJourneysViewController: UIViewController, MenuBackHandling, UICollectionViewDataSource, UICollectionViewDelegate {
    private let server: JellyfinProvider
    private let listed: (JellyfinProvider) async throws -> [RemediaNetworkTitle]
    private let isCurrentUser: () -> Bool
    /// The journeys the page shows: read by tests.
    private(set) var paths: [RemediaJourneys.Path] = []
    private let heading = UILabel()
    /// What the page says when it has no journey to show, over a button that leaves it.
    let message = UILabel()
    let backButton = HeroPillButton()
    private let spinner = UIActivityIndicatorView(style: .large)
    let list = RemediaJourneyPages.list(row: false)
    private var request: Task<Void, Never>?
    private var asks = 0
    private var hearing: AnyCancellable?

    /// The sidebar's Journeys row: the page comes up full screen over the open sidebar, as the Time
    /// Machine does, and Menu leaves it for the row.
    static func open(from sidebar: UIViewController) {
        guard sidebar.presentedViewController == nil, let server = RemediaNetworkStore.signedIn else { return }
        sidebar.present(RemediaJourneysViewController(server: server), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    /// `listed` hands the page the library's titles, and `isCurrentUser` says whether its sign-in is still the
    /// app's. The app's own listing and sign-in unless a test passes others.
    init(server: JellyfinProvider, listed: @escaping (JellyfinProvider) async throws -> [RemediaNetworkTitle] = RemediaJourneyPages.listed,
         isCurrentUser: (() -> Bool)? = nil) {
        self.server = server
        self.listed = listed
        self.isCurrentUser = isCurrentUser ?? { RemediaNetworkStore.signedIn === server }
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    deinit { request?.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.045, blue: 0.075, alpha: 1)
        view.accessibilityIdentifier = "remedia.journeys"
        heading.text = String(localized: "Journeys")
        heading.font = RemediaJourneyPages.serif(72)
        heading.textColor = .white
        message.font = .systemFont(ofSize: 30)
        message.textColor = .lightGray
        message.textAlignment = .center
        message.numberOfLines = 3
        message.isHidden = true
        backButton.title = String(localized: "Back")
        backButton.isHidden = true
        backButton.addAction(UIAction { [weak self] _ in self?.leave() }, for: .primaryActionTriggered)
        list.dataSource = self
        list.delegate = self
        for child in [heading, list, message, backButton, spinner] as [UIView] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        NSLayoutConstraint.activate([
            heading.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: MediaRowMetrics.rowLeading),
            heading.topAnchor.constraint(equalTo: view.topAnchor, constant: 64),
            list.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 16),
            list.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            message.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            message.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -40),
            message.widthAnchor.constraint(lessThanOrEqualToConstant: 1100),
            backButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            backButton.topAnchor.constraint(equalTo: message.bottomAnchor, constant: 36),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        // A film watched from a journey's page changes how far along its card says it is.
        hearing = RemediaJourneyPages.watchMarks(over: self) { [weak self] in self?.load() }
        spinner.startAnimating()
        load()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard checkUser() else { return }
        MenuPressInterceptor.register(self)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        MenuPressInterceptor.resign(self)
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        paths.isEmpty ? (backButton.isHidden ? [] : [backButton]) : [list]
    }

    func handleMenuBack() -> Bool {
        guard RemediaJourneyPages.isInFront(self) else { return false }
        leave()
        return true
    }

    private func leave() {
        asks += 1
        request?.cancel()
        dismiss(animated: !UIAccessibility.isReduceMotionEnabled)
    }

    /// The page is the user's it was opened for: two users of one server are two sign-ins.
    @discardableResult
    private func checkUser() -> Bool {
        guard isCurrentUser() else {
            asks += 1
            request?.cancel()
            // By whoever presented the page, so a film's page or a player over it goes with it: asked of the
            // page itself, UIKit would close only what is over it.
            (presentingViewController ?? self).dismiss(animated: false)
            return false
        }
        return true
    }

    private func load() {
        asks += 1
        let mine = asks
        request?.cancel()
        request = Task { [weak self, server, listed] in
            do {
                let paths = await RemediaJourneyPages.paths(from: try await listed(server))
                guard let self, mine == self.asks, !Task.isCancelled, self.checkUser() else { return }
                self.show(paths, failed: false)
            } catch {
                guard let self, mine == self.asks, !Task.isCancelled else { return }
                // What is on the page stays when a later read fails.
                if self.paths.isEmpty { self.show([], failed: true) }
            }
        }
    }

    private func show(_ every: [RemediaJourneys.Path], failed: Bool) {
        spinner.stopAnimating()
        // The week's set, and every journey the visit has shown: a journey finished from here keeps its card
        // until the page is opened again.
        let week = RemediaJourneys.week(ofDay: RemediaGenreRow.day())
        let keep = RemediaJourneys.shown(every, week: week).union(paths.map(\.journey.key))
        let found = every.filter { keep.contains($0.journey.key) }
        // The order is the visit's: a film watched in a journey that is open over this page does not move
        // its card from under the remote. The same journeys are drawn again in place, so focus comes back
        // to the card it left.
        let places = Dictionary(paths.enumerated().map { ($1.journey.key, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = found.enumerated()
            .sorted { (places[$0.element.journey.key] ?? .max, $0.offset) < (places[$1.element.journey.key] ?? .max, $1.offset) }
            .map(\.element)
        let same = !paths.isEmpty && paths.map(\.journey) == ordered.map(\.journey)
        paths = ordered
        if same {
            for place in list.indexPathsForVisibleItems {
                (list.cellForItem(at: place) as? RemediaShowCardCell)?.configure(item: RemediaJourneyPages.stand(for: paths[place.item]))
                let caption = list.supplementaryView(forElementKind: RemediaJourneyCaption.kind, at: place) as? RemediaJourneyCaption
                caption?.label.text = paths[place.item].progressLine
            }
            return
        }
        list.reloadData()
        message.isHidden = !found.isEmpty
        backButton.isHidden = !found.isEmpty
        message.text = failed ? String(localized: "Check the connection to your server and try again.")
            : String(localized: "No journeys yet. A journey needs four films of one theme, told by their tags on the server.")
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    // MARK: UICollectionView

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { paths.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: RemediaShowCardCell.reuseID, for: indexPath)
        (cell as? RemediaShowCardCell)?.configure(item: RemediaJourneyPages.stand(for: paths[indexPath.item]))
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView {
        let caption = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: RemediaJourneyCaption.kind, for: indexPath)
        (caption as? RemediaJourneyCaption)?.label.text = paths[safe: indexPath.item]?.progressLine
        return caption
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard checkUser(), presentedViewController == nil, let path = paths[safe: indexPath.item] else { return }
        present(RemediaJourneyViewController(server: server, journey: path.journey, path: path, listed: listed, isCurrentUser: isCurrentUser),
                animated: !UIAccessibility.isReduceMotionEnabled)
    }
}

// MARK: - One journey

/// One journey: its picture, its name and sentence, how far along it is, Play, and its films in a row.
@MainActor
final class RemediaJourneyViewController: UIViewController, MenuBackHandling, UICollectionViewDataSource, UICollectionViewDelegate {
    private enum Metrics {
        static let barLength: CGFloat = 300
        static let playWidth: CGFloat = 760
    }

    private let server: JellyfinProvider
    private let journey: RemediaJourney
    private let listed: (JellyfinProvider) async throws -> [RemediaNetworkTitle]
    private let isCurrentUser: () -> Bool
    /// The journey as the page shows it: read by tests.
    private(set) var path: RemediaJourneys.Path?
    /// Starts a film and opens a film's page. The app's own unless a test passes others.
    var play: (MediaItem, _ fromBeginning: Bool, UIViewController) -> Void = { film, fromBeginning, page in
        ProviderPlayer.play(film, fromBeginning: fromBeginning, from: page, onDismiss: nil)
    }
    var openDetail: (MediaItem, UIViewController) -> Void = { film, page in
        let detail = PreviewCarouselViewController(items: [film], selectedIndex: 0, sourceFrame: .zero, sourceTarget: nil,
                                                   standaloneDetail: true, onDismiss: { _ in })
        page.present(detail, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private let backdrop = UIImageView()
    private let side = GradientView(.axial, from: CGPoint(x: 0, y: 0.5), to: CGPoint(x: 1, y: 0.5),
                                    alphas: [0.72, 0.72, 0.6, 0], locations: [0, 0.36, 0.46, 0.72])
    private let floor = GradientView(.axial, from: CGPoint(x: 0.5, y: 0), to: CGPoint(x: 0.5, y: 1),
                                     alphas: [0, 0, 0.6, 0.9, 0.94], locations: [0, 0.3, 0.5, 0.62, 1])
    private let kicker = UILabel()
    private let nameLabel = UILabel()
    private let sentenceLabel = UILabel()
    private let factsLabel = UILabel()
    private let barTrack = UIView()
    private let barFill = UIView()
    private var barWidth: NSLayoutConstraint!
    let progressLabel = UILabel()
    let playButton = HeroPillButton()
    /// What the page says of its films, and how long the bar's fill is: read by tests.
    var facts: String? { factsLabel.text }
    var barLength: CGFloat { barWidth.constant }
    /// The line the films stand on.
    private let rail = UIView()
    let list = RemediaJourneyPages.list(row: true)
    private let spinner = UIActivityIndicatorView(style: .large)
    private var request: Task<Void, Never>?
    private var asks = 0
    private var hearing: AnyCancellable?
    /// The picture the page wants behind it, so one that arrives late for another film is dropped.
    private var wanted: URL?
    private var pictureTask: Task<Void, Never>?
    /// Whether the row has been put where the next film is: once, as the journey first shows.
    private var placed = false

    /// The page of the journey under `key`, for its card on the Search page. nil with no Jellyfin
    /// server signed in, or for a key that is on no list.
    static func page(forKey key: String) -> RemediaJourneyViewController? {
        guard let server = RemediaNetworkStore.signedIn, let journey = RemediaJourneys.journey(key: key) else { return nil }
        return RemediaJourneyViewController(server: server, journey: journey)
    }

    /// `path` is the journey as whoever opens the page has it, drawn at once; without one the page
    /// reads it. `listed` hands the page the library's titles, and `isCurrentUser` says whether its
    /// sign-in is still the app's: the app's own listing and sign-in unless a test passes others.
    init(server: JellyfinProvider, journey: RemediaJourney, path: RemediaJourneys.Path? = nil,
         listed: @escaping (JellyfinProvider) async throws -> [RemediaNetworkTitle] = RemediaJourneyPages.listed,
         isCurrentUser: (() -> Bool)? = nil) {
        self.server = server
        self.isCurrentUser = isCurrentUser ?? { RemediaNetworkStore.signedIn === server }
        self.journey = journey
        self.path = path
        self.listed = listed
        super.init(nibName: nil, bundle: nil)
        // Over the page that opened it, which stays in its window: the Search page takes leaving its
        // window for the tab being left.
        modalPresentationStyle = .overFullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    deinit {
        request?.cancel()
        pictureTask?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.02, green: 0.027, blue: 0.055, alpha: 1)
        view.accessibilityIdentifier = "remedia.journey"
        backdrop.contentMode = .scaleAspectFill
        backdrop.clipsToBounds = true
        kicker.font = .systemFont(ofSize: 20, weight: .semibold)
        kicker.textColor = UIColor.white.withAlphaComponent(0.8)
        kicker.attributedText = NSAttributedString(string: String(localized: "Journey").uppercased(), attributes: [.kern: 6.8])
        nameLabel.font = RemediaJourneyPages.serif(84)
        nameLabel.textColor = .white
        nameLabel.adjustsFontSizeToFitWidth = true
        nameLabel.minimumScaleFactor = 0.6
        nameLabel.text = journey.name
        sentenceLabel.font = .systemFont(ofSize: 29)
        sentenceLabel.textColor = UIColor.white.withAlphaComponent(0.88)
        sentenceLabel.numberOfLines = 2
        sentenceLabel.text = journey.sentence
        factsLabel.font = .systemFont(ofSize: 25, weight: .medium)
        factsLabel.textColor = UIColor.white.withAlphaComponent(0.7)
        barTrack.backgroundColor = UIColor.white.withAlphaComponent(0.26)
        barTrack.layer.cornerRadius = 3
        barTrack.clipsToBounds = true
        barFill.backgroundColor = .white
        barFill.translatesAutoresizingMaskIntoConstraints = false
        barTrack.addSubview(barFill)
        progressLabel.font = .systemFont(ofSize: 22, weight: .medium)
        progressLabel.textColor = UIColor.white.withAlphaComponent(0.8)
        let progressRow = UIStackView(arrangedSubviews: [barTrack, progressLabel])
        progressRow.spacing = 18
        progressRow.alignment = .center
        playButton.iconImage = UIImage(systemName: "play.fill")
        playButton.addAction(UIAction { [weak self] _ in self?.playNext() }, for: .primaryActionTriggered)
        let column = UIStackView(arrangedSubviews: [kicker, nameLabel, sentenceLabel, factsLabel, progressRow, playButton])
        column.axis = .vertical
        column.alignment = .leading
        column.spacing = 14
        column.setCustomSpacing(4, after: kicker)
        column.setCustomSpacing(22, after: factsLabel)
        column.setCustomSpacing(26, after: progressRow)
        rail.backgroundColor = UIColor.white.withAlphaComponent(0.28)
        rail.isUserInteractionEnabled = false
        list.dataSource = self
        list.delegate = self
        for child in [backdrop, side, floor, column, rail, list, spinner] as [UIView] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        barWidth = barFill.widthAnchor.constraint(equalToConstant: 0)
        // Right of Play, so Up from any film of the row lands on Play: tvOS moves focus straight up or not at
        // all, and Play stands over the row's first cards only (seen with the remote: Up from the third card went nowhere).
        let upGuide = UIFocusGuide()
        upGuide.preferredFocusEnvironments = [playButton]
        view.addLayoutGuide(upGuide)
        NSLayoutConstraint.activate([
            upGuide.leadingAnchor.constraint(equalTo: playButton.trailingAnchor),
            upGuide.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            upGuide.topAnchor.constraint(equalTo: playButton.topAnchor),
            upGuide.bottomAnchor.constraint(equalTo: playButton.bottomAnchor),
        ])
        let tile = RemediaShowCard.tile
        let rowHeight = 20 + tile.frame.height + RemediaJourneyPages.captionHeight + 60
        NSLayoutConstraint.activate([
            backdrop.topAnchor.constraint(equalTo: view.topAnchor),
            backdrop.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            backdrop.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            backdrop.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            side.topAnchor.constraint(equalTo: view.topAnchor),
            side.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            side.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            side.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            floor.topAnchor.constraint(equalTo: view.topAnchor),
            floor.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            floor.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            floor.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            column.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: MediaRowMetrics.rowLeading),
            column.topAnchor.constraint(equalTo: view.topAnchor, constant: 110),
            column.widthAnchor.constraint(lessThanOrEqualToConstant: 860),
            barTrack.widthAnchor.constraint(equalToConstant: Metrics.barLength),
            barTrack.heightAnchor.constraint(equalToConstant: 6),
            barFill.leadingAnchor.constraint(equalTo: barTrack.leadingAnchor),
            barFill.topAnchor.constraint(equalTo: barTrack.topAnchor),
            barFill.bottomAnchor.constraint(equalTo: barTrack.bottomAnchor),
            barWidth,
            playButton.widthAnchor.constraint(lessThanOrEqualToConstant: Metrics.playWidth),
            list.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -50),
            list.heightAnchor.constraint(equalToConstant: rowHeight),
            // Behind the cards, at their middle: the line the films stand on.
            rail.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            rail.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            rail.heightAnchor.constraint(equalToConstant: 3),
            rail.centerYAnchor.constraint(equalTo: list.topAnchor, constant: 20 + tile.frame.height / 2),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: list.centerYAnchor),
        ])
        // A film watched from here moves the journey on: the listing is dropped at a watch mark, and read again.
        hearing = RemediaJourneyPages.watchMarks(over: self) { [weak self] in self?.load() }
        // A tap, so it fires as the button is let go and a held Play/Pause still opens Who's Watching.
        let tap = UITapGestureRecognizer(target: self, action: #selector(playPausePressed))
        tap.allowedPressTypes = [NSNumber(value: UIPress.PressType.playPause.rawValue)]
        view.addGestureRecognizer(tap)
        render()
        if path == nil { spinner.startAnimating() }
        load()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard checkUser() else { return }
        MenuPressInterceptor.register(self)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        MenuPressInterceptor.resign(self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        placeRow()
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        path == nil ? [] : [playButton]
    }

    func handleMenuBack() -> Bool {
        guard RemediaJourneyPages.isInFront(self) else { return false }
        leave()
        return true
    }

    private func leave() {
        asks += 1
        request?.cancel()
        dismiss(animated: !UIAccessibility.isReduceMotionEnabled)
    }

    @discardableResult
    private func checkUser() -> Bool {
        guard isCurrentUser() else {
            asks += 1
            request?.cancel()
            // By whoever presented the page, so a film's page or a player over it goes with it: asked of the
            // page itself, UIKit would close only what is over it.
            (presentingViewController ?? self).dismiss(animated: false)
            return false
        }
        return true
    }

    private func load() {
        asks += 1
        let mine = asks
        request?.cancel()
        request = Task { [weak self, server, listed, journey] in
            do {
                let paths = await RemediaJourneyPages.paths(from: try await listed(server))
                guard let self, mine == self.asks, !Task.isCancelled, self.checkUser() else { return }
                // A journey the library no longer has (its films gone, or fewer than a journey takes) has no page.
                // Not from under a film's page: that would close the film's page and leave this one.
                guard let found = paths.first(where: { $0.journey == journey }) else {
                    if self.presentedViewController == nil { self.leave() }
                    return
                }
                let sameFilms = self.path?.stops.map(\.ref) == found.stops.map(\.ref)
                self.path = found
                self.render(redrawingInPlace: sameFilms)
            } catch {
                // What is on the page stays when a read fails; a page with nothing to show leaves.
                guard let self, mine == self.asks, !Task.isCancelled, self.path == nil else { return }
                self.leave()
            }
        }
    }

    /// Draws the journey as `path` has it. The films' cards are drawn again in place, so focus
    /// stays on the film it is on.
    private func render(redrawingInPlace: Bool = false) {
        guard let path else { return }
        spinner.stopAnimating()
        factsLabel.text = path.factsLine
        progressLabel.text = String(localized: "\(path.watched) of \(path.stops.count) watched")
        playButton.title = path.playLabel
        playButton.accessibilityLabel = path.playLabel
        RemediaMotion.fill(barWidth, to: Metrics.barLength * CGFloat(path.watched) / CGFloat(max(path.stops.count, 1)), in: barTrack)
        if redrawingInPlace {
            // The same films with other watch marks: each card on screen is given its film again, so the list
            // keeps its cells and focus stays where it is.
            for place in list.indexPathsForVisibleItems {
                if let film = path.stops[safe: place.item] { (list.cellForItem(at: place) as? RemediaShowCardCell)?.configure(item: film) }
            }
        } else {
            list.reloadData()
        }
        if !isFocusInRow { showPicture(of: path.plays) }
        placeRow()
        if UIFocusSystem.focusSystem(for: view)?.focusedItem == nil {
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
        }
    }

    /// Puts the row where the next film is, once: Down from Play then lands on it.
    private func placeRow() {
        guard !placed, let path, list.bounds.width > 0, list.numberOfItems(inSection: 0) == path.stops.count else { return }
        placed = true
        guard let next = nextIndex, next > 0 else { return }
        list.layoutIfNeeded()
        list.scrollToItem(at: IndexPath(item: next, section: 0), at: .left, animated: false)
    }

    private var nextIndex: Int? {
        guard let path, let next = path.plays else { return nil }
        return path.stops.firstIndex { $0.ref == next.ref }
    }

    private var isFocusInRow: Bool {
        (UIFocusSystem.focusSystem(for: view)?.focusedItem as? UIView)?.isDescendant(of: list) == true
    }

    /// The film in focus, when focus is in the row.
    private var filmInFocus: MediaItem? {
        guard let cell = UIFocusSystem.focusSystem(for: view)?.focusedItem as? UICollectionViewCell,
              let place = list.indexPath(for: cell) else { return nil }
        return path?.stops[safe: place.item]
    }

    /// The wide picture behind the page: of the film in focus, or of the film Play starts.
    private func showPicture(of film: MediaItem?) {
        let url = film.flatMap { $0.artwork.backdrop ?? $0.artwork.thumbnail }
        guard url != wanted else { return }
        wanted = url
        pictureTask?.cancel()
        guard let url else { return set(picture: nil) }
        if let cached = ImageCacheManager.shared.cachedImage(for: url, quality: .full) { return set(picture: cached) }
        pictureTask = Task { [weak self] in
            let image = await ImageCacheManager.shared.image(for: url, quality: .full)
            guard let self, !Task.isCancelled, self.wanted == url else { return }
            self.set(picture: image)
        }
    }

    private func set(picture: UIImage?) {
        RemediaMotion.swap(in: backdrop) { [backdrop] in backdrop.image = picture }
    }

    private func playNext() {
        guard checkUser(), presentedViewController == nil, let path, let film = path.plays else { return }
        // Every film watched: Play starts the journey over, from the first film's beginning.
        // ponytail: how far along is the server's watched marks, so a second time through cannot be followed
        // and Start Over stays on the first film. A round of its own would be kept by the app, for each user.
        play(film, path.next == nil, self)
    }

    @objc private func playPausePressed() {
        guard checkUser(), presentedViewController == nil else { return }
        if let film = filmInFocus { play(film, false, self) } else { playNext() }
    }

    // MARK: UICollectionView

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { path?.stops.count ?? 0 }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: RemediaShowCardCell.reuseID, for: indexPath)
        if let film = path?.stops[safe: indexPath.item] { (cell as? RemediaShowCardCell)?.configure(item: film) }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView {
        let caption = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: RemediaJourneyCaption.kind, for: indexPath)
        (caption as? RemediaJourneyCaption)?.label.text = path?.stops[safe: indexPath.item]?.year.map(String.init)
        return caption
    }

    /// Down from Play lands on the film to watch next, wherever it is in the row.
    func indexPathForPreferredFocusedView(in collectionView: UICollectionView) -> IndexPath? {
        nextIndex.map { IndexPath(item: $0, section: 0) }.flatMap { collectionView.cellForItem(at: $0) == nil ? nil : $0 }
    }

    func collectionView(_ collectionView: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext,
                        with coordinator: UIFocusAnimationCoordinator) {
        if let place = context.nextFocusedIndexPath {
            showPicture(of: path?.stops[safe: place.item])
        } else {
            showPicture(of: path?.plays)
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard checkUser(), presentedViewController == nil, let film = path?.stops[safe: indexPath.item] else { return }
        openDetail(film, self)
    }
}
