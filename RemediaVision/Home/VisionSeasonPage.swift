// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// A holiday's page, which its section's More card opens: every title of the holiday in the
/// libraries the sidebar shows, as the Apple TV's (`RemediaSeasonPage`, answered by
/// `RemediaNetworkProvider.seasonAnswer`): a top picture of its newest titles under a badge, its
/// episodes in a row, and its films and series in the list under it. Seerr is asked nothing.
struct VisionSeasonPage: View {
    let holiday: RemediaHoliday
    let providerID: String
    @EnvironmentObject private var browse: BrowseStore
    @StateObject private var loader = VisionSeasonPageLoader()
    @State private var items: [MediaItem]?
    @State private var sort: LibrarySortOption

    init(holiday: RemediaHoliday, providerID: String) {
        self.holiday = holiday
        self.providerID = providerID
        _sort = State(initialValue: VisionLibraryModel.sort(for: RemediaSeasonPage.library(for: holiday, onServer: providerID)))
    }

    private var showsHero: Bool { (UserDefaults.standard.object(forKey: "showLibraryHero") as? Bool) ?? true }

    var body: some View {
        Group {
            if let all = loader.all {
                page(all)
            } else if let error = loader.error {
                VisionErrorView(title: "Couldn't Load", message: error) { await load() }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(holiday.name)
        .toolbar {
            ToolbarItem {
                Menu("Sort", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort By", selection: $sort) {
                        ForEach(RemediaNetworkPage.sorts, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.inline)
                }
            }
        }
        // Read again at a watch mark, so the page shows its marks as they are.
        .task(id: browse.watchStateRevision) { await load() }
        .onChange(of: sort) { _, new in
            UserDefaults.standard.set(new.rawValue, forKey: VisionLibraryModel.sortKey(RemediaSeasonPage.library(for: holiday, onServer: providerID)))
            Task { await makeList() }
        }
    }

    private func load() async {
        guard let server = browse.provider(for: providerID) as? JellyfinProvider else {
            return loader.fail(String(localized: "Server not available"))
        }
        let (holiday, libraries) = (holiday, RemediaNetworkCatalog.libraries(browse.sidebarLibraries, of: server))
        await loader.load {
            let found = try await RemediaSeasonCatalog.titles(of: holiday, in: libraries, of: server)
            return await RemediaSeasons.everything(of: found, holiday)
        }
        await makeList()
    }

    private func makeList() async {
        guard let titles = loader.all?.titles else { return }
        let asked = sort
        let sorted = await VisionRowsPageModel.sorted(titles, by: asked.seamSort)
        // A sort chosen meanwhile makes its own list.
        if asked == sort { items = sorted }
    }

    private func page(_ all: (titles: [RemediaNetworkTitle], episodes: [RemediaNetworkTitle])) -> some View {
        let hero = showsHero ? VisionRowsPageModel.topPicture(of: all.titles) : []
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if hero.isEmpty {
                    badge(count: all.titles.count + all.episodes.count).padding(.horizontal, VisionMetrics.pageMargin)
                } else {
                    VisionHomeHero(items: hero)
                        .overlay(alignment: .topLeading) {
                            badge(count: all.titles.count + all.episodes.count)
                                .padding(.leading, VisionMetrics.pageMargin + 32).padding(.top, 28).allowsHitTesting(false)
                        }
                }
                if !all.episodes.isEmpty {
                    VisionTitleRail(title: String(localized: "Episodes"), items: all.episodes.map(\.item))
                }
                if !all.titles.isEmpty {
                    Text("All Titles").font(.title2.bold())
                        .padding(.horizontal, VisionMetrics.pageMargin)
                        .accessibilityAddTraits(.isHeader)
                    if let items {
                        VisionLibraryGrid(slots: items.map(Optional.some), tile: .poster) { _ in }
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(40)
                    }
                }
            }
            .padding(.vertical, 24)
        }
    }

    /// Whose page it is, and how many of the holiday's titles the library has.
    private func badge(count: Int) -> some View {
        HStack(spacing: 18) {
            Text(holiday.name).font(.largeTitle.bold())
            Rectangle().fill(.white.opacity(0.3)).frame(width: 2, height: 34)
            Text(VisionRowsPageModel.countLine(own: count, inAll: nil)).font(.title3.weight(.medium)).foregroundStyle(.white.opacity(0.75))
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.5), radius: 8)
        .accessibilityElement(children: .combine)
    }
}

/// Reads the holiday's page, and keeps the latest read's titles.
@MainActor
final class VisionSeasonPageLoader: ObservableObject {
    typealias Titles = (titles: [RemediaNetworkTitle], episodes: [RemediaNetworkTitle])

    @Published private(set) var all: Titles?
    @Published private(set) var error: String?

    func load(_ read: () async throws -> Titles) async {
        do {
            let found = try await read()
            // A read a newer one cut short keeps none of its older marks, even landing after it.
            guard !Task.isCancelled else { return }
            all = found
            error = nil
        } catch where isCancellationError(error) {
        } catch {
            fail(error.localizedDescription)
        }
    }

    /// Said only while the page has nothing to show.
    func fail(_ message: String) {
        if all == nil { error = message }
    }
}
