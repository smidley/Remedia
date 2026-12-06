// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// One library: its own rows, then every title as a paged grid from A to Z (or the sort chosen
/// for it) with Sort, Filter, letters and Shuffle. Pushed by `VisionRoute.library`. The movie
/// library's Collections row is under its rows; the library's server's Playlists and Favorites
/// are reached from the toolbar menu.
struct VisionLibraryView: View {
    let library: MediaLibrary
    @EnvironmentObject private var browse: BrowseStore
    @Environment(\.visionActions) private var actions
    @Environment(\.visionOpen) private var open
    @State private var sort: LibrarySortOption
    @State private var filter = LibraryFilter.none
    @State private var filterOptions = LibraryFilterOptions()
    @State private var rows: [MediaHub] = []
    @State private var collections: [MediaItem] = []
    @State private var letters: [LibraryFirstCharacter] = []
    @State private var slots = PagedSlots<MediaItem>(pageSize: VisionLibraryView.pageSize)
    @State private var error: String?
    @State private var loadedQuery: String?
    @State private var loadedRevision: Int?
    @State private var isFetchingFirstPage = false
    @State private var jump: Int?
    @State private var shuffleFailure: String?

    private static let pageSize = 90
    private static let sorts: [(LibrarySortOption, String)] = [
        (.titleAsc, String(localized: "Title")),
        (.addedAtDesc, String(localized: "Date Added")),
        (.releaseDateDesc, String(localized: "Release Date")),
        (.ratingDesc, String(localized: "Rating"))
    ]

    init(library: MediaLibrary) {
        self.library = library
        _sort = State(initialValue: VisionLibraryModel.sort(for: library))
    }

    private var sorts: [(LibrarySortOption, String)] {
        let offered = IOSLibrarySorts.menu(
            offered: browse.provider(for: library.providerID)?.sortOptions(for: library.kind) ?? LibrarySortOption.expressible(for: library.kind))
        return Self.sorts.filter { offered.contains($0.0) }
    }

    private var queryKey: String { "\(sort.rawValue)|\(filter)" }
    private var offersGenreAndDecade: Bool { library.kind == .movies || library.kind == .shows }
    private var tile: RemediaLibraryList.Tile { VisionLibraryModel.tile(in: library) }
    private var jumpsByLetter: Bool { sort == .titleAsc && !filter.isActive && !letters.isEmpty }
    private var hasPlaylists: Bool { !browse.playlists(providerID: library.providerID).isEmpty }

    var body: some View {
        Group {
            if slots.slots.isEmpty, rows.isEmpty, let error {
                VisionErrorView(title: "Couldn't Load Library", message: error) { await restart() }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 28) {
                            ForEach(rows) { hub in
                                VisionShelfView(hub: hub)
                            }
                            if !collections.isEmpty {
                                VisionRail(title: String(localized: "Collections"), items: collections) { item, width in
                                    VisionTileButton(item: item) { VisionPosterCard(item: item, width: width) }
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
        .onChange(of: sort) { _, new in UserDefaults.standard.set(new.rawValue, forKey: VisionLibraryModel.sortKey(library)) }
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
            Text("All Titles").font(.title2.bold())
            if filter.isActive { Text("Filtered").font(.callout).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, VisionMetrics.pageMargin)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var list: some View {
        if slots.slots.isEmpty, !slots.claimedPages.isEmpty, !isFetchingFirstPage {
            ContentUnavailableView(filter.unwatchedOnly ? String(localized: "Nothing Unwatched") : String(localized: "No Items"), systemImage: library.icon)
        } else if slots.slots.isEmpty {
            ProgressView().frame(maxWidth: .infinity).padding(40)
        } else {
            VisionLibraryGrid(slots: slots.slots, tile: tile, slotAppeared: slotAppeared)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem {
            if jumpsByLetter {
                Menu("Letter", systemImage: "textformat.abc") {
                    ForEach(letters, id: \.title) { letter in
                        Button(letter.title) {
                            jump = VisionLibraryModel.offset(of: letter.title, in: letters)
                        }
                    }
                }
            }
        }
        ToolbarItem {
            Menu("Sort", systemImage: "arrow.up.arrow.down") {
                Picker("Sort By", selection: $sort) {
                    ForEach(sorts, id: \.0) { Text($0.1).tag($0.0) }
                }
                .pickerStyle(.inline)
            }
        }
        ToolbarItem {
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
        let hubs = (try? await HomeFeed.libraryRows(provider, library)) ?? []
        rows = VisionLibraryModel.rows(hubs, in: library)
        if library.kind == .movies, let found = try? await provider.collections(in: library) {
            collections = VisionLibraryModel.collectionsRow(found, in: library)
        }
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
            rows = VisionLibraryModel.rows((try? await HomeFeed.libraryRows(provider, library)) ?? [], in: library)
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
