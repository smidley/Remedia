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

    // MARK: - A switch of profile

    private func jellyfin() -> JellyfinProvider {
        JellyfinProvider(serverID: "srv", displayName: "NAS", userID: "u1",
                         client: JellyfinClient(baseURL: URL(string: "https://jellyfin.invalid")!, token: "tok",
                                                transport: { _ in throw URLError(.notConnectedToInternet) }))
    }

    private func year(_ year: Int) -> RemediaYearSummary {
        RemediaYearSummary(year: year, movies: 4, episodes: 10, hours: 12, kinds: [], picture: nil, mood: nil, show: nil)
    }

    func test_aSwitchOfProfile_emptiesHomesYearAtOnce_beforeTheNextUsersReadLands() async {
        let was = VisionHomeExtras.read
        defer { VisionHomeExtras.read = was }
        let server = jellyfin()
        let films = [MediaLibrary(id: "films", providerID: server.id, title: "Films", kind: .movies)]
        let extras = VisionHomeExtras()
        VisionHomeExtras.read = { _, _, _, _ in .init(year: self.year(2026)) }
        extras.follow(session: 0)
        await extras.load(server: server, libraries: films)
        XCTAssertEqual(extras.year?.year, 2026, "premise: the user before's year is read")

        let held = AsyncStream<Void>.makeStream()
        VisionHomeExtras.read = { _, _, _, _ in
            for await _ in held.stream { break }
            return .init(year: self.year(2025))
        }
        extras.follow(session: 1)
        let reading = Task { await extras.load(server: server, libraries: films) }
        for _ in 0..<5 { await Task.yield() }
        XCTAssertNil(extras.year, "what the user before watched most is gone before the next user's read lands")
        held.continuation.yield()
        await reading.value
        XCTAssertEqual(extras.year?.year, 2025, "the next user's own year is read")
    }

    func test_aReadOfTheUserBefore_landingAfterASwitch_isDropped() async {
        let was = VisionHomeExtras.read
        defer { VisionHomeExtras.read = was }
        let server = jellyfin()
        let films = [MediaLibrary(id: "films", providerID: server.id, title: "Films", kind: .movies)]
        let extras = VisionHomeExtras()
        let held = AsyncStream<Void>.makeStream()
        VisionHomeExtras.read = { _, _, _, _ in
            for await _ in held.stream { break }
            return .init(year: self.year(2026))
        }
        extras.follow(session: 0)
        let reading = Task { await extras.load(server: server, libraries: films) }
        for _ in 0..<5 { await Task.yield() }
        extras.follow(session: 1)
        held.continuation.yield()
        await reading.value
        XCTAssertNil(extras.year, "the user before's read is not shown to the next user")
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
    // MARK: - The Networks row's tiles

    /// A server that answers as Jellyfin does: a title's studios only when a request asks for them.
    private func serverWithStudios() -> JellyfinProvider {
        JellyfinProvider(serverID: "studios", displayName: "NAS", userID: "u1",
                         client: JellyfinClient(baseURL: URL(string: "https://jellyfin.invalid")!, token: "tok", transport: { request in
                             let url = try XCTUnwrap(request.url)
                             let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                             let asksStudios = query.contains { $0.name == "studioIds" }
                                 || query.contains { $0.name == "fields" && ($0.value ?? "").contains("Studios") }
                             let studio = #"{"Name":"Netflix","Id":"0f1e2d3c"}"#
                             let body: String
                             if url.path.hasSuffix("/Studios") {
                                 body = #"{"Items":["# + studio + "]}"
                             } else {
                                 let items = (1...3).map { n in
                                     #"{"Id":"s\#(n)","Name":"Show \#(n)","Type":"Series","DateCreated":"2026-01-0\#(n)T00:00:00Z""#
                                         + (asksStudios ? #","Studios":["# + studio + "]" : "") + "}"
                                 }
                                 body = #"{"Items":["# + items.joined(separator: ",") + "]}"
                             }
                             let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                             return (Data(body.utf8), response)
                         }))
    }

    func test_theNetworksTiles_areReadWithTheTitlesStudios_asOnTheAppleTV() async {
        let server = serverWithStudios()
        let shows = [MediaLibrary(id: "shows-\(UUID().uuidString)", providerID: server.id, title: "Shows", kind: .shows)]
        let tiles = await VisionHomeExtras.networkTiles(of: server, in: shows)
        XCTAssertEqual(tiles.map(\.network.key), ["netflix"], "three titles of Netflix make its tile, though a plain listing names no studio")
        XCTAssertEqual(tiles.first?.count, 3)
    }
}
