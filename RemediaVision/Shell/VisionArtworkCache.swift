// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import ImageIO
import UIKit

/// Memory cache for every piece of artwork. Artwork URLs carry their requested size, so URL
/// identity is also decode-size identity.
actor VisionArtworkCache {
    static let shared = VisionArtworkCache()

    nonisolated(unsafe) private let images = NSCache<NSURL, UIImage>()
    /// One shared fetch per URL, cancelled once every caller waiting on it is cancelled.
    private struct Download {
        let id: UUID
        let task: Task<UIImage?, Never>
        var waiters: Int
    }
    private var downloads: [URL: Download] = [:]
    private static let urlCache = ArtworkRequest.makeCache()
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = urlCache
        return URLSession(configuration: config)
    }()

    private init() {
        images.countLimit = 400
        images.totalCostLimit = 160 * 1024 * 1024
    }

    func clear() {
        images.removeAllObjects()
        Self.urlCache.removeAllCachedResponses()
    }

    /// Read synchronously so a recreated tile shows its art on the first frame.
    nonisolated func cachedImage(for url: URL) -> UIImage? {
        images.object(forKey: url as NSURL)
    }

    func image(for url: URL) async -> UIImage? {
        if let cached = images.object(forKey: url as NSURL) { return cached }
        if var existing = downloads[url] {
            existing.waiters += 1
            downloads[url] = existing
            return await wait(for: existing, url: url)
        }
        let task = Task.detached(priority: .userInitiated) { () -> UIImage? in
            let fetched = url.isFileURL
                ? (try? Data(contentsOf: url)).map { ($0, URLResponse()) }
                : try? await Self.session.data(from: url)
            guard let (data, response) = fetched,
                  ((response as? HTTPURLResponse)?.statusCode ?? 200) < 400 else { return nil }
            if let image = Self.decode(data) { return image }
            guard let svg = await SVGRasterizer.decode(data, maxPixelSize: 512) else { return nil }
            return UIImage(cgImage: svg)
        }
        let download = Download(id: UUID(), task: task, waiters: 1)
        downloads[url] = download
        return await wait(for: download, url: url)
    }

    private func wait(for download: Download, url: URL) async -> UIImage? {
        let image = await withTaskCancellationHandler {
            await download.task.value
        } onCancel: {
            Task { await self.dropWaiter(for: url, id: download.id) }
        }
        if downloads[url]?.id == download.id { downloads[url] = nil }
        if let image {
            let pixels = Int(image.size.width * image.scale * image.size.height * image.scale)
            images.setObject(image, forKey: url as NSURL, cost: max(1, pixels) * 4)
        }
        return image
    }

    private func dropWaiter(for url: URL, id: UUID) {
        guard var download = downloads[url], download.id == id else { return }
        download.waiters -= 1
        if download.waiters > 0 {
            downloads[url] = download
        } else {
            downloads[url] = nil
            download.task.cancel()
        }
    }

    /// Decodes at full size here, off the main thread; UIImage(data:) would decode at first draw.
    private nonisolated static func decode(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let longSide = max(props?[kCGImagePropertyPixelWidth] as? Int ?? 0, props?[kCGImagePropertyPixelHeight] as? Int ?? 0)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longSide
        ]
        guard longSide > 0, let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
