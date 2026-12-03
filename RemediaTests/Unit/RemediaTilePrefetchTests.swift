// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
import UIKit
@testable import Remedia

/// A list fetches the covers of the tiles about to come on screen, and lets go of those that are no
/// longer coming: a library's list and a shelf row of posters.
@MainActor
final class RemediaTilePrefetchTests: XCTestCase {

    private let server = FakeJellyfinServer()

    private func pause(_ seconds: Double) async {
        await withCheckedContinuation { (waited: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { waited.resume() }
        }
    }

    private func eventually(within seconds: Double = 10, _ arrived: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !arrived(), Date() < end { await pause(0.02) }
    }

    private func picture() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 40, height: 60), format: format).pngData { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 60))
        }
    }

    private func film(_ id: String, cover: URL?) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: "prefetch-tests", itemID: id), kind: .movie,
                  title: "Film \(id)", sortTitle: nil, overview: nil, year: 2025, runtime: 6000, parentRef: nil,
                  grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: cover, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil)
    }

    private let list = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())

    // MARK: - The prefetcher

    func test_aPlaceComingOnScreen_hasItsCoverFetched_atThePostersTier() async throws {
        let pictures = try HeldPictures(picture: picture())
        pictures.release()
        let address = try await pictures.address()
        let cover = try XCTUnwrap(URL(string: "\(address)/Items/\(UUID().uuidString)/Images/Primary"))
        let prefetch = RemediaTilePrefetch()
        prefetch.cover = { _ in cover }

        prefetch.collectionView(list, prefetchItemsAt: [IndexPath(item: 4, section: 0)])
        await eventually { ImageCacheManager.shared.cachedImage(for: cover) != nil }

        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: cover), "the cover of a place coming on screen was not fetched")
        XCTAssertTrue(pictures.requested.first?.contains("MaxWidth=900") == true,
                      "the cover was not asked for at the tier a poster asks for: \(pictures.requested)")
    }

    func test_aPlaceNoLongerComing_isLetGo() async throws {
        let pictures = try HeldPictures(picture: picture())
        let address = try await pictures.address()
        let cover = try XCTUnwrap(URL(string: "\(address)/Items/\(UUID().uuidString)/Images/Primary"))
        let prefetch = RemediaTilePrefetch()
        prefetch.cover = { _ in cover }
        let place = IndexPath(item: 9, section: 0)

        prefetch.collectionView(list, prefetchItemsAt: [place])
        await eventually { pictures.asked == 1 }
        XCTAssertEqual(pictures.asked, 1, "premise: the cover is being downloaded")
        prefetch.collectionView(list, cancelPrefetchingForItemsAt: [place])
        pictures.release()
        await pause(0.5)

        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: cover),
                     "a cover for a place no longer coming went on downloading and decoding")
    }

    // MARK: - A shelf row

    func test_aShelfRowOfPosters_fetchesItsPostersCovers_andNoOtherRowsTiles() throws {
        let cover = try XCTUnwrap(URL(string: "https://remedia-test.invalid/Items/f1/Images/Primary"))
        let posters = HomeSectionData.hub(id: HomeSectionID(raw: "hub:recent"), title: "Recently Added",
                                          items: [film("f0", cover: nil), film("f1", cover: cover)],
                                          isContinueWatching: false, hubKey: nil, hubIdentifier: nil)
        XCTAssertEqual(RemediaTilePrefetch.cover(in: posters, at: 1), cover)
        XCTAssertNil(RemediaTilePrefetch.cover(in: posters, at: 2), "a place past the row's titles")

        let watching = HomeSectionData.hub(id: HomeSectionID(raw: "hub:cw"), title: "Continue Watching",
                                           items: [film("f1", cover: cover)],
                                           isContinueWatching: true, hubKey: nil, hubIdentifier: nil)
        XCTAssertNil(RemediaTilePrefetch.cover(in: watching, at: 0), "a Continue Watching card loads its own picture")
    }

    func test_aShelfRow_namesItsPrefetcherToTheList() {
        let row = ShelfRowCell(frame: CGRect(x: 0, y: 0, width: 1920, height: 400))
        XCTAssertTrue(row.rowCollectionView.prefetchDataSource === row.remediaPrefetch,
                      "a shelf row does not fetch its tiles' covers ahead")
    }

    // MARK: - A library's list

    func test_aLibrarysList_fetchesTheCoversOfThePlacesComingOnScreen() async throws {
        let pictures = try HeldPictures(picture: picture())
        pictures.release()
        let address = try await pictures.address()
        let titles = (0..<60).map { #"{"Id":"title\#($0)","Name":"Title \#($0)","Type":"Movie","ImageTags":{"Primary":"t\#($0)"}}"# }
        server.respond("/Items", query: ["includeItemTypes": "Movie", "startIndex": "0"],
                       body: #"{"Items":[\#(titles.joined(separator: ","))],"TotalRecordCount":60}"#)
        server.respond("/Items/Latest", body: "[]")
        server.respond("", body: #"{"Items":[],"TotalRecordCount":0}"#)
        let jellyfin = JellyfinProvider(
            serverID: "prefetch-\(UUID().uuidString)", displayName: "NAS", userID: "user-1",
            client: JellyfinClient(baseURL: try XCTUnwrap(URL(string: address)), token: "tok", transport: server.transport))
        let films = MediaLibrary(id: "lib", providerID: jellyfin.id, title: "Films", kind: .movies)
        MediaProviderRegistry.shared.register(jellyfin)
        addTeardownBlock { @MainActor in
            MediaProviderRegistry.shared.unregister(providerID: jellyfin.id)
            LibrarySettingsManager.shared.librarySortOptions[films.settingsKey] = nil
        }
        let page = HomeViewController(mode: .library(key: films.settingsKey, title: films.title), providerLibrary: films)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.rootViewController = page
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }

        let list = try XCTUnwrap(page.view.subviews.compactMap { $0 as? UICollectionView }.first)
        func gridSection() -> Int? {
            (list.dataSource as? UICollectionViewDiffableDataSource<HomeSectionID, HomeItemID>)?
                .snapshot().sectionIdentifiers.firstIndex(of: .grid)
        }
        await eventually { gridSection().map { list.numberOfItems(inSection: $0) } == 60 }
        let grid = try XCTUnwrap(gridSection(), "premise: the library's titles are listed")
        XCTAssertFalse(pictures.requested.contains { $0.contains("/title59/") }, "premise: the last title's cover is not on screen")

        let prefetch = try XCTUnwrap(list.prefetchDataSource, "a library's list does not fetch its tiles' covers ahead")
        prefetch.collectionView(list, prefetchItemsAt: [IndexPath(item: 59, section: grid)])
        await eventually { pictures.requested.contains { $0.contains("/title59/") } }

        XCTAssertTrue(pictures.requested.contains { $0.contains("/title59/") },
                      "the cover of a place coming on screen was not fetched: \(pictures.requested)")
    }
}
