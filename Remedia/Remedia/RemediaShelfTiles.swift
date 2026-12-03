import UIKit

/// One tile of a shelf row: which title it is (`id`) and what it shows of it (`look`, a hash of what its cell draws).
/// A row the page tells its tiles changes only the tiles whose titles changed, in place, where it reloaded them all.
nonisolated struct RemediaShelfTile: Hashable {
    let id: AnyHashable
    let look: Int
}

extension ShelfRowCell {
    /// Gives a row whose tiles changed only the tiles that changed, and says whether it did: a title that left takes
    /// its tile away, a new one gets a tile of its own, a title whose look changed is given again in its cell, and
    /// every other tile keeps its cell, untouched. The row's count and its provider are already of `tiles`.
    ///
    /// False, with nothing done, for a row not told its tiles, one that shows a skeleton, one whose tiles repeat a
    /// title, and one whose tiles did not change at all: the caller draws it again, as before.
    func remediaChangeInPlace(from were: [RemediaShelfTile]?, to tiles: [RemediaShelfTile]?) -> Bool {
        guard let were, let tiles, let list = rowCollectionView,
              Set(were.map(\.id)).count == were.count, Set(tiles.map(\.id)).count == tiles.count
        else { return false }
        // A batch on a list that still has a layout to do is a reload. So the layout first, and the count it leaves
        // has to be the old tiles' still (a skeleton tile is in neither list).
        list.layoutIfNeeded()
        guard list.numberOfItems(inSection: 0) == were.count,
              collectionView(list, numberOfItemsInSection: 0) == tiles.count
        else { return false }
        let diff = tiles.map(\.id).difference(from: were.map(\.id))
        let removed = diff.removals.compactMap { change -> IndexPath? in
            if case let .remove(place, _, _) = change { IndexPath(item: place, section: 0) } else { nil }
        }
        let inserted = diff.insertions.compactMap { change -> IndexPath? in
            if case let .insert(place, _, _) = change { IndexPath(item: place, section: 0) } else { nil }
        }
        let now = Dictionary(uniqueKeysWithValues: tiles.map { ($0.id, $0.look) })
        // A reconfigure in a batch names its tile by its place before the batch, as a reload does.
        let changed = were.indices.filter { place in now[were[place].id].map { $0 != were[place].look } ?? false }
            .map { IndexPath(item: $0, section: 0) }
        guard !removed.isEmpty || !inserted.isEmpty || !changed.isEmpty else { return false }
        UIView.performWithoutAnimation {
            performRowBatch {
                list.deleteItems(at: removed)
                list.insertItems(at: inserted)
                list.reconfigureItems(at: changed)
            }
            list.layoutIfNeeded()   // the tiles now on screen are handed out at once, as the reload's layout did
        }
        return true
    }
}
