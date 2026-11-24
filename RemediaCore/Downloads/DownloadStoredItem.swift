// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import Foundation

nonisolated extension MediaItem {
    /// The copy a download keeps: refs on the download's own server key, and no credential in any
    /// artwork URL.
    func storedForDownload(providerID: String) -> MediaItem {
        func ref(_ r: MediaItemRef?) -> MediaItemRef? { r.map { MediaItemRef(providerID: providerID, itemID: $0.itemID) } }
        func art(_ a: MediaArtwork?) -> MediaArtwork? {
            a.map { a in
                MediaArtwork(poster: Self.scrubbed(a.poster), backdrop: Self.scrubbed(a.backdrop),
                             thumbnail: Self.scrubbed(a.thumbnail), logo: Self.scrubbed(a.logo))
            }
        }
        return MediaItem(
            ref: ref(self.ref) ?? self.ref, kind: kind, title: title, sortTitle: sortTitle, overview: overview, year: year,
            releaseDate: releaseDate, contentRating: contentRating, runtime: runtime, isMusic: isMusic,
            parentRef: ref(parentRef), grandparentRef: ref(grandparentRef), seriesTitle: seriesTitle,
            episodeNumber: episodeNumber, seasonNumber: seasonNumber, childProgress: childProgress,
            userState: userState, artwork: art(artwork) ?? artwork, parentArtwork: art(parentArtwork),
            grandparentArtwork: art(grandparentArtwork), versionCount: versionCount, editionTitle: editionTitle,
            identity: identity, genres: genres, externalIDs: externalIDs, libraryID: libraryID)
    }

    private static let credentialNames: Set<String> = ["api_key", "apikey", "token"]

    private static func scrubbed(_ url: URL?) -> URL? {
        guard let url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let kept = parts.queryItems?.filter { !credentialNames.contains($0.name.lowercased()) }
        parts.queryItems = kept?.isEmpty == true ? nil : kept
        return parts.url
    }
}
