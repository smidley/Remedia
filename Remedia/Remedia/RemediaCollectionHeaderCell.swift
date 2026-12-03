// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCollectionHeaderCell.swift
//  Remedia
//
//  The top of a collection's page (`RemediaCollection` has its rules): the word Collection,
//  the collection's name or logo, a line of facts, its description, how far through it you are,
//  and Play and Shuffle. It stands on the page's picture, which is the page's own
//  `HeroBackdropView`. The buttons, the age-rating badge and the type sizes are the hero's, so
//  the top of this page reads as the top of Home does.
//
//  At the upper right is the logo of the title in focus, where the collection's poster once stood.
//  While a button has focus no poster is highlighted, and it is the title Play starts. A title
//  with no logo has its name there in letters, as the hero has.
//

import UIKit

@MainActor
final class RemediaCollectionHeaderCell: UICollectionViewCell {
    static let reuseID = "remedia.collection.header"

    var onPlay: (() -> Void)?
    var onShuffle: (() -> Void)?

    private enum Metrics {
        /// From the top of the screen to the first line, and from the buttons to the cell's end.
        static let top: CGFloat = 80
        static let bottom: CGFloat = 44
        static let barLength: CGFloat = 300
        static let descriptionWidth: CGFloat = 780
        /// A logo is as tall as the name's line and no wider than this.
        static let logoWidth: CGFloat = 520
        /// The room at the upper right for the title in focus: as much as Home's hero gives a logo.
        static let titleRoom = CGSize(width: 520, height: 180)
        /// Between the text and that room.
        static let roomGap: CGFloat = 40
        /// The header's least height. It is what a poster at the right gave it (80 + 390 + 24), so
        /// the rows are where they were.
        static let height: CGFloat = 494
        /// Play at its widest: room for a title of some thirty letters with its time left. What is
        /// longer is shortened before the button has it (`fitsPlay`).
        static let playWidth: CGFloat = 880
    }

    private let column = UIStackView()
    private let kicker = UILabel()
    private let nameLabel = UILabel()
    private let logoView = UIImageView()
    /// The name's line. The logo lies in it, so nothing under it moves when a logo arrives.
    private let nameRoom = UIView()
    private let factsLabel = UILabel()
    private let ratingBadge = HeroRatingBadgeView()
    private let factsRow = UIStackView()
    private let descriptionLabel = UILabel()
    private let barTrack = UIView()
    private let barFill = UIView()
    private let progressLabel = UILabel()
    private let progressRow = UIStackView()
    private let playButton = HeroPillButton()
    private let shuffleButton = HeroCircleButton()
    private let buttonRow = UIStackView()
    /// The title in focus: its logo, or its name in letters.
    private let titleRoom = UIView()
    /// Holds the logo and the name, so each of the two halos has a layer.
    private let titleInk = UIView()
    private let titleLogo = UIImageView()
    private let titleName = UILabel()
    /// Right of the buttons, so Up from any poster of the first row lands on Play.
    private let upGuide = UIFocusGuide()

    private var barWidth: NSLayoutConstraint!
    private var logoShape: NSLayoutConstraint?

    private var share: CGFloat?
    private var logoURL: URL?
    private var logoTask: Task<Void, Never>?
    private var members: [MediaItem] = []
    /// The title whose mark is wanted at the upper right, shown or still on its way.
    private var wanted: Wanted?
    private var titleTask: Task<Void, Never>?
    /// When the corner last took another title.
    private var lastMove: CFTimeInterval = 0

    private struct Wanted: Equatable {
        let logo: URL?
        let name: String
    }

    /// What stands at the upper right for the title in focus.
    enum TitleMark: Equatable {
        case logo(URL)
        case name(String)
    }

    static let titleRoomID = "remedia.collection.title-in-focus"
    /// What is drawn at the upper right now: read by tests.
    private(set) var titleMark: TitleMark?
    /// The time, for telling focus at rest from focus running. A test keeps its own.
    var clock: () -> CFTimeInterval = CACurrentMediaTime
    /// Fetches a logo, sized as the app's cards ask for one. A test answers in its place.
    var loadLogo: @MainActor (URL) async -> UIImage? = { await ImageCacheManager.shared.image(for: $0) }

    /// Whether Play has room for `words` on its one line: the pill at its widest, less its
    /// padding, its glyph and the gap after it. `RemediaCollection.playTitle` shortens to this.
    static func fitsPlay(_ words: String) -> Bool {
        let room = Metrics.playWidth - 2 * HeroPillButton.sidePadding - 24 - HeroPillButton.iconGap
        return ceil((words as NSString).size(withAttributes: [.font: HeroPillButton.titleFont]).width) <= room
    }

    /// What Play says, whether Shuffle and the logo show, and the bar's fill: read by tests.
    var playTitle: String { playButton.title }
    var showsShuffle: Bool { !shuffleButton.isHidden }
    var showsLogo: Bool { !logoView.isHidden }
    var barShare: CGFloat? { share }
    var barLength: CGFloat { barWidth.constant }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func setUp() {
        backgroundColor = .clear
        clipsToBounds = false
        contentView.clipsToBounds = false

        kicker.font = .systemFont(ofSize: 20, weight: .semibold)
        kicker.textColor = UIColor.white.withAlphaComponent(0.74)

        // The hero's title: 72 pt heavy serif. One line, shrunk to fit, so the page keeps its height.
        let heavy = UIFont.systemFont(ofSize: 72, weight: .heavy)
        nameLabel.font = heavy.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: 72) } ?? heavy
        nameLabel.textColor = .white
        nameLabel.adjustsFontSizeToFitWidth = true
        nameLabel.minimumScaleFactor = 0.6
        nameLabel.shadowColor = UIColor.black.withAlphaComponent(0.5)
        nameLabel.shadowOffset = CGSize(width: 0, height: 3)

        logoView.contentMode = .scaleAspectFit
        logoView.isHidden = true
        // The name's line sets the room's height. A picture's own size would, given the say.
        for axis in [NSLayoutConstraint.Axis.horizontal, .vertical] {
            logoView.setContentCompressionResistancePriority(.init(1), for: axis)
            logoView.setContentHuggingPriority(.init(1), for: axis)
        }
        for view in [nameLabel, logoView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            nameRoom.addSubview(view)
        }

        factsLabel.font = .systemFont(ofSize: 25, weight: .medium)
        factsLabel.textColor = .white
        factsLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        ratingBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
        ratingBadge.setContentHuggingPriority(.required, for: .horizontal)
        factsRow.spacing = 12
        factsRow.alignment = .center
        factsRow.addArrangedSubview(factsLabel)
        factsRow.addArrangedSubview(ratingBadge)

        descriptionLabel.font = .systemFont(ofSize: 25, weight: .regular)
        descriptionLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        descriptionLabel.numberOfLines = 2

        barTrack.backgroundColor = UIColor.white.withAlphaComponent(0.26)
        barTrack.layer.cornerRadius = 3
        barTrack.clipsToBounds = true
        barFill.backgroundColor = .white
        barFill.translatesAutoresizingMaskIntoConstraints = false
        barTrack.addSubview(barFill)
        progressLabel.font = .systemFont(ofSize: 22, weight: .medium)
        progressLabel.textColor = UIColor.white.withAlphaComponent(0.8)
        progressRow.spacing = 18
        progressRow.alignment = .center
        progressRow.addArrangedSubview(barTrack)
        progressRow.addArrangedSubview(progressLabel)

        playButton.iconImage = UIImage(systemName: "play.fill")
        playButton.addAction(UIAction { [weak self] _ in self?.onPlay?() }, for: .primaryActionTriggered)
        shuffleButton.setImage(UIImage(systemName: "shuffle"), for: .normal)
        shuffleButton.accessibilityLabel = String(localized: "Shuffle")
        shuffleButton.addAction(UIAction { [weak self] _ in self?.onShuffle?() }, for: .primaryActionTriggered)
        buttonRow.spacing = HeroPillButton.rowGap
        buttonRow.alignment = .center
        buttonRow.addArrangedSubview(playButton)
        buttonRow.addArrangedSubview(shuffleButton)

        column.axis = .vertical
        column.alignment = .leading
        column.translatesAutoresizingMaskIntoConstraints = false
        for view in [kicker, nameRoom, factsRow, descriptionLabel, progressRow, buttonRow] {
            column.addArrangedSubview(view)
        }
        contentView.addSubview(column)

        titleRoom.translatesAutoresizingMaskIntoConstraints = false
        titleRoom.isUserInteractionEnabled = false
        titleRoom.accessibilityIdentifier = Self.titleRoomID
        // A dark halo in the mark's own shape, close about it and then wide. The page's shade is
        // under the words and the row, and the corner is the picture: a white logo was lost over
        // a bright one, and one halo left a fifth of its box only a fifth darker (measured).
        for (layer, radius) in [(titleInk.layer, CGFloat(7)), (titleRoom.layer, 26)] {
            layer.shadowColor = UIColor.black.cgColor
            layer.shadowOpacity = 0.9
            layer.shadowRadius = radius
            layer.shadowOffset = .zero
        }
        titleLogo.contentMode = .scaleAspectFit
        titleLogo.isHidden = true
        // The hero's own letters for a title with no logo, at a size for the corner.
        let letters = UIFont.systemFont(ofSize: 46, weight: .heavy)
        titleName.font = letters.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: 46) } ?? letters
        titleName.textColor = .white
        titleName.textAlignment = .right
        titleName.numberOfLines = 2
        titleName.lineBreakMode = .byTruncatingTail
        titleName.shadowColor = UIColor.black.withAlphaComponent(0.5)
        titleName.shadowOffset = CGSize(width: 0, height: 3)
        titleName.isHidden = true
        titleInk.frame = CGRect(origin: .zero, size: Metrics.titleRoom)
        titleInk.addSubview(titleLogo)
        titleInk.addSubview(titleName)
        titleRoom.addSubview(titleInk)
        contentView.addSubview(titleRoom)

        contentView.addLayoutGuide(upGuide)
        upGuide.preferredFocusEnvironments = [playButton]

        barWidth = barFill.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Metrics.top),
            column.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            // 999: the layout's estimate of the cell's height holds until the cell is measured.
            column.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -Metrics.bottom).withPriority(999),
            column.trailingAnchor.constraint(equalTo: titleRoom.leadingAnchor, constant: -Metrics.roomGap),
            contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: Metrics.height).withPriority(999),

            descriptionLabel.widthAnchor.constraint(lessThanOrEqualToConstant: Metrics.descriptionWidth),
            barTrack.widthAnchor.constraint(equalToConstant: Metrics.barLength),
            barTrack.heightAnchor.constraint(equalToConstant: 6),
            barFill.leadingAnchor.constraint(equalTo: barTrack.leadingAnchor),
            barFill.topAnchor.constraint(equalTo: barTrack.topAnchor),
            barFill.bottomAnchor.constraint(equalTo: barTrack.bottomAnchor),
            barWidth,
            nameLabel.topAnchor.constraint(equalTo: nameRoom.topAnchor),
            nameLabel.bottomAnchor.constraint(equalTo: nameRoom.bottomAnchor),
            nameLabel.leadingAnchor.constraint(equalTo: nameRoom.leadingAnchor),
            nameLabel.trailingAnchor.constraint(equalTo: nameRoom.trailingAnchor),
            logoView.topAnchor.constraint(equalTo: nameRoom.topAnchor),
            logoView.bottomAnchor.constraint(equalTo: nameRoom.bottomAnchor),
            logoView.leadingAnchor.constraint(equalTo: nameRoom.leadingAnchor),
            logoView.widthAnchor.constraint(lessThanOrEqualToConstant: Metrics.logoWidth),
            playButton.widthAnchor.constraint(lessThanOrEqualToConstant: Metrics.playWidth),

            titleRoom.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Metrics.top),
            titleRoom.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            titleRoom.widthAnchor.constraint(equalToConstant: Metrics.titleRoom.width),
            titleRoom.heightAnchor.constraint(equalToConstant: Metrics.titleRoom.height),

            upGuide.leadingAnchor.constraint(equalTo: buttonRow.trailingAnchor, constant: 16),
            upGuide.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            upGuide.topAnchor.constraint(equalTo: buttonRow.topAnchor),
            upGuide.bottomAnchor.constraint(equalTo: buttonRow.bottomAnchor)
        ])
    }

    // MARK: - Configure

    /// `arrival` runs what it is handed once the page is there to be seen, and the bar's fill
    /// waits for it. The page fades in for longer than a bar takes to fill: begun when the titles
    /// arrive, the fill was over before it showed. With no `arrival` the bar fills now.
    func configure(collection: MediaItem, members: [MediaItem], arrival: ((@escaping () -> Void) -> Void)? = nil) {
        kicker.attributedText = NSAttributedString(string: String(localized: "Collection").uppercased(), attributes: [.kern: 6.8])
        nameLabel.text = collection.title

        let facts = RemediaCollection.facts(of: collection, members: members)
        factsLabel.text = facts.text
        ratingBadge.text = facts.rating
        ratingBadge.isHidden = facts.rating == nil

        descriptionLabel.text = collection.overview
        descriptionLabel.isHidden = (collection.overview ?? "").isEmpty

        let progress = RemediaCollection.progress(members)
        progressRow.isHidden = progress == nil
        progressLabel.text = progress?.text
        share = progress.map { CGFloat($0.share) }
        let fill = { [weak self] in
            guard let self else { return }
            RemediaMotion.fill(self.barWidth, to: (self.share ?? 0) * Metrics.barLength, in: self.barTrack)
        }
        if let arrival { arrival(fill) } else { fill() }

        playButton.title = RemediaCollection.playTitle(members, fits: Self.fitsPlay)
        // VoiceOver has room for all of it.
        playButton.accessibilityLabel = RemediaCollection.playTitle(members)
        shuffleButton.isHidden = RemediaCollection.films(members).count < 2

        showLogo(collection.artwork.logo)
        respace()

        self.members = members
        // The titles' logos, fetched ahead: by the time focus is on a poster its logo is there.
        let logos = members.compactMap(Self.logo(of:))
        Task(priority: .utility) { await ImageCacheManager.shared.prefetch(urls: logos) }
        let focused = UIFocusSystem.focusSystem(for: self)?.focusedItem as? UIView
        if let title = focused.flatMap(titleInFocus) ?? RemediaCollectionPage.playTarget(members) { show(title) }
    }

    /// The gaps between the lines that show. A hidden line takes its gap with it.
    private func respace() {
        let shown = column.arrangedSubviews.filter { !$0.isHidden }
        for (line, next) in zip(shown, shown.dropFirst()) {
            let gap: CGFloat = next === buttonRow ? 24 : next === progressRow ? 22 : line === kicker ? 12 : 14
            column.setCustomSpacing(gap, after: line)
        }
    }

    /// The collection's logo takes its name's place once it has arrived. Until then, and when
    /// the server lists one it does not send, the name stays.
    private func showLogo(_ url: URL?) {
        guard url != logoURL else { return }
        logoURL = url
        logoTask?.cancel()
        logoView.image = nil
        logoView.isHidden = true
        nameLabel.isHidden = false
        guard let url else { return }
        logoTask = Task { [weak self] in
            guard let load = self?.loadLogo else { return }
            let image = await load(url)
            guard !Task.isCancelled, let self, self.logoURL == url, let image, image.size.width > 0, image.size.height > 0 else { return }
            self.logoShape?.isActive = false
            self.logoShape = self.logoView.widthAnchor.constraint(equalTo: self.logoView.heightAnchor,
                                                                  multiplier: image.size.width / image.size.height).withPriority(999)
            self.logoShape?.isActive = true
            self.logoView.image = image
            self.logoView.isHidden = false
            self.nameLabel.isHidden = true
        }
    }

    // MARK: - The title in focus

    /// A title's logo, as the app's cards choose one: an episode's is its show's.
    private static func logo(of title: MediaItem) -> URL? { title.grandparentArtwork?.logo ?? title.artwork.logo }

    private func titleInFocus(_ focused: UIView) -> MediaItem? {
        RemediaCollectionPage.title(inFocus: focused, header: self, members: members)
    }

    /// Focus moves between the posters under the header, which is told of none of it: it listens.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: UIFocusSystem.didUpdateNotification, object: nil)
        guard window != nil else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(focusMoved), name: UIFocusSystem.didUpdateNotification,
                                               object: nil)
    }

    /// Focus on a poster of this page, or on one of the header's buttons, names a title. Anywhere
    /// else (a menu, the player, another page) the corner keeps what it has.
    @objc private func focusMoved(_ note: Notification) {
        let context = note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext
        if let title = context?.nextFocusedView.flatMap(titleInFocus) { show(title) }
    }

    /// Puts a title's mark at the upper right: its logo, or its name when it has none or the
    /// server sends none. A step made from rest is shown at once. Held, the remote moves focus
    /// along a row ten posters a second: a title focus only passes is not shown, and the corner
    /// empties until focus has rested for `RemediaMotion.quick`. A logo still on its way leaves
    /// the corner empty too, never with the title before, and one that arrives for a title no
    /// longer in focus is dropped.
    private func show(_ title: MediaItem) {
        let next = Wanted(logo: Self.logo(of: title), name: title.title)
        guard next != wanted else { return }
        wanted = next
        titleTask?.cancel()
        let running = clock() - lastMove < RemediaMotion.quick
        lastMove = clock()
        if !running, let (mark, image) = ready(next) { return draw(mark, image) }
        draw(nil)
        titleTask = Task { [weak self] in
            if running { try? await Task.sleep(for: .seconds(RemediaMotion.quick)) }
            guard !Task.isCancelled, let self, self.wanted == next else { return }
            if let (mark, image) = self.ready(next) { return self.draw(mark, image) }
            guard let url = next.logo else { return }
            let image = await self.loadLogo(url)
            guard !Task.isCancelled, self.wanted == next else { return }
            if let image, image.size.width > 0, image.size.height > 0 {
                self.draw(.logo(url), image)
            } else {
                self.draw(.name(next.name))
            }
        }
    }

    /// What can be drawn for a title at once: its name when it has no logo, or a logo already fetched.
    private func ready(_ title: Wanted) -> (TitleMark, UIImage?)? {
        guard let url = title.logo else { return (.name(title.name), nil) }
        return ImageCacheManager.shared.cachedImage(for: url).map { (.logo(url), $0) }
    }

    /// The old mark gives way to the new one. A logo keeps its shape, as large as the room lets
    /// it be, and a name is as many as two lines: each at the room's top right. Both are placed
    /// here by hand. Left to the header's constraints, a name set between two layouts of the page
    /// had no size, and so did not show (seen in the simulator, 2026-11-13).
    private func draw(_ mark: TitleMark?, _ image: UIImage? = nil) {
        guard mark != titleMark else { return }
        titleMark = mark
        let room = Metrics.titleRoom
        func place(_ view: UIView, _ size: CGSize) {
            view.frame = CGRect(x: room.width - size.width, y: 0, width: size.width, height: size.height)
        }
        RemediaMotion.swap(in: titleRoom) { [self] in
            titleLogo.image = image
            titleLogo.isHidden = image == nil
            if let size = image?.size {
                let fit = min(room.width / size.width, room.height / size.height)
                place(titleLogo, CGSize(width: size.width * fit, height: size.height * fit))
            }
            if case .name(let name) = mark { titleName.text = name } else { titleName.text = nil }
            titleName.isHidden = titleName.text == nil
            let lines = titleName.sizeThatFits(room)
            place(titleName, CGSize(width: min(lines.width, room.width), height: min(lines.height, room.height)))
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        RemediaMotion.recycle(barWidth)
    }

    // MARK: - Focus

    override var canBecomeFocused: Bool { false }

    override var preferredFocusEnvironments: [UIFocusEnvironment] { [playButton] }

    /// Off while a button holds focus, or Right from Shuffle would bounce back to Play.
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        upGuide.isEnabled = context.nextFocusedView?.isDescendant(of: self) != true
    }
}
