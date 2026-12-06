// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// One library, as the Apple TV draws it: a top picture of its newest titles (Settings, Library,
/// Hero), its own rows with Recently Added left to the picture and the Collections row after the
/// last Continue Watching or recent row, then every title as a paged grid from A to Z (or the sort
/// chosen for it) with Sort, Filter, letters and Shuffle. A library with collections can list them
/// in place of its titles (View). Pushed by `VisionRoute.library`. The library's server's Playlists
/// and Favorites are reached from the toolbar menu.
struct VisionLibraryView: View {
    let library: MediaLibrary
    @EnvironmentObject private var browse: BrowseStore
    @Environment(\.visionActions) private var actions
    @Environment(\.visionOpen) private var open
    @AppStorage("showLibraryHero") private var showsHero = true
    @AppStorage("showLibraryRecentRows") private var recentRows = true
    @State private var sort: LibrarySortOption
    @State private var filter = LibraryFilter.none
    @State private var filterOptions = LibraryFilterOptions()
    @State private var hubs: [MediaHub] = []
    @State private var collections: [MediaItem] = []
    @State private var showsCollections = false
    @State private var letters: [LibraryFirstCharacter] = []
    @State private var slots = PagedSlots<MediaItem>(pageSize: VisionLibraryView.pageSize)
    @State private var error: String?
    @State private var loadedQuery: String?
    @State private var loadedRevision: Int?
    @State private var isFetchingFirstPage = false
    @State private var jump: Int?
    @State private var shuffleFailure: String?

    private static let pageSize = 90

    init(library: MediaLibrary) {
        self.library = library
        _sort = State(initialValue: VisionLibraryModel.sort(for: library))
    }

    private var sorts: [LibrarySortOption] {
        VisionLibraryModel.sorts(for: library, provider: browse.provider(for: library.providerID))
    }

    private var queryKey: String { "\(sort.rawValue)|\(filter)" }
    private var offersGenreAndDecade: Bool { library.kind == .movies || library.kind == .shows }
    private var hero: [MediaItem] { showsHero ? VisionLibraryModel.hero(hubs) : [] }
    private var sections: [VisionLibraryRow] {
        // `recentRows` is read so a change in Settings draws the rows again.
        _ = recentRows
        return VisionLibraryModel.sections(rows: VisionLibraryModel.rows(hubs, in: library, underAHero: !hero.isEmpty),
                                           collections: VisionLibraryModel.collectionsRow(collections, in: library),
                                           collectionsView: showsCollections)
    }
    private var jumpsByLetter: Bool {
        VisionLibraryModel.jumpsByLetter(sort: sort, filtered: filter.isActive, collectionsView: showsCollections, letters: letters)
    }
    private var hasPlaylists: Bool { !browse.playlists(providerID: library.providerID).isEmpty }

    var body: some View {
        Group {
            if slots.slots.isEmpty, hubs.isEmpty, let error {
                VisionErrorView(title: "Couldn't Load Library", message: error) { await restart() }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 28) {
                            if !hero.isEmpty { VisionHomeHero(items: hero) }
                            ForEach(sections) { section in
                                switch section {
                                case .hub(let hub) where VisionLibraryRow.isContinueWatching(id: hub.id):
                                    VisionContinueRail(title: hub.title, items: hub.items)
                                case .hub(let hub):
                                    VisionShelfView(hub: hub)
                                case .collections(let items):
                                    VisionRail(title: String(localized: "Collections"), items: items) { item, width in
                                        VisionTileButton(item: item) { VisionPosterCard(item: item, width: width) }
                                    }
                                }
                            }
                            listHeader
                            list
                        }
                        .padding(.vertical, 24)
                    }
                    .onChange(of: jump) { _, index in
                        guard let index else { return }
                        withAnimation { proxy.scrollTo(index, anchor: .top) }
                        jump = nil
                    }
                }
            }
        }
        .navigationTitle(browse.labels.title(library.title, providerID: library.providerID))
        .toolbar { toolbar }
        .onChange(of: sort) { _, new in VisionLibraryModel.setSort(new, for: library) }
        .alert("Couldn't Shuffle", isPresented: Binding(get: { shuffleFailure != nil }, set: { if !$0 { shuffleFailure = nil } }),
               actions: { Button("OK") {} }, message: { Text(shuffleFailure ?? "") })
        .task(id: library.id) {
            await loadSideLists()
        }
        .task(id: "\(queryKey)|\(browse.watchStateRevision)") {
            if loadedQuery != queryKey || (slots.slots.isEmpty && slots.claimedPages.isEmpty) {
                await restart()
            } else if loadedRevision != browse.watchStateRevision {
                await refetchLoaded()
            }
        }
    }

    // MARK: - Parts

    private var listHeader: some View {
        HStack {
            Text(showsCollections ? "Collections" : "All Titles").font(.title2.bold())
            if filter.isActive, !showsCollections { Text("Filtered").font(.callout).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, VisionMetrics.pageMargin)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var list: some View {
        if showsCollections {
            // Whole, in the server's order: no paging, letters or sort, as on the Apple TV.
            VisionLibraryGrid(slots: collections.map(Optional.some), tile: VisionLibraryModel.tile(in: library, collections: true)) { _ in }
        } else if slots.slots.isEmpty, !slots.claimedPages.isEmpty, !isFetchingFirstPage {
            ContentUnavailableView(filter.unwatchedOnly ? String(localized: "Nothing Unwatched") : String(localized: "No Items"), systemImage: library.icon)
        } else if slots.slots.isEmpty {
            ProgressView().frame(maxWidth: .infinity).padding(40)
        } else {
            VisionLibraryGrid(slots: slots.slots, tile: VisionLibraryModel.tile(in: library), slotAppeared: slotAppeared)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem {
            if jumpsByLetter {
                Menu("Letter", systemImage: "textformat.abc") {
                    ForEach(VisionLibraryModel.letterEntries(letters, descending: sort == .titleDesc), id: \.title) { entry in
                        Button(entry.title) { jump = entry.offset }
                    }
                }
            }
        }
        ToolbarItem {
            if !collections.isEmpty {
                Menu("View", systemImage: showsCollections ? "square.stack" : "square.grid.2x2") {
                    Picker("View", selection: $showsCollections) {
                        Text("Titles").tag(false)
                        Text("Collections").tag(true)
                    }
                    .pickerStyle(.inline)
                }
            }
        }
        ToolbarItem {
            if !showsCollections {
                Menu("Sort", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort By", selection: $sort) {
                        ForEach(sorts, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.inline)
                }
            }
        }
        ToolbarItem {
            if !showsCollections {
                Menu("Filter", systemImage: filter.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease") {
                    Picker("Show", selection: $filter.unwatchedOnly) {
                        Text("All").tag(false)
                        Text("Unwatched").tag(true)
                    }
                    .pickerStyle(.inline)
                    if offersGenreAndDecade {
                        if !filterOptions.genres.isEmpty {
                            Picker("Genre", selection: Binding(
                                get: { filter.genre?.id ?? "" },
                                set: { id in filter.genre = filterOptions.genres.first { $0.id == id } })) {
                                Text("All").tag("")
                                ForEach(filterOptions.genres, id: \.id) { Text(verbatim: $0.name).tag($0.id) }
                            }
                        }
                        if !filterOptions.decades.isEmpty {
                            Picker("Decade", selection: Binding(
                                get: { filter.decade ?? 0 }, set: { filter.decade = $0 == 0 ? nil : $0 })) {
                                Text("All").tag(0)
                                ForEach(filterOptions.decades, id: \.self) { Text(verbatim: LibraryFilter.decadeTitle($0)).tag($0) }
                            }
                        }
                    }
                }
            }
        }
        ToolbarItem {
            Menu("More", systemImage: "ellipsis") {
                if library.canShuffle {
                    Button("Shuffle", systemImage: "shuffle") { shuffle() }
                }
                if hasPlaylists {
                    Button("Playlists", systemImage: "list.and.film") { open(.playlists(providerID: library.providerID)) }
                }
                if FavoritesFeed.isAvailable(browse.allProviders) {
                    Button("Favorites", systemImage: "heart") { open(.favorites) }
                }
            }
        }
    }

    // MARK: - Loading

    private func loadSideLists() async {
        guard let provider = browse.provider(for: library.providerID) else { return }
        if offersGenreAndDecade {
            filterOptions = (try? await provider.filterOptions(in: library)) ?? LibraryFilterOptions()
        }
        letters = (try? await provider.letterCounts(in: library)) ?? []
        hubs = (try? await HomeFeed.libraryRows(provider, library)) ?? []
        // Every library's collections, as the Apple TV asks: the row, and the View that lists them.
        if let found = try? await provider.collections(in: library) { collections = found }
    }

    private func shuffle() {
        guard let provider = browse.provider(for: library.providerID) else { return }
        let unwatched = filter.unwatchedOnly
        Task {
            do {
                if let queue = try await provider.shuffleQueue(for: library, unwatchedOnly: unwatched) { actions.playQueue(queue.playlistQueue) }
            } catch let error where isCancellationError(error) {
            } catch {
                shuffleFailure = error.localizedDescription
            }
        }
    }

    private func restart() async {
        slots = PagedSlots(pageSize: Self.pageSize)
        error = nil
        loadedQuery = queryKey
        loadedRevision = browse.watchStateRevision
        isFetchingFirstPage = true
        defer { isFetchingFirstPage = false }
        slots.claim(0)
        await fetch(0)
    }

    private func refetchLoaded() async {
        loadedRevision = browse.watchStateRevision
        for start in slots.claimedPages { await fetch(start) }
        if let provider = browse.provider(for: library.providerID) {
            hubs = (try? await HomeFeed.libraryRows(provider, library)) ?? hubs
            if let found = try? await provider.collections(in: library) { collections = found }
        }
    }

    private func slotAppeared(_ index: Int) {
        for target in [index, index + Self.pageSize / 2] where target < slots.slots.count {
            guard let start = slots.unclaimedPage(containing: target) else { continue }
            slots.claim(start)
            Task { await fetch(start) }
        }
    }

    private func fetch(_ start: Int) async {
        let query = queryKey
        do {
            guard let provider = browse.provider(for: library.providerID) else { throw MediaProviderError.unreachable }
            let page = try await provider.items(in: library, sort: sort.seamSort, filter: filter,
                                                page: Page(offset: start, limit: Self.pageSize))
            guard query == queryKey else { return }
            slots.fill(page.items, at: start, total: page.total)
            error = nil
        } catch {
            guard query == queryKey else { return }
            slots.release(start)
            if !isCancellationError(error), slots.slots.isEmpty { self.error = error.localizedDescription }
        }
    }
}

/// A Continue Watching row of a library's or a network's page: its Continue Watching cards, with the
/// line that says "Next" and what is left, the titles as the page lists them.
struct VisionContinueRail: View {
    let title: String
    let items: [MediaItem]

    var body: some View {
        VisionRail(title: title, kind: .landscape, items: items, across: VisionMetrics.continueAcross) { item, width in
            VisionTileButton(item: item) { VisionContinueCard(item: item, width: width, inContinueWatching: true) }
        }
    }
}
