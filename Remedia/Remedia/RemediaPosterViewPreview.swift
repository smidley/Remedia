// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPosterViewPreview.swift
//  Remedia
//
//  What Settings' left panel shows while the Poster View row (Appearance, TV Show Libraries) has
//  focus, in place of the page's icon: three of the library's own shows on a small shelf, as wide
//  cards or as posters as the switch says. The tiles are the shelf's own cells
//  (`RemediaShowCardCell`, `PosterCell`) at their real sizes and spacing, scaled down by one factor,
//  so the two looks keep the proportions of a real show library. The sample follows the switch
//  itself (`UserDefaults.didChangeNotification`): a press of the row changes it under the remote,
//  and focus never leaves the row. It takes no focus and no press, and VoiceOver reads the row's
//  description instead. With fewer than three shows on hand the places are plain cards.
//

import UIKit

@MainActor
final class RemediaPosterViewPreview: UIView {
    /// The Poster View row's id (`SettingsContent.withLibrarySwitches`).
    static let rowID = "showsPosters"
    static let count = 3

    /// The first three shows of the server's rows (Home's and the libraries' Recently Added), each
    /// once: a show, or a lone new episode or season standing for its show, as a row of shows draws
    /// them (`RemediaLibraryList.show(of:)`). Never Continue Watching, whose cards are its own.
    static func shows(in rows: CachedHomeRail) -> [MediaItem] {
        var seen = Set<MediaItemRef>()
        return rows.filter { !$0.isContinueWatching }.flatMap(\.items)
            .filter { RemediaLibraryList.show(of: $0).map { seen.insert($0).inserted } ?? false }
            .prefix(count).map { $0 }
    }

    let cards = (0..<count).map { _ in RemediaShowCardCell(frame: .zero) }
    let posters = (0..<count).map { _ in PosterCell(frame: .zero) }
    /// The two shelves at the real tiles' size, each scaled by `scale`.
    let cardRow = UIView()
    let posterRow = UIView()
    /// What the real card row, three across, is drawn at to stand inside the panel with a margin.
    let scale: CGFloat
    private(set) var shown: [MediaItem] = []
    private(set) var showsPosters = RemediaLibrarySwitch.showsPosters.isOn()
    private var watch: NSObjectProtocol?

    override init(frame: CGRect) {
        let card = RemediaShowCard.tile, poster = MediaRowMetrics.poster
        func lay(_ cells: [UICollectionViewCell], in row: UIView, size: CGSize, gap: CGFloat) {
            for (i, cell) in cells.enumerated() {
                cell.frame = CGRect(x: CGFloat(i) * (size.width + gap), y: 0, width: size.width, height: size.height)
                row.addSubview(cell)
            }
            row.bounds = CGRect(x: 0, y: 0, width: CGFloat(cells.count) * size.width + CGFloat(cells.count - 1) * gap, height: size.height)
        }
        lay(cards, in: cardRow, size: card.frame, gap: card.gap)
        lay(posters, in: posterRow, size: poster.frame, gap: poster.gap)
        scale = (SettingsLeftPanelView.width - 2 * MediaRowMetrics.rowLeading) / cardRow.bounds.width
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        for row in [cardRow, posterRow] {
            row.transform = CGAffineTransform(scaleX: scale, y: scale)
            addSubview(row)
        }
        cards.forEach { $0.configurePlaceholder() }
        posters.forEach { $0.configurePlaceholder() }
        draw()
        watch = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    isolated deinit {
        if let watch { NotificationCenter.default.removeObserver(watch) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for row in [cardRow, posterRow] { row.center = CGPoint(x: bounds.midX, y: bounds.midY) }
    }

    /// Gives the sample its shows: the server's own as last read, unless a test hands it some.
    func show(_ items: [MediaItem]? = nil) {
        let items = items ?? Self.shows(in: ServerDataStore.shared.visibleHomeRows)
        guard items.map(\.ref) != shown.map(\.ref) || shown.isEmpty else { return }
        shown = items
        for i in 0..<Self.count {
            if let item = items[safe: i] {
                cards[i].configure(item: item)
                posters[i].configure(item: item)
            } else {
                cards[i].configurePlaceholder()
                posters[i].configurePlaceholder()
            }
        }
    }

    /// Draws the look the switch says, through `RemediaMotion.swap` (at once with Reduce Motion).
    private func follow() {
        let posters = RemediaLibrarySwitch.showsPosters.isOn()
        guard posters != showsPosters else { return }
        showsPosters = posters
        RemediaMotion.swap(in: self) { self.draw() }
    }

    private func draw() {
        cardRow.isHidden = showsPosters
        posterRow.isHidden = !showsPosters
    }
}
