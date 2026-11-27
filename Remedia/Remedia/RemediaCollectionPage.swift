// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCollectionPage.swift
//  Remedia
//
//  A collection's page as Remedia draws it (`RemediaCollection` has the rules):
//  a header over rows of the collection's titles, where the page was its name over a poster grid
//  before. The page is still `HomeViewController`, so its focus, scrolling, long-press menu,
//  preview and refresh after watching are the app's own. This is what that page calls, each from
//  a line marked "Remedia:".
//

import UIKit

@MainActor
enum RemediaCollectionPage {
    /// The collection a page shows, when Remedia draws its page.
    private static func collection(in mode: HomeMode) -> MediaItem? {
        guard case .collection(let collection) = mode else { return nil }
        return collection
    }

    private static let rowPrefix = "remedia.collection."

    /// Whether `section` is a row of a collection's page, by its id. Its posters carry a line under them,
    /// so such a row stays posters whatever it holds (`RemediaShowCard.isRow`).
    static func isRow(_ section: HomeSectionData) -> Bool { section.id.raw.hasPrefix(rowPrefix) }

    /// The page's sections: the header, then a shelf row for each of `RemediaCollection.rows`.
    /// nil leaves the page to its own sections: not such a collection, or no title has arrived yet.
    static func sections(for mode: HomeMode, members: [MediaItem?]) -> [HomeSectionData]? {
        guard let collection = collection(in: mode) else { return nil }
        let members = members.compactMap { $0 }
        guard !members.isEmpty else { return nil }
        return [.sortHeader(title: collection.title)] + RemediaCollection.rows(members).map { row in
            .hub(id: HomeSectionID(raw: rowPrefix + RemediaCollection.key(of: row)),
                 title: RemediaCollection.title(of: row), items: row.members,
                 isContinueWatching: false, hubKey: nil, hubIdentifier: nil)
        }
    }

    /// Whether a row of the page rests with the page at its top, where the page otherwise brings a
    /// row to the middle of the screen. The first row does: the header is then whole above it, and
    /// its upper right names the title in focus. A page with a row for each decade is taller than the
    /// screen, and in the middle its first row cut the header's first lines.
    static func restsAtTop(_ section: Int, in mode: HomeMode) -> Bool {
        section == 1 && collection(in: mode) != nil
    }

    /// The wide picture the page draws across its top, as Home's hero draws one: the collection's
    /// own, or the one `RemediaCollection.pictureLender` names. nil when no title has one, and
    /// `backdrop`, the hero's, then steps aside: empty it is a grey slate over the page's own wash
    /// of colour, which is the whole of the page's background then, as before.
    static func picture(for collection: MediaItem, members: [MediaItem?], on backdrop: UIView) -> URL? {
        let url = RemediaCollection.pictureLender(for: collection, members: members.compactMap { $0 })
            .heroBackdropRequest().backdropURL
        backdrop.alpha = url == nil ? 0 : 1
        if url != nil, !backdrop.subviews.contains(where: { $0 is Shade }) {
            backdrop.addSubview(Shade(frame: backdrop.bounds))
        }
        return url
    }

    /// The shade a collection's page lays over its picture: dark under the words at the left, and
    /// from the row of posters down, where the picture gives way to the page. The hero's own
    /// scrim darkens the far left and little else: it carries Home's few words, low on the
    /// picture, and this page writes more, and higher (a real collection's facts ran over neon
    /// signs). It sits in the hero's backdrop, so it fades and lifts off with the picture.
    private final class Shade: UIView {
        private let side = CAGradientLayer()
        private let floor = CAGradientLayer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            autoresizingMask = [.flexibleWidth, .flexibleHeight]
            // Over whatever the hero brings to its front: a second picture, and its own scrims after it.
            layer.zPosition = 1
            // The words end 860 pt in at most, and the room for the title in focus starts at 1320.
            side.startPoint = CGPoint(x: 0, y: 0.5)
            side.endPoint = CGPoint(x: 1, y: 0.5)
            side.colors = [0.72, 0.72, 0.6, 0].map { UIColor.black.withAlphaComponent($0).cgColor }
            side.locations = [0, 0.36, 0.46, 0.72]
            // The row's name is 518 pt down at the highest (a header is 494 pt at least), about 530 with all its lines.
            floor.startPoint = CGPoint(x: 0.5, y: 0)
            floor.endPoint = CGPoint(x: 0.5, y: 1)
            floor.colors = [0, 0, 0.6, 0.86, 0.9].map { UIColor.black.withAlphaComponent($0).cgColor }
            floor.locations = [0, 0.28, 0.44, 0.54, 1]
            layer.addSublayer(side)
            layer.addSublayer(floor)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            side.frame = bounds
            floor.frame = bounds
            CATransaction.commit()
        }
    }

    /// The header's cell, in the slot the playlist page's header has. Play starts what
    /// `RemediaCollection.start` says: films through the page's own playlist path, so they carry
    /// on in order; a series through `playAlone`, the page's Play for one title. Shuffle is the
    /// playlist page's, over the films. nil where `sections` is.
    static func header(in list: UICollectionView, at indexPath: IndexPath, on page: HomeViewController,
                       members: [MediaItem?], playAlone: @escaping (MediaItem) -> Void) -> UICollectionViewCell? {
        // Asked for every page's sort header: the mode is read before a library's titles are copied.
        guard let collection = collection(in: page.mode) else { return nil }
        let members = members.compactMap { $0 }
        guard !members.isEmpty else { return nil }
        list.register(RemediaCollectionHeaderCell.self, forCellWithReuseIdentifier: RemediaCollectionHeaderCell.reuseID)
        guard let cell = list.dequeueReusableCell(withReuseIdentifier: RemediaCollectionHeaderCell.reuseID,
                                                  for: indexPath) as? RemediaCollectionHeaderCell else { return nil }
        cell.configure(collection: collection, members: members) { [weak page] fill in
            // Once the page has faded in. `animate` answers false when no transition is under way.
            if page?.transitionCoordinator?.animate(alongsideTransition: nil, completion: { _ in fill() }) != true { fill() }
        }
        let entries = RemediaCollectionQueue.rows(of:)   // marked, so the player's rail says Collection
        cell.onPlay = { [weak page] in
            switch RemediaCollection.start(members) {
            case .films(let films, let place):
                page?.startPlaylist(entries(films), at: place, shuffled: false, title: collection.title)
            case .alone(let title):
                playAlone(title)
            case nil:
                break
            }
        }
        cell.onShuffle = { [weak page] in
            page?.startPlaylist(entries(RemediaCollection.films(members)), at: 0, shuffled: true, title: collection.title)
        }
        return cell
    }

    // MARK: - The title in focus

    /// The title Play starts: the one to watch next, or the first once all are watched.
    static func playTarget(_ members: [MediaItem]) -> MediaItem? {
        switch RemediaCollection.start(members) {
        case .films(let films, let place): return films[place]
        case .alone(let title): return title
        case nil: return nil
        }
    }

    /// The title a collection's header names at its upper right when focus is on `focused`: the
    /// title whose poster it is, or, on one of the header's buttons, the one Play starts. nil when
    /// focus is anywhere else. `sections` puts the rows after the header, in `RemediaCollection.rows`'
    /// order, and a row's tiles are its titles in order.
    static func title(inFocus focused: UIView, header: UICollectionViewCell, members: [MediaItem]) -> MediaItem? {
        if focused.isDescendant(of: header) { return playTarget(members) }
        guard let list = header.superview as? UICollectionView else { return nil }
        for case let row as ShelfRowCell in list.visibleCells where focused.isDescendant(of: row) {
            guard let section = list.indexPath(for: row)?.section, let tiles = row.rowCollectionView,
                  let tile = sequence(first: focused, next: \.superview).first(where: { $0.superview === tiles }) as? UICollectionViewCell,
                  let place = tiles.indexPath(for: tile)?.item else { return nil }
            let rows = RemediaCollection.rows(members)
            guard rows.indices.contains(section - 1), rows[section - 1].members.indices.contains(place) else { return nil }
            return rows[section - 1].members[place]
        }
        return nil
    }

    // MARK: - A poster's caption

    /// Marks the caption among a tile's views.
    private static let captionTag = 0x5243_4150

    /// Hangs `RemediaCollection.caption` under a poster of a collection's page: at the resting
    /// artwork's leading edge, and far enough down to clear the poster when it grows in focus.
    /// The poster tile (`PosterCell`) has no caption of its own, because one would crop its poster.
    /// A tile is reused, so anywhere else, and for a title with nothing to say, the line is taken
    /// off. A square tile (music) has none: this place is a poster's.
    static func caption(_ cell: UICollectionViewCell, for item: MediaItem, in mode: HomeMode) {
        let old = cell.contentView.viewWithTag(captionTag) as? UILabel
        guard collection(in: mode) != nil, item.isMusic != true, let text = RemediaCollection.caption(for: item) else {
            old?.removeFromSuperview()
            return
        }
        let line = old ?? UILabel()
        if old == nil {
            line.tag = captionTag
            line.font = .systemFont(ofSize: 22, weight: .medium)
            line.textColor = UIColor(white: 1, alpha: 0.62)
            cell.contentView.addSubview(line)
        }
        line.text = text
        let tile = MediaRowMetrics.poster
        line.frame = CGRect(x: (tile.frame.width - tile.art.width) / 2, y: tile.frame.height + 4,
                            width: tile.art.width, height: ceil(line.font.lineHeight))
    }
}
