// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit
import XCTest
@testable import Remedia

/// A title's page opened from a row of Home, and what Home's list is left with when that page goes: closed with
/// Menu, or torn down from outside by whatever closes everything that is open (a link, a switch of profile, the
/// related map's Home button). Home switches its list's memory of the last tile in focus off while a
/// title's page is open, and it has to be on again afterwards, or focus that leaves the list and comes back
/// lands at the list's start.
@MainActor
final class RemediaHomeTeardownTests: XCTestCase {
    private struct Opened {
        let page: HomeViewController
        let list: UICollectionView
        let row: ShelfRowCell
        let titlePage: PreviewCarouselViewController
    }

    /// Home as a window's root, signed in to a stand-in server whose newest films are a row of posters, with a
    /// title's page open from that row's first poster. No real server is asked anything.
    private func homeWithATitlesPageOpen() async throws -> Opened {
        let links = DeepLinkHandler.shared, wasReady = links.isShellReady   // reading the servers tells the link handler
        let server = StubMediaProvider(id: "jellyfin:scope-test", kind: .jellyfin)   // the server the account below names
        let films = (0..<3).map { index in
            MediaItem(
                ref: MediaItemRef(providerID: server.id, itemID: "film-\(index)"), kind: .movie, title: "Film \(index + 1)",
                sortTitle: nil, overview: nil, year: 2025, runtime: 6000, parentRef: nil, grandparentRef: nil,
                episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                parentArtwork: nil, grandparentArtwork: nil)
        }
        server.libraryList = [MediaLibrary(id: "films", providerID: server.id, title: "Films", kind: .movies)]
        server.hubsByLibrary = ["films": [MediaHub(id: "films.recentlyAdded", providerID: server.id,
                                                   title: "Recently Added in Films", style: .shelf, items: films)]]
        MediaProviderRegistry.shared.register(server)
        let account = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "scope-test",
                                              serverName: "Den", userID: "u1", userName: "viewer")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        addTeardownBlock { @MainActor in
            MediaProviderRegistry.shared.unregister(providerID: server.id)
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
            ServerDataStore.shared.reload()
            links.isShellReady = wasReady
        }
        let store = ServerDataStore.shared
        store.reload()
        await eventually { !store.isLoading && !store.homeRows.isEmpty }
        XCTAssertFalse(store.homeRows.isEmpty, "premise: the server's row is Home's")

        let page = HomeViewController(mode: .home)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor [weak page] in
            page?.dismiss(animated: false)
            window.rootViewController = nil
            window.isHidden = true
            appWindow?.makeKey()
            // The page lives on for a moment (the tasks it starts as it loads hold it), and follows the store
            // meanwhile: a later test's sign-in would reach it.
            let end = Date().addingTimeInterval(5)
            while page != nil, Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
        }
        let list = try XCTUnwrap(page.view.subviews.compactMap { $0 as? UICollectionView }.first)
        func posters() -> ShelfRowCell? {
            list.visibleCells.compactMap { $0 as? ShelfRowCell }.first { $0.rowCollectionView.numberOfItems(inSection: 0) == films.count }
        }
        await eventually { !list.isHidden && posters() != nil }
        let row = try XCTUnwrap(posters(), "premise: the row of the three films is on Home")
        XCTAssertTrue(list.remembersLastFocusedIndexPath, "premise: Home's list remembers the last tile in focus")

        row.onSelect?(0)
        await eventually { page.presentedViewController is PreviewCarouselViewController }
        let titlePage = try XCTUnwrap(page.presentedViewController as? PreviewCarouselViewController, "premise: the title's page is open")
        XCTAssertFalse(list.remembersLastFocusedIndexPath, "premise: under a title's page the list's memory is off")
        return Opened(page: page, list: list, row: row, titlePage: titlePage)
    }

    private func eventually(_ arrived: () -> Bool) async {
        let end = Date().addingTimeInterval(3)
        while !arrived(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// Whatever closes everything that is open dismisses from the window's root, and the title's page runs no
    /// close of its own: it only hears that it has gone. Home showed its posters again then, and left its
    /// list's memory off until a title's page next closed with Menu (seen in a walk: after the related map's
    /// Home button, focus that left the row for the side menu came back on another row).
    func test_aTitlesPageTornDownFromOutside_leavesHomesListRememberingAgain() async throws {
        let home = try await homeWithATitlesPageOpen()

        home.page.dismiss(animated: false)   // as the app's root view closes what is open over it

        await eventually { home.page.presentedViewController == nil && home.list.remembersLastFocusedIndexPath }
        XCTAssertNil(home.page.presentedViewController, "premise: the title's page is gone")
        XCTAssertFalse(home.row.tilesHiddenForPreview, "the row's posters are back")
        XCTAssertTrue(home.list.remembersLastFocusedIndexPath, "Home's list does not remember the last tile in focus again")
    }

    /// The ordinary close is as it was: with Menu, Home sends focus back to the poster itself, and the list's
    /// memory stays off until that is done.
    func test_aTitlesPageClosedWithMenu_keepsTheListsMemoryOffUntilItHasGone_andOnAfterwards() async throws {
        let home = try await homeWithATitlesPageOpen()
        let menu = NSSelectorFromString("menuGestureFired")
        _ = try XCTUnwrap(home.titlePage.responds(to: menu) ? menu : nil, "Menu reaches a title's page another way now")
        await eventually { home.titlePage.state.phase == .carouselStable }
        XCTAssertEqual(home.titlePage.state.phase, .carouselStable, "premise: the title's page has flown in, and takes Menu")

        home.titlePage.perform(menu)

        XCTAssertEqual(home.titlePage.state.phase, .exiting, "premise: Menu closes the title's page")
        // The films here have no poster, and a tile with no artwork gives the title's page nothing to fly back to
        // (`PosterCell.previewArtworkLoaded`). So the page fades out: its teardown runs at the press, and it is
        // dismissed when the fade ends, 0.35 s later. That is the window this poll looks into: a teardown that
        // turned the list's memory on would show here, with the page still presented. After a flight back to a
        // tile the teardown and the dismissal are two statements, one after the other, and a look every 20 ms
        // would most likely miss it: with posters here, this poll would no longer hold the guard.
        var early = false
        await eventually {
            if home.page.presentedViewController != nil, home.list.remembersLastFocusedIndexPath { early = true }
            return home.page.presentedViewController == nil && home.list.remembersLastFocusedIndexPath
        }
        XCTAssertNil(home.page.presentedViewController, "the title's page did not close")
        XCTAssertFalse(early, "the list's memory was on while the title's page was still on its way out")
        XCTAssertTrue(home.list.remembersLastFocusedIndexPath, "Home's list does not remember the last tile in focus again")
    }
}
