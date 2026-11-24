// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

final class DownloadGateAndStoredItemTests: XCTestCase {
    private func ref(_ provider: String) -> MediaItemRef { MediaItemRef(providerID: provider, itemID: "1") }

    // MARK: - Gate

    func test_gate_jellyfinCanDownload_otherIdsCannot() {
        XCTAssertTrue(IOSDownloadGate.canDownload(ref("jellyfin:srv")))
        XCTAssertFalse(IOSDownloadGate.canDownload(ref("tmdb")))
        XCTAssertFalse(IOSDownloadGate.canDownload(ref("")))
    }

    // MARK: - The copy a download keeps

    private func item(provider: String, art: String) -> MediaItem {
        let url = URL(string: art)
        let artwork = MediaArtwork(poster: url, backdrop: url, thumbnail: url, logo: url)
        return MediaItem(
            ref: MediaItemRef(providerID: provider, itemID: "ep"), kind: .episode, title: "Pilot", sortTitle: nil, overview: nil,
            year: nil, runtime: 1300, parentRef: MediaItemRef(providerID: provider, itemID: "season"),
            grandparentRef: MediaItemRef(providerID: provider, itemID: "show"), seriesTitle: "Show", episodeNumber: 1,
            seasonNumber: 1, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: artwork, parentArtwork: artwork, grandparentArtwork: artwork)
    }

    func test_storedJellyfinItem_keepsItsImagesWithoutTheKey() throws {
        let jelly = item(provider: "jellyfin:srv", art: "http://jf.local:8096/Items/ep/Images/Primary?tag=t1&ApiKey=SECRET&maxWidth=300")
        let stored = jelly.storedForDownload(providerID: "jellyfin:srv")
        let poster = try XCTUnwrap(stored.artwork.poster)
        XCTAssertEqual(poster.path, "/Items/ep/Images/Primary")
        XCTAssertEqual(URLComponents(url: poster, resolvingAgainstBaseURL: false)?.queryItems?.map(\.name), ["tag", "maxWidth"])
        XCTAssertEqual(stored.ref.providerID, "jellyfin:srv")
    }
}
