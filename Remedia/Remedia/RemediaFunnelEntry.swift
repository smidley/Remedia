// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import TVUIKit
import UIKit

/// One compact Home action. It uses the existing shelf hooks, with no extra sidebar destination.
@MainActor
enum RemediaFunnelEntry {
    static let sectionID = HomeSectionID(raw: "remedia.decision-funnel")
    static let tile = MediaRowMetrics.Tile(
        art: CGSize(width: MediaRowMetrics.gridWidth(columns: 1), height: 100), lockup: .card)
    /// The white line round the bar in focus: without it, it is hard to tell that a click would press the
    /// bar. White, as the Guide's outline in focus is.
    static let focusLine: CGFloat = 4

    /// Settings, Appearance, Rows, Find Something to Watch: whether Home has the bar. On until it is switched
    /// off. The Apple TV's, not a user's, and iCloud does not carry it. Home is told at the press.
    static let switchKey = "remediaFunnelOnHome"
    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: switchKey) as? Bool ?? true }
        set {
            guard newValue != isOn else { return }
            UserDefaults.standard.set(newValue, forKey: switchKey)
            NotificationCenter.default.post(name: HomeRowSettings.changedNotification, object: nil)
        }
    }

    /// The Shortlist's bar, beside this one: Home has it only while the shortlist holds a title.
    static let shortlistID = HomeSectionID(raw: "remedia.shortlist")

    /// Either of Home's two bars.
    static func isEntry(_ section: HomeSectionData) -> Bool { section.id == sectionID || section.id == shortlistID }

    static func inserted(into sections: [HomeSectionData], available: Bool) -> [HomeSectionData] {
        guard available else { return sections }
        var sections = sections
        // Keep Continue Watching prominent and the holiday directly beneath it. The bars follow
        // that block; without either they follow the hero, before the library rows. Find something to
        // watch first, and the Shortlist under it.
        var place = (sections.lastIndex { $0.kind == .continueWatching || RemediaSeasonRow.isRow($0) }
            ?? sections.lastIndex { $0.kind == .hero }).map { $0 + 1 } ?? 0
        if isOn, !sections.contains(where: { $0.id == sectionID }) {
            sections.insert(bar(sectionID, ref: "open", title: String(localized: "Find something to watch")), at: place)
            place += 1
        }
        // The count is in the item's id, so a bar whose count changed is a bar drawn again.
        let count = RemediaShortlist.titles().count
        if count > 0, !sections.contains(where: { $0.id == shortlistID }) {
            sections.insert(bar(shortlistID, ref: "open-\(count)", title: String(localized: "Shortlist")), at: place)
        }
        return sections
    }

    private static func bar(_ id: HomeSectionID, ref: String, title: String) -> HomeSectionData {
        let item = MediaItem(
            ref: .init(providerID: id == sectionID ? "remedia-funnel" : "remedia-shortlist", itemID: ref), kind: .unknown,
            title: title, sortTitle: nil, overview: nil, year: nil, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: .init(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: .init(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
        return HomeSectionData(id: id, kind: .recentlyAdded, title: nil,
                               headerStyle: .swiftUIInfiniteRow, totalSize: nil, items: [item],
                               hubKey: nil, hubIdentifier: nil)
    }

    static func cell(in list: UICollectionView, at path: IndexPath, section: HomeSectionData) -> UICollectionViewCell? {
        guard isEntry(section) else { return nil }
        list.register(RemediaFunnelEntryCell.self, forCellWithReuseIdentifier: RemediaFunnelEntryCell.reuseID)
        let cell = list.dequeueReusableCell(withReuseIdentifier: RemediaFunnelEntryCell.reuseID, for: path)
        // One cell class for both bars: a cell handed on is dressed again as the bar it is for.
        (cell as? RemediaFunnelEntryCell)?.dress(shortlist: section.id == shortlistID ? RemediaShortlist.titles().count : nil)
        return cell
    }

    static func open(_ section: HomeSectionData, from presenter: UIViewController) -> Bool {
        guard isEntry(section) else { return false }
        guard let server = RemediaNetworkStore.signedIn, presenter.presentedViewController == nil else { return true }
        presenter.present(section.id == shortlistID ? RemediaShortlistViewController(server: server)
                          : RemediaFunnelViewController(server: server), animated: false)
        return true
    }
}

final class RemediaFunnelEntryCell: UICollectionViewCell {
    static let reuseID = "RemediaFunnelEntryCell"
    private let card = TVCardView()
    private let icon = UIImageView(image: UIImage(systemName: "sparkles"))
    private let title = UILabel()
    /// How many titles the Shortlist holds: the Shortlist's bar only.
    private let count = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityIdentifier = "remedia.funnel.open"
        accessibilityLabel = String(localized: "Find something to watch")
        accessibilityTraits = .button
        clipsToBounds = false
        contentView.clipsToBounds = false
        card.translatesAutoresizingMaskIntoConstraints = false
        card.contentSize = RemediaFunnelEntry.tile.hostSize
        contentView.addSubview(card)
        card.contentView.backgroundColor = UIColor(white: 0.12, alpha: 1)
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        title.text = String(localized: "Find something to watch")
        title.font = .systemFont(ofSize: 32, weight: .semibold)
        title.textColor = .white
        title.numberOfLines = 2
        let arrow = UIImageView(image: UIImage(systemName: "chevron.right"))
        arrow.tintColor = .white
        arrow.contentMode = .scaleAspectFit
        count.font = .systemFont(ofSize: 30, weight: .semibold)
        count.textColor = UIColor(white: 0.7, alpha: 1)
        count.setContentHuggingPriority(.required, for: .horizontal)
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        for view in [icon, title, count, arrow] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            card.contentView.addSubview(view)
        }
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: RemediaFunnelEntry.tile.hostSize.width),
            card.heightAnchor.constraint(equalToConstant: RemediaFunnelEntry.tile.hostSize.height),
            icon.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: 28),
            icon.centerYAnchor.constraint(equalTo: card.contentView.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 36), icon.heightAnchor.constraint(equalToConstant: 36),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 24),
            title.centerYAnchor.constraint(equalTo: card.contentView.centerYAnchor),
            title.trailingAnchor.constraint(lessThanOrEqualTo: count.leadingAnchor, constant: -20),
            count.trailingAnchor.constraint(equalTo: arrow.leadingAnchor, constant: -20),
            count.centerYAnchor.constraint(equalTo: card.contentView.centerYAnchor),
            arrow.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -28),
            arrow.centerYAnchor.constraint(equalTo: card.contentView.centerYAnchor),
            arrow.widthAnchor.constraint(equalToConstant: 22), arrow.heightAnchor.constraint(equalToConstant: 28)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    /// The bar for Find something to watch (`shortlist` nil), or for the Shortlist, with how many titles it holds.
    func dress(shortlist: Int?) {
        let shortlisted = shortlist != nil
        icon.image = UIImage(systemName: shortlisted ? "bookmark" : "sparkles")
        title.text = shortlisted ? String(localized: "Shortlist") : String(localized: "Find something to watch")
        count.text = shortlist.map { $0.formatted() }
        accessibilityIdentifier = shortlisted ? "remedia.shortlist.open" : "remedia.funnel.open"
        accessibilityLabel = title.text
        accessibilityValue = count.text
    }

    /// A dark bar on a dark page: TVUIKit's lift alone barely showed that the bar had focus. The line is
    /// the bar's own border, so it grows with the lift, and it changes at once with focus: nothing is timed.
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let focused = context.nextFocusedView === self || context.nextFocusedView?.isDescendant(of: self) == true
        card.contentView.layer.borderColor = UIColor.white.cgColor
        card.contentView.layer.borderWidth = focused ? RemediaFunnelEntry.focusLine : 0
    }

    /// A bar handed out again wears no line until it is told it has focus.
    override func prepareForReuse() {
        super.prepareForReuse()
        card.contentView.layer.borderWidth = 0
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if #available(tvOS 27, *) { card.contentView.layer.cornerRadius = 20 }
        else { card.contentView.layer.cornerRadius = 12 }
        card.contentView.layer.cornerCurve = .continuous
        card.contentView.clipsToBounds = true
    }
}
