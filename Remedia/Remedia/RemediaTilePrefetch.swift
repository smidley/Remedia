// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import UIKit

/// Fetches a list's covers ahead of its tiles: a tile about to come on screen finds its cover in memory.
/// UIKit says which places are coming (`prefetchItemsAt`) and which are no longer
/// (`cancelPrefetchingForItemsAt`), and a cover no longer wanted is let go. Only a poster's cover is
/// fetched ahead, at the tier the poster asks for (`PosterCell.cover(of:)`, `.thumb`): any other tile
/// loads its own picture.
@MainActor
final class RemediaTilePrefetch: NSObject, UICollectionViewDataSourcePrefetching {

    /// The cover the tile at a place will ask for; nil where the tile is no poster.
    var cover: ((IndexPath) -> URL?)?

    private var fetching: [IndexPath: (id: UUID, task: Task<Void, Never>)] = [:]

    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        for place in indexPaths where fetching[place] == nil {
            guard let url = cover?(place) else { continue }
            let id = UUID()
            let task = Task(priority: .utility) { [weak self] in
                _ = await ImageCacheManager.shared.image(for: url, quality: .thumb)
                if self?.fetching[place]?.id == id { self?.fetching[place] = nil }
            }
            fetching[place] = (id, task)
        }
    }

    func collectionView(_ collectionView: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        for place in indexPaths { fetching.removeValue(forKey: place)?.task.cancel() }
    }

    /// The cover a tile of a shelf row asks for, where the tile is a poster: a row of titles that is no
    /// row of tiles or of show cards (`RemediaNetworkRow.shelf(of:)`) and no row of episode stills.
    static func cover(in row: HomeSectionData, at place: Int) -> URL? {
        guard RemediaNetworkRow.shelf(of: row) == nil,
              row.kind == .recentlyAdded || (row.kind == .searchGrid && !row.isEpisodeRow),
              let item = row.items[safe: place] else { return nil }
        return PosterCell.cover(of: item)
    }
}
