// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNetworkBadge.swift
//  Remedia
//
//  Whose page this is: a network's name and how many of its titles the library has, at the
//  top left of the network's page ("HBO | 38 titles in your library"). The page under it is
//  the app's library page, which names itself only above its list, far down the page. Where
//  Seerr has given the network's logo, the logo stands for the name, as on its tile.
//
//  A genre's page says whose it is the same way ("Comedy | 64 titles in your library"): its
//  name, and how many films and series of it the library has, counted together.
//
//  The badge is over the top picture. With the top picture switched off it is in the room the
//  page leaves above its first row. It goes as the page scrolls, and when the page jumps back
//  to its top it comes down with the top picture. It is left out when a page has neither: a
//  network none of whose titles has a wide picture, whose first row is at the top of the screen.
//

import UIKit

final class RemediaNetworkBadge: UIView {
    /// From the page's left edge and its top.
    static let origin = CGPoint(x: MediaRowMetrics.rowLeading, y: 64)
    /// The badge is gone once the page has scrolled this far.
    private static let fade: CGFloat = 80
    /// Marks the logo's view.
    static let logoID = "remedia.network.badge.logo"
    /// The room a logo fits in: as tall as the name's line.
    private static let logoBox = CGSize(width: 260, height: 53)
    /// The name `ScrollToTopTransition` gives the slide it draws a jump to the top with.
    static let slide = "returnToTop"

    private let logo = UIImageView()
    private var logoSize: [NSLayoutConstraint] = []
    private let name = UILabel()
    private let rule = UIView()
    private let count = UILabel()
    private weak var list: UICollectionView?
    private var watching: [NSKeyValueObservation] = []
    /// The page was scrolled away from the line when the list was last heard.
    private var away = false
    /// From a jump back to the page's top until the line has joined the page's slide.
    private var arriving = false

    init(name title: String, over list: UICollectionView) {
        self.list = list
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isHidden = true
        name.text = title
        name.font = .systemFont(ofSize: 44, weight: .bold)
        name.textColor = .white
        rule.backgroundColor = UIColor(white: 1, alpha: 0.3)
        rule.isHidden = true
        count.font = .systemFont(ofSize: 26, weight: .medium)
        count.textColor = UIColor(white: 1, alpha: 0.7)
        count.isHidden = true
        logo.accessibilityIdentifier = Self.logoID
        logo.isAccessibilityElement = true
        logo.accessibilityLabel = title
        logo.contentMode = .scaleAspectFit
        logo.isHidden = true
        // Over a picture: a soft shadow keeps the words readable on a bright one.
        for view in [logo, name, count] {
            view.layer.shadowColor = UIColor.black.cgColor
            view.layer.shadowOpacity = 0.5
            view.layer.shadowRadius = 8
            view.layer.shadowOffset = .zero
        }
        let row = UIStackView(arrangedSubviews: [logo, name, rule, count])
        row.alignment = .center
        row.spacing = 18
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            rule.widthAnchor.constraint(equalToConstant: 2),
            rule.heightAnchor.constraint(equalToConstant: 34),
        ])
        // The page moves its list itself, a frame at a time, and its rows come after it is made.
        watching = [list.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.settle() } },
                    list.observe(\.contentSize) { [weak self] _, _ in MainActor.assumeIsolated { self?.settle() } }]
    }

    required init?(coder: NSCoder) { fatalError() }

    /// How many of the network's titles the library has. With Seerr's lists, also how many the
    /// network has in all, when that is more.
    func show(count titles: Int, inAll all: Int? = nil) {
        if let all, all > titles {
            count.text = String(localized: "\(titles) in your library, \(all) in all")
        } else {
            count.text = titles == 1 ? String(localized: "1 title in your library") : String(localized: "\(titles) titles in your library")
        }
        rule.isHidden = false
        count.isHidden = false
    }

    /// The network's logo in place of its name, whole in its box. Its name again with nil.
    func show(logo picture: UIImage?) {
        NSLayoutConstraint.deactivate(logoSize)
        logoSize = []
        if let size = picture?.size, size.width > 0, size.height > 0 {
            let fit = min(Self.logoBox.width / size.width, Self.logoBox.height / size.height)
            logoSize = [logo.widthAnchor.constraint(equalToConstant: size.width * fit),
                        logo.heightAnchor.constraint(equalToConstant: size.height * fit)]
            NSLayoutConstraint.activate(logoSize)
        }
        logo.image = logoSize.isEmpty ? nil : picture
        logo.isHidden = logo.image == nil
        name.isHidden = logo.image != nil
    }

    /// The line comes down with the top picture: it takes the slide the list has, the page's own, so no timing is
    /// chosen here. With no slide (Reduce Motion, a jump the page does not draw) it is simply there.
    private func arrive() {
        arriving = false
        settle()
        guard !isHidden, let ride = list?.layer.animation(forKey: Self.slide) else { return }
        layer.add(ride, forKey: Self.slide)
    }

    /// Shown while there is room for it and the page is at its top.
    private func settle() {
        guard let list else { return }
        // Asked of the page's sections, not of the top picture's cell. Menu from a row jumps the page to its top, and
        // the jump is heard here before the layout brings that cell back: with no cell there was no room, the line
        // hid, and nothing asked again until the page was scrolled.
        let sections = list.dataSource as? UICollectionViewDiffableDataSource<HomeSectionID, HomeItemID>
        let overPicture = sections?.sectionIdentifier(for: 0) == .hero
        // 53 pt: the name's line, until the badge has been laid out.
        let hasRoom = overPicture || list.contentInset.top >= Self.origin.y + max(bounds.height, 53)
        let scrolled = list.contentOffset.y + list.adjustedContentInset.top
        // Back at the top in one step: a jump. The page draws it as a slide of the list, which it starts once the
        // offset is set, so the line waits a turn for it. Shown now, it would stand at rest while the row and the
        // top picture's buttons and title slid through it.
        if away, scrolled <= 0, hasRoom, !arriving {
            arriving = true
            DispatchQueue.main.async { [weak self] in self?.arrive() }
        }
        away = scrolled >= Self.fade
        alpha = hasRoom && !arriving ? max(0, min(1, 1 - scrolled / Self.fade)) : 0
        // Hidden, not only clear: a view over a tile keeps focus from it, whatever it draws.
        isHidden = alpha == 0
    }

    /// Puts a network's badge, a genre's or a mood's, on its page, over the page's list. Nothing on any other page.
    static func install(in view: UIView, over list: UICollectionView, for library: MediaLibrary?) {
        guard let library, RemediaRowsPage.isOpenedFromATile(library) else { return }
        // The library that stands for a network or a genre is named for it.
        let badge = RemediaNetworkBadge(name: library.title, over: list)
        badge.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(badge)
        NSLayoutConstraint.activate([
            badge.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: origin.x),
            badge.topAnchor.constraint(equalTo: view.topAnchor, constant: origin.y),
        ])
        // A genre has no logo, and no count but the library's own.
        let network = RemediaNetworkPage.network(of: library)
        // The tile that opened the page has usually loaded the logo already.
        let logos = RemediaNetworkLogos.shared
        if let network, let cached = logos.cachedPicture(for: network) {
            badge.show(logo: cached)
        } else if let network {
            Task { [weak badge] in
                guard let picture = await logos.picture(for: network) else { return }
                badge?.show(logo: picture)
            }
        }
        // The page's own titles, from the answer its rows wait on. Not the list's total: with Seerr's rows a
        // network's list holds the titles the library lacks too, and comes after the rows.
        Task { [weak badge] in
            let provider = MediaProviderRegistry.shared.provider(for: library.providerID) as? RemediaNetworkProvider
            guard let own = try? await provider?.own(in: library) else { return }
            // A network's rows wait on the same answer from Seerr, so the count is written once.
            var all: Int?
            if let network { all = await RemediaSeerrLists.shared.lists(of: network, visit: library.settingsKey)?.total }
            // How many the network has in all counts titles a user with limits may not see.
            badge?.show(count: own, inAll: RemediaSeerrLimits.shared.judges ? nil : all)
        }
    }
}
