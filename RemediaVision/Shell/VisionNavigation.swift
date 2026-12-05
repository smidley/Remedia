// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// A page pushed on the detail column's stack. Features push these through `\.visionOpen` and never
/// name each other's views; `VisionRootView.destination(for:)` maps each case to its view once.
enum VisionRoute: Hashable {
    case detail(MediaItem)
    /// A See All grid for one row.
    case hub(MediaHub)
    case playlist(MediaPlaylist)
    /// One server's playlists.
    case playlists(providerID: String)
    /// Every server's favorite movies and shows.
    case favorites
    /// A network's or a studio's titles in the library.
    case network(RemediaNetwork, providerID: String)
    case library(MediaLibrary)
    /// A cast or crew member; `providerID` is the server whose artwork URL the portrait is.
    case person(MediaPerson, providerID: String)
    case timeMachine(MediaLibrary)
    case journeys
    /// One journey, by its key.
    case journey(String)
    case relatedMap(MediaItem)
    /// A mood's or a genre's titles; `providerID` is the Jellyfin server they are of.
    case wayIn(RemediaWayIn, providerID: String)
    /// Live TV's scheduled and finished recordings.
    case liveRecordings
    /// Find Something to Watch: three questions, then up to three titles.
    case findSomethingToWatch
}

extension VisionRoute {
    /// The server this page's content comes from; empty for pages that span them.
    var providerID: String {
        switch self {
        case .detail(let item), .relatedMap(let item): item.ref.providerID
        case .hub(let hub): hub.providerID
        case .playlist(let playlist): playlist.item.ref.providerID
        case .playlists(let providerID), .network(_, let providerID), .wayIn(_, let providerID): providerID
        case .library(let library), .timeMachine(let library): library.providerID
        case .person(_, let providerID): providerID
        case .favorites, .journeys, .journey, .liveRecordings, .findSomethingToWatch: ""
        }
    }
}

/// A row of the window's sidebar. Selecting one swaps the detail column's stack.
enum VisionSidebarItem: Hashable {
    case search
    case home
    case library(MediaLibrary)
    /// Set in under a movie library, as on the Apple TV.
    case libraryCollections(MediaLibrary)
    case timeMachine(MediaLibrary)
    case journeys
    case liveTV
    case settings

    /// The rows in order: Search and Home, each library with the rows set in under a movie library
    /// (Collections, Time Machine, and the Journeys under the first), then Live TV and Settings.
    /// Music and photo libraries are left out by the same switches the Apple TV uses.
    static func rows(libraries: [MediaLibrary], hasCollections: Set<String>, liveTV: Bool,
                     collectionsOn: Bool, timeMachineOn: Bool, journeysInSidebar: Bool,
                     settings: Bool = true) -> [VisionSidebarItem] {
        var rows: [VisionSidebarItem] = [.search, .home]
        var journeysPlaced = !journeysInSidebar
        for library in RemediaScope.listed(libraries) {
            rows.append(.library(library))
            guard library.kind == .movies else { continue }
            if collectionsOn, hasCollections.contains(library.settingsKey) { rows.append(.libraryCollections(library)) }
            if timeMachineOn { rows.append(.timeMachine(library)) }
            if !journeysPlaced {
                rows.append(.journeys)
                journeysPlaced = true
            }
        }
        if liveTV { rows.append(.liveTV) }
        // A profile with limits has no Settings while a saved user is freer (`RemediaProfiles.hidesSettings`).
        if settings { rows.append(.settings) }
        return rows
    }

    /// The server this row lists, nil for the rows that span them.
    var providerID: String? {
        switch self {
        case .library(let library), .libraryCollections(let library), .timeMachine(let library): library.providerID
        default: nil
        }
    }

    var title: String {
        switch self {
        case .search: String(localized: "Search")
        case .home: String(localized: "Home")
        case .library(let library): library.title
        case .libraryCollections: String(localized: "Collections")
        case .timeMachine: String(localized: "Time Machine")
        case .journeys: String(localized: "Journeys")
        case .liveTV: String(localized: "Live TV")
        case .settings: String(localized: "Settings")
        }
    }

    var icon: String {
        switch self {
        case .search: "magnifyingglass"
        case .home: "house"
        case .library(let library): library.icon
        case .libraryCollections: "square.stack"
        case .timeMachine: "clock.arrow.circlepath"
        case .journeys: "point.topleft.down.to.point.bottomright.curvepath"
        case .liveTV: "play.tv"
        case .settings: "gearshape"
        }
    }

    /// Rows set in under a library are drawn indented.
    var isSetIn: Bool {
        switch self {
        case .libraryCollections, .timeMachine, .journeys: true
        default: false
        }
    }
}

/// The browse window's sidebar row and each row's pushed pages, so switching rows and back keeps
/// them. The app keeps it, so the window comes back where it was when Away closed it. A profile or
/// server switch drops them all: they hold the old one's items.
@MainActor
final class VisionPaths: ObservableObject {
    @Published var paths: [VisionSidebarItem: [VisionRoute]] = [:]
    @Published var selection: VisionSidebarItem? = .home
    private var generation: Int?

    var current: VisionSidebarItem { selection ?? .home }

    /// Made once, so the environment they are handed down through is the same at every pass.
    private(set) lazy var open: (VisionRoute) -> Void = { [weak self] in self?.push($0) }
    private(set) lazy var select: (VisionSidebarItem) -> Void = { [weak self] in self?.selection = $0 }

    /// Pushes a page on the current row's stack.
    func push(_ route: VisionRoute) {
        paths[current, default: []].append(route)
    }

    func generationChanged(to new: Int) {
        defer { generation = new }
        guard let generation, generation != new else { return }
        reset()
    }

    /// Drops every open page and goes Home, as a sign-out of the last server must.
    func reset() {
        paths = paths.mapValues { _ in [] }
        if selection != .home { selection = .home }
    }

    /// Drops the pages that show a removed server's content, and its row.
    func prune(removing providers: Set<String>) {
        for key in Array(paths.keys) { paths[key] = paths[key]?.filter { !providers.contains($0.providerID) } }
        if let id = selection?.providerID, providers.contains(id) { selection = .home }
    }
}

extension EnvironmentValues {
    /// Pushes a page on the current stack.
    @Entry var visionOpen: (VisionRoute) -> Void = { _ in }
    /// Selects a sidebar row.
    @Entry var visionSelect: (VisionSidebarItem) -> Void = { _ in }
}
