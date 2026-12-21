// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeasonRow.swift
//  Remedia
//
//  The holiday's section on the Search page at rest. While a holiday
//  is near, the page's first titles are his own films, series and episodes of it, under the
//  holiday's name: one of the best films not watched in the holiday's days on one large card, another each day,
//  and the rest in a row of small cards under it, the films first. Which holiday, and which titles,
//  is `RemediaSeasons` in RemediaCore.
//  Discover's provider asks for them beside its own rows (`RemediaDiscover.swift`), as one row.
//
//  The page has that row as two sections (`split`): the large card's, under the holiday's name,
//  and the row of the rest, with no name of its own. Both are rows of titles like any other:
//  Select opens the title and a long press its menu, by the page's own lines. What is the
//  season's is its cards, drawn here and handed to the page through the Networks row's hooks
//  (`RemediaNetworkRow`): the large one under the shelf's tile kind `.featured`, the small ones
//  on the Networks row's own tile. And one move: Down from the large card, which a guide of the
//  row's own hands to the row's first card (`RemediaSeasonRowEntry`).
//
//  A holiday with more titles than the section shows has a More card as the row's last
//  (`RemediaSeasonMoreCell`). It is no title: Select on it opens the holiday's page (`open`), the
//  app's library page over a library that stands for the holiday (`RemediaSeasonPage`), with every
//  title of it. Its episodes are a row of that page, drawn with the section's small cards.
//

import TVUIKit
import UIKit

@MainActor
enum RemediaSeasonRow {
    /// The holiday the page features now. A test names one, and puts `todays` back.
    static var holiday: () -> RemediaHoliday? = todays

    /// Today's, where the device is and by its region. None in a test run, unless the start names
    /// a day (`RemediaSeasons.today`).
    static let todays: () -> RemediaHoliday? = {
        RemediaSeasons.today(now: Date(), environment: ProcessInfo.processInfo.environment)
            .flatMap { RemediaSeasons.holiday(on: $0, region: Locale.current.region?.identifier) }
    }

    /// The first of the holiday's days, which a film watched since then gives the large card up by.
    /// A test names one, and puts `todaysBeginning` back.
    static var began: () -> Date? = todaysBeginning

    /// Today's holiday's, where the device is and by its region. None in a test run, unless the
    /// start names a day.
    static let todaysBeginning: () -> Date? = {
        let region = Locale.current.region?.identifier
        guard let today = RemediaSeasons.today(now: Date(), environment: ProcessInfo.processInfo.environment),
              let holiday = RemediaSeasons.holiday(on: today, region: region) else { return nil }
        return RemediaSeasons.began(holiday, on: today, region: region)
    }

    /// The large card's section on the page: the row Discover's provider makes, under the id the
    /// page gives a row of its provider's.
    static let sectionID = HomeSectionID(raw: ServerDataStore.rowID(RemediaDiscoverPage.providerID, RemediaSeasons.rowID))
    /// The section of the row under the large card. The page's own: the provider makes no such row.
    static let moreID = HomeSectionID(raw: ServerDataStore.rowID(RemediaDiscoverPage.providerID, RemediaSeasons.rowID + "More"))

    /// The large card: from margin to margin, 1760 by 520 pt. No taller, so that the row under it
    /// is whole on the screen with it, and the next row's name under that.
    static let tile = MediaRowMetrics.Tile(art: CGSize(width: MediaRowMetrics.gridWidth(columns: 1), height: 520), lockup: .card)

    /// Whether `section` is one of the holiday's two.
    static func isRow(_ section: HomeSectionData) -> Bool { section.id == sectionID || section.id == moreID }

    /// Whether `section` is the row of episodes on a holiday's page (`RemediaNetworkProvider.seasonAnswer`):
    /// by the id the page gives a row of its provider's. Its cards are the section's small ones.
    static func isEpisodes(_ section: HomeSectionData) -> Bool {
        section.id.raw.hasSuffix(ServerDataStore.rowID(RemediaSeasonPage.providerSuffix, RemediaSeasonPage.episodesRowID))
    }

    /// The section's two rows can come onto a page that is drawn, and go from one: on Home when its titles are
    /// read (`RemediaSeasonStore`) or the season is over, on the Search page when its rows are asked again. Above a
    /// row in focus they must not push it down the screen, nor pull it up: the page holds that row where it is.
    static func comesLate(_ id: HomeSectionID) -> Bool { id == sectionID || id == moreID }

    /// The page's sections with the holiday's in two: its first title, the large card's, under
    /// the holiday's name, and the rest right after it in a row with no name of its own. A
    /// holiday of one title is its large card alone. Neither part is asked for more of itself.
    ///
    /// The large card is a film's (`largeCard`). A holiday with no film has none: what it features
    /// is one row of small cards, under the holiday's name. The year's section, whose first card
    /// is no title, says that its first is its large card whatever it is.
    static func split(_ sections: [HomeSectionData], largeCard: (MediaItem) -> Bool = { $0.kind == .movie }) -> [HomeSectionData] {
        sections.flatMap { section -> [HomeSectionData] in
            guard section.id == sectionID else { return [section] }
            // The day's film on the large card (`RemediaSeasons.turned`). The year's card is no film, and does not turn.
            var section = section
            section.items = RemediaSeasons.turned(section.items, on: RemediaGenreRow.day(), since: began())
            guard let first = section.items.first else { return [section] }
            func part(_ id: HomeSectionID, _ title: String?, _ items: [MediaItem]) -> HomeSectionData {
                HomeSectionData(id: id, kind: section.kind, title: title, headerStyle: section.headerStyle, totalSize: nil, items: items,
                                hubKey: nil, hubIdentifier: nil)
            }
            guard largeCard(first) else { return [part(moreID, section.title, section.items)] }
            guard section.items.count > 1 else { return [section] }
            return [part(sectionID, section.title, [first]), part(moreID, nil, Array(section.items.dropFirst()))]
        }
    }

    /// Home's sections of the holiday, which stand under Continue Watching there,
    /// of the titles Home's store holds (`RemediaSeasonStore`): the large
    /// card's under the holiday's name, and the row of the rest. They go by the ids the Search page's two have, so
    /// the cards, the room between the two rows, the way down from the large card and the place the section rests
    /// are that page's. None out of season, the day after the holiday too, though the store has yet to ask again.
    ///
    /// With no holiday's section Home has the year's there, at the turn of the year (`RemediaYearRow`): the same
    /// two ids, with cards of its own. Neither with the section switched off in Settings (`RemediaSeasonStore.isOn`).
    static func onHome() -> [HomeSectionData] {
        let store = RemediaSeasonStore.shared
        guard store.isOn else { return [] }
        guard let held = store.holiday, held == holiday(), !store.titles.isEmpty else { return RemediaYearRow.sections() }
        return split([.hub(id: sectionID, title: held.name, items: store.titles, isContinueWatching: false, hubKey: nil, hubIdentifier: nil)])
    }

    /// `items`, the titles of Home's top picture, without those Home's section features:
    /// the top picture does not repeat the row under it. A featured episode's card
    /// is its show's picture, so its show goes too, and so does an episode of a series the section features. As they
    /// came while Home has no section, and when that would leave the top picture with nothing.
    // ponytail: taken out of the ten the top picture picked, so it shows fewer than ten when it held one of
    // them. Pick ten from what is left if that shows.
    static func besideHomesSection(_ items: [MediaItem]) -> [MediaItem] {
        let featured = Set(onHome().flatMap(\.items).flatMap { [$0.ref, $0.grandparentRef].compactMap { $0 } })
        guard !featured.isEmpty else { return items }
        let rest = items.filter { !featured.contains($0.ref) && !($0.grandparentRef.map(featured.contains) ?? false) }
        return rest.isEmpty ? items : rest
    }

    /// `layout`, the page's own for a row, with the row under the large card stood 88 pt under
    /// it, artwork to artwork: the two rows' cells edge to edge. Any other section's as it came.
    ///
    /// The page lays a row with no name under the room it leaves below the row before, and 8 pt
    /// more: 124.5 pt under the large card, which read as another section whose name was
    /// missing. So the row is taken up by the room under the large card's row, and given the
    /// room a named row has under it: the next row's name stands where it does under any row.
    /// No closer than edge to edge: whether a cell over another's keeps focus from a card is the
    /// focus engine's to say, and only an Apple TV would show it.
    static func spaced(_ layout: NSCollectionLayoutSection, for section: HomeSectionData) -> NSCollectionLayoutSection {
        // A row that stands alone, under the holiday's name (no film, so no large card), is a row like any other.
        guard section.id == moreID, section.title == nil else { return layout }
        layout.contentInsets.top = -MediaRowMetrics.shelfInsets(for: tile).bottom
        layout.contentInsets.bottom = MediaRowMetrics.shelfInsets(for: RemediaNetworkRow.tile).bottom
        return layout
    }

    /// How far down the screen the section's name stands while the section has focus: tvOS's safe
    /// area at the top of a screen.
    static let nameTop: CGFloat = 60

    /// Where the page rests while one of the section's two rows has focus: with the section's
    /// name at the top of the screen. nil for any other row, which rests where the page rests it.
    ///
    /// The large card and the row under it are one section on the screen, so both rest in that
    /// one place: the card and the row are whole on the screen, with the next row's name at its
    /// foot, and Down from the card or Up from the row moves focus and not the page. Held to the
    /// page's own rule the row would rest in the middle of the screen, the card cut off above it.
    ///
    /// The page rests the first row under a top picture on a band 390 pt down, where the large
    /// card ran past the foot of the screen, and every deeper row in the middle of the screen,
    /// where the top picture's dots stood right over the card and read as the section's own (both
    /// seen, 2026-11-14, of the first look's cards). At the top, nothing of the top picture is
    /// over the section. The section rests there whether it is first under the top picture or
    /// under Recently Searched, so it does not change its place because a title was opened from a
    /// search.
    ///
    /// First on the page (no top picture, nothing searched lately) the large card is right under
    /// tvOS's keys, which are on screen only at the page's top. There the page moves no further
    /// than the card needs to be whole on screen, which under a keyboard of one row is not at
    /// all. With the keys off the screen, tvOS's own move up from the card put focus on them
    /// where nobody sees it (seen with the Search tab's hand-off for a press switched off, which
    /// is what a swipe gets). The row under the card does not fit under the keys with it, so with
    /// focus in the row the section rests as it does everywhere else. Up from the row is the card,
    /// which brings the page back to its top.
    static func restingY(forSection index: Int, of sections: [HomeSectionData], in list: UICollectionView) -> CGFloat? {
        // A row that stands alone, under the holiday's name, rests where the page rests any row.
        guard sections.indices.contains(index), isRow(sections[index]), sections[index].id == sectionID || sections[index].title == nil
        else { return nil }
        // The section's name is over its large card, which is the row before the row of the rest.
        let card = sections[index].id == moreID ? index - 1 : index
        let header = UICollectionView.elementKindSectionHeader
        guard card >= 0, let name = list.layoutAttributesForSupplementaryElement(ofKind: header, at: IndexPath(item: 0, section: card))?.frame
        else { return nil }
        let top = -list.adjustedContentInset.top
        let end = max(0, list.contentSize.height + list.contentInset.bottom - list.bounds.height)
        var rest = name.minY - nameTop
        if index == 0, let row = list.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))?.frame {
            rest = min(rest, row.maxY - list.bounds.height)
        }
        return max(top, min(rest, end))
    }

    /// The card at `indexPath` of one of the section's two rows: the large card, or a small one
    /// of the row under it, the More card among them. A small one too for the row of episodes on
    /// a holiday's page. nil for any other row. The year's section goes by the same two ids,
    /// and its cards are its own.
    static func cell(in list: UICollectionView, at indexPath: IndexPath, section: HomeSectionData) -> UICollectionViewCell? {
        guard isRow(section) || isEpisodes(section) else { return nil }
        if let cell = RemediaYearRow.cell(in: list, at: indexPath, section: section) { return cell }
        if section.id == moreID { RemediaSeasonRowEntry.stand(over: list) }
        let item = section.items[safe: indexPath.item]
        if let item, RemediaSeasons.isMore(item) {
            list.register(RemediaSeasonMoreCell.self, forCellWithReuseIdentifier: RemediaSeasonMoreCell.reuseID)
            let cell = list.dequeueReusableCell(withReuseIdentifier: RemediaSeasonMoreCell.reuseID, for: indexPath)
            (cell as? RemediaSeasonMoreCell)?.configure(of: RemediaSeasons.holiday(ofMore: item))
            return cell
        }
        let card: RemediaFeaturedCardCell.Type = section.id == sectionID ? RemediaFeaturedCardCell.self : RemediaFeaturedRowCardCell.self
        // Registered here, not in the shelf's own list of cells.
        list.register(card, forCellWithReuseIdentifier: card.reuseID)
        let cell = list.dequeueReusableCell(withReuseIdentifier: card.reuseID, for: indexPath)
        if let item { (cell as? RemediaFeaturedCardCell)?.configure(item: item) }
        return cell
    }

    /// Opens the holiday's page over `page` when the card at `index` of `section` is the More card.
    /// False for any other card: a title, which the page opens as it opens any row's. The page is
    /// of the Jellyfin server signed in, as a mood's is.
    static func open(_ section: HomeSectionData, _ index: Int, from page: UIViewController) -> Bool {
        guard isRow(section), let holiday = section.items[safe: index].flatMap(RemediaSeasons.holiday(ofMore:)) else { return false }
        guard let server = RemediaNetworkStore.signedIn else { return true }
        var top = page
        while let presented = top.presentedViewController { top = presented }
        top.present(RemediaNetworkRow.page(over: RemediaSeasonPage.library(for: holiday, onServer: server.id)), animated: true)
        return true
    }

    /// Whose card it is: the title's, and an episode's is its show's, by name or by logo.
    static func name(of item: MediaItem) -> String {
        item.kind == .episode ? item.seriesTitle ?? item.title : item.title
    }

    /// The card's line: "Movie · 1987 · Comedy", "TV Show · 1964 · Comedy", or an episode's
    /// "S5, E8 · The One with All the Thanksgivings". What the server does not know is left out.
    static func line(of item: MediaItem) -> String {
        let parts: [String?]
        if item.kind == .episode {
            let number = item.seasonNumber.flatMap { season in item.episodeNumber.map { String(localized: "S\(season), E\($0)") } }
            parts = [number, item.title]
        } else {
            parts = [item.kind == .movie ? String(localized: "Movie") : String(localized: "TV Show"),
                     item.year.map { String($0) }, item.genres?.first]
        }
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
}

/// A card of the holiday's section: the title's wide picture, with its logo (or its name where it
/// has none) over one line. This is the large card, across the screen, with the title's
/// description under the line. A card of the row under it (`RemediaFeaturedRowCardCell`) is the
/// same card small, without the description. Built the way `RemediaShowCardCell` is, on TVUIKit's
/// card.
class RemediaFeaturedCardCell: UICollectionViewCell {
    /// What differs between the large card and a card of the row under it.
    struct Look {
        let tile: MediaRowMetrics.Tile
        /// The largest a logo is drawn.
        let logoBox: CGSize
        /// How far the words stand in from the card's left edge, and how far the line's foot is
        /// above the card's.
        let inset: CGFloat
        let lineFoot: CGFloat
        /// The sizes of the name's letters and the line's, and how far over the line the logo
        /// and the name stand.
        let nameSize: CGFloat
        let lineSize: CGFloat
        let logoGap: CGFloat
        let nameGap: CGFloat
        /// The large card's alone: the title's description under the line, a shade down the
        /// picture's left side, and a picture read at a top picture's size.
        let isLarge: Bool

        static let large = Look(tile: RemediaSeasonRow.tile, logoBox: CGSize(width: 480, height: 150), inset: 56, lineFoot: 136,
                                nameSize: 56, lineSize: 28, logoGap: 22, nameGap: 14, isLarge: true)
        static let small = Look(tile: RemediaNetworkRow.tile, logoBox: CGSize(width: 190, height: 76), inset: MediaProgressInfoBar.leadingInset,
                                lineFoot: 14, nameSize: 28, lineSize: 20, logoGap: 8, nameGap: 4, isLarge: false)
    }

    class var look: Look { .large }
    class var reuseID: String { "RemediaFeaturedCardCell" }

    private let card = TVCardView()
    private let picture = UIImageView()
    /// Darken the foot of the picture and, on the large card, its left side, under the words. A
    /// card whose words stand elsewhere hides them, and has a shade of its own (`RemediaYearCardCell`).
    let foot = GradientView(.axial, from: CGPoint(x: 0.5, y: 0.42), to: CGPoint(x: 0.5, y: 1), alphas: [0, 0.82], locations: nil)
    let side = GradientView(.axial, from: CGPoint(x: 0, y: 0.5), to: CGPoint(x: 0.58, y: 0.5), alphas: [0.6, 0], locations: nil)
    private let logo = UIImageView()
    private let nameLabel = UILabel()
    private let lineLabel = UILabel()
    private let overviewLabel = UILabel()
    /// Remedia: the tick a watched title wears, as a show's card in a library does (`RemediaShowCardCell`).
    private let tick = RemediaEpisodeCardCell.mark("checkmark.circle", size: 34, symbol: 26)
    private(set) var watchedTickShown = false
    private var logoWidth: NSLayoutConstraint!
    private var logoHeight: NSLayoutConstraint!
    // The large card's width, which is the page's: 1800 pt with its focus growth on a page as wide as the screen, less on one that is
    // not (Search beside tvOS's Grid keyboard). The picture is 16:9 of it, cut to the card's height.
    private var cardWidth: NSLayoutConstraint!
    private var pictureHeight: NSLayoutConstraint!
    private var pictureTop: NSLayoutConstraint!
    /// Moves on with every title the card is given, so a picture that arrives late for the title
    /// before is dropped.
    private var showing: UInt64 = 0
    /// The loads of the pictures this card shows (its wide picture, its logo), stopped when the card
    /// is given another title or handed on.
    private var loads: [Task<Void, Never>] = []

    /// How wide the large card's words run.
    private static let wordsWidth: CGFloat = 900
    /// The share of the picture's cut that comes off its top: a 16:9 picture is taller than the
    /// large card, and what matters in one is more often above its middle than below.
    private static let cutOffTheTop: CGFloat = 0.26
    private static let restingRim = UIColor(white: 1, alpha: 0.03).cgColor

    /// TVCardView puts its platter back to the system's corner on every focus change, and a rounder
    /// clip shows the platter past the corners, as measured on the Continue Watching card.
    private let cornerRadius: CGFloat = {
        if #available(tvOS 27, *) { return 20 }
        return 12
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.clipsToBounds = false
        clipsToBounds = false
        isAccessibilityElement = true

        let look = Self.look, host = look.tile.hostSize
        card.translatesAutoresizingMaskIntoConstraints = false
        card.contentSize = host
        contentView.addSubview(card)

        let content = card.contentView
        // Solid: TVCardView lights a card in focus from behind, and one it shows through (no
        // picture yet) turns white under the title's name.
        content.backgroundColor = UIColor(white: 0.12, alpha: 1)
        content.layer.borderColor = Self.restingRim
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        logo.contentMode = .scaleAspectFit
        nameLabel.font = .systemFont(ofSize: look.nameSize, weight: .bold)
        nameLabel.textColor = .white
        nameLabel.numberOfLines = 2
        lineLabel.font = .systemFont(ofSize: look.lineSize, weight: .semibold)
        lineLabel.textColor = UIColor(white: 1, alpha: 0.92)
        overviewLabel.font = .systemFont(ofSize: 25, weight: .regular)
        overviewLabel.textColor = UIColor(white: 1, alpha: 0.74)
        overviewLabel.numberOfLines = 2
        overviewLabel.isHidden = !look.isLarge
        side.isHidden = !look.isLarge
        for view in [picture, foot, side, logo, nameLabel, lineLabel, overviewLabel, tick] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        logoWidth = logo.widthAnchor.constraint(equalToConstant: 0)
        logoHeight = logo.heightAnchor.constraint(equalToConstant: 0)
        // The picture is as wide as the card and 16:9. That is taller than the large card, which
        // cuts it. A small card is a little taller than 16:9 of its width, and its picture fills it.
        cardWidth = card.widthAnchor.constraint(equalToConstant: host.width)
        pictureHeight = picture.heightAnchor.constraint(equalToConstant: 0)
        pictureTop = picture.topAnchor.constraint(equalTo: content.topAnchor)
        fitPicture(toCardWidth: host.width)
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            cardWidth,
            card.heightAnchor.constraint(equalToConstant: host.height),

            picture.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            picture.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            pictureTop,
            pictureHeight,
            foot.topAnchor.constraint(equalTo: content.topAnchor),
            foot.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            foot.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            foot.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            side.topAnchor.constraint(equalTo: content.topAnchor),
            side.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            side.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            side.trailingAnchor.constraint(equalTo: content.trailingAnchor),

            // The line has a place of its own, so it does not move from card to card whatever
            // the description's length. The logo or the name stands on it, the description under it.
            lineLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: look.inset),
            lineLabel.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -look.lineFoot),
            // 999: TVCardView lays its content out at zero width first.
            lineLabel.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -look.inset).withPriority(999),
            overviewLabel.leadingAnchor.constraint(equalTo: lineLabel.leadingAnchor),
            overviewLabel.topAnchor.constraint(equalTo: lineLabel.bottomAnchor, constant: 14),
            overviewLabel.widthAnchor.constraint(lessThanOrEqualToConstant: Self.wordsWidth),
            overviewLabel.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -look.inset).withPriority(999),
            logo.leadingAnchor.constraint(equalTo: lineLabel.leadingAnchor),
            logo.bottomAnchor.constraint(equalTo: lineLabel.topAnchor, constant: -look.logoGap),
            logoWidth, logoHeight,
            tick.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            tick.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            nameLabel.leadingAnchor.constraint(equalTo: lineLabel.leadingAnchor),
            nameLabel.bottomAnchor.constraint(equalTo: lineLabel.topAnchor, constant: -look.nameGap),
            nameLabel.widthAnchor.constraint(lessThanOrEqualToConstant: Self.wordsWidth),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -look.inset).withPriority(999),
        ])
        clear()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemediaFeaturedCardCell is not Storyboard-backed") }

    /// The picture: as wide as the card and 16:9, which is taller than the large card, and cut. A small card is a little
    /// taller than 16:9 of its width, and its picture fills it.
    private func fitPicture(toCardWidth width: CGFloat) {
        let host = Self.look.tile.hostSize
        let height = max(host.height, width * 9 / 16)
        pictureHeight.constant = height
        pictureTop.constant = -(height - host.height) * Self.cutOffTheTop
    }

    /// How wide the large card is now: the cell's, which is the page's less its two margins and its focus growth.
    /// nil for a card of the row under it, and while the cell has no width. `RemediaYearCardCell` lays its words by it.
    var largeCardWidth: CGFloat? {
        guard Self.look.isLarge, bounds.width > 0 else { return nil }
        return bounds.width
    }

    override func layoutSubviews() {
        // Remedia: the large card is as wide as its cell, which is narrower than the screen's on Search beside the Grid keyboard
        if let width = largeCardWidth, abs(width - cardWidth.constant) > 0.5 {
            cardWidth.constant = width
            card.contentSize = CGSize(width: width, height: Self.look.tile.hostSize.height)
            fitPicture(toCardWidth: width)
        }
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

    /// The title's wide picture, under its logo or its name and its line, and on the large card
    /// its description.
    func configure(item: MediaItem) {
        configure(name: RemediaSeasonRow.name(of: item), line: RemediaSeasonRow.line(of: item), overview: item.overview,
                  picture: item.artwork.backdrop, logo: item.artwork.logo)
        // Remedia: a watched title says so, as a show's card does.
        watchedTickShown = RemediaLibraryList.watching(item) == .watched
        tick.isHidden = !watchedTickShown
    }

    /// A wide picture, under a logo or a name and a line, and on the large card a description:
    /// a title's (`configure(item:)`), or those of a card that is no title (`RemediaYearRow`).
    func configure(name: String, line: String, overview: String? = nil, picture wide: URL?, logo: URL? = nil) {
        clear()
        let isLarge = Self.look.isLarge
        accessibilityLabel = [name, line].filter { !$0.isEmpty }.joined(separator: ", ")
        nameLabel.text = name
        lineLabel.text = line
        overviewLabel.text = isLarge ? overview : nil
        // No name while a logo is on its way: letters that turn into a logo are a flicker. A logo
        // that will not load leaves the name.
        nameLabel.isHidden = logo != nil
        // The large card is nearly the screen's width, so its picture is read at the size a top
        // picture is: the title's page then opens on a picture the cache already holds. A small
        // card's is read at the size any card's is.
        show(wide, quality: isLarge ? .full : .thumb) { [weak self] in self?.picture.image = $0 }
        show(logo, quality: .thumb) { [weak self] in self?.setLogo($0) }
    }

    private func clear() {
        showing &+= 1
        loads.forEach { $0.cancel() }
        loads = []
        accessibilityLabel = nil
        picture.image = nil
        setLogo(nil)
        nameLabel.text = nil
        lineLabel.text = nil
        overviewLabel.text = nil
        watchedTickShown = false
        tick.isHidden = true
    }

    private func setLogo(_ image: UIImage?) {
        logo.image = image
        logo.isHidden = image == nil
        nameLabel.isHidden = image != nil
        guard let size = image?.size, size.width > 0, size.height > 0 else { return }
        let box = Self.look.logoBox
        let scale = min(box.width / size.width, box.height / size.height)
        logoWidth.constant = size.width * scale
        logoHeight.constant = size.height * scale
    }

    /// Hands `use` the image at `url`, or nil when it cannot be had: now when the image cache has
    /// it in memory, and when it arrives otherwise, unless the card has been given another title
    /// by then.
    private func show(_ url: URL?, quality: ImageQuality, use: @escaping (UIImage?) -> Void) {
        guard let url else { return }
        if let cached = ImageCacheManager.shared.cachedImage(for: url, quality: quality) { return use(cached) }
        let asked = showing
        loads.append(Task { [weak self] in
            let image = await ImageCacheManager.shared.image(for: url, quality: quality)
            await MainActor.run {
                guard let self, self.showing == asked else { return }
                use(image)
            }
        })
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        clear()
    }
}

extension RemediaFeaturedCardCell: PreviewSourceTile {
    var previewArtworkView: UIView { card.contentView }
    var previewCornerRadius: CGFloat { cornerRadius }
    var previewArtworkLoaded: Bool { picture.image != nil }
}

/// A card of the row under the holiday's large card: the same card, small.
final class RemediaFeaturedRowCardCell: RemediaFeaturedCardCell {
    override class var look: Look { .small }
    override class var reuseID: String { "RemediaFeaturedRowCardCell" }
}

/// The More card, last in the row under the holiday's large card when the holiday has more titles
/// than the section shows: the size of the row's cards, a plain plate with a word and a chevron,
/// and no picture, so it does not read as a title. It takes focus as a card does (TVUIKit's card),
/// and Select opens the holiday's page (`RemediaSeasonRow.open`).
final class RemediaSeasonMoreCell: UICollectionViewCell {
    static let reuseID = "RemediaSeasonMoreCell"

    private let card = TVCardView()
    private let word = UILabel()
    private static let restingRim = UIColor(white: 1, alpha: 0.08).cgColor

    /// As the row's cards have it (`RemediaFeaturedCardCell`).
    private let cornerRadius: CGFloat = {
        if #available(tvOS 27, *) { return 20 }
        return 12
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.clipsToBounds = false
        clipsToBounds = false
        isAccessibilityElement = true
        accessibilityTraits = .button

        let host = RemediaNetworkRow.tile.hostSize
        card.translatesAutoresizingMaskIntoConstraints = false
        card.contentSize = host
        contentView.addSubview(card)
        let content = card.contentView
        // Solid, as a card with no picture yet: TVCardView lights a card in focus from behind.
        content.backgroundColor = UIColor(white: 0.12, alpha: 1)
        content.layer.borderColor = Self.restingRim

        word.text = String(localized: "season.more", defaultValue: "More")
        word.font = .systemFont(ofSize: 32, weight: .semibold)
        word.textColor = UIColor(white: 1, alpha: 0.86)
        let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 24, weight: .semibold)))
        chevron.tintColor = UIColor(white: 1, alpha: 0.6)
        let line = UIStackView(arrangedSubviews: [word, chevron])
        line.spacing = 12
        line.alignment = .center
        line.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(line)
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: host.width),
            card.heightAnchor.constraint(equalToConstant: host.height),
            line.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            line.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])
        configure(of: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemediaSeasonMoreCell is not Storyboard-backed") }

    /// VoiceOver hears the word and whose page it opens: "More, Christmas".
    func configure(of holiday: RemediaHoliday?) {
        accessibilityLabel = [word.text, holiday?.name].compactMap { $0 }.joined(separator: ", ")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let content = card.contentView.layer
        content.cornerRadius = cornerRadius
        content.cornerCurve = .continuous
        content.masksToBounds = true
        content.borderWidth = 1
        CATransaction.commit()
    }

    /// The rim goes while the card is in focus, as the row's other cards' does.
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let focused = context.nextFocusedView === self || context.nextFocusedView?.isDescendant(of: self) == true
        card.contentView.layer.borderColor = focused ? UIColor.clear.cgColor : Self.restingRim
    }
}

/// Hands Down from the holiday's large card to a card of the row under it: the card last in
/// focus there, or the row's first on screen.
///
/// The large card is as wide as the screen, so tvOS's own pick under it is a card from the
/// middle of the row (seen in the simulator: the second or the third, and not the same each
/// time). A focus guide stands in the gap over the row's cards and takes the move. It is on only
/// while the large card has focus, so every other move, Up from the row included, is tvOS's own.
/// It hears of focus itself, since a shelf is told nothing of focus outside it, and each time it
/// asks whether its shelf still shows the row: a shelf is reused for other rows, which are
/// entered by tvOS's own moves.
final class RemediaSeasonRowEntry: UIFocusGuide {
    private weak var list: UICollectionView?
    private var settling = false

    /// The guide over `list`, the row's own list inside its shelf: made once for a shelf, and
    /// settled once the cards being handed out now are in the list.
    static func stand(over list: UICollectionView) {
        guard let shelf = list.superview else { return }
        let entry = shelf.layoutGuides.lazy.compactMap { $0 as? RemediaSeasonRowEntry }.first ?? RemediaSeasonRowEntry(over: list, in: shelf)
        guard !entry.settling else { return }
        entry.settling = true
        DispatchQueue.main.async { [weak entry] in
            guard let entry else { return }
            entry.settling = false
            entry.settle(UIFocusSystem.focusSystem(for: shelf)?.focusedItem)
        }
    }

    /// Across the top of the shelf, in the room over the row's cards: under the large card's frame
    /// and over theirs.
    private init(over list: UICollectionView, in shelf: UIView) {
        self.list = list
        super.init()
        isEnabled = false
        shelf.addLayoutGuide(self)
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: shelf.topAnchor),
            leadingAnchor.constraint(equalTo: shelf.leadingAnchor),
            trailingAnchor.constraint(equalTo: shelf.trailingAnchor),
            heightAnchor.constraint(equalToConstant: 12),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(focusMoved), name: UIFocusSystem.didUpdateNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemediaSeasonRowEntry is not Storyboard-backed") }

    @objc private func focusMoved(_ note: Notification) {
        settle((note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext)?.nextFocusedItem)
    }

    /// On, and aimed, while `focused` is the large card and the shelf shows the row. Off otherwise.
    private func settle(_ focused: UIFocusItem?) {
        let card = Self.nearest(RemediaFeaturedCardCell.self, from: focused as? UIView)
        let landing = card.map { type(of: $0).look.isLarge } == true ? list.flatMap(Self.landing) : nil
        preferredFocusEnvironments = landing.map { [$0] } ?? []
        isEnabled = landing != nil
    }

    /// The card Down lands on: the one last in focus in the row, or the first, of those whole on
    /// the screen.
    private static func landing(in list: UICollectionView) -> UICollectionViewCell? {
        let whole = list.visibleCells.filter {
            ($0 is RemediaFeaturedRowCardCell || $0 is RemediaSeasonMoreCell) && $0.frame.minX >= list.bounds.minX - 1 && $0.frame.maxX <= list.bounds.maxX + 1
        }
        let last = nearest(ShelfRowCell.self, from: list)?.lastFocusedItemIndex.flatMap { list.cellForItem(at: IndexPath(item: $0, section: 0)) }
        return last.flatMap { whole.contains($0) ? $0 : nil } ?? whole.min { $0.frame.minX < $1.frame.minX }
    }

    /// `view`, or the nearest view that holds it, of the kind asked for.
    private static func nearest<Kind: UIView>(_ kind: Kind.Type, from view: UIView?) -> Kind? {
        var view = view
        while let current = view, !(current is Kind) { view = current.superview }
        return view as? Kind
    }
}

// MARK: - What answers a holiday's page

extension RemediaNetworkProvider {
    /// The holiday's titles in the libraries the sidebar shows, as the server lists them now for
    /// whoever is watching: what the section reads, and all of it (`RemediaSeasons.everything`).
    /// The page's row is the holiday's episodes, the best rated first, and its list every film and
    /// series of it. `titles` holds all of them, for the page's top line. Seerr is asked nothing:
    /// the page is of the library's own titles.
    ///
    /// `fresh` asks the server again, so a page that comes back from a title shows its marks as
    /// they are. The log is told what a read found: counts and a time, and no title.
    func seasonAnswer(of holiday: RemediaHoliday, in library: MediaLibrary, fresh: Bool) async throws -> RemediaNetworkTitles.Answer {
        let page = self, visit = library.settingsKey
        return try await kept.answer(of: visit, fresh: fresh) {
            let began = Date()
            // Read first: in the first moment after launch this waits for the libraries to load.
            let asked = RemediaNetworkCatalog.libraries(try await page.shown(), of: page.server)
            let found = try await RemediaSeasonCatalog.titles(of: holiday, in: asked, of: page.server)
            let all = await RemediaSeasons.everything(of: found, holiday)   // sorted off the main thread
            page.note(String(format: "Season page: %d films and series and %d episodes of %d found in %.1f s",
                             all.titles.count, all.episodes.count, found.tagged.count + found.named.count, Date().timeIntervalSince(began)))
            let episodes = RemediaNetworkPage.Row(id: RemediaSeasonPage.episodesRowID, title: String(localized: "Episodes"),
                                                  items: all.episodes.map(\.item))
            // The list as a task: it is then sorted once for a sort, off the main actor.
            return .init(titles: all.titles + all.episodes, rows: all.episodes.isEmpty ? [] : [episodes], list: Task { all.titles })
        }
    }
}
