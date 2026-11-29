// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaEpisodeCardTests.swift
//  RemediaTests
//
//  An episode's card on a show's season line: five across, the artwork 16:9 so the whole still
//  shows, and the episode's number and name under the picture, where they cover nothing of it.
//

import TVUIKit
import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaEpisodeCardTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    private func episode(_ id: String, number: Int, name: String, watched: Bool = false, still: URL? = nil) -> MediaItem {
        let ref = { MediaItemRef(providerID: "jellyfin:srv", itemID: $0) }
        return MediaItem(
            ref: ref(id), kind: .episode, title: name, sortTitle: nil, overview: nil, year: nil, runtime: 2400,
            parentRef: ref("s1"), grandparentRef: ref("show"), episodeNumber: number, seasonNumber: 1, childProgress: nil,
            userState: MediaUserState(isPlayed: watched, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: still, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    private func views<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        ((root as? T).map { [$0] } ?? []) + root.subviews.filter { !$0.isHidden }.flatMap { views(type, in: $0) }
    }

    /// A card of the rail's own size, laid out.
    private func card(_ episode: MediaItem, point: RemediaSeasonProgress.Point = .init()) -> RemediaEpisodeCardCell {
        let cell = RemediaEpisodeCardCell(frame: CGRect(origin: .zero, size: RemediaSeasonTimeline.cellSize))
        cell.configure(episode: episode, point: point)
        cell.layoutIfNeeded()
        return cell
    }

    private func picture(of cell: RemediaEpisodeCardCell) throws -> TVCardView {
        try XCTUnwrap(views(TVCardView.self, in: cell).first)
    }

    /// The number and the name, wherever in the cell they are, as frames in the cell.
    private func words(of cell: RemediaEpisodeCardCell) -> [(text: String, frame: CGRect, label: UILabel)] {
        views(UILabel.self, in: cell).compactMap { label in
            label.text.map { ($0, label.convert(label.bounds, to: cell), label) }
        }
    }

    /// Five fit between the margins with the grid's gap between them, and the artwork is 16:9.
    func test_theCard_isFiveAcross_andSixteenByNine_onTheGrid() {
        XCTAssertEqual(RemediaSeasonTimeline.across, 5)
        let art = RemediaSeasonTimeline.card.art
        XCTAssertEqual(art, CGSize(width: MediaRowMetrics.gridWidth(columns: 5), height: 180))
        XCTAssertEqual(art.width / art.height, 16 / 9, accuracy: 0.001)
        XCTAssertEqual(5 * art.width + 4 * MediaRowMetrics.tileGap, screen.width - 2 * MediaRowMetrics.rowLeading)
        XCTAssertEqual(RemediaSeasonTimeline.cellSize.width, art.width, "a cell is its artwork's width, so the artwork lands on the grid")
    }

    /// The picture carries no text and no shade for text. The number stands under the card's
    /// frame, which is as far as the card grows in focus, and the name under the number.
    func test_theNumberAndTheName_standUnderThePicture_whichCarriesNoText() throws {
        let cell = card(episode("e3", number: 3, name: "Assured Destruction"))
        let picture = try picture(of: cell)
        XCTAssertEqual(views(UILabel.self, in: picture).compactMap(\.text), [], "no text on the picture")
        XCTAssertEqual(views(GradientView.self, in: picture).count, 0, "and no shade for text")

        let words = words(of: cell)
        XCTAssertEqual(words.map(\.text), ["E3", "Assured Destruction"])
        let grown = picture.convert(picture.bounds, to: cell)
        XCTAssertEqual(grown.size, RemediaSeasonTimeline.card.frame)
        for word in words {
            XCTAssertGreaterThanOrEqual(word.frame.minY, grown.maxY, "\(word.text) is clear of the card grown in focus")
            XCTAssertGreaterThanOrEqual(word.frame.minX, 0)
            XCTAssertLessThanOrEqual(word.frame.maxX, cell.bounds.width, "and of the next card's column")
            XCTAssertLessThanOrEqual(word.frame.maxY, cell.bounds.height, "and inside the cell, so the rail does not cut it")
            XCTAssertGreaterThan(word.frame.height, 20)
        }
        XCTAssertLessThanOrEqual(words[0].frame.maxY, words[1].frame.minY, "the number on its line, the name on the line under it")
        XCTAssertEqual(words[0].frame.minX, words[1].frame.minX)
    }

    /// A name too long for its card is cut at its end, on one line, inside the card's width.
    func test_aLongName_isCutAtItsEnd_withinTheCardsWidth() throws {
        let long = "The One Where Everything That Could Possibly Go Wrong Goes Wrong at Once"
        let cell = card(episode("e1", number: 1, name: long))
        let name = try XCTUnwrap(words(of: cell).first { $0.text == long })
        XCTAssertEqual(name.label.numberOfLines, 1)
        XCTAssertEqual(name.label.lineBreakMode, .byTruncatingTail)
        XCTAssertGreaterThan(name.label.intrinsicContentSize.width, name.frame.width, "the name is longer than its line")
        XCTAssertEqual(name.frame.minX, 0)
        XCTAssertEqual(name.frame.maxX, RemediaSeasonTimeline.card.art.width, "and ends with the artwork")
        XCTAssertLessThan(name.frame.height, 40, "one line")
    }

    /// The season line's point stands over the middle of the card, and the resting artwork is
    /// the cell's width.
    func test_theLinesPoint_standsOverTheMiddleOfTheCard() throws {
        let cell = card(episode("e2", number: 2, name: "IFF"))
        let line = try XCTUnwrap(views(RemediaSeasonLineView.self, in: cell).first)
        let picture = try picture(of: cell)
        XCTAssertEqual(line.convert(line.pointFrame, to: cell).midX, picture.frame.midX, accuracy: 0.5)
        XCTAssertEqual(picture.frame.midX, cell.bounds.midX, accuracy: 0.5)
        XCTAssertEqual(picture.frame.minY, RemediaSeasonTimeline.lineHeight, "the card starts under the line's strip")
    }

    /// The tick and the play mark stay on the picture, on discs dark enough for a white symbol
    /// to read 4.5 to 1 on a white still, now that no shade lies under them.
    func test_theMarks_stayOnThePicture_andReadOnAWhiteStill() throws {
        func marks(_ point: RemediaSeasonProgress.Point) throws -> [UIImageView] {
            let content = try picture(of: card(episode("e1", number: 1, name: "A"), point: point)).contentView
            return views(UIImageView.self, in: content).filter { $0.layer.cornerRadius > 0 }
        }
        /// White against a white still seen through a black disc of this alpha.
        func contrast(_ mark: UIImageView) -> CGFloat {
            var alpha: CGFloat = 0
            mark.backgroundColor?.getWhite(nil, alpha: &alpha)
            let seen = 1 - alpha
            let light = seen <= 0.04045 ? seen / 12.92 : pow((seen + 0.055) / 1.055, 2.4)
            return 1.05 / (light + 0.05)
        }
        let watched = try marks(RemediaSeasonProgress.Point(isWatched: true))
        XCTAssertEqual(watched.count, 1, "the tick")
        let next = try marks(RemediaSeasonProgress.Point(isNext: true))
        XCTAssertEqual(next.count, 1, "the play mark")
        XCTAssertEqual(try marks(RemediaSeasonProgress.Point()).count, 0)
        for mark in watched + next {
            XCTAssertGreaterThanOrEqual(contrast(mark), 4.5)
        }
    }

    // MARK: - A still's shape

    /// Puts a picture where the image cache keeps what it has downloaded for an address of its
    /// own, so the cache finds it on disk and asks nobody for it.
    private func stillOnDisk(_ size: CGSize) throws -> URL {
        let url = try XCTUnwrap(URL(string: "remedia-test://episode-cards/\(UUID().uuidString).png"))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let folder = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent(ImageCacheManager.directoryName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(url.absoluteString.sha256Hash())
        try XCTUnwrap(picture.pngData()).write(to: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        return url
    }

    /// The still a card shows, once it has loaded.
    private func shownStill(_ size: CGSize) async throws -> UIImageView {
        let cell = card(episode("e1", number: 1, name: "A", still: try stillOnDisk(size)))
        let content = try picture(of: cell).contentView
        func still() -> UIImageView? { views(UIImageView.self, in: content).first { $0.image != nil && $0.layer.cornerRadius == 0 } }
        let end = Date().addingTimeInterval(10)
        while still() == nil, Date() < end { try await Task.sleep(for: .milliseconds(20)) }
        cell.layoutIfNeeded()
        let view = try XCTUnwrap(still(), "the still did not load")
        XCTAssertEqual(view.convert(view.bounds, to: content), content.bounds, "the still's view is the whole card")
        return view
    }

    /// A 16:9 still fills the card. A still of another shape (an older show's 4:3) is fitted on
    /// the card's ground, so all of it shows.
    func test_aSixteenByNineStill_fillsTheCard_andAnotherShape_isFittedWhole() async throws {
        let wide = try await shownStill(CGSize(width: 640, height: 360))
        XCTAssertEqual(wide.contentMode, .scaleAspectFill)
        let nearly = try await shownStill(CGSize(width: 640, height: 356))
        XCTAssertEqual(nearly.contentMode, .scaleAspectFill, "a hair off 16:9 still fills, with no hairline at its edges")
        let old = try await shownStill(CGSize(width: 640, height: 480))
        XCTAssertEqual(old.contentMode, .scaleAspectFit, "a 4:3 still shows whole")
        XCTAssertTrue(old.clipsToBounds)
    }

    // MARK: - In the rail

    /// The show page's rows, loaded with a show of these episodes and laid out on a screen.
    private func loadedRail(_ episodes: [MediaItem]) -> BelowFoldCollectionView {
        let provider = StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin)
        provider.childrenByParent["show"] = [JellyfinFixtures.mediaItem("s1", kind: .season)]
        provider.episodesByShow["show"] = episodes
        MediaProviderRegistry.shared.register(provider)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: provider.id) }

        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map(UIWindow.init(windowScene:)) ?? UIWindow(frame: screen)
        window.frame = screen
        let rail = BelowFoldCollectionView(frame: screen)
        window.addSubview(rail)
        window.isHidden = false
        let loaded = expectation(description: "the show loaded")
        rail.onSeasonsLoaded = { _, _ in loaded.fulfill() }
        rail.configure(item: JellyfinFixtures.mediaItem("show", kind: .show), detail: nil)
        wait(for: [loaded], timeout: 3)
        rail.layoutIfNeeded()
        addTeardownBlock { @MainActor in window.isHidden = true }
        return rail
    }

    /// In the page's rail the cards stand a grid column apart, and no card's frame, which is how
    /// far it grows in focus, reaches the words under itself or under the card beside it.
    func test_inTheRail_cardsStandAColumnApart_andNoCardGrowsOverAnyWords() throws {
        let rail = loadedRail((1...8).map { episode("e\($0)", number: $0, name: "A Name Long Enough to Fill Its Whole Line \($0)") })
        let cards = views(RemediaEpisodeCardCell.self, in: rail).sorted { $0.frame.minX < $1.frame.minX }
        XCTAssertGreaterThanOrEqual(cards.count, 4)
        let width = MediaRowMetrics.gridWidth(columns: 5)
        XCTAssertEqual(cards.map(\.frame.size), Array(repeating: RemediaSeasonTimeline.cellSize, count: cards.count))
        for (card, next) in zip(cards, cards.dropFirst()) {
            XCTAssertEqual(next.frame.minX - card.frame.minX, width + MediaRowMetrics.tileGap)
        }
        let scroller = try XCTUnwrap(cards.first?.superview)
        let grown = try cards.map { card -> CGRect in
            let picture = try picture(of: card)
            return picture.convert(picture.bounds, to: scroller)
        }
        for card in cards {
            let words = views(UILabel.self, in: card).filter { $0.text != nil }
            XCTAssertEqual(words.count, 2)
            for word in words {
                let frame = word.convert(word.bounds, to: scroller)
                XCTAssertFalse(grown.contains { $0.intersects(frame) }, "a card grown in focus covers \(word.text ?? "")")
                XCTAssertLessThanOrEqual(frame.maxY, scroller.bounds.maxY, "the rail cuts \(word.text ?? "")")
            }
        }
    }
}
