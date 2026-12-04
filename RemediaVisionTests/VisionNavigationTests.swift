// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

@MainActor
final class VisionNavigationTests: XCTestCase {
    private func library(_ id: String, _ kind: MediaLibrary.LibraryKind) -> MediaLibrary {
        MediaLibrary(id: id, providerID: "srv", title: id, kind: kind)
    }

    private func rows(_ libraries: [MediaLibrary], collections: Set<String> = [], timeMachine: Bool = true,
                      journeys: Bool = false) -> [VisionSidebarItem] {
        VisionSidebarItem.rows(libraries: libraries, hasCollections: collections, liveTV: false,
                               collectionsOn: true, timeMachineOn: timeMachine, journeysInSidebar: journeys)
    }

    func test_aNewSession_resetsEveryStack() {
        let paths = VisionPaths()
        let films = library("films", .movies), shows = library("shows", .shows)
        paths.paths[.library(films)] = [.journeys, .journey("x")]
        paths.paths[.library(shows)] = [.liveRecordings]
        paths.generationChanged(to: 0)
        XCTAssertFalse(paths.paths.isEmpty, "the same session keeps its stacks")
        paths.generationChanged(to: 1)
        XCTAssertTrue(paths.paths.values.allSatisfy(\.isEmpty), "a profile or server switch drops every open page")
    }

    func test_theSidebar_hidesMusicAndPhotos() {
        let movies = library("films", .movies), shows = library("shows", .shows)
        let listed = rows([movies, shows, library("songs", .music), library("pics", .photos)], timeMachine: false)
        XCTAssertEqual(listed, [.search, .home, .library(movies), .library(shows), .settings])
    }

    func test_aLibrary_listsItsTimeMachineRow_whileItsSwitchIsOn() {
        let movies = library("films", .movies), shows = library("shows", .shows)
        XCTAssertEqual(rows([movies, shows]), [.search, .home, .library(movies), .timeMachine(movies), .library(shows), .settings])
        XCTAssertFalse(rows([movies, shows], timeMachine: false).contains(.timeMachine(movies)))
        XCTAssertFalse(rows([shows]).contains { if case .timeMachine = $0 { true } else { false } }, "only a movie library has one")
    }

    func test_signingOut_resetsEveryStack_andARemovedServerLosesOnlyItsPages() {
        let paths = VisionPaths()
        let mine = library("films", .movies)
        let other = MediaLibrary(id: "x", providerID: "gone", title: "x", kind: .movies)
        paths.paths[.home] = [.library(mine), .library(other), .journeys]
        paths.prune(removing: ["gone"])
        XCTAssertEqual(paths.paths[.home], [.library(mine), .journeys])
        paths.reset()
        XCTAssertTrue(paths.paths.values.allSatisfy(\.isEmpty))
    }
}
