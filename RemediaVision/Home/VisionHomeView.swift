// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// Home: the hero, Continue Watching, the holiday's section or "Your year", Find Something to
/// Watch, each library's rows and the personal rows, and the Networks row last. The signed-out
/// state is the shell's.
struct VisionHomeView: View {
    @EnvironmentObject private var browse: BrowseStore
    @StateObject private var extras = VisionHomeExtras()
    @State private var trending: [MediaItem] = []

    private var hasContent: Bool {
        browse.continueWatchingHub != nil || !browse.shelves.isEmpty || (!browse.failures.isEmpty && !browse.libraries.isEmpty)
    }

    private var sections: [VisionHomeSection] {
        VisionHomeModel.sections(
            rows: browse.homeRows,
            showsHolidayOrYear: VisionHomeExtras.seasonalIsOn && (extras.holiday != nil || extras.year != nil),
            offersFunnel: VisionHomeExtras.server != nil,
            showsNetworks: !extras.networks.isEmpty && !HomeRowSettings.isHidden("remedia.networks"))
    }

    var body: some View {
        Group {
            if hasContent { feed } else { placeholder }
        }
        .navigationTitle("Home")
        .task(id: [String(HeroSources.isEnabled)] + HeroSources.sources.map(\.rawValue) + browse.shelves.map(\.id)
                   + browse.hiddenSidebarLibraries.sorted()) {
            guard HeroSources.isEnabled else { return }
            trending = await browse.trendingHeroItems()
        }
        // Read at each session, emptied first at a switch of profile, and again once the libraries land.
        .task(id: [String(browse.sessionGeneration)] + browse.sidebarLibraries.map(\.id)) {
            extras.follow(session: browse.sessionGeneration)
            await loadExtras()
        }
        .task(id: browse.watchStateRevision) { await loadExtras(readsYear: false) }
    }

    private func loadExtras(readsYear: Bool = true) async {
        await extras.load(server: VisionHomeExtras.server, libraries: browse.sidebarLibraries, readsYear: readsYear)
    }

    private var heroItems: [MediaItem] {
        guard HeroSources.isEnabled else { return [] }
        // The hero never lists Continue Watching: the row under it does.
        return HomeHero.items(sources: HeroSources.sources, continueWatching: [], shelves: browse.shelves,
                              trending: trending, personal: browse.personalRows,
                              heroPins: HomePlaylistPins.pins(in: .hero))
    }

    private var feed: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                if !heroItems.isEmpty { VisionHomeHero(items: heroItems) }
                ForEach(browse.failedServers) { VisionServerFailureBanner(failure: $0) }
                ForEach(sections, id: \.self) { section in
                    switch section {
                    case .continueWatching(let hub), .shelf(let hub): VisionShelfView(hub: hub)
                    case .holiday: if let holiday = extras.holiday { VisionHolidaySection(holiday: holiday) }
                    case .year: if let year = extras.year { VisionYearSection(summary: year) }
                    case .findSomethingToWatch: VisionFunnelBar()
                    case .networks: VisionNetworksRow(tiles: extras.networks)
                    }
                }
            }
            .padding(.vertical, 28)
        }
        .task(id: heroItems.map(\.id)) {
            await browse.prefetchArtwork(heroItems.map {
                ($0, VisionItemArtwork.url(browse, item: $0, kind: .backdrop, width: 1400, aspectRatio: 16 / 9, scale: 2))
            })
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        if browse.isLoadingContent {
            ProgressView()
        } else if let error = browse.contentError ?? browse.failedServers.first?.message {
            VisionErrorView(title: "Couldn't Load Home", message: error) { await browse.refresh() }
        } else {
            ContentUnavailableView("Nothing on Home Yet", systemImage: "rectangle.stack",
                                   description: Text("Add titles to your server, then refresh."))
        }
    }
}
