// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeasonTimeline.swift
//  Remedia
//
//  The show page as a season timeline. In place of a vertical list of episodes, the user moves
//  along a season's line: episodes that are watched are marked, the next one is highlighted,
//  and another season is chosen without leaving the screen. These are
//  its numbers. The views are `RemediaEpisodeCardCell` and `RemediaSeasonLineView`; the page
//  that hosts them is `BelowFoldCollectionView`.
//

import UIKit

enum RemediaSeasonTimeline {
    /// The strip over each card that holds its stretch of the season line, and the line's
    /// centre from the top of that strip.
    static let lineHeight: CGFloat = 64
    static let lineCentre: CGFloat = 30

    /// How many episodes show between the margins.
    static let across = 5

    /// An episode's card: five across on the grid and 16:9, an episode still's own shape, so the
    /// whole picture shows.
    static let card: MediaRowMetrics.Tile = {
        let width = MediaRowMetrics.gridWidth(columns: across)
        return MediaRowMetrics.Tile(art: CGSize(width: width, height: (width * 9 / 16).rounded()), lockup: .card)
    }()

    /// The episode's number and name stand under the card's frame, clear of the picture at rest
    /// and of the card grown in focus: a line for the number over a line for the name.
    static let captionHeight: CGFloat = 56
    /// The space left under the name on the page's first screen: tvOS's title-safe margin.
    static let captionBottom: CGFloat = 60
    /// From the foot of the resting picture to the foot of the cell.
    static let underArt = (card.frame.height - card.art.height) / 2 + captionHeight + captionBottom

    /// A cell of the rail: the strip, the card's frame, the number and name, and the space left
    /// under them. It is the artwork's width, so the cells' edges, and with them the artwork,
    /// land on the grid.
    static let cellSize = CGSize(
        width: card.art.width,
        height: lineHeight + card.frame.height + captionHeight + captionBottom)

    /// Whether a still of this size fills the card. One within a fiftieth of 16:9 does. Any
    /// other shape (an older show's 4:3) is fitted on the card's dark ground, so it shows whole.
    static func fills(_ still: CGSize) -> Bool {
        guard still.width > 0, still.height > 0 else { return true }
        return abs(still.width / still.height * 9 / 16 - 1) <= 0.02
    }

    /// Where a season divider starts in the rail, so that its chip, which is centred for the
    /// taller card of `EpisodeCell`, is level with the middle of this one.
    static let dividerTop = (lineHeight + card.frame.height / 2 - EpisodeCell.thumbHeight / 2).rounded()
}

// MARK: - The page's first screen

extension RemediaSeasonTimeline {
    /// True for a page that opens on its episodes: a show, a season, or an episode.
    static func applies(to item: MediaItem?) -> Bool {
        switch item?.kind {
        case .show, .season, .episode: return true
        default: return false
        }
    }

    /// How far such a page lifts its rail from the page's own peek at the bottom edge once it is open:
    /// until the rail's cells end at the bottom of the screen, so all of the card shows.
    static var lift: CGFloat { cellSize.height - BelowFoldCollectionView.episodePeek }

    /// The buttons' distance from the bottom of that page, in place of the page's own shelf peek:
    /// clear of the season pills, which rest over the rail as far as they do in the page's own layout.
    static var chromeBottom: CGFloat {
        cellSize.height + BelowFoldCollectionView.detailsTopY - ExpandedDetailContainerView.seasonPillTop + 40
    }

    /// The season the episode at `index` of the rail is in: from one season divider to the next.
    /// nil for a divider, or a place the rail does not have.
    static func season(around index: Int, in rail: [BelowFoldItem]) -> ClosedRange<Int>? {
        func isDivider(_ item: BelowFoldItem) -> Bool {
            if case .seasonDivider = item { return true }
            return false
        }
        guard rail.indices.contains(index), !isDivider(rail[index]) else { return nil }
        let first = (rail[..<index].lastIndex(where: isDivider) ?? -1) + 1
        let last = (rail[index...].firstIndex(where: isDivider) ?? rail.count) - 1
        return first...last
    }

    /// The item of the rail to rest at its leading edge so that the episode at `index` shows.
    static func leadingItem(showing index: Int, in rail: [BelowFoldItem]) -> Int {
        guard let season = season(around: index, in: rail) else { return index }
        return RemediaSeasonProgress.leadingIndex(showing: index, in: season, across: across)
    }
}

// MARK: - The line's motion

extension RemediaSeasonTimeline {
    /// The cards a jump of the rail brings on screen, whose line draws itself in. They are the
    /// season's cards around the item it comes to rest on (`leading`): those between the
    /// margins and the one that peeks in at each side, less those on screen already.
    static func arriving(at leading: Int, in rail: [BelowFoldItem], besides shown: [UICollectionViewCell]) -> Set<String> {
        guard let season = season(around: leading, in: rail) else { return [] }
        let onScreen = Set(shown.compactMap { ($0 as? RemediaEpisodeCardCell)?.episodeID })
        let cards = rail[max(season.lowerBound, leading - 1)...min(season.upperBound, leading + across)]
        return Set(cards.compactMap { item -> String? in
            if case let .episode(id) = item { return id }
            return nil
        }).subtracting(onScreen)
    }
}

extension BelowFoldCollectionView {
    /// A jump of the rail is about to bring `cards` on screen. Each waits with an empty line as
    /// it shows, and once the rail is at rest the line fills through them as one flow. From then
    /// on a card that shows is one the user moved to.
    func remediaLineArrives(_ cards: Set<String>, along scroller: UIScrollView) {
        remediaLineDrawsIn = cards
        RemediaSeasonLineFlow.atRest(of: scroller) { [weak self] in
            // Unless the rail has been filled for another title since: that one has yet to arrive.
            if self?.remediaLineDrawsIn != nil { self?.remediaLineDrawsIn = [] }
        }
    }

    /// A card that a jump of the rail brings on screen draws its line in as it shows, whenever
    /// its cell was made. A card the user moves to is never among `remediaLineDrawsIn`.
    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell,
                        forItemAt indexPath: IndexPath) {
        // Every row under the first is drawn where the page's slide has it.
        cell.transform = lowerRowTransform(for: indexPath)
        guard let card = cell as? RemediaEpisodeCardCell, let id = card.episodeID,
              remediaLineDrawsIn?.remove(id) != nil else { return }
        card.drawLineIn()
    }
}

extension RemediaSeasonProgress {
    /// The point of episode `id` among the episodes of the page's rail. A season's line runs
    /// from one of the rail's season dividers to the next.
    // ponytail: every card shown walks the whole rail. Keep the points beside the rail if a
    // show with thousands of episodes makes scrolling it stutter.
    static func point(of id: String, in rail: [BelowFoldItem], episodes: [String: MediaItem]) -> Point {
        var listed: [MediaItem] = []
        var starts: Set<Int> = []
        for item in rail {
            switch item {
            case .episode(let episodeID): if let episode = episodes[episodeID] { listed.append(episode) }
            case .seasonDivider: starts.insert(listed.count)
            default: break
            }
        }
        guard let index = listed.firstIndex(where: { $0.ref.itemID == id }) else { return Point() }
        return points(for: listed, linesStartAt: starts)[index]
    }
}
