// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// The page a sidebar row opens. Every row has one: a new row does not compile until it does.
/// The item actions are set on the page itself, as on every pushed page (`VisionDestination`).
struct VisionSidebarPage: View {
    let row: VisionSidebarItem
    let gate: VisionProfileGate

    var body: some View {
        page.visionActionHost()
    }

    @ViewBuilder
    private var page: some View {
        switch row {
        case .home: VisionHomeView()
        case .search: VisionSearchView()
        case .journeys: VisionJourneysView()
        case .library(let library): VisionLibraryView(library: library)
        case .libraryCollections(let library): VisionCollectionsView(library: library)
        case .timeMachine(let library): VisionTimeMachineView(library: library)
        case .liveTV: VisionLiveTVView()
        case .settings: VisionSettingsView(gate: gate)
        }
    }
}

/// The window: a tab bar of Search, Home, each library and Live TV, drawn by visionOS as a strip of
/// icons at the window's leading edge that opens out with the names when it is looked at, as the
/// TV app's does. Each row has a NavigationStack of its own.
struct VisionRootView: View {
    @EnvironmentObject private var browse: BrowseStore
    @EnvironmentObject private var profiles: VisionProfileGate
    /// The app's, not the window's: the window comes back where it was after Away closed it.
    @EnvironmentObject private var paths: VisionPaths
    /// Whether a Live TV source is in use. Read from the sources alone, so a guide update does not
    /// draw the window again.
    @State private var hasLiveTV = VisionSidebarItem.showsLiveTV(sources: LiveTVDataStore.shared.sources)

    var body: some View {
        TabView(selection: Binding(get: { paths.current }, set: { paths.selection = $0 })) {
            ForEach(rows, id: \.self) { row in
                Tab(row.title, systemImage: row.icon, value: row) {
                    stack(for: row)
                }
            }
        }
        // Nothing behind Who's Watching can be used: not a page, not its bar, not the tab bar.
        .disabled(profiles.isUp)
        .allowsHitTesting(!profiles.isUp)
        // Nor seen: a glass element of the page draws through the overlay's material, and the
        // posters behind are the user before's. The overlay stands on an empty window.
        .opacity(Self.contentOpacity(asking: profiles.isUp))
        .environment(\.visionOpen, paths.open)
        .environment(\.visionSelect, paths.select)
        // Who's Watching covers the window from its first frame: nothing of the user before is seen.
        .overlay {
            if profiles.isUp {
                VisionWhoIsWatchingView(gate: profiles)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.regularMaterial)
            }
        }
        // A title added while the app is open: a small card at the window's top trailing corner.
        .visionNewTitleCard()
        .onChange(of: browse.sessionGeneration, initial: true) { _, generation in
            paths.generationChanged(to: generation)
        }
        // Sign-out does not bump the generation: it clears the content, so every page goes with it.
        .onChange(of: browse.hasServers) { old, new in
            if old, !new { paths.reset() }
        }
        // Signing out of one server drops its pages and rows.
        .onChange(of: browse.providerOrder) { old, new in
            let removed = Set(old).subtracting(new)
            guard !removed.isEmpty else { return }
            paths.prune(removing: removed)
        }
        // The Collections row needs the servers asked which libraries have one.
        .onReceive(LiveTVDataStore.shared.$sources) { hasLiveTV = VisionSidebarItem.showsLiveTV(sources: $0) }
        .onChange(of: browse.sidebarLibraries, initial: true) { _, libraries in
            RemediaCollectionsStore.shared.ask(libraries)
        }
        // A library that leaves the sidebar leaves its row selected with nothing to show.
        .onChange(of: rows) { _, rows in
            if let selection = paths.selection, !rows.contains(selection) { paths.selection = .home }
        }
    }

    /// The window's content while Who's Watching is up: none of it shows.
    static func contentOpacity(asking: Bool) -> Double { asking ? 0 : 1 }

    private var rows: [VisionSidebarItem] {
        VisionSidebarItem.rows(
            libraries: VisionSidebarOrder.arranged(browse.sidebarLibraries.sidebarOrder(servers: browse.providerOrder)),
            hasCollections: RemediaCollectionsStore.shared.having, liveTV: hasLiveTV,
            collectionsOn: RemediaSidebarSwitch.collections.isOn, timeMachineOn: RemediaSidebarSwitch.timeMachine.isOn,
            journeysInSidebar: RemediaJourneyPlace.shared.inSidebar,
            settings: settingsShown)
    }

    /// Settings is left out for a profile with limits while a saved user is freer.
    private var settingsShown: Bool {
        _ = profiles.roster
        return !RemediaProfiles.hidesSettings
    }

    private func stack(for row: VisionSidebarItem) -> some View {
        NavigationStack(path: Binding(get: { paths.paths[row] ?? [] }, set: { paths.paths[row] = $0 })) {
            root(for: row)
                .navigationDestination(for: VisionRoute.self) { VisionDestination(route: $0) }
        }
        .toolbar(profiles.isUp ? .hidden : .automatic, for: .navigationBar)
        // The tab bar's ornament too: nothing of the window shows round Who's Watching.
        .toolbar(profiles.isUp ? .hidden : .automatic, for: .tabBar)
        .toolbar {
            Button { profiles.open() } label: {
                if let watching = watching {
                    VisionProfileFace(profile: watching, size: 32)
                } else {
                    Image(systemName: "person.crop.circle")
                }
            }
            .accessibilityLabel("Who's Watching")
        }
        // A new row is a new stack: pages keep their items in view state. Coming back after the
        // time away is a new stack too, so no sheet opened from a page (a new PIN, a picture
        // selector, Add User) stays open behind Who's Watching.
        .id(StackID(row: row, resets: profiles.resets))
    }

    /// Whoever is watching, for the toolbar's picture.
    private var watching: RemediaProfiles.Profile? {
        _ = profiles.roster
        return RemediaProfiles.active
    }

    @ViewBuilder
    private func root(for row: VisionSidebarItem) -> some View {
        if !browse.hasServers, row != .liveTV, row != .settings {
            VisionSetupView()
        } else {
            VisionSidebarPage(row: row, gate: profiles)
        }
    }
}

/// The detail column's identity: its sidebar row, and how often the window came back after the time away.
private struct StackID: Hashable {
    let row: VisionSidebarItem
    let resets: Int
}

/// The one place a route becomes a view. The item actions are set on the page itself: set on the
/// stack from outside, they did not reach the pages it pushes.
struct VisionDestination: View {
    let route: VisionRoute
    @EnvironmentObject private var browse: BrowseStore

    var body: some View {
        page.visionActionHost()
    }

    @ViewBuilder
    private var page: some View {
        switch route {
        case .detail(let item):
            // A collection's page is its own; every other title has the title page.
            if item.kind == .collection {
                VisionCollectionView(collection: item)
            } else {
                VisionDetailView(item: item) { try browse.provider(for: $0) }
            }
        case .hub(let hub): VisionHubGridView(hub: hub)
        case .playlist(let playlist): VisionPlaylistView(playlist: playlist)
        case .playlists(let providerID): VisionPlaylistsView(providerID: providerID)
        case .favorites: VisionFavoritesView()
        case .network(let network, let providerID): VisionRowsPage(subject: .network(network), providerID: providerID)
        case .library(let library): VisionLibraryView(library: library)
        case .person(let person, let providerID): VisionPersonView(person: person, providerID: providerID)
        case .timeMachine(let library): VisionTimeMachineView(library: library)
        case .journeys: VisionJourneysView()
        case .journey(let key): VisionJourneyView(key: key)
        case .wayIn(let way, let providerID): VisionRowsPage(subject: .way(way), providerID: providerID)
        case .season(let holiday, let providerID): VisionSeasonPage(holiday: holiday, providerID: providerID)
        case .relatedMap(let item): VisionRelatedMapView(item: item)
        case .liveRecordings: VisionLiveRecordingsView()
        case .findSomethingToWatch: VisionFunnelView()
        }
    }
}
