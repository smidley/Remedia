// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaLastWatchedTests: XCTestCase {
    private let watched = Date(timeIntervalSince1970: 1_796_299_200)   // 2026-12-03, noon UTC
    private var said: String { "Last watched " + watched.formatted(date: .abbreviated, time: .omitted) }

    private func item(_ kind: MediaKind, provider: String = "nobody", played: Bool = false,
                      offset: TimeInterval = 0, viewed: Date?) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: provider, itemID: "title"), kind: kind, title: "Harbour", sortTitle: nil,
                  overview: nil, year: 2020, runtime: 1800, parentRef: nil, grandparentRef: nil,
                  episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: played, viewOffset: offset, isFavorite: false, lastViewedAt: viewed),
                  artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil), parentArtwork: nil,
                  grandparentArtwork: nil)
    }

    /// The words the page shows.
    private func words(in view: UIView) -> [String] {
        let own = view.isHidden ? nil : (view as? UILabel)?.text
        return (own.map { [$0] } ?? []) + view.subviews.flatMap { $0.isHidden ? [] : words(in: $0) }
    }

    private func eventually(_ done: () -> Bool) async {
        for _ in 0..<300 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    func test_aWatchedFilm_saysWhen_andOneNeverWatchedSaysNothing() {
        let page = MediaDetailChromeView()
        page.item = item(.movie, played: true, viewed: watched)
        XCTAssertTrue(words(in: page).contains(said), "\(words(in: page))")

        page.item = item(.movie, offset: 600, viewed: watched)
        XCTAssertTrue(words(in: page).contains(said), "part way through counts")

        // A title marked unwatched again keeps its date on the server.
        page.item = item(.movie, viewed: watched)
        XCTAssertFalse(words(in: page).contains { $0.hasPrefix("Last watched") }, "\(words(in: page))")
    }

    func test_marksChangedWhileThePageIsOpen_changeTheLine() {
        let page = MediaDetailChromeView()
        page.item = item(.movie, viewed: nil)
        page.refreshWatchState(from: item(.movie, played: true, viewed: watched))
        XCTAssertTrue(words(in: page).contains(said), "\(words(in: page))")
        page.refreshWatchState(from: item(.movie, viewed: watched))
        XCTAssertFalse(words(in: page).contains(said), "\(words(in: page))")
    }

    func test_anEpisodesOwnPage_saysWhen() {
        let page = MediaItemDetailPageViewController(item: item(.episode, played: true, viewed: watched),
                                                     seriesTitle: "Harbour", onPlay: { _, _ in })
        page.loadViewIfNeeded()
        XCTAssertTrue(words(in: page.view).contains(said), "\(words(in: page.view))")
    }

    func test_aShow_saysWhenItsNewestWatchedEpisodeWas() async {
        let fake = FakeJellyfinServer()
        fake.respond("/Items", query: ["parentId": "title", "filters": "IsPlayed"], body: """
        {"Items":[{"Id":"e","Name":"E","Type":"Episode","UserData":{"Played":true,\
        "LastPlayedDate":"2026-12-03T12:00:00.0000000Z"}}],"TotalRecordCount":1}
        """)
        let jellyfin = JellyfinProvider(serverID: "last-watched", displayName: "NAS", userID: "viewer",
                                        client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture",
                                                               transport: fake.transport))
        MediaProviderRegistry.shared.register(jellyfin)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: jellyfin.id) }

        let page = MediaDetailChromeView()
        page.item = item(.show, provider: jellyfin.id, viewed: nil)
        await eventually { self.words(in: page).contains(self.said) }
        XCTAssertTrue(words(in: page).contains(said), "\(words(in: page))")
    }
}
