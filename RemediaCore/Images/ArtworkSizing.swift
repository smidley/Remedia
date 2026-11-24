// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2026 Bain Gurley

import Foundation

/// Asks a media server for artwork already sized for a tile. A stored poster is often
/// 2000x3000 and a backdrop 3840x2160; a tile decodes at most 900 px of either.
nonisolated enum ArtworkSizing {
    /// JPEG quality asked of the server.
    static let quality = 95

    /// `url` rewritten to return a copy fitted inside `maxPixel` square, never upscaled.
    /// Anything that is not a Jellyfin poster, still or backdrop comes back unchanged.
    static func fitted(_ url: URL, maxPixel: Int) -> URL {
        let path = url.path
        if path.contains("/Images/") { return jellyfin(url, path: path, maxPixel: maxPixel) ?? url }
        return url
    }

    /// `/Items/<id>/Images/Primary|Backdrop|Thumb[/<index>]` gains a size box. The server reads
    /// these names in either case.
    private static func jellyfin(_ url: URL, path: String, maxPixel: Int) -> URL? {
        guard let range = path.range(of: "/Images/"), path[..<range.lowerBound].contains("/Items/"),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let parts = path[range.upperBound...].split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2, ["Primary", "Backdrop", "Thumb"].contains(String(parts[0])) else {
            return nil
        }
        let sizing: Set<String> = ["fillwidth", "fillheight", "maxwidth", "maxheight", "width", "height", "quality"]
        let query = components.queryItems ?? []
        // Already sized by its caller: leave it.
        guard !query.contains(where: { sizing.contains($0.name.lowercased()) }) else { return nil }
        components.queryItems = query + [
            URLQueryItem(name: "MaxWidth", value: "\(maxPixel)"),
            URLQueryItem(name: "MaxHeight", value: "\(maxPixel)"),
            URLQueryItem(name: "Quality", value: "\(quality)")
        ]
        return components.url
    }
}
