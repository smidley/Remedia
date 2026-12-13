// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNetworkRow.swift
//  Remedia
//
//  The Networks row and the Studios row: content is browsed by network, from a row on Home.
//  A tile for each network or studio the library has three titles of. Select opens its page.
//
//  They are two rows, one for networks and one for studios. Home has the Networks row alone, as
//  its last row, and a switch that hides it under Settings, Appearance, Rows. Discover has both,
//  last.
//
//  Home builds its rows as before. The lines marked "Remedia:" in
//  HomeViewController and ShelfRowCell put a row in, give its tile a size, hand its
//  tiles to this file to draw, and send a tap here.
//

import TVUIKit
import UIKit

@MainActor
enum RemediaNetworkRow {
    static let sectionID = HomeSectionID(raw: "remedia.networks")
    static let studiosID = HomeSectionID(raw: "remedia.studios")
    /// What Home Rows' switch hides Home's row by (`HomeRowSettings`).
    static let hiddenID = "remedia.networks"

    /// Four across and 16:9: 410 by 231 pt.
    static let tile: MediaRowMetrics.Tile = {
        let width = MediaRowMetrics.gridWidth(columns: 4)
        return MediaRowMetrics.Tile(art: CGSize(width: width, height: (width * 9 / 16).rounded()), lockup: .card)
    }()

    /// The Genres row is one for Home's lines too: its tiles have this row's size, and its
    /// questions go on to `RemediaGenreRow`. So are the holiday's two sections, whose cards are
    /// their own (`RemediaSeasonRow`): the page hands them their cells and sizes through the same lines.
    /// And the row of episodes on a holiday's page, which is drawn with the holiday's small cards.
    static func isRow(_ section: HomeSectionData) -> Bool {
        section.id == sectionID || section.id == studiosID || RemediaFunnelEntry.isEntry(section)
            || RemediaGenreRow.isRow(section) || RemediaSeasonRow.isRow(section) || RemediaSeasonRow.isEpisodes(section)
    }

    /// The shelf's kind of tile for one of the rows: the holiday's large card, or this row's
    /// tile, which the row under the large card has too.
    static func kind(of section: HomeSectionData) -> ShelfRowCell.TileKind {
        if RemediaFunnelEntry.isEntry(section) { return .funnel }
        return section.id == RemediaSeasonRow.sectionID ? .featured : .network
    }

    /// The shelf's kind of tile for a row whose tiles this file hands the page: one of the rows above, or a
    /// row of shows, whose cards are this row's size, four across (`RemediaShowCard.isRow`). nil for any
    /// other row, which is the page's own.
    static func shelf(of section: HomeSectionData) -> ShelfRowCell.TileKind? {
        isRow(section) ? kind(of: section) : RemediaShowCard.isRow(section) ? .network : nil
    }

    /// The rows of tiles that can come onto a page that is on screen, and go from one, above a row that has focus:
    /// this row, which stands over the Studios row, and the Moods and Genres rows (`RemediaGenreRow.comesLate`).
    /// Above a row in focus they would push it down, so the page moves by as much
    /// (`applySnapshotKeepingFocusedRowStill`). The Studios row is last wherever it is, and is over nothing.
    static func comesLate(_ id: HomeSectionID) -> Bool { id == sectionID || id == RemediaFunnelEntry.shortlistID || RemediaGenreRow.comesLate(id) }

    /// Where the list itself pulled a page back to while its rows were applied, or nil when it pulled nothing back.
    /// A page grown too short for where it stood (`stood`, read before the apply) the list moves up to its own end,
    /// and the page is then put no further than that. The end is worked out here only to tell such a page from any
    /// other: a list also moves a page a few points up for a row that lands where another stood (measured on tvOS
    /// 27.2, 515 to 510 as a section landed first under a top picture), and held to those few points the row in
    /// focus went down by the height of what had landed, off the screen for a row that rests low on it.
    static func pullBack(of list: UIScrollView, from stood: CGFloat) -> CGFloat? {
        let end = list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height
        return list.contentOffset.y < stood && stood > end ? list.contentOffset.y : nil
    }

    /// Whether Home has a Networks row to show or to hide: the library has three networks or more.
    static var homeHasNetworks: Bool {
        RemediaNetworkStore.shared.tiles.count { $0.network.group == .service } >= RemediaNetworks.networksForHomesRow
    }

    /// Home's sections as Remedia has them.
    /// While a holiday is near, its section stands under Continue Watching, wherever that row is, or under the top
    /// picture when nothing is in progress (`RemediaSeasonRow.onHome`). The Networks row is last, when Home has
    /// one and it is not switched off in Settings.
    static func onHome(_ sections: [HomeSectionData]) -> [HomeSectionData] {
        var sections = sections
        let above = sections.lastIndex { $0.kind == .continueWatching } ?? sections.lastIndex { $0.kind == .hero }
        sections.insert(contentsOf: RemediaSeasonRow.onHome(), at: above.map { $0 + 1 } ?? 0)
        sections = RemediaFunnelEntry.inserted(into: sections, available: RemediaNetworkStore.signedIn != nil)
        guard homeHasNetworks, !HomeRowSettings.isHidden(hiddenID), let row = row(.service) else { return sections }
        return sections + [row]
    }

    /// Discover's sections with its rows of tiles: Genres among its rows of titles
    /// (`RemediaGenreRow`), then Networks and then Studios last. Each of those two is there from
    /// its first tile: Home's switch and Home's three networks are Home's. The holiday's row is
    /// its large card with the rest in a row under it (`RemediaSeasonRow.split`). At the turn of
    /// the year the year's section stands where a holiday's would (`RemediaYearRow.inserted`).
    static func appended(to sections: [HomeSectionData]) -> [HomeSectionData] {
        RemediaGenreRow.inserted(into: RemediaYearRow.inserted(into: RemediaSeasonRow.split(sections)))
            + [row(.service), row(.studio)].compactMap { $0 }
    }

    /// One of the two rows, of the tiles the store holds. nil while it has none.
    private static func row(_ group: RemediaNetwork.Group) -> HomeSectionData? {
        let tiles = RemediaNetworkStore.shared.tiles.filter { $0.network.group == group }
        guard !tiles.isEmpty else { return nil }
        let networks = group == .service
        return .hub(id: networks ? sectionID : studiosID, title: networks ? String(localized: "Networks") : String(localized: "Studios"),
                    items: tiles.map(item), isContinueWatching: false, hubKey: nil, hubIdentifier: nil)
    }

    /// The row's tile size, for Home's layout: a row of shows is laid out at its cards' size. nil for any other row.
    static func tile(for section: HomeSectionData) -> MediaRowMetrics.Tile? {
        if RemediaFunnelEntry.isEntry(section) { return RemediaFunnelEntry.tile }
        if RemediaShowCard.isRow(section) { return RemediaShowCard.tile }
        return section.id == RemediaSeasonRow.sectionID ? RemediaSeasonRow.tile : isRow(section) ? tile : nil
    }

    /// The tile at `indexPath` of the row. nil for any other row.
    static func cell(in list: UICollectionView, at indexPath: IndexPath, section: HomeSectionData) -> UICollectionViewCell? {
        if let cell = RemediaFunnelEntry.cell(in: list, at: indexPath, section: section) { return cell }
        if let cell = RemediaSeasonRow.cell(in: list, at: indexPath, section: section) { return cell }
        if let cell = RemediaGenreRow.cell(in: list, at: indexPath, section: section) { return cell }
        if let cell = RemediaShowCard.cell(in: list, at: indexPath, row: section) { return cell }
        guard isRow(section), indexPath.item < section.items.count else { return nil }
        // Registered here, not in the shelf's own list of cells.
        list.register(RemediaNetworkTileCell.self, forCellWithReuseIdentifier: RemediaNetworkTileCell.reuseID)
        let cell = list.dequeueReusableCell(withReuseIdentifier: RemediaNetworkTileCell.reuseID, for: indexPath)
        if let tile = tile(of: section.items[indexPath.item]) { (cell as? RemediaNetworkTileCell)?.configure(tile) }
        return cell
    }

    /// Opens the network's page, the genre's or the mood's, over `page` when `section` is one of the rows.
    /// False for any other row, and for the holiday's section: its cards are titles, which the
    /// page opens as it opens any row's, but for its More card, which opens the holiday's page
    /// (`RemediaSeasonRow.open`). The year's section, under the holiday's ids, opens its
    /// own cards: most of them are no titles (`RemediaYearRow.open`).
    static func open(_ section: HomeSectionData, _ index: Int, from page: UIViewController) -> Bool {
        if RemediaYearRow.open(section, index, from: page) { return true }
        if RemediaFunnelEntry.open(section, from: page) { return true }
        if RemediaSeasonRow.open(section, index, from: page) { return true }
        guard isRow(section), !RemediaSeasonRow.isRow(section), !RemediaSeasonRow.isEpisodes(section) else { return false }
        let opened: UIViewController? = RemediaGenreRow.isRow(section) ? RemediaGenreRow.page(of: section, at: index)
            : section.items[safe: index].flatMap(tile(of:)).flatMap { Self.page(for: $0.network) }
        guard let opened else { return true }
        var top = page
        while let presented = top.presentedViewController { top = presented }
        top.present(opened, animated: true)
        return true
    }

    /// The app's library page over one network's titles. nil with no Jellyfin server signed in.
    static func page(for network: RemediaNetwork) -> HomeViewController? {
        RemediaNetworkStore.signedIn.map { page(over: RemediaNetworkPage.library(for: network, onServer: $0.id)) }
    }

    /// The app's library page over a library that stands for a network, for a genre, for a mood, or for a holiday.
    static func page(over library: MediaLibrary) -> HomeViewController {
        RemediaNetworkPage.provider = provider(for:)
        RemediaNetworkTitles.shared.forget(library.settingsKey)   // what is kept is from the last visit
        RemediaSeerrLists.shared.forget(visit: library.settingsKey)
        RemediaSeerrSource.install()   // a title its rows hold that the library lacks is described by Seerr
        // The title heads the page's list and nothing else. The page's top line says whose page it is,
        // so the list says what it is, "All Titles", and the network's name is not shown twice.
        // A genre's list is headed the same.
        return HomeViewController(mode: .library(key: library.settingsKey, title: String(localized: "All Titles")),
                                      providerLibrary: library)
    }

    // MARK: - What stands for a tile

    /// A tile in Home's list of the row's items. Of a kind Home never plays and has no menu
    /// for. Its id carries the tile's content, so the row draws its tiles again when a poster
    /// changes, and it has no artwork, so Home's top picture never takes it for a title.
    private static func item(_ tile: RemediaNetworks.Tile) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: "remedia-networks", itemID: "\(tile.network.key)|\(tile.hashValue)"),
            kind: .unknown, title: tile.network.name, sortTitle: nil, overview: nil, year: nil, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    /// The tile an item stands for. Its name alone when the row has changed since Home listed it.
    private static func tile(of item: MediaItem) -> RemediaNetworks.Tile? {
        let key = String(item.ref.itemID.prefix { $0 != "|" })
        return RemediaNetworkStore.shared.tiles.first { $0.network.key == key }
            ?? RemediaNetworks.network(key: key).map { RemediaNetworks.Tile(network: $0, count: 0, posters: []) }
    }

    // MARK: - What answers a network's page, a genre's, a mood's, and Discover's

    /// For a library that stands for a network, for a genre, for a mood, or for Discover: the server behind
    /// it, the libraries the sidebar shows, Home's Continue Watching, and every library, to know
    /// when one is hidden. A network's library names its server, and so do a genre's and a mood's.
    /// Discover's names none: the sidebar keeps that page, so it is of the Jellyfin server signed
    /// in when it asks.
    static func provider(for id: String) -> (any MediaProvider)? {
        let discover = id == RemediaDiscoverPage.providerID
        let named = (RemediaNetworkPage.server(ofProvider: id) ?? RemediaWayIn.server(ofProvider: id) ?? RemediaSeasonPage.server(ofProvider: id))
            .flatMap { MediaProviderRegistry.shared.providers[$0] as? JellyfinProvider }
        guard let server = discover ? RemediaNetworkStore.signedIn : named else { return nil }
        let serverID = server.id
        return RemediaNetworkProvider(server: server, kept: discover ? RemediaDiscover.kept : .shared,
                                      shown: { try await shownLibraries(of: server) },
                                      watching: { await watching(on: serverID) },
                                      everyLibrary: { await ServerDataStore.shared.libraries })
    }

    /// The libraries the sidebar shows, once the app has this server's.
    ///
    /// The app has a server's libraries when its first load of the server has ended, and a
    /// server that was asleep at launch leaves it with none. A page opened then read that as a
    /// server with nothing on it. So the server itself is asked: one that does
    /// not answer fails the page's question, and the page offers Try Again. One that answers has
    /// the app load it, and the page waits for that: the app's are the libraries the sidebar
    /// shows and hides. A load that then fails is a failure of the page's question too.
    // ponytail: no limit of its own. A server that names its libraries and then hangs keeps the
    // page behind Loading until the app's load gives up, thirty seconds a request.
    static func shownLibraries(of server: JellyfinProvider) async throws -> [MediaLibrary] {
        let servers = ServerDataStore.shared, serverID = server.id
        func loaded() -> Bool { servers.libraries.contains { $0.providerID == serverID } }
        // Only a library the app lists is waited for: a server with Live TV alone never has one here.
        if !loaded(), try await server.libraries().contains(where: { ServerDataStore.browsableKinds.contains($0.kind) }) {
            if !servers.isLoading { servers.reload() }
            while servers.isLoading, !loaded() { try await Task.sleep(for: .milliseconds(50)) }
            // The server named its libraries and the app's own load of them failed: not a server with none.
            guard loaded() else { throw MediaProviderError.unreachable }
        }
        return servers.visibleLibraries
    }

    /// Home's Continue Watching row of one server, once the servers have loaded. The change that
    /// brings a page back for its rows makes the servers load again too, and the row is of that
    /// answer. Two seconds at most: after that the page takes the row as it is.
    private static func watching(on serverID: String) async -> [MediaItem] {
        let servers = ServerDataStore.shared
        let patience = ContinuousClock.now + .seconds(2)
        while servers.isLoading, ContinuousClock.now < patience { try? await Task.sleep(for: .milliseconds(50)) }
        let row = servers.homeRows.first { $0.isContinueWatching && $0.providerID == serverID }
        return RemediaContinueWatching.listed(row?.items ?? [])
    }
}

/// One network's tile: its logo or its name at the left, its three newest posters fanned at the
/// right. The fan opens while the tile is in focus.
final class RemediaNetworkTileCell: UICollectionViewCell {
    static let reuseID = "RemediaNetworkTileCell"
    /// Marks a poster's view, so a test can count them.
    static let posterID = "remedia.network.poster"
    /// Marks the logo's view.
    static let logoID = "remedia.network.logo"

    /// Where the tile's logo comes from: the app's own, unless a test hands the cell another
    /// before it is configured.
    var logos = RemediaNetworkLogos.shared

    private let card = TVCardView()
    private let plate = RemediaNetworkPlate()
    private var network: RemediaNetwork?
    /// The address of the logo the tile shows, or is waiting for.
    private var shown: URL?
    /// How long the name's place is left empty for a logo on its way.
    private static let patience: Duration = .seconds(1)
    private var loading: Task<Void, Never>?
    /// The radius TVCardView gives its platter (see ContinueWatchingCell): a larger clip shows the platter.
    private let cornerRadius: CGFloat = {
        if #available(tvOS 27, *) { return 20 }
        return 12
    }()
    private static let restingRim = UIColor(white: 1, alpha: 0.07).cgColor

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.clipsToBounds = false
        clipsToBounds = false
        // The host is TVUIKit's focused size: the card rests its content short of it.
        let host = RemediaNetworkRow.tile.hostSize
        card.translatesAutoresizingMaskIntoConstraints = false
        card.contentSize = host
        contentView.addSubview(card)
        plate.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(plate)
        card.contentView.layer.borderColor = Self.restingRim
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: host.width),
            card.heightAnchor.constraint(equalToConstant: host.height),
            plate.topAnchor.constraint(equalTo: card.contentView.topAnchor),
            plate.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor),
            plate.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor),
            plate.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor),
        ])
        // A logo is a picture: the network's name is what is read out.
        isAccessibilityElement = true
        accessibilityTraits = .button
        // The logos are asked for after Home has drawn. A tile takes its own in place when it
        // arrives: drawing the row again could take focus from the tile in the user's hand.
        NotificationCenter.default.addObserver(self, selector: #selector(logosChanged(_:)),
                                               name: RemediaNetworkLogos.changedNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ tile: RemediaNetworks.Tile) {
        network = tile.network
        accessibilityLabel = tile.network.name
        plate.show(tile)
        showLogo()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        plate.setOpen(false, animated: false)
        loading?.cancel()
        loading = nil
        shown = nil
        network = nil
        plate.show(.name)
    }

    @objc private func logosChanged(_ note: Notification) {
        guard (note.object as AnyObject?) === logos else { return }
        showLogo()
    }

    /// The network's logo where Seerr has given one: at once when it is in memory, else when it
    /// has loaded, with the name's place left empty for a moment meanwhile. The name where there
    /// is none, and where it will not load.
    private func showLogo() {
        let url = network.flatMap { logos.url(for: $0) }
        if url != nil, url == shown { return }
        loading?.cancel()
        loading = nil
        shown = url
        guard let network, url != nil else { return plate.show(.name) }
        if let cached = logos.cachedPicture(for: network) { return plate.show(.logo(cached)) }
        plate.show(.loading)
        loading = Task { [weak self, logos] in
            // A logo usually comes at once. A slow one leaves the tile without a name this long only.
            let named = Task { [weak self] in
                try? await Task.sleep(for: Self.patience)
                guard let self, !Task.isCancelled, self.shown == url else { return }
                self.plate.show(.name)
            }
            let picture = await logos.picture(for: network)
            named.cancel()
            guard let self, !Task.isCancelled, self.shown == url else { return }
            self.plate.show(picture.map { .logo($0) } ?? .name)
        }
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let focused = context.nextFocusedView === self || context.nextFocusedView?.isDescendant(of: self) == true
        setFanOpen(focused, animated: true)
        // Apple's floating view clears its rim while in focus.
        card.contentView.layer.borderColor = focused ? UIColor.clear.cgColor : Self.restingRim
    }

    /// The posters fan open while the tile is in focus.
    func setFanOpen(_ open: Bool, animated: Bool) {
        plate.setOpen(open, animated: animated)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        card.contentView.layer.cornerRadius = cornerRadius
        card.contentView.layer.cornerCurve = .continuous
        card.contentView.clipsToBounds = true
        card.contentView.layer.borderWidth = 1
        CATransaction.commit()
    }
}

/// The inside of a tile. Laid out in the tile's own measure, 410 pt wide, and scaled to
/// whatever size the card gives it.
private final class RemediaNetworkPlate: UIView {
    /// What stands for the network at the tile's left.
    enum Mark {
        case name
        /// A logo is on its way: nothing yet.
        case loading
        case logo(UIImage)
    }

    private static let width: CGFloat = 410
    /// The room a logo fits in, 30 pt from the left and centred top to bottom.
    private static let logoBox = CGSize(width: 148, height: 84)
    /// A poster of the fan, at rest.
    private static let poster = CGSize(width: 104, height: 156)
    /// From the back of the fan to the front: where a poster's left edge is, how far it is
    /// turned at rest and while the fan is open, how far it moves while open, and how much it
    /// is darkened. The front one is the newest title's.
    private static let fan: [(left: CGFloat, turn: CGFloat, open: CGFloat, moved: CGPoint, dimmed: CGFloat)] = [
        (212, -12, -12, CGPoint(x: 0, y: 8), 0.45),   // the back one only sinks: turned or moved left, its corner comes over the logo
        (246, -3, -3, .zero, 0.2),
        (286, 7, 10, CGPoint(x: 6, y: -2), 0),
    ]

    private let backing = CAGradientLayer()
    private let name = UILabel()
    private let logo = UIImageView()
    private let posters = (0..<3).map { _ in UIImageView() }
    private var urls: [URL] = []
    private var loads: [Task<Void, Never>] = []
    private var isOpen = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backing.colors = [UIColor(red: 0.137, green: 0.137, blue: 0.153, alpha: 1).cgColor,
                          UIColor(red: 0.09, green: 0.09, blue: 0.102, alpha: 1).cgColor]
        backing.startPoint = CGPoint(x: 0, y: 0)
        backing.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(backing)
        name.textColor = .white
        name.numberOfLines = 2
        addSubview(name)
        logo.accessibilityIdentifier = RemediaNetworkTileCell.logoID
        logo.contentMode = .scaleAspectFit
        logo.isHidden = true
        addSubview(logo)
        for (place, poster) in posters.enumerated() {
            poster.accessibilityIdentifier = RemediaNetworkTileCell.posterID
            poster.contentMode = .scaleAspectFill
            poster.clipsToBounds = true
            poster.backgroundColor = UIColor(white: 1, alpha: 0.08)
            poster.layer.cornerCurve = .continuous
            poster.layer.anchorPoint = CGPoint(x: 0.5, y: 1)   // a poster turns about the middle of its foot
            let shade = UIView()
            shade.backgroundColor = UIColor(white: 0, alpha: Self.fan[place].dimmed)
            shade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            poster.addSubview(shade)
            addSubview(poster)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The front of the fan is the newest poster. With fewer than three, the back ones are left out.
    func show(_ tile: RemediaNetworks.Tile) {
        name.text = tile.network.name
        let front = Array(tile.posters.prefix(posters.count))
        if front != urls {
            urls = front
            loads.forEach { $0.cancel() }
            loads = []
            for (place, poster) in posters.enumerated() {
                let url = urls[safe: posters.count - 1 - place]
                poster.isHidden = url == nil
                poster.image = url.flatMap { ImageCacheManager.shared.cachedImage(for: $0) }
                guard let url, poster.image == nil else { continue }
                loads.append(Task { [weak self, weak poster] in
                    let image = await ImageCacheManager.shared.image(for: url)
                    guard let self, let poster, self.urls.contains(url), !Task.isCancelled else { return }
                    poster.image = image
                })
            }
        }
        setNeedsLayout()
    }

    func show(_ mark: Mark) {
        switch mark {
        case .name:
            logo.image = nil
            name.isHidden = false
        case .loading:
            logo.image = nil
            name.isHidden = true
        case .logo(let picture):
            logo.image = picture
            name.isHidden = true
        }
        logo.isHidden = logo.image == nil
        setNeedsLayout()
    }

    /// The posters move apart while the tile is in focus: the front one turns and lifts, the back one sinks.
    func setOpen(_ open: Bool, animated: Bool) {
        guard open != isOpen else { return }
        isOpen = open
        guard animated else { return place() }
        RemediaMotion.animate(RemediaMotion.quick) { self.place() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backing.frame = bounds
        CATransaction.commit()
        let unit = bounds.width / Self.width
        // With no poster the name has the tile's width. Beside posters it keeps to the logo's box:
        // the fan opens toward it in focus.
        let room = urls.isEmpty ? Self.width - 60 : Self.logoBox.width
        name.font = .systemFont(ofSize: Self.nameSize(name.text ?? "", in: room) * unit, weight: .heavy)
        name.frame = CGRect(x: 30 * unit, y: 0, width: room * unit, height: bounds.height)
        if let picture = logo.image?.size, picture.width > 0, picture.height > 0 {
            // Whole, whatever its shape: as wide or as tall as the box allows.
            let fit = min(Self.logoBox.width / picture.width, Self.logoBox.height / picture.height) * unit
            let size = CGSize(width: picture.width * fit, height: picture.height * fit)
            logo.frame = CGRect(x: 30 * unit, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        }
        place()
    }

    private func place() {
        let unit = bounds.width / Self.width
        for (poster, spot) in zip(posters, Self.fan) {
            let moved = isOpen ? spot.moved : .zero
            poster.transform = .identity
            poster.bounds.size = CGSize(width: Self.poster.width * unit, height: Self.poster.height * unit)
            poster.layer.cornerRadius = 12 * unit
            poster.center = CGPoint(x: (spot.left + Self.poster.width / 2 + moved.x) * unit,
                                    y: (38 + Self.poster.height + moved.y) * unit)
            poster.transform = CGAffineTransform(rotationAngle: (isOpen ? spot.open : spot.turn) * .pi / 180)
        }
    }

    /// The largest size at which the name fits its side of the tile in two lines with no word broken.
    private static func nameSize(_ name: String, in width: CGFloat) -> CGFloat {
        let sizes: [CGFloat] = [46, 40, 34, 30, 26, 22]
        return sizes.first { size in
            let font = UIFont.systemFont(ofSize: size, weight: .heavy)
            let words = name.split(separator: " ").map { (String($0) as NSString).size(withAttributes: [.font: font]).width }
            let lines = (name as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                        options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil)
            return (words.max() ?? 0) <= width && lines.height <= font.lineHeight * 2 + 1
        } ?? 22
    }
}
