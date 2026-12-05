// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// What stands in for a screen until it is built.
struct VisionPlaceholder: View {
    let title: String

    var body: some View {
        ContentUnavailableView(title, systemImage: "hammer")
    }
}

/// The window: a sidebar of Search, Home, each library and Live TV over a detail column with one
/// NavigationStack per sidebar row.
struct VisionRootView: View {
    @EnvironmentObject private var browse: BrowseStore
    @EnvironmentObject private var profiles: VisionProfileGate
    @StateObject private var paths = VisionPaths()
    @StateObject private var shellBox = VisionShellBox()
    @State private var selection: VisionSidebarItem? = .home
    /// Whether a Live TV source is in use. Read from the sources alone, so a guide update does not
    /// draw the window again.
    @State private var hasLiveTV = VisionSidebarItem.showsLiveTV(sources: LiveTVDataStore.shared.sources)

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detailStack
        }
        // Nothing behind Who's Watching can be used: not a page, not its bar, not the sidebar.
        .disabled(profiles.isUp)
        .allowsHitTesting(!profiles.isUp)
        .environment(\.visionOpen) { push($0) }
        .environment(\.visionSelect) { selection = $0 }
        .environment(\.visionOpenWhoIsWatching) { profiles.open() }
        // Who's Watching covers the window from its first frame: nothing of the user before is seen.
        .overlay {
            if profiles.isUp {
                VisionWhoIsWatchingView(gate: profiles)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.regularMaterial)
            }
        }
        .task { shellBox.openWhoIsWatching = { profiles.open() } }
        .onChange(of: browse.sessionGeneration, initial: true) { _, generation in
            paths.generationChanged(to: generation)
            if selection != .home { selection = .home }
        }
        // Sign-out does not bump the generation: it clears the content, so every page goes with it.
        .onChange(of: browse.hasServers) { old, new in
            if old, !new {
                paths.reset()
                selection = .home
            }
        }
        // Signing out of one server drops its pages and rows.
        .onChange(of: browse.providerOrder) { old, new in
            let removed = Set(old).subtracting(new)
            guard !removed.isEmpty else { return }
            paths.prune(removing: removed)
            if let id = selection?.providerID, removed.contains(id) { selection = .home }
        }
        // The Collections row needs the servers asked which libraries have one.
        .onReceive(LiveTVDataStore.shared.$sources) { hasLiveTV = VisionSidebarItem.showsLiveTV(sources: $0) }
        .onChange(of: browse.sidebarLibraries, initial: true) { _, libraries in
            RemediaCollectionsStore.shared.ask(libraries)
        }
        // A library that leaves the sidebar leaves its row selected with nothing to show.
        .onChange(of: rows) { _, rows in
            if let selection, !rows.contains(selection) { self.selection = .home }
        }
    }

    private var rows: [VisionSidebarItem] {
        VisionSidebarItem.rows(
            libraries: browse.sidebarLibraries.sidebarOrder(servers: browse.providerOrder),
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

    private var sidebar: some View {
        List(rows, id: \.self, selection: $selection) { row in
            Label(row.title, systemImage: row.icon)
                .padding(.leading, row.isSetIn ? 20 : 0)
        }
        .navigationTitle("Remedia")
    }

    private var current: VisionSidebarItem { selection ?? .home }

    private var detailStack: some View {
        NavigationStack(path: Binding(get: { paths.paths[current] ?? [] }, set: { paths.paths[current] = $0 })) {
            root
                .navigationDestination(for: VisionRoute.self) { destination(for: $0) }
        }
        .toolbar(profiles.isUp ? .hidden : .automatic, for: .navigationBar)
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
        .visionActionHost()
        // A new row is a new stack: pages keep their items in view state. Coming back after the
        // time away is a new stack too, so no sheet opened from a page (a new PIN, a picture
        // selector, Add User) stays open behind Who's Watching.
        .id(StackID(row: current, resets: profiles.resets))
    }

    /// Whoever is watching, for the toolbar's picture.
    private var watching: RemediaProfiles.Profile? {
        _ = profiles.roster
        return RemediaProfiles.active
    }

    @ViewBuilder
    private var root: some View {
        if !browse.hasServers, current != .liveTV, current != .settings {
            VisionSetupView()
        } else {
            switch current {
            case .home: VisionHomeView()
            case .search: VisionSearchView()
            case .journeys: VisionJourneysView()
            case .library(let library): VisionLibraryView(library: library)
            case .libraryCollections(let library): VisionCollectionsView(library: library)
            case .liveTV: VisionLiveTVView()
            case .settings: VisionSettingsView(gate: profiles)
            default: VisionPlaceholder(title: current.title)
            }
        }
    }

    /// The one place a route becomes a view.
    @ViewBuilder
    private func destination(for route: VisionRoute) -> some View {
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
        case .network(let network, let providerID): VisionNetworkPage(network: network, providerID: providerID)
        case .library(let library): VisionLibraryView(library: library)
        case .person(let person, let providerID): VisionPersonView(person: person, providerID: providerID)
        case .timeMachine(let library): VisionTimeMachineView(library: library)
        case .journeys: VisionJourneysView()
        case .journey(let key): VisionJourneyView(key: key)
        case .wayIn(let way, let providerID): VisionWayInPage(way: way, providerID: providerID)
        case .relatedMap(let item): VisionRelatedMapView(item: item)
        case .liveRecordings: VisionLiveRecordingsView()
        case .findSomethingToWatch: VisionFunnelView()
        }
    }

    private func push(_ route: VisionRoute) {
        paths.paths[current, default: []].append(route)
    }
}

/// The detail column's identity: its sidebar row, and how often the window came back after the time away.
private struct StackID: Hashable {
    let row: VisionSidebarItem
    let resets: Int
}
