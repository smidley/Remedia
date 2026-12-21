import XCTest
@testable import Remedia

/// A card of the holiday's section says when its title is watched, as a show's card in a library does.
@MainActor
final class RemediaHolidayWatchedTickTests: XCTestCase {
    private func item(played: Bool, kind: MediaKind = .movie) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: "jellyfin:tick", itemID: UUID().uuidString), kind: kind, title: "A Title", sortTitle: nil,
                  overview: nil, year: nil, runtime: 5400, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil,
                  childProgress: nil,
                  userState: MediaUserState(isPlayed: played, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil)
    }

    func test_aWatchedTitle_hasATickOnItsCard_andAnUnwatchedOneHasNone() {
        let cell = RemediaFeaturedRowCardCell(frame: CGRect(x: 0, y: 0, width: 410, height: 231))
        cell.configure(item: item(played: true))
        XCTAssertTrue(cell.watchedTickShown, "a watched film's card did not say so")
        cell.configure(item: item(played: false))
        XCTAssertFalse(cell.watchedTickShown, "a card given an unwatched film after a watched one kept the tick")
    }

    func test_aCardHandedOn_orGivenNoTitle_hasNoTick() {
        let cell = RemediaFeaturedRowCardCell(frame: CGRect(x: 0, y: 0, width: 410, height: 231))
        cell.configure(item: item(played: true))
        cell.prepareForReuse()
        XCTAssertFalse(cell.watchedTickShown, "a card handed on kept the tick of its title before")
        cell.configure(item: item(played: true))
        cell.configure(name: "A Card", line: "Not a title", picture: nil)
        XCTAssertFalse(cell.watchedTickShown, "a card that is no title kept a tick")
    }
}
