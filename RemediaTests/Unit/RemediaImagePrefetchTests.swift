// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
import UIKit
@testable import Remedia

/// Pictures fetched ahead are fetched as part of the caller's task, so a caller that no longer
/// wants them can stop them; the top picture stops what it fetched for a page it has left.
@MainActor
final class RemediaImagePrefetchTests: XCTestCase {

    private let cache = ImageCacheManager.shared

    private func pause(_ seconds: Double) async {
        await withCheckedContinuation { (waited: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { waited.resume() }
        }
    }

    private func eventually(within seconds: Double = 10, _ arrived: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !arrived(), Date() < end { await pause(0.02) }
    }

    private func picture() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 36), format: format).pngData { context in
            UIColor.purple.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        }
    }

    private func backdrop(at address: String) throws -> URL {
        try XCTUnwrap(URL(string: "\(address)/Items/\(UUID().uuidString)/Images/Backdrop"))
    }

    private func film(_ backdrop: URL) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: "prefetch-tests", itemID: UUID().uuidString), kind: .movie,
                  title: "Film", sortTitle: nil, overview: nil, year: 2025, runtime: 6000, parentRef: nil,
                  grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: nil, backdrop: backdrop, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil)
    }

    // MARK: - The cache

    func test_aPrefetchWhoseTaskIsCancelled_isLetGo() async throws {
        let pictures = try HeldPictures(picture: picture())
        let url = try backdrop(at: try await pictures.address())

        let prefetch = Task(priority: .utility) { [cache] in await cache.prefetch(urls: [url], quality: .full) }
        await eventually { pictures.asked == 1 }
        XCTAssertEqual(pictures.asked, 1, "premise: the picture is being downloaded")
        prefetch.cancel()
        await prefetch.value
        pictures.release()
        await pause(0.5)

        XCTAssertNil(cache.cachedImage(for: url, quality: .full),
                     "a prefetch nobody wants any more went on downloading and decoding its picture")
    }

    // MARK: - The top picture

    func test_theTopPicture_letsGoOfTheBackdropItFetchedAhead_forAPageItHasLeft() async throws {
        let pictures = try HeldPictures(picture: picture())
        let address = try await pictures.address()
        let urls = try (0..<4).map { _ in try backdrop(at: address) }
        let hero = MediaItemHeroOverlayView()
        hero.configure(items: urls.map(film), initialIndex: 0, onIndexChanged: { _, _, _ in },
                       onPlay: { _ in }, onInfo: { _ in })
        await eventually { pictures.asked == 1 }
        XCTAssertEqual(pictures.asked, 1, "premise: the second page's backdrop is fetched ahead")

        hero.advance()   // to the second page: its backdrop is shown, so it goes on
        hero.advance()   // to the third: the second page's is left, and the fourth page's is fetched ahead
        await eventually { pictures.asked >= 3 }
        pictures.release()
        await eventually {
            cache.cachedImage(for: urls[3], quality: .full) != nil && cache.cachedImage(for: urls[2], quality: .full) != nil
        }
        XCTAssertNotNil(cache.cachedImage(for: urls[3], quality: .full), "premise: the next page's backdrop came")
        XCTAssertNotNil(cache.cachedImage(for: urls[2], quality: .full), "the page shown keeps its backdrop")
        XCTAssertNil(cache.cachedImage(for: urls[1], quality: .full),
                     "a page the top picture has left went on downloading its backdrop")
    }

    // MARK: - The full size

    /// The screen's width in pixels, at most 3840.
    private var screenPixels: Int {
        let bounds = UIScreen.main.nativeBounds
        return min(3840, Int(max(bounds.width, bounds.height)))
    }

    func test_aFullSizePicture_isAskedOfTheServer_fittedToTheScreen() async throws {
        let pictures = try HeldPictures(picture: picture())
        pictures.release()
        let url = try backdrop(at: try await pictures.address())

        let image = await cache.image(for: url, quality: .full)

        XCTAssertNotNil(image, "premise: the picture came")
        let asked = try XCTUnwrap(pictures.requested.first)
        XCTAssertTrue(asked.contains("MaxWidth=\(screenPixels)") && asked.contains("MaxHeight=\(screenPixels)"),
                      "a full-size picture downloaded the file itself, not a copy fitted to the screen: \(asked)")
    }

    func test_warmingAFullSizePicture_fetchesTheCopyAFullSizeReadAsksFor() async throws {
        let pictures = try HeldPictures(picture: picture())
        pictures.release()
        let url = try backdrop(at: try await pictures.address())

        await cache.warmFullSize(url)
        let image = await cache.image(for: url, quality: .full)

        XCTAssertNotNil(image, "premise: the picture came")
        XCTAssertEqual(pictures.asked, 1, "the full-size read downloaded again what was warmed for it")
    }
}
