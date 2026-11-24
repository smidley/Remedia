// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit
import XCTest
@testable import Remedia

final class RemediaDecodedImagesTests: XCTestCase {
    func testBackdropLoadsDoNotEvictPostersOrChannelLogos() {
        let cache = RemediaDecodedImages()
        let poster = UIImage()
        let logo = UIImage()
        let backdrop = UIImage()
        cache[.thumb].setObject(poster, forKey: "shared", cost: 2 << 20)
        cache[.logo].setObject(logo, forKey: "shared", cost: 256 << 10)
        cache[.full].setObject(backdrop, forKey: "shared", cost: 32 << 20)
        XCTAssertTrue(cache[.full].object(forKey: "shared") === backdrop)

        for index in 0..<24 {
            cache[.full].setObject(UIImage(), forKey: "backdrop-\(index)" as NSString, cost: 32 << 20)
        }

        XCTAssertTrue(cache[.thumb].object(forKey: "shared") === poster)
        XCTAssertTrue(cache[.logo].object(forKey: "shared") === logo)
    }

    @MainActor
    func testPlaybackTrimsOnlyBackdropsUntilTheLastPlayerLeaves() {
        let cache = RemediaDecodedImages()
        let first = UIViewController()
        let second = UIViewController()
        let normalBudget = cache[.full].totalCostLimit
        cache[.full].setObject(UIImage(), forKey: "art")
        cache[.thumb].setObject(UIImage(), forKey: "art")

        cache.setPlayer(first, visible: true)
        XCTAssertNil(cache[.full].object(forKey: "art"))
        XCTAssertNotNil(cache[.thumb].object(forKey: "art"))
        let playbackBudget = cache[.full].totalCostLimit
        XCTAssertLessThan(playbackBudget, normalBudget)

        cache.setPlayer(second, visible: true)
        cache.setPlayer(first, visible: false)
        XCTAssertEqual(cache[.full].totalCostLimit, playbackBudget)
        cache.setPlayer(second, visible: false)
        XCTAssertEqual(cache[.full].totalCostLimit, normalBudget)
    }

    func testDiskInvalidationDropsEveryDecodedSizeOfTheKey() {
        let cache = RemediaDecodedImages()
        for quality in ImageQuality.allCases {
            cache[quality].setObject(UIImage(), forKey: "stale")
            cache[quality].setObject(UIImage(), forKey: "fresh")
        }

        cache.remove(key: "stale")

        for quality in ImageQuality.allCases {
            XCTAssertNil(cache[quality].object(forKey: "stale"))
            XCTAssertNotNil(cache[quality].object(forKey: "fresh"))
        }
    }

    /// Top Shelf's card pictures, about 7 MB each at 1816 px, are asked for at the full tier, and
    /// with a count of five a refresh that drew a few new cards pushed the hero's backdrops out.
    func test_theBackdropTier_isBoundedByBytes_soSmallFullSizePicturesLeaveTheHerosBackdrops() {
        let cache = RemediaDecodedImages()
        let shown = UIImage()
        let next = UIImage()
        cache[.full].setObject(shown, forKey: "hero", cost: 33 << 20)
        cache[.full].setObject(next, forKey: "hero-next", cost: 33 << 20)
        for index in 0..<6 {
            cache[.full].setObject(UIImage(), forKey: "card-\(index)" as NSString, cost: 7 << 20)
        }
        XCTAssertTrue(cache[.full].object(forKey: "hero") === shown, "the hero's backdrop stays")
        XCTAssertTrue(cache[.full].object(forKey: "hero-next") === next, "and its next page's")
    }

    // MARK: - Through the app's own image cache and cast cell

    /// A picture stored where the image cache looks, decoded into it at `quality`. Its address is its own.
    private func cachedPicture(_ quality: ImageQuality, size: CGSize = CGSize(width: 64, height: 64)) async throws -> URL {
        let url = try XCTUnwrap(URL(string: "https://remedia-test.invalid/\(UUID().uuidString).png"))
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.systemOrange.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let directory = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent(ImageCacheManager.directoryName)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(url.absoluteString.sha256Hash())
        try XCTUnwrap(image.pngData()).write(to: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        let decoded = await ImageCacheManager.shared.image(for: url, quality: quality)
        XCTAssertNotNil(decoded, "the stored picture decodes")
        return url
    }

    @MainActor
    func test_aMemoryWarning_emptiesTheDecodedPictures_andTheirFilesStay() async throws {
        let poster = try await cachedPicture(.thumb)
        let backdrop = try await cachedPicture(.full)
        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: poster))
        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: backdrop, quality: .full))

        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)

        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: poster), "a memory warning empties the posters")
        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: backdrop, quality: .full), "and the backdrops")
        let again = await ImageCacheManager.shared.image(for: poster)
        XCTAssertNotNil(again, "decoded again from its file")
    }

    @MainActor
    func test_aVideoPlayerOnScreen_dropsTheImageCachesBackdrops_andKeepsItsPosters() async throws {
        let poster = try await cachedPicture(.thumb)
        let backdrop = try await cachedPicture(.full)
        let player = UIViewController()
        ImageCacheManager.shared.setVideoPlayer(player, visible: true)
        defer { ImageCacheManager.shared.setVideoPlayer(player, visible: false) }

        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: backdrop, quality: .full), "the backdrops are let go")
        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: poster), "the posters stay")
    }

    /// A round photo is drawn once, off the main thread, and the next cell of the same
    /// person shows that very picture. Its corners stay clear, so the focus effect stays round.
    @MainActor
    func test_aCastPhoto_isDrawnRoundOnce_andTheNextCellShowsTheSameOne_withClearCorners() async throws {
        let url = try await cachedPicture(.thumb, size: CGSize(width: 300, height: 450))
        let first = CastCell()
        first.configure(name: "A", subtitle: nil, imageURL: url)
        let firstPhoto = try XCTUnwrap(photoView(in: first))
        let atConfigure = firstPhoto.image
        let deadline = Date().addingTimeInterval(5)
        while firstPhoto.image === atConfigure, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        let round = try XCTUnwrap(firstPhoto.image)

        let second = CastCell()
        second.configure(name: "B", subtitle: nil, imageURL: url)
        XCTAssertTrue(photoView(in: second)?.image === round, "the second cell shows the kept round photo at once")

        let picture = try XCTUnwrap(round.cgImage)
        // A wide-colour Apple TV crashes on 16-bit float artwork in a focus-layered view; the simulator's
        // default is 8-bit, so the format itself is pinned too.
        XCTAssertEqual(RemediaCastPhotos.format(scale: 2).preferredRange, .standard)
        XCTAssertEqual(picture.bitsPerComponent, 8)
        XCTAssertEqual(picture.bitsPerPixel, 32)
        XCTAssertEqual(alpha(of: picture, x: 0, y: 0), 0, "a clear corner, so focus stays round")
        XCTAssertEqual(alpha(of: picture, x: picture.width - 1, y: picture.height - 1), 0)
        XCTAssertEqual(alpha(of: picture, x: picture.width / 2, y: picture.height / 2), 255, "the photo inside")
    }

    /// The two stand-in pictures a focus-layered view shows until its artwork comes: a cast cell's dark
    /// circle and a poster's clear tile. A wide-colour Apple TV draws 16-bit float unless it is told
    /// otherwise, and UIKit's shadow check of such a view reads past the end of that picture
    /// (`RemediaCastPhotos.format`). A simulator's screen is not wide-colour, so no picture drawn here
    /// can tell the two depths apart: this reads the two files and holds every renderer in them to the
    /// 8-bit format. It fails when a merge takes either line back.
    @MainActor
    func test_theStandInPictures_ofACastCellAndAPoster_areDrawnWithTheEightBitFormat() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for path in ["Remedia/Views/Media/MediaDetail/UIKit/Cells/CastCell.swift",
                     "Remedia/Views/Media/UIKit/Cells/PosterCell.swift"] {
            let source = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            let renderers = source.components(separatedBy: .newlines).filter { $0.contains("UIGraphicsImageRenderer(") }
            XCTAssertFalse(renderers.isEmpty, "\(path) no longer draws a picture this way: read it again")
            for line in renderers {
                XCTAssertTrue(line.contains("format: RemediaCastPhotos.format("),
                              "\(path) draws at the screen's own depth: \(line.trimmingCharacters(in: .whitespaces))")
            }
        }

        // The pictures themselves are what they were: a poster's stand-in clear, as large as its tile's
        // artwork at one pixel a point, and a cast cell's a dark circle at the screen's scale.
        let blank = try XCTUnwrap(PosterCell.blankArtwork.cgImage)
        XCTAssertEqual(blank.bitsPerComponent, 8)
        XCTAssertEqual(CGSize(width: blank.width, height: blank.height), MediaRowMetrics.poster.art)
        XCTAssertEqual(alpha(of: blank, x: blank.width / 2, y: blank.height / 2), 0, "a poster's stand-in is clear")

        let standIn = try XCTUnwrap(photoView(in: CastCell())?.image)
        let circle = try XCTUnwrap(standIn.cgImage)
        XCTAssertEqual(circle.bitsPerComponent, 8)
        XCTAssertEqual(standIn.scale, UIGraphicsImageRendererFormat.preferred().scale, "at the screen's scale")
        XCTAssertEqual(standIn.size.width, CastCell.circleSize, accuracy: 0.5)
        XCTAssertEqual(alpha(of: circle, x: 0, y: 0), 0, "a clear corner, so focus stays round")
        XCTAssertEqual(alpha(of: circle, x: circle.width / 2, y: circle.height / 4), 255, "the dark circle")
    }

    private func photoView(in view: UIView) -> UIImageView? {
        for sub in view.subviews {
            if let image = sub as? UIImageView, image.adjustsImageWhenAncestorFocused { return image }
            if let found = photoView(in: sub) { return found }
        }
        return nil
    }

    private func alpha(of image: CGImage, x: Int, y: Int) -> UInt8 {
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        }
        return pixel[3]
    }
}
