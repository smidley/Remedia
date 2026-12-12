// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaYearRow.swift
//  Remedia
//
//  "Your 2026": a section at the turn of the year that says what whoever is watching watched
//  most, such as which kinds of titles. It shows from 26 December to 15 January. What a year is,
//  is `RemediaYear`'s rule, and what is kept of it `RemediaYearStore`'s.
//
//  The section is a holiday's section with other cards (`RemediaSeasonRow`): one large card over
//  a row of small ones, under the holiday's two section ids. So the cards' sizes, the room
//  between the two rows, the way down from the large card and the place the section rests are
//  the holiday's, and no line of the page is the year's own. The two are never on a page
//  together: a holiday's section has the place. What is the year's is here: its two sections,
//  made of the store's summary, its cards, and Select, since most of its cards are no titles.
//

import UIKit

@MainActor
enum RemediaYearRow {
    /// The day the section goes by. A test names one, and puts `todays` back.
    static var day: () -> Date? = todays

    /// Today. None in a test run, unless the start names a day (`RemediaSeasons.today`).
    static let todays: () -> Date? = {
        RemediaSeasons.today(now: Date(), environment: ProcessInfo.processInfo.environment)
    }

    /// The year the section is of today. nil out of its three weeks.
    static func year() -> Int? {
        day().flatMap { RemediaYear.showing(on: $0) }
    }

    // MARK: - The section

    /// What stands in a page's list for a card that is no title: the large card, a kind's and
    /// the mood's.
    static let providerID = "remedia-year"

    /// The year's two sections, of the summary the store holds: the large card's, under
    /// "Your 2026", and the row under it: his top kinds, his top mood and his top show. None out
    /// of the three weeks, with a holiday near, or while the store holds no summary of this year.
    static func sections() -> [HomeSectionData] {
        guard RemediaSeasonRow.holiday() == nil, let summary = RemediaYearStore.shared.summary, summary.year == year() else { return [] }
        // A stand-in's id carries the summary, so both rows draw their cards again when a number
        // or a picture changes.
        let mark = summary.hashValue
        var row = summary.kinds.prefix(RemediaYear.kindsInRow).map { stand(in: "kind.\($0.key)|\(mark)", named: name(of: $0)) }
        if let mood = summary.mood { row.append(stand(in: "mood.\(mood.key)|\(mark)", named: RemediaMoods.mood(key: mood.key)?.name ?? "")) }
        // The show's card is the show's own item: a long press opens its menu, as on any title.
        if let show = summary.show { row.append(show.item) }
        let card = stand(in: "card|\(mark)", named: summary.kinds.first.map { name(of: $0) } ?? "")
        // The year as text: as a number it is written "2,026" (seen), and the catalog's "Your %lld" would show that.
        let title = String(localized: "Your \(String(summary.year))")
        // Its first card is the large one whatever it is: a holiday's is a film, and with no film it has none.
        return RemediaSeasonRow.split([.hub(id: RemediaSeasonRow.sectionID, title: title, items: [card] + row,
                                            isContinueWatching: false, hubKey: nil, hubIdentifier: nil)], largeCard: { _ in true })
    }

    /// Whether `section` is one of the year's two: under a holiday's ids, with a stand-in of the
    /// year's first.
    static func isRow(_ section: HomeSectionData) -> Bool {
        RemediaSeasonRow.isRow(section) && section.items.first?.ref.providerID == providerID
    }

    /// The Search page's sections with the year's two where a holiday's would stand: right under
    /// the top picture and Recently Searched. Home has them through `RemediaSeasonRow.onHome`.
    ///
    /// The page keeps the rows it shows while it asks for them again, and the year's first day is
    /// the day after Christmas's last: rows kept from the day before can still hold the holiday's,
    /// under these same two ids. A page handed one id twice stops the app. The year's sections are
    /// only made with no holiday near, so a holiday's section here is yesterday's, and gives way.
    static func inserted(into sections: [HomeSectionData]) -> [HomeSectionData] {
        let year = Self.sections()
        guard !year.isEmpty else { return sections }
        var sections = sections.filter { !RemediaSeasonRow.isRow($0) }
        let above = sections.lastIndex { $0.kind == .hero || $0.kind == .searchPrompt }
        sections.insert(contentsOf: year, at: above.map { $0 + 1 } ?? 0)
        return sections
    }

    /// The card at `indexPath` of one of the year's two rows. nil for any other row, a holiday's
    /// too.
    static func cell(in list: UICollectionView, at indexPath: IndexPath, section: HomeSectionData) -> UICollectionViewCell? {
        guard isRow(section), let item = section.items[safe: indexPath.item] else { return nil }
        let summary = RemediaYearStore.shared.summary
        // Registered here, so the shelf's own list of cells stays as it is.
        guard section.id == RemediaSeasonRow.moreID else {
            list.register(RemediaYearCardCell.self, forCellWithReuseIdentifier: RemediaYearCardCell.reuseID)
            let cell = list.dequeueReusableCell(withReuseIdentifier: RemediaYearCardCell.reuseID, for: indexPath)
            if let summary { (cell as? RemediaYearCardCell)?.configure(summary) }
            return cell
        }
        list.register(RemediaFeaturedRowCardCell.self, forCellWithReuseIdentifier: RemediaFeaturedRowCardCell.reuseID)
        let cell = list.dequeueReusableCell(withReuseIdentifier: RemediaFeaturedRowCardCell.reuseID, for: indexPath)
        // Its name alone when the year has changed since the page listed the card.
        var line = "", picture: URL?
        switch stood(for: item) {
        case .kind(let key):
            let kind = summary?.kinds.first { $0.key == key }
            (line, picture) = (kind.map { Self.line(of: $0) } ?? "", kind?.picture)
        case .mood(let key):
            (line, picture) = (moodLine, summary?.mood.flatMap { $0.key == key ? $0.picture : nil })
        case .show:
            (line, picture) = (summary?.show.map { Self.line(of: $0) } ?? "", item.artwork.backdrop)
        case .year:
            break
        }
        (cell as? RemediaFeaturedRowCardCell)?.configure(name: item.title, line: line, picture: picture, logo: item.artwork.logo)
        // Down from the large card lands on the row's first card, as under a holiday's.
        RemediaSeasonRowEntry.stand(over: list)
        return cell
    }

    /// Opens what the card at `index` of one of the year's two rows stands for, over `page`: the
    /// top kind's page for the large card, a kind's page or the mood's for its card, and the
    /// show's own page for the show's. False for any other row.
    ///
    /// The show's card cannot be left to the page. The page opens a row's title on a card among
    /// the row's others, to page along, and this row's others are no titles. So the show opens
    /// straight onto its full page, as More Info opens a title.
    static func open(_ section: HomeSectionData, _ index: Int, from page: UIViewController) -> Bool {
        guard isRow(section) else { return false }
        guard let item = section.items[safe: index] else { return true }
        let opened: UIViewController?
        switch stood(for: item) {
        case .year:
            opened = RemediaYearStore.shared.summary?.kinds.first.flatMap { RemediaGenres.genre(key: $0.key) }
                .flatMap { RemediaGenreRow.page(for: .genre($0)) }
        case .kind(let key):
            opened = RemediaGenres.genre(key: key).flatMap { RemediaGenreRow.page(for: .genre($0)) }
        case .mood(let key):
            opened = RemediaMoods.mood(key: key).flatMap { RemediaGenreRow.page(for: .mood($0)) }
        case .show:
            opened = PreviewCarouselViewController(items: [item], selectedIndex: 0, sourceFrame: .zero, sourceTarget: nil,
                                                   standaloneDetail: true, onDismiss: { _ in })
        }
        guard let opened else { return true }
        var top = page
        while let presented = top.presentedViewController { top = presented }
        top.present(opened, animated: true)
        return true
    }

    // MARK: - What stands for a card

    private enum Card {
        case year
        case kind(String)
        case mood(String)
        case show
    }

    /// What an item of the section stands for: a stand-in by its id, and the show's own item is
    /// the show.
    private static func stood(for item: MediaItem) -> Card {
        guard item.ref.providerID == providerID else { return .show }
        let id = item.ref.itemID.prefix { $0 != "|" }
        if id.hasPrefix("kind.") { return .kind(String(id.dropFirst(5))) }
        if id.hasPrefix("mood.") { return .mood(String(id.dropFirst(5))) }
        return .year
    }

    /// A card that is no title, in a page's list: of a kind the page never plays and has no menu
    /// for, as a Genres card is. It has no artwork, so Home's top picture never takes it for a
    /// title, and its card is given its picture when it is drawn.
    private static func stand(in id: String, named name: String) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: providerID, itemID: id),
            kind: .unknown, title: name, sortTitle: nil, overview: nil,
            year: nil, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    // MARK: - The words: `RemediaYearWords`'s, shared with the other apps

    typealias Words = RemediaYearWords.Words

    static func name(of kind: RemediaYearSummary.Kind) -> String { RemediaYearWords.name(of: kind) }
    static func words(of summary: RemediaYearSummary) -> Words { RemediaYearWords.words(of: summary) }
    static func share(of kind: RemediaYearSummary.Kind) -> String { RemediaYearWords.share(of: kind) }
    static func line(of kind: RemediaYearSummary.Kind) -> String { RemediaYearWords.line(of: kind) }
    static var moodLine: String { RemediaYearWords.moodLine }
    static func line(of show: RemediaYearSummary.Show) -> String { RemediaYearWords.line(of: show) }
}

/// The year's large card: at the left what he watched most, in words, and at the right a bar for
/// each of his top kinds, over the wide picture of a title of the top kind. It is the holiday's
/// large card with other words: its size, its picture and its move in focus are that card's.
///
/// The numbers are the design's, in points from the card's own edges (its content is 1760 by 520).
final class RemediaYearCardCell: RemediaFeaturedCardCell {
    override class var reuseID: String { "RemediaYearCardCell" }
    /// Marks a bar's track, so a test can find them.
    static let trackID = "remedia.year.track"

    private static let nameFont = UIFont.systemFont(ofSize: 150, weight: .heavy)
    /// A name wider than this is set smaller, so it stays clear of the bars.
    private static let wordsWidth: CGFloat = 960
    /// The smallest a name is set on one line: half its size.
    private static let nameFloor: CGFloat = 0.5
    private static let barWidth: CGFloat = 580

    private let captionLabel = UILabel()
    private let kindLabel = UILabel()
    private let thenLabel = UILabel()
    private let countsLabel = UILabel()
    private let rows = (0..<RemediaYear.bars).map { _ in RemediaYearBar() }
    // The designed card is 1760 pt of art. On a page that is narrower (Search beside tvOS's Grid keyboard) the card is as
    // wide as the page, and what stands across it keeps its place in proportion: the bars start, and the words end, at the
    // same share of the card's width, their size the same. `layout` is the share the words and bars are laid out for.
    private static let designed: CGFloat = 1760
    private var layout: CGFloat = 1
    private var barLeading: [NSLayoutConstraint] = []
    private var barTrack: [NSLayoutConstraint] = []
    private var wordWidths: [NSLayoutConstraint] = []
    private var fractions: [CGFloat] = []
    private var words: RemediaYearRow.Words?

    override init(frame: CGRect) {
        super.init(frame: frame)
        // The words stand in other places than a holiday's, so the card has a shade of its own:
        // dark enough at the left to read white words over any picture, and lighter under the bars.
        foot.isHidden = true
        side.isHidden = true
        let shades = [
            GradientView(.axial, from: CGPoint(x: 0, y: 0.5), to: CGPoint(x: 1, y: 0.5), alphas: [0.92, 0.72, 0.35], locations: [0, 0.46, 1]),
            GradientView(.axial, from: CGPoint(x: 0.5, y: 1), to: CGPoint(x: 0.5, y: 0.4), alphas: [0.6, 0], locations: nil),
        ]
        kindLabel.font = Self.nameFont
        kindLabel.textColor = .white
        // A long name ("Action & Adventure") is set smaller, to no less than half, and keeps its
        // middle where the largest has it, as drawn. `setting(of:)` has the rest.
        kindLabel.adjustsFontSizeToFitWidth = true
        kindLabel.minimumScaleFactor = Self.nameFloor
        kindLabel.baselineAdjustment = .alignCenters
        thenLabel.font = .systemFont(ofSize: 34, weight: .semibold)
        thenLabel.textColor = UIColor(white: 1, alpha: 0.9)
        // One line in English. Two kinds' names in Greek or Dutch can want a second, which the card has room for.
        thenLabel.numberOfLines = 2
        countsLabel.font = .systemFont(ofSize: 28, weight: .semibold)
        countsLabel.textColor = UIColor(white: 1, alpha: 0.74)
        // One line where the card has its designed width. Narrower (Search beside tvOS's Grid keyboard), a language's longer counts take a second.
        countsLabel.numberOfLines = 2

        let content = previewArtworkView   // the card's own content, which the picture fills
        var views: [UIView] = shades
        views += [captionLabel, kindLabel, thenLabel, countsLabel]
        views += rows
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        var constraints = shades.flatMap {
            [$0.topAnchor.constraint(equalTo: content.topAnchor), $0.bottomAnchor.constraint(equalTo: content.bottomAnchor),
             $0.leadingAnchor.constraint(equalTo: content.leadingAnchor), $0.trailingAnchor.constraint(equalTo: content.trailingAnchor)]
        }
        constraints += [
            captionLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 64),
            captionLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 92),
            // The drawing has the name in a box as tall as its letters' size, 136 pt down. A
            // label's box is taller than its letters' size, by the same above and below.
            kindLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 60),
            kindLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 136 - (Self.nameFont.lineHeight - Self.nameFont.pointSize) / 2),
            kindLabel.widthAnchor.constraint(lessThanOrEqualToConstant: Self.wordsWidth),
            thenLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 64),
            thenLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 318),
            thenLabel.widthAnchor.constraint(lessThanOrEqualToConstant: Self.wordsWidth),
            countsLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 64),
            countsLabel.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -52),
            countsLabel.widthAnchor.constraint(lessThanOrEqualToConstant: Self.wordsWidth),
        ]
        // A bar every 76 pt, from 96 pt down.
        for (place, row) in rows.enumerated() {
            let leading = row.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 1100)
            let track = row.widthAnchor.constraint(equalToConstant: Self.barWidth)
            barLeading.append(leading)
            barTrack.append(track)
            constraints += [leading, row.topAnchor.constraint(equalTo: content.topAnchor, constant: 96 + 76 * CGFloat(place)), track]
        }
        wordWidths = constraints.filter { $0.relation == .lessThanOrEqual && $0.constant == Self.wordsWidth && $0.firstAttribute == .width }
        NSLayoutConstraint.activate(constraints)
        empty()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemediaYearCardCell is not Storyboard-backed") }

    /// The bars the card shows, top to bottom, each with how long its fill is now. For a test.
    var bars: [(name: String, share: String, length: CGFloat)] {
        rows.filter { !$0.isHidden }.map { ($0.nameLabel.text ?? "", $0.shareLabel.text ?? "", $0.length.constant) }
    }

    /// The card of a year: its words, its bars, and the picture of a title of its top kind.
    func configure(_ summary: RemediaYearSummary) {
        configure(name: "", line: "", picture: summary.picture)
        show(RemediaYearRow.words(of: summary))
        // The top kind's bar is the whole track, and the others are as long as their share is of its share.
        let top = CGFloat(max(1, summary.kinds.first?.share ?? 1))
        fractions = (0..<rows.count).map { place in summary.kinds[safe: place].map { min(1, CGFloat($0.share) / top) } ?? 0 }
        for (place, row) in rows.enumerated() {
            let kind = summary.kinds[safe: place]
            row.isHidden = kind == nil
            guard let kind else { continue }
            row.show(name: RemediaYearRow.name(of: kind), share: RemediaYearRow.share(of: kind),
                     length: Self.barWidth * layout * fractions[place])
        }
    }

    /// The words and bars across a card that is narrower than the designed one. Only a change of width moves them: the width
    /// is the page's, which a card is laid out in, and a bar's fill is told its length again as the first one is.
    override func layoutSubviews() {
        if let width = largeCardWidth {
            let share = min(1, (width - 40) / Self.designed)
            if abs(share - layout) > 0.001 { fit(to: share) }
        }
        super.layoutSubviews()
    }

    private func fit(to share: CGFloat) {
        layout = share
        for (place, row) in rows.enumerated() {
            barLeading[place].constant = 1100 * share
            barTrack[place].constant = Self.barWidth * share
            if place < fractions.count { row.resize(to: Self.barWidth * share * fractions[place]) }
        }
        for width in wordWidths { width.constant = Self.wordsWidth * share }
        if let words { show(words) }   // the name is set to the room it has now
    }

    /// How a kind's name is set: the size of its letters, and on how many lines. On one line at
    /// 150 pt, which the label sets smaller where the name is wider than its room, down to half:
    /// English's widest, "Action & Adventure", at 0.70, and Portuguese's "Ficção científica e
    /// fantasia" at 0.51 (measured). A name that half would still cut is set on two lines at
    /// 72 pt, which are no taller than the one: Greek's "Επιστημονική φαντασία και φαντασία".
    static func setting(of name: String, room: CGFloat = wordsWidth) -> (size: CGFloat, lines: Int) {
        let width = (name as NSString).size(withAttributes: [.font: nameFont]).width
        return width * nameFloor <= room ? (nameFont.pointSize, 1) : (72, 2)
    }

    /// The card's words. Apart from the year's numbers, so that a language's widest can be drawn.
    func show(_ words: RemediaYearRow.Words) {
        self.words = words
        accessibilityLabel = words.spoken
        // Capitals, with their letters spaced a fifth of their size.
        captionLabel.attributedText = NSAttributedString(string: words.caption, attributes: [
            .font: UIFont.systemFont(ofSize: 24, weight: .bold), .kern: 4.8, .foregroundColor: UIColor(white: 1, alpha: 0.7),
        ])
        let setting = Self.setting(of: words.name, room: Self.wordsWidth * layout)
        kindLabel.font = Self.nameFont.withSize(setting.size)
        kindLabel.numberOfLines = setting.lines
        kindLabel.text = words.name
        thenLabel.text = words.then
        countsLabel.text = words.counts
    }

    private func empty() {
        captionLabel.attributedText = nil
        kindLabel.text = nil
        thenLabel.text = nil
        countsLabel.text = nil
        for row in rows { row.isHidden = true }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        empty()
        // A card that is reused is simply there: its bars do not fill in again.
        for row in rows { RemediaMotion.recycle(row.length) }
    }
}

/// One bar of the year's large card: a kind's name and its share on one line, over a track with
/// its fill. 580 by 54 pt, the track at its foot.
private final class RemediaYearBar: UIView {
    let nameLabel = UILabel()
    let shareLabel = UILabel()
    private let track = UIView()
    private let fill = UIView()
    /// How long the fill is. Set through `RemediaMotion.fill`, as every progress bar's is.
    private(set) lazy var length = fill.widthAnchor.constraint(equalToConstant: 0)

    init() {
        super.init(frame: .zero)
        nameLabel.font = .systemFont(ofSize: 27, weight: .semibold)
        nameLabel.textColor = .white
        shareLabel.font = .systemFont(ofSize: 27, weight: .bold)
        shareLabel.textColor = .white
        shareLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        track.backgroundColor = UIColor(white: 1, alpha: 0.16)
        track.layer.cornerRadius = 5
        track.accessibilityIdentifier = RemediaYearCardCell.trackID
        fill.backgroundColor = .white
        fill.layer.cornerRadius = 5
        for view in [nameLabel, shareLabel, track] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        fill.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(fill)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 54),
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            nameLabel.topAnchor.constraint(equalTo: topAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: shareLabel.leadingAnchor, constant: -12),
            shareLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            shareLabel.topAnchor.constraint(equalTo: topAnchor),
            track.leadingAnchor.constraint(equalTo: leadingAnchor),
            track.trailingAnchor.constraint(equalTo: trailingAnchor),
            track.bottomAnchor.constraint(equalTo: bottomAnchor),
            track.heightAnchor.constraint(equalToConstant: 10),
            fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fill.topAnchor.constraint(equalTo: track.topAnchor),
            fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
            length,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemediaYearBar is not Storyboard-backed") }

    func show(name: String, share: String, length value: CGFloat) {
        nameLabel.text = name
        shareLabel.text = share
        RemediaMotion.fill(length, to: value, in: track)
    }

    /// The track is another length, so the fill is: the one place that is told its length, as `show` is, so that a fill
    /// that is on its way ends at this length and not at the one it was begun for.
    func resize(to value: CGFloat) {
        RemediaMotion.fill(length, to: value, in: track)
    }
}
