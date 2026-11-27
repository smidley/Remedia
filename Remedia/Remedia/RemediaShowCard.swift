// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaShowCard.swift
//  Remedia
//
//  A show in its library's list: a landscape card, not a poster. The card is a 16:9 picture,
//  four across on Continue Watching's columns: the show's wide picture, with its logo in the lower
//  left corner, or its name in letters when it has no logo. The upper right corner says what the
//  poster said of watching: how many episodes are left, or a tick once all are watched. It is
//  built the way `PlaylistCardCell` is. `HomeViewController` asks `lists` where it lays a
//  library's list out and where it fills it.
//
//  A row of a page that holds only shows is these cards too, four across, where it was posters
//  (`isRow`): Home's Recently Added row of a TV library, and any other row of titles with nothing
//  but shows in it. Such a row is one of the shelf's rows of tiles, so the page hands it its size
//  and its cells through the lines it has for those (`RemediaNetworkRow.shelf`, `tile(for:)`,
//  `cell(in:at:section:)`). An episode or a season in such a row is drawn as its show.
//

import TVUIKit
import UIKit

@MainActor
enum RemediaShowCard {
    /// The card: a 16:9 picture as wide as a Continue Watching card.
    static let tile: MediaRowMetrics.Tile = {
        let width = MediaRowMetrics.gridWidth(columns: RemediaLibraryList.cardsAcross)
        return MediaRowMetrics.Tile(art: CGSize(width: width, height: (width * 9 / 16).rounded()), lockup: .card)
    }()

    /// From one row's picture to the next row's: as far apart as rows of posters are.
    static var pitch: CGFloat { tile.art.height + MediaRowMetrics.posterGridPitch - MediaRowMetrics.poster.art.height }

    /// Whether a library's list is cards. `collections`: the list is showing the library's collections.
    static func lists(_ library: MediaLibrary?, collections: Bool) -> Bool {
        library.map { RemediaLibraryList.tile(in: $0.kind, collections: collections) == .card } ?? false
    }

    /// Whether a row of a page is a row of shows, drawn as cards: a row of titles that holds only shows
    /// (`RemediaLibraryList.isRowOfShows`). Not Continue Watching, whose cards are its own, nor a search's
    /// results, which change with every letter typed and stay posters. Not one of the rows of tiles
    /// (the holiday's row has cards of its own), and not a row of a collection's page, whose posters
    /// carry a line under them.
    static func isRow(_ section: HomeSectionData) -> Bool {
        section.kind == .recentlyAdded && !RemediaNetworkRow.isRow(section) && !RemediaCollectionPage.isRow(section)
            && RemediaLibraryList.isRowOfShows(section.items)
    }

    /// The card at `path` of a row of shows. nil for any other row.
    static func cell(in list: UICollectionView, at path: IndexPath, row section: HomeSectionData) -> UICollectionViewCell? {
        guard isRow(section), let item = section.items[safe: path.item] else { return nil }
        // Registered here, not in the shelf's own list of cells.
        list.register(RemediaShowCardCell.self, forCellWithReuseIdentifier: RemediaShowCardCell.reuseID)
        return cell(in: list, at: path, showing: item)
    }

    /// The rows whose tile changed from one drawing of a page to the next: a row that holds only shows
    /// now and did not, or the other way round. Its cards are not as tall as its posters, and a page
    /// lays a row out again only when it is told to. A row that is new to the page is not among them.
    static func retiled(from were: [HomeSectionData], to sections: [HomeSectionData]) -> [HomeSectionID] {
        let rows = Set(were.map(\.id)), cards = Set(were.filter(isRow).map(\.id))
        return sections.filter { rows.contains($0.id) && isRow($0) != cards.contains($0.id) }.map(\.id)
    }

    /// The list's layout: the poster grid's, with the card's size and number across.
    static func listSection() -> NSCollectionLayoutSection {
        let across = RemediaLibraryList.cardsAcross
        let card = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1 / CGFloat(across)), heightDimension: .absolute(pitch)))
        let row = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(pitch)),
            repeatingSubitem: card, count: across)
        row.interItemSpacing = .fixed(tile.gap)
        let section = NSCollectionLayoutSection(group: row)
        section.contentInsetsReference = .none
        section.contentInsets = NSDirectionalEdgeInsets(top: 24, leading: tile.leading, bottom: 48, trailing: tile.leading)
        return section
    }

    /// The card for a place in the list: its show, or nothing while that part of the list is
    /// still on its way.
    static func cell(in list: UICollectionView, at path: IndexPath, showing item: MediaItem?) -> UICollectionViewCell {
        let cell = list.dequeueReusableCell(withReuseIdentifier: RemediaShowCardCell.reuseID, for: path) as! RemediaShowCardCell
        if let item, !item.isGridPlaceholder { cell.configure(item: item) } else { cell.configurePlaceholder() }
        return cell
    }
}

final class RemediaShowCardCell: UICollectionViewCell {
    static let reuseID = "RemediaShowCardCell"

    private let card = TVCardView()
    private let picture = UIImageView()
    /// Darkens the lower half of the picture, under the logo or the name.
    private let scrim = GradientView(.axial, from: CGPoint(x: 0.5, y: 0.45), to: CGPoint(x: 0.5, y: 1),
                                     alphas: [0, 0.7], locations: nil)
    private let logo = UIImageView()
    private let nameLabel = UILabel()
    private let unwatched = PosterWatchedBadge()
    /// Holds the plus of a title the library lacks, where a poster's top right column holds it.
    private let requestMark = UIStackView()
    /// The tick a watched episode has on the show's own page.
    private let tick = RemediaEpisodeCardCell.mark("checkmark.circle", size: 34, symbol: 26)
    private var logoWidth: NSLayoutConstraint!
    private var logoHeight: NSLayoutConstraint!
    /// Moves on with every show the card is given, so a picture that arrives late for the show
    /// before is dropped.
    private var showing: UInt64 = 0
    /// The loads of the pictures this card shows (its wide picture, its logo), stopped when the card
    /// is given another show or handed on: a list scrolled fast left two running for every card it
    /// had passed.
    private var loads: [Task<Void, Never>] = []

    /// The largest a logo is drawn: Continue Watching's share of the card's width.
    private static let logoBox = CGSize(width: (RemediaShowCard.tile.art.width * 0.4625).rounded(),
                                        height: (RemediaShowCard.tile.art.height * 0.4).rounded())
    /// Where the logo or the name sits, from the picture's left and bottom edges.
    private static let inset = CGPoint(x: MediaProgressInfoBar.leadingInset, y: 14)
    private static let restingRim = UIColor(white: 1, alpha: 0.03).cgColor

    /// TVCardView puts its platter back to the system's corner on every focus change, and a rounder
    /// clip shows the platter past the corners: measured on the Continue Watching card.
    private let cornerRadius: CGFloat = {
        if #available(tvOS 27, *) { return 20 }
        return 12
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.clipsToBounds = false
        clipsToBounds = false
        isAccessibilityElement = true

        let host = RemediaShowCard.tile.hostSize
        card.translatesAutoresizingMaskIntoConstraints = false
        card.contentSize = host
        contentView.addSubview(card)

        let content = card.contentView
        // The grey of a poster's blank, and as solid: TVCardView lights a card in focus from behind,
        // and a card it shows through (no picture, or none yet) turns white under the show's name.
        content.backgroundColor = UIColor(white: 0.12, alpha: 1)
        content.layer.borderColor = Self.restingRim
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        logo.contentMode = .scaleAspectFit
        nameLabel.font = .systemFont(ofSize: 30, weight: .bold)
        nameLabel.textColor = .white
        nameLabel.numberOfLines = 2
        for view in [picture, scrim, logo, nameLabel, unwatched, tick, requestMark] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        logoWidth = logo.widthAnchor.constraint(equalToConstant: 0)
        logoHeight = logo.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: host.width),
            card.heightAnchor.constraint(equalToConstant: host.height),

            picture.topAnchor.constraint(equalTo: content.topAnchor),
            picture.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            picture.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            picture.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scrim.topAnchor.constraint(equalTo: content.topAnchor),
            scrim.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            scrim.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scrim.trailingAnchor.constraint(equalTo: content.trailingAnchor),

            logo.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.inset.x),
            logo.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -Self.inset.y),
            logoWidth, logoHeight,
            nameLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.inset.x),
            nameLabel.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -Self.inset.y),
            // 999: TVCardView lays its content out at zero width first.
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -Self.inset.x).withPriority(999),

            unwatched.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            unwatched.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            tick.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            tick.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            requestMark.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            requestMark.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
        ])
        configurePlaceholder()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemediaShowCardCell is not Storyboard-backed") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let content = card.contentView.layer
        content.cornerRadius = cornerRadius
        content.cornerCurve = .continuous
        content.masksToBounds = true
        content.borderWidth = 1   // the rim a card has at rest, as Continue Watching's
        CATransaction.commit()
    }

    /// The rim goes while the card is in focus, as TVUIKit's own does.
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let focused = context.nextFocusedView === self || context.nextFocusedView?.isDescendant(of: self) == true
        card.contentView.layer.borderColor = focused ? UIColor.clear.cgColor : Self.restingRim
    }

    /// The show's wide picture, or the middle of its poster when it has none, under its logo or its name.
    /// An episode's card, and a season's, is its show's: the show's wide picture and the show's name,
    /// never the episode's own still or the season's own poster. A title the library lacks carries its plus.
    func configure(item: MediaItem) {
        configurePlaceholder()
        // The show's artwork as an episode or a season carries it. Its wide picture rides the title's own
        // artwork where the title has none of its own (`JellyfinMediaMapper.artwork`).
        let series = item.kind == .episode ? item.grandparentArtwork : item.kind == .season ? item.parentArtwork : nil
        let name = item.kind == .episode || item.kind == .season ? item.seriesTitle ?? item.title : item.title
        let logoURL = series?.logo ?? item.artwork.logo
        accessibilityLabel = name
        nameLabel.text = name
        // No name while a logo is on its way: letters that turn into a logo are a flicker. A logo
        // that will not load leaves the name.
        nameLabel.isHidden = logoURL != nil
        let wide = series?.backdrop ?? item.artwork.backdrop ?? series?.poster ?? item.artwork.thumbnail ?? item.artwork.poster
        show(wide) { [weak self] in self?.picture.image = $0 }
        show(logoURL) { [weak self] in self?.setLogo($0) }
        RemediaPlusMark.show(for: item, in: requestMark)
        switch RemediaLibraryList.watching(item) {
        case .unwatched(let left):
            unwatched.setStyle(.unwatchedCount(left))
            unwatched.isHidden = false
        case .watched: tick.isHidden = false
        case .nothing: break
        }
    }

    /// A blank card, for a place in the list whose page has not arrived. The list turns such a
    /// place into its show on this same card, and back on a new sort, so everything is cleared here.
    func configurePlaceholder() {
        showing &+= 1
        loads.forEach { $0.cancel() }
        loads = []
        accessibilityLabel = nil
        picture.image = nil
        setLogo(nil)
        nameLabel.text = nil
        unwatched.isHidden = true
        tick.isHidden = true
        RemediaPlusMark.show(for: nil, in: requestMark)
    }

    private func setLogo(_ image: UIImage?) {
        logo.image = image
        logo.isHidden = image == nil
        nameLabel.isHidden = image != nil
        guard let size = image?.size, size.width > 0, size.height > 0 else { return }
        let scale = min(Self.logoBox.width / size.width, Self.logoBox.height / size.height)
        logoWidth.constant = size.width * scale
        logoHeight.constant = size.height * scale
    }

    /// Hands `use` the image at `url`, or nil when it cannot be had: now when the image cache has
    /// it in memory, so a card scrolled back to has no empty frame, and when it arrives otherwise,
    /// unless the card has been given another show by then.
    private func show(_ url: URL?, use: @escaping (UIImage?) -> Void) {
        guard let url else { return }
        if let cached = ImageCacheManager.shared.cachedImage(for: url) { return use(cached) }
        let asked = showing
        loads.append(Task { [weak self] in
            let image = await ImageCacheManager.shared.image(for: url)
            await MainActor.run {
                guard let self, self.showing == asked else { return }
                use(image)
            }
        })
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        configurePlaceholder()
    }
}

extension RemediaShowCardCell: PreviewSourceTile {
    var previewArtworkView: UIView { card.contentView }
    var previewCornerRadius: CGFloat { cornerRadius }
    var previewArtworkLoaded: Bool { picture.image != nil }
}
