// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCastPhotos.swift
//  Remedia
//
//  A cast or crew member's round photo, drawn once off the main thread and kept.
//  `CastCell` used to draw each photo into a circle on the main thread every time a cell was
//  configured, about seven in one layout pass of a cast rail or Search's People row. The circle
//  keeps clear corners, so the system focus effect stays round.
//

import UIKit

nonisolated enum RemediaCastPhotos {
    // NSCache is safe to use from any thread.
    nonisolated(unsafe) private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 16 << 20
        return cache
    }()
    private static let artworkQueue = DispatchQueue(label: "remedia.cast-photos", qos: .userInitiated)

    static func key(for url: URL, side: CGFloat, scale: CGFloat) -> String {
        "\(side)#\(scale)#\(url.absoluteString)"
    }

    static func cached(for key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    static func image(for url: URL, key: String, side: CGFloat, scale: CGFloat) async -> UIImage? {
        if let image = cached(for: key) { return image }
        guard let source = await ImageCacheManager.shared.image(for: url), !Task.isCancelled else { return nil }
        return await withCheckedContinuation { continuation in
            artworkQueue.async {
                // A cell for the same photo may have rendered it while this job was waiting.
                if let image = cached(for: key) {
                    continuation.resume(returning: image)
                    return
                }
                let image = circular(source, side: side, scale: scale)
                let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
                cache.setObject(image, forKey: key as NSString, cost: cost)
                continuation.resume(returning: image)
            }
        }
    }

    /// 8 bits a channel always. A wide-colour Apple TV draws 16-bit float by default, and UIKit's
    /// shadow check of a focus-layered view (`adjustsImageWhenAncestorFocused`, `TVPosterView`) reads
    /// past the end of such an image: a SIGSEGV in vImage. A cast cell's and a poster's stand-in
    /// pictures are drawn with it too. With no scale named, the screen's own.
    static func format(scale: CGFloat? = nil) -> UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat.preferred()
        if let scale { format.scale = scale }
        format.opaque = false
        format.preferredRange = .standard
        return format
    }

    /// Keep transparent corners so UIKit masks the focus effect to the circle.
    private static func circular(_ image: UIImage, side: CGFloat, scale: CGFloat) -> UIImage {
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        return UIGraphicsImageRenderer(size: bounds.size, format: format(scale: scale)).image { _ in
            UIBezierPath(ovalIn: bounds).addClip()
            let fit = max(side / image.size.width, side / image.size.height)
            let size = CGSize(width: image.size.width * fit, height: image.size.height * fit)
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2,
                                  width: size.width, height: size.height))
        }
    }
}
