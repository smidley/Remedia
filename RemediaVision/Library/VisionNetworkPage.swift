// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// A network's (or a studio's) titles in the library, from A to Z unless another order is picked.
/// Worked out from the one listing of the libraries the sidebar shows, as the Networks row is.
/// Seerr's whole list is not part of this page. Pushed by `VisionRoute.network`.
struct VisionNetworkPage: View {
    let network: RemediaNetwork
    let providerID: String
    @EnvironmentObject private var browse: BrowseStore
    @State private var sort: SortOption = .titleAsc
    @State private var listing: [RemediaNetworkTitle]?
    @State private var error: String?

    private static let sorts: [(SortOption, String)] = [
        (.titleAsc, String(localized: "Title")), (.addedAtDesc, String(localized: "Date Added")),
        (.releaseDateDesc, String(localized: "Release Date")), (.ratingDesc, String(localized: "Rating"))
    ]

    var body: some View {
        Group {
            if let listing {
                let shown = VisionNetworkModel.titles(of: network, among: listing, sort: sort)
                if shown.items.isEmpty {
                    ContentUnavailableView("No Titles", systemImage: "tv")
                } else {
                    ScrollView {
                        VisionPosterGrid(items: shown.items, loadMore: nil).padding(.vertical, 24)
                    }
                }
            } else if let error {
                VisionErrorView(title: "Couldn't Load", message: error) { await load() }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(network.name)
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
        } catch let error where isCancellationError(error) {
        } catch {
            if listing == nil { self.error = error.localizedDescription }
        }
    }
}
