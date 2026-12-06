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
        paths.selection = .library(other)
        paths.prune(removing: ["gone"])
        XCTAssertEqual(paths.paths[.home], [.library(mine), .journeys])
        XCTAssertEqual(paths.selection, .home, "a removed server's row is left for Home")
        paths.selection = .library(mine)
        paths.reset()
        XCTAssertTrue(paths.paths.values.allSatisfy(\.isEmpty))
        XCTAssertEqual(paths.selection, .home)
    }

    /// The view a sidebar row's page draws: the branch its switch took.
    private func page(_ row: VisionSidebarItem, gate: VisionProfileGate) -> String {
        var value: Any = VisionSidebarPage(row: row, gate: gate).body
        while true {
            let name = String(describing: type(of: value))
            if name.hasPrefix("ModifiedContent"),
               let content = Mirror(reflecting: value).children.first(where: { $0.label == "content" })?.value {
                value = content
            } else if name.hasPrefix("_ConditionalContent"),
                      let storage = Mirror(reflecting: value).children.first?.value,
                      let branch = Mirror(reflecting: storage).children.first?.value {
                value = branch
            } else {
                break
            }
        }
        return String(describing: type(of: value))
    }

    func test_everySidebarRow_opensItsOwnPage() {
        let movies = library("films", .movies)
        let gate = VisionProfileGate()
        let pages: [(VisionSidebarItem, String)] = [
            (.search, "VisionSearchView"), (.home, "VisionHomeView"), (.library(movies), "VisionLibraryView"),
            (.libraryCollections(movies), "VisionCollectionsView"), (.timeMachine(movies), "VisionTimeMachineView"),
            (.journeys, "VisionJourneysView"), (.liveTV, "VisionLiveTVView"), (.settings, "VisionSettingsView"),
        ]
        for (row, expected) in pages {
            XCTAssertEqual(page(row, gate: gate), expected, "\(row) opens its own page, not a stand-in")
        }
    }

    func test_aPushedPage_andARowsPage_haveTheRealActions() {
        // The actions are set on the page itself: from outside the stack, a pushed page got the do-nothing default.
        for route in [VisionRoute.favorites, .journeys, .liveRecordings] {
            XCTAssertTrue(String(describing: type(of: VisionDestination(route: route).body)).contains("VisionActionHost"),
                          "\(route)")
        }
        let page = VisionSidebarPage(row: .home, gate: VisionProfileGate()).body
        XCTAssertTrue(String(describing: type(of: page)).contains("VisionActionHost"))
    }
}
