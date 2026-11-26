// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeerrPictures.swift
//  Remedia
//
//  Where a picture Seerr names is fetched from. Seerr names TMDB's pictures by file name
//  ("/abc.png"). It hands the files out itself only while its admin has Enable Image Caching
//  switched on, and the switch is off unless somebody turned it on. With it off, Seerr's own
//  web page loads them from TMDB's picture site, and so does the Apple TV. Picture files
//  only: the app asks TMDB nothing about a title and carries no key.
//

import Foundation

nonisolated enum RemediaSeerrPictures {
    /// A logo in white at 500 px wide: the filter Seerr's own Discover page puts on its logos.
    static let whiteLogo = "w500_filter(duotone,ffffff,bababa)"

    private static let tmdb = "https://image.tmdb.org/t/p/"
    private static let relay = "/imageproxy/tmdb/t/p/"

    /// The address of a picture: through the user's Seerr while it relays pictures, else on
    /// TMDB's picture site. A file name is another server's text, so only a plain one gives an
    /// address: "/", then letters, digits, "-", "_" and single dots.
    /// A plain, short file name with its leading slash, as TMDB's are (32 characters). It is
    /// another server's text: what is not one is neither kept nor made into an address.
    static func isFileName(_ path: String) -> Bool {
        path.utf8.count <= 100 && path.wholeMatch(of: #/\/[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)*/#) != nil
    }

    /// How a connection's pictures come: its address, and whether it relays them.
    struct Way: Sendable, Equatable {
        let seerr: URL
        let relays: Bool
        /// Seerr's Enable Partial Series Requests, which the same answer carries: whether a
        /// request may be for some of a series' seasons. An older Seerr may not say, and then it may.
        var partial = true

        func url(_ path: String, size: String) -> URL? {
            RemediaSeerrPictures.url(path, size: size, seerr: seerr, relays: relays)
        }
    }

    /// Asks Seerr whether it relays pictures: its Enable Image Caching. An older Seerr may not
    /// say, and then it does not. nil when it could not be asked.
    static func way(of client: RemediaSeerrClient) async -> Way? {
        guard let settings: PublicSettings = try? await client.get("settings/public") else { return nil }
        return Way(seerr: client.baseURL, relays: settings.cacheImages ?? false, partial: settings.partialRequestsEnabled ?? true)
    }

    private struct PublicSettings: Decodable, Sendable {
        let cacheImages: Bool?
        let partialRequestsEnabled: Bool?
    }

    static func url(_ path: String, size: String, seerr: URL, relays: Bool) -> URL? {
        guard isFileName(path) else { return nil }
        guard relays else { return URL(string: tmdb + size + path) }
        var base = seerr.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base + relay + size + path)
    }
}
