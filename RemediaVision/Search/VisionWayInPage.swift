// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// A mood's or a genre's page: the library's titles of it from A to Z unless another order is picked,
/// and with Seerr connected a row of More to Request. Worked out from the one listing of the
/// libraries the sidebar shows, as the cards are. Pushed by `VisionRoute.wayIn`.
struct VisionWayInPage: View {
    let way: RemediaWayIn
    let providerID: String
    @EnvironmentObject private var browse: BrowseStore
    @State private var sort: SortOption = .titleAsc
    @State private var listing: [RemediaNetworkTitle]?
    @State private var request: RemediaNetworkPage.Row?
    @State private var error: String?
    @State private var visit = UUID().uuidString

    private static let sorts: [(SortOption, String)] = [
        (.titleAsc, String(localized: "Title")), (.addedAtDesc, String(localized: "Date Added")),
        (.releaseDateDesc, String(localized: "Release Date")), (.ratingDesc, String(localized: "Rating"))
    ]

    var body: some View {
        Group {
            if let listing {
                let own = RemediaNetworks.unique(way.titles(among: listing))
                if own.isEmpty, request == nil {
                    ContentUnavailableView("No Titles", systemImage: "film.stack")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 24) {
                            if let request {
                                VisionRail(title: request.title, items: request.items) { item, width in
                                    VisionTileButton(item: item) { VisionPosterCard(item: item, width: width) }
                                }
                            }
                            VisionPosterGrid(items: RemediaNetworkPage.listed(own, by: sort), loadMore: nil)
                        }
                        .padding(.vertical, 24)
                    }
                }
            } else if let error {
                VisionErrorView(title: "Couldn't Load", message: error) { await load() }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(way.name)
        .toolbar {
            ToolbarItem {
                Menu("Sort", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort By", selection: $sort) {
                        ForEach(Self.sorts, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .pickerStyle(.inline)
                }
            }
        }
        .task(id: browse.watchStateRevision) { await load() }
        .onDisappear { RemediaSeerrLists.shared.forget(visit: visit) }
    }

    private func load() async {
        guard let server = browse.provider(for: providerID) as? JellyfinProvider else {
            error = String(localized: "Server not available")
            return
        }
        let libraries = RemediaNetworkCatalog.libraries(browse.sidebarLibraries, of: server)
        do {
            listing = try await RemediaLibraryListing.shared.titles(of: server, in: libraries)
            error = nil
        } catch let failure where isCancellationError(failure) {
            return
        } catch {
            if listing == nil { self.error = error.localizedDescription }
            return
        }
        await moreToRequest(server: server)
    }

    /// With Seerr connected: up to twenty titles of the way in that the library lacks, a film and a
    /// series by turns. Never held up the page: it joins when it comes.
    private func moreToRequest(server: JellyfinProvider) async {
        guard RemediaSeerr.client != nil, let listing, let lists = await RemediaSeerrLists.shared.more(of: way, visit: visit) else { return }
        let own = RemediaNetworks.unique(way.titles(among: listing)).map(\.item)
        guard let placed = await VisionSeerrPlacing.placed(lists.films + lists.series, own: own, on: server) else { return }
        request = RemediaSeerrRows.moreToRequest(id: way.key + ".more", films: lists.films, series: lists.series, placed: placed) {
            lists.pictures?.url($0, size: $1)
        }
    }
}
