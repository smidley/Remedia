import UIKit
import XCTest
@testable import Remedia

/// A shelf row whose titles change gives only the changed tiles their new titles: the other tiles keep their
/// cells, and the row's provider is not asked for them again.
@MainActor
final class RemediaShelfTilesTests: XCTestCase {
    private var window: UIWindow!
    private var row: ShelfRowCell!
    /// How many times the row asked its provider for each place since `forget()`.
    private var asked: [Int: Int] = [:]

    override func setUp() async throws {
        try await super.setUp()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.rootViewController = UIViewController()
        window.isHidden = false
        row = ShelfRowCell(frame: CGRect(x: 0, y: 100, width: 1920, height: 520))
        window.rootViewController?.view.addSubview(row)
        row.cellProvider = { [weak self] list, path in
            self?.asked[path.item, default: 0] += 1
            return list.dequeueReusableCell(withReuseIdentifier: PosterCell.reuseID, for: path)
        }
        addTeardownBlock { @MainActor [window] in window?.isHidden = true }
    }

    func test_oneTitleThatChanges_isTheOnlyTileGivenAgain_andTheOthersKeepTheirCells() throws {
        let tiles = (0..<8).map { RemediaShelfTile(id: "film-\($0)", look: 0) }
        show(tiles)
        let cells = visibleCells()
        XCTAssertGreaterThanOrEqual(cells.count, 4, "premise: several tiles are on screen")

        var changed = tiles
        changed[2] = RemediaShelfTile(id: "film-2", look: 1)   // its poster changed on the server, say
        show(changed)

        XCTAssertEqual(asked, [2: 1], "only the tile that changed is given its title again")
        for (place, cell) in cells where place != 2 {
            XCTAssertTrue(row.rowCollectionView.cellForItem(at: IndexPath(item: place, section: 0)) === cell, "tile \(place) keeps its cell")
        }
    }

    func test_aTitleThatLeavesTheRow_takesItsTileAway_andTheTilesAfterItKeepTheirCells() throws {
        let tiles = (0..<8).map { RemediaShelfTile(id: "film-\($0)", look: 0) }
        show(tiles)
        let cells = visibleCells()

        var fewer = tiles
        fewer.remove(at: 1)
        show(fewer)

        XCTAssertEqual(row.rowCollectionView.numberOfItems(inSection: 0), 7)
        for (place, cell) in cells where place > 1 {
            XCTAssertTrue(row.rowCollectionView.cellForItem(at: IndexPath(item: place - 1, section: 0)) === cell,
                          "tile \(place) keeps its cell, one place on")
        }
        XCTAssertEqual(asked.keys.filter { $0 < cells.count - 1 }, [], "no tile that was on screen is given its title again: \(asked)")
    }

    func test_aRowToldNoTiles_isDrawnAsBefore() throws {
        row.configure(kind: .poster, realCount: 8, hasSkeleton: false, contentToken: 1, initialOffset: 0)
        settle()
        let onScreen = visibleCells().count
        asked = [:]
        row.configure(kind: .poster, realCount: 8, hasSkeleton: false, contentToken: 2, initialOffset: 0)
        settle()
        XCTAssertEqual(asked.count, onScreen, "every tile on screen is given its title again")
    }

    // MARK: - Helpers

    private var token = 0

    /// The row is told `tiles` and configured for them, as the page does, and settles.
    private func show(_ tiles: [RemediaShelfTile]) {
        asked = [:]
        token += 1
        row.remediaTiles = tiles
        row.configure(kind: .poster, realCount: tiles.count, hasSkeleton: false, contentToken: token, initialOffset: 0)
        settle()
        if token > 1 { return }
        asked = [:]
    }

    private func visibleCells() -> [Int: UICollectionViewCell] {
        Dictionary(uniqueKeysWithValues: row.rowCollectionView.visibleCells.compactMap { cell in
            row.rowCollectionView.indexPath(for: cell).map { ($0.item, cell) }
        })
    }

    private func settle() {
        row.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    }
}
