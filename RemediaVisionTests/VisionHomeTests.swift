// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

@MainActor
final class VisionHomeTests: XCTestCase {
    private func episode(_ id: String, show: String, watched: TimeInterval) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: "jellyfin:srv", itemID: id),
            kind: .episode, title: id, sortTitle: nil, overview: nil, year: nil, runtime: nil,
            parentRef: nil, grandparentRef: MediaItemRef(providerID: "jellyfin:srv", itemID: show),
            episodeNumber: 1, seasonNumber: 1, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 1000, isFavorite: false,
                                      lastViewedAt: Date(timeIntervalSince1970: watched)),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil)
    }

    func test_home_continueWatching_listsTenAShowOnce() {
        // Twelve shows, and a second episode of show 0 watched most recently of all.
        var items = (0..<12).map { episode("e\($0)", show: "show\($0)", watched: TimeInterval(1000 + $0)) }
        items.append(episode("again", show: "show0", watched: 5000))
        let row = VisionHomeModel.continueWatching(items)
        XCTAssertEqual(row.count, 10)
        let shows = row.map { $0.grandparentRef ?? $0.ref }
        XCTAssertEqual(Set(shows).count, 10, "a show is listed once")
        XCTAssertEqual(row.first?.ref.itemID, "again", "by its episode watched last")
    }

    func test_home_sections_putTheHolidayUnderContinueWatching_andNetworksLast() {
        let cw = MediaHub(id: BrowseStore.continueWatchingID, providerID: "", title: "Continue Watching", style: .shelf, items: [])
        let recent = MediaHub(id: "recent", providerID: "jellyfin:srv", title: "Recently Added", style: .shelf, items: [])
        let order = VisionHomeModel.sections(rows: [recent, cw], showsHolidayOrYear: true, offersFunnel: true, showsNetworks: true)
        XCTAssertEqual(order, [.shelf(recent), .continueWatching(cw), .holiday, .year, .findSomethingToWatch, .networks])
        let off = VisionHomeModel.sections(rows: [cw, recent], showsHolidayOrYear: false, offersFunnel: false, showsNetworks: false)
        XCTAssertEqual(off, [.continueWatching(cw), .shelf(recent)])
    }
}
