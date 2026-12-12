import TVUIKit
import XCTest
@testable import Remedia

/// A page that is narrower than the screen: Search beside tvOS's Grid keyboard, which gives the results 1330 of the
/// screen's 1920 pt. Its rows count their columns, rest their one-across card and cut what scrolls out by the width
/// they have, and by the screen's own at 1920.
@MainActor
final class RemediaNarrowPageTests: XCTestCase {
    private var window: UIWindow!

    override func setUp() async throws {
        try await super.setUp()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.rootViewController = UIViewController()
        window.isHidden = false
        addTeardownBlock { @MainActor [window] in window?.isHidden = true }
    }

    private let kinds: [ShelfRowCell.TileKind] = [.continueWatching, .poster, .music, .live, .person, .episode, .network, .featured, .funnel]

    /// A row on a page as wide as the screen is every number it had: nothing there is read from a width.
    func test_atTheScreensWidth_everyKindCountsItsColumnsAsItAlwaysDid() {
        for kind in kinds {
            XCTAssertEqual(kind.fullCount(in: 1920), kind.fullCount, "\(kind)")
            XCTAssertEqual(kind.fullCount(in: nil), kind.fullCount, "\(kind)")
            XCTAssertEqual(kind.tileWidth(in: 1920), kind.tileWidth, "\(kind)")
            XCTAssertEqual(kind.tileWidth(in: nil), kind.tileWidth, "\(kind)")
        }
    }

    /// Beside the Grid keyboard four posters stand whole between the margins, with a sliver of the fifth: the equation
    /// on `MediaRowMetrics`, solved for the width the page has.
    func test_inTheGridKeyboardsWidth_theColumnsThatFitAreCounted() {
        XCTAssertEqual(ShelfRowCell.TileKind.poster.fullCount(in: 1330), 4)
        XCTAssertEqual(ShelfRowCell.TileKind.person.fullCount(in: 1330), 4)
        XCTAssertEqual(ShelfRowCell.TileKind.continueWatching.fullCount(in: 1330), 2)
        XCTAssertEqual(ShelfRowCell.TileKind.episode.fullCount(in: 1330), 2)
        XCTAssertEqual(ShelfRowCell.TileKind.network.fullCount(in: 1330), 2)
        XCTAssertEqual(ShelfRowCell.TileKind.live.fullCount(in: 1330), 2)
        XCTAssertEqual(ShelfRowCell.TileKind.featured.fullCount(in: 1330), 1)
        XCTAssertEqual(ShelfRowCell.TileKind.featured.tileWidth(in: 1330), 1330 - 120, "margin to margin, with the card's growth")
        // A page too narrow for one whole tile still shows the one.
        XCTAssertEqual(ShelfRowCell.TileKind.network.fullCount(in: 400), 1)
    }

    private func row(width: CGFloat, adapting: Bool = true, kind: ShelfRowCell.TileKind = .poster, count: Int = 12) -> ShelfRowCell {
        let row = ShelfRowCell(frame: CGRect(x: 1920 - width, y: 100, width: width, height: 520))
        window.rootViewController?.view.addSubview(row)
        row.rowCollectionView.register(RemediaFeaturedCardCell.self, forCellWithReuseIdentifier: RemediaFeaturedCardCell.reuseID)
        row.cellProvider = { list, path in
            kind == .featured ? list.dequeueReusableCell(withReuseIdentifier: RemediaFeaturedCardCell.reuseID, for: path)
                              : list.dequeueReusableCell(withReuseIdentifier: PosterCell.reuseID, for: path)
        }
        row.adaptsToWidth = adapting
        row.configure(kind: kind, realCount: count, hasSkeleton: false, contentToken: 1, initialOffset: 0)
        row.layoutIfNeeded()
        row.rowCollectionView.layoutIfNeeded()
        return row
    }

    /// The tile focus passes the fourth is the first to move the row, where on the screen's width it is the sixth. Left to the
    /// screen's width the row left the focused tile past the page's right edge, selectable and never seen.
    func test_aRowBesideTheGridKeyboard_scrollsWhenFocusPassesTheFourthTile() {
        let beside = row(width: 1330)
        beside.prepareFocusRestoreLayout(on: 3)
        XCTAssertEqual(beside.rowCollectionView.contentOffset.x, 0, "the fourth poster is whole in the row")
        beside.prepareFocusRestoreLayout(on: 4)
        XCTAssertEqual(beside.rowCollectionView.contentOffset.x, 300, "the fifth is not: the row moves one pitch")
        beside.prepareFocusRestoreLayout(on: 8)
        XCTAssertEqual(beside.rowCollectionView.contentOffset.x, 5 * 300, "the ninth rests last of four")

        let full = row(width: 1920)
        full.prepareFocusRestoreLayout(on: 5)
        XCTAssertEqual(full.rowCollectionView.contentOffset.x, 0, "on the screen's width the sixth poster is whole")
        full.prepareFocusRestoreLayout(on: 6)
        XCTAssertEqual(full.rowCollectionView.contentOffset.x, 300)
    }

    /// A page that does not say that its rows adapt (a title's page, the carousel's) keeps the screen's numbers whatever width its rows have.
    func test_aRowThatDoesNotAdapt_keepsTheScreensNumbers() {
        let plain = row(width: 1330, adapting: false)
        plain.prepareFocusRestoreLayout(on: 4)
        XCTAssertEqual(plain.rowCollectionView.contentOffset.x, 0)
        XCTAssertNil(plain.contentView.layer.mask)
    }

    /// What has scrolled out of the row's left edge is cut there beside the keyboard, where the page's edge is not the screen's.
    func test_aRowBesideTheGridKeyboard_cutsWhatScrollsOutOfItsLeftEdge_andOnlyThere() throws {
        let beside = row(width: 1330)
        let mask = try XCTUnwrap(beside.contentView.layer.mask, "cut at the row's left edge")
        XCTAssertEqual(mask.frame.minX, 0)
        XCTAssertLessThan(mask.frame.minY, -300, "nothing is cut above the row: a tile grows in focus")
        XCTAssertGreaterThan(mask.frame.maxX, beside.bounds.width + 300, "nor to its right, the screen's edge")
        XCTAssertGreaterThan(mask.frame.maxY, beside.bounds.height + 300, "nor under it")

        XCTAssertNil(row(width: 1920).contentView.layer.mask, "a row as wide as the screen is cut by nothing: its left edge is the screen's")
    }

    /// The holiday's and the year's large card runs margin to margin of the page it is on, and is as it was on the screen's.
    func test_theLargeCard_runsMarginToMarginOfThePageItIsOn() throws {
        func card(in width: CGFloat) throws -> UICollectionViewCell {
            let shelf = row(width: width, kind: .featured, count: 1)
            return try XCTUnwrap(shelf.rowCollectionView.cellForItem(at: IndexPath(item: 0, section: 0)), "the card is drawn")
        }
        let beside = try card(in: 1330)
        XCTAssertEqual(beside.frame.width, 1330 - 120)
        XCTAssertEqual(beside.frame.minX, 60, "its artwork rests on the 80 pt margin: the frame is 20 pt wider each side")
        XCTAssertEqual(beside.frame.height, RemediaSeasonRow.tile.frame.height, "no taller")
        let full = try card(in: 1920)
        XCTAssertEqual(full.frame.width, RemediaSeasonRow.tile.frame.width)
        XCTAssertEqual(full.frame.width, 1800)
    }

    /// The card's picture, and the room its words have, follow its width.
    func test_theLargeCard_laysItsPictureAndItsCardOutByTheWidthItHas() throws {
        let shelf = row(width: 1330, kind: .featured, count: 1)
        let cell = try XCTUnwrap(shelf.rowCollectionView.cellForItem(at: IndexPath(item: 0, section: 0)) as? RemediaFeaturedCardCell)
        cell.layoutIfNeeded()
        func find(in view: UIView) -> TVCardView? {
            view as? TVCardView ?? view.subviews.lazy.compactMap(find).first
        }
        let card = try XCTUnwrap(find(in: cell), "the cell has its card")
        XCTAssertEqual(card.frame.width, 1330 - 120, accuracy: 0.5, "the card is as wide as its cell")
        XCTAssertLessThanOrEqual(card.frame.maxX, cell.bounds.width + 0.5, "and ends inside it")
    }

    /// A row put back where it was scrolled to, before its page's width was known, is held to the columns that fit once it is.
    func test_aRowPutBackWhereItWasScrolledTo_isHeldToTheColumnsThatFitBesideTheGridKeyboard() {
        // 8 posters: on the screen's 6 columns the last offset is 2 pitches, beside the keyboard's 4 it is 4.
        let row = ShelfRowCell(frame: CGRect(x: 590, y: 100, width: 1330, height: 520))
        window.rootViewController?.view.addSubview(row)
        row.cellProvider = { list, path in list.dequeueReusableCell(withReuseIdentifier: PosterCell.reuseID, for: path) }
        row.adaptsToWidth = true
        row.configure(kind: .poster, realCount: 8, hasSkeleton: false, contentToken: 1, initialOffset: 4 * 300)
        row.layoutIfNeeded()
        XCTAssertNotNil(row.narrowWidth, "premise: the row is beside the keyboard once it is in a window")
        // The collection's own end holds it a little short of the 4 pitches here; the screen's 6 columns would have held it to 2.
        XCTAssertGreaterThan(row.rowCollectionView.contentOffset.x, 3 * 300, "its place is kept, not held to the screen's 2 pitches")
    }

    /// The year's large card, narrower: its bars and words are laid across the width it has, and none runs off the card or into the other.
    func test_theYearsCard_besideTheGridKeyboard_laysItsWordsAndBarsAcrossTheWidthItHas() throws {
        func summary() -> RemediaYearSummary {
            RemediaYearSummary(year: 2026, movies: 19, episodes: 10, hours: 43,
                               kinds: [("scifi-fantasy", 43), ("action-adventure", 30), ("crime-mystery", 20)].map { .init(key: $0.0, share: $0.1, picture: nil) },
                               picture: nil, mood: nil, show: nil)
        }
        let shelf = row(width: 1330, kind: .featured, count: 1)
        shelf.rowCollectionView.register(RemediaYearCardCell.self, forCellWithReuseIdentifier: RemediaYearCardCell.reuseID)
        shelf.cellProvider = { list, path in
            let cell = list.dequeueReusableCell(withReuseIdentifier: RemediaYearCardCell.reuseID, for: path) as! RemediaYearCardCell
            cell.configure(summary())
            return cell
        }
        shelf.rowCollectionView.reloadData()
        shelf.rowCollectionView.layoutIfNeeded()
        let card = try XCTUnwrap(shelf.rowCollectionView.cellForItem(at: IndexPath(item: 0, section: 0)) as? RemediaYearCardCell)
        card.layoutIfNeeded()
        let content = card.previewArtworkView
        XCTAssertEqual(content.bounds.width, 1330 - 160, accuracy: 0.5, "premise: the card's art runs margin to margin of the page")
        let labels = views(UILabel.self, in: card)
        let tracks = views(UIView.self, in: card).filter { $0.accessibilityIdentifier == RemediaYearCardCell.trackID && !$0.isHiddenInHierarchy }
        XCTAssertEqual(tracks.count, 3)
        func box(_ view: UIView) -> CGRect { view.convert(view.bounds, to: content) }
        let words = labels.filter { !($0.text ?? "").isEmpty && box($0).minX < 100 }
        let wordsRight = words.map { box($0).maxX }.max() ?? 0
        for track in tracks {
            XCTAssertLessThanOrEqual(box(track).maxX, content.bounds.width + 0.5, "a bar ends inside the card")
            XCTAssertGreaterThan(box(track).minX, wordsRight, "a bar starts clear of the words")
        }
    }

    private func views<T: UIView>(_ type: T.Type, in view: UIView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }
}

private extension UIView {
    var isHiddenInHierarchy: Bool { sequence(first: self, next: \.superview).contains { $0.isHidden } }
}
