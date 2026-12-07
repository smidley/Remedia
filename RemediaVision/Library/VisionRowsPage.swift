// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// What a network's, a studio's, a genre's or a mood's page is of. On the Apple TV each is the
/// library page over a library that stands for it (`RemediaNetworkPage`, `RemediaWayIn`).
enum VisionRowsSubject: Hashable {
    case network(RemediaNetwork)
    case way(RemediaWayIn)

    var name: String {
        switch self {
        case .network(let network): network.name
        case .way(let way): way.name
        }
    }

    /// The library that stands for it: its settings key is what a sort chosen on its page is kept by.
    func library(onServer providerID: String) -> MediaLibrary {
        switch self {
        case .network(let network): RemediaNetworkPage.library(for: network, onServer: providerID)
        case .way(let way): way.library(onServer: providerID)
        }
    }
}

/// All Titles: every title with its letters, or, for a profile with limits whose list holds Seerr's
/// titles, the list judged a page at a time as it is scrolled, with no letters.
enum VisionRowsList {
    case plain([MediaItem], letters: [LibraryFirstCharacter])
    case judged(RemediaJudgedList)
}

/// The page's rules, as the Apple TV's `RemediaNetworkProvider` and library page apply them, decided
/// without a view.
@MainActor
enum VisionRowsPageModel {
    /// The rows made of the library's titles. A network's: Continue Watching on it, Recently Added,
    /// Top Rated and its two largest genres (`RemediaNetworkPage.rows`). A genre's or a mood's: Top
    /// Unwatched Movies and Top Unwatched Shows (`RemediaDiscoverPage.rows`).
    static func libraryRows(of subject: VisionRowsSubject, titles: [RemediaNetworkTitle], watching: [MediaItem]) -> [RemediaNetworkPage.Row] {
        switch subject {
        case .network(let network): RemediaNetworkPage.rows(of: network, titles: titles, watching: watching)
        case .way(let way): RemediaDiscoverPage.rows(of: RemediaDiscoverPage.unwatched(among: titles), prefix: way.key)
        }
    }

    /// The rows the page lists. A network's Recently Added is left out under a top picture made of its
    /// newest titles (`RemediaLibraryRows.listsRecentlyAdded`), and out with the Recent Rows switch off.
    static func shown(_ rows: [RemediaNetworkPage.Row], of subject: VisionRowsSubject, underAHero: Bool,
                      recentRows: Bool) -> [RemediaNetworkPage.Row] {
        let library = subject.library(onServer: "")
        return rows.compactMap { row in
            // Continue Watching lists the fifteen watched last, a show once, as a library's own row does.
            if VisionLibraryRow.isContinueWatching(id: row.id) {
                let items = RemediaContinueWatching.listed(row.items, limit: RemediaContinueWatching.libraryLimit)
                return items.isEmpty ? nil : RemediaNetworkPage.Row(id: row.id, title: row.title, items: items)
            }
            guard row.id.lowercased().contains("recentlyadded") else { return row }
            return recentRows && RemediaLibraryRows.listsRecentlyAdded(in: library, underAHero: underAHero) ? row : nil
        }
    }

    /// The top picture: the newest titles with a wide picture, ten at most. Whatever the rows hold, it
    /// shows titles the library has.
    static func topPicture(of titles: [RemediaNetworkTitle], by sort: SortOption = .addedAtDesc) -> [MediaItem] {
        Array(RemediaNetworkPage.listed(titles, by: sort).filter { item in
            item.isMusic != true && (item.grandparentArtwork?.backdrop ?? item.artwork.backdrop) != nil
        }.prefix(10))
    }

    /// A holiday's top picture is its best rated films, as its section's large card is a film's
    /// (the Apple TV's `RemediaNetworkProvider.hubs`). With no film, its other titles.
    static func topPicture(ofHoliday titles: [RemediaNetworkTitle]) -> [MediaItem] {
        let films = titles.filter { $0.item.kind == .movie }
        return topPicture(of: films.isEmpty ? titles : films, by: .ratingDesc)
    }

    /// The badge's line: how many of its titles the library has, and with Seerr's lists how many the
    /// network has in all, when that is more.
    static func countLine(own: Int, inAll all: Int?) -> String {
        if let all, all > own { return String(localized: "\(own) in your library, \(all) in all") }
        return own == 1 ? String(localized: "1 title in your library") : String(localized: "\(own) titles in your library")
    }

    /// All Titles in `sort`'s order. A list that holds Seerr's titles is judged for a profile with
    /// limits, so a title over the limit is never shown: never an unjudged list of Seerr's.
    static func list(_ titles: [RemediaNetworkTitle], by sort: LibrarySortOption, judges: Bool = RemediaSeerrLimits.shared.judges,
                     judge: @escaping @MainActor ([MediaItem]) async -> Void = { await RemediaSeerrLists.shared.judge($0) },
                     shows: @escaping @MainActor (MediaItem) -> Bool = mayShow) async -> VisionRowsList {
        let items = await sorted(titles, by: sort.seamSort)
        if judges, items.contains(where: { $0.ref.providerID == RemediaSeerrRows.providerID }) {
            return .judged(RemediaJudgedList(items, judge: judge, shows: shows))
        }
        return .plain(items, letters: await letters(of: titles))
    }

    /// A title of the library's, or one of Seerr's that the limits allow once judged.
    static func mayShow(_ item: MediaItem) -> Bool {
        item.ref.providerID != RemediaSeerrRows.providerID
            || RemediaSeerrLimits.shared.mayRequest(item.ref.itemID, isFilm: item.kind == .movie)
    }

    // A network can list thousands of titles: sorted and counted off the main actor.

    @concurrent
    nonisolated static func sorted(_ titles: [RemediaNetworkTitle], by sort: SortOption) async -> [MediaItem] {
        RemediaNetworkPage.listed(titles, by: sort)
    }

    @concurrent
    nonisolated static func letters(of titles: [RemediaNetworkTitle]) async -> [LibraryFirstCharacter] {
        RemediaNetworkPage.letters(of: titles)
    }

    @concurrent
    nonisolated static func merged(own: [RemediaNetworkTitle], listed: [RemediaSeerrTitle], placed: [String: RemediaSeerrRows.Placing],
                                   pictures: RemediaSeerrPictures.Way?) async -> [RemediaNetworkTitle] {
        RemediaNetworkPage.everything(own: own, listed: listed, placed: placed) { pictures?.url($0, size: $1) }
    }
}

/// Reads one visit of the page, as the Apple TV does: the library's titles and the rows made of them,
/// Seerr's rows when they are ready within the page's patience, then the list of every title.
@MainActor
final class VisionRowsPageLoader: ObservableObject {
    @Published private(set) var hero: [MediaItem] = []
    @Published private(set) var rows: [RemediaNetworkPage.Row] = []
    /// How many of its titles the library has. nil until read.
    @Published private(set) var own: Int?
    @Published private(set) var inAll: Int?
    @Published private(set) var logo: URL?
    /// All Titles so far: the whole list, or the pages of a judged list asked for so far. nil while made.
    @Published private(set) var items: [MediaItem]?
    @Published private(set) var letters: [LibraryFirstCharacter] = []
    @Published private(set) var error: String?

    let subject: VisionRowsSubject
    /// One visit: Seerr gives it the same answer each time it asks.
    let visit = UUID().uuidString
    private let seerr = RemediaSeerrLists.shared
    private var titles: [RemediaNetworkTitle] = []
    /// The titles of the list: the library's, or every title Seerr lists for the network.
    private var listed: [RemediaNetworkTitle] = []
    /// The visit has drawn Seerr's rows: back on screen it waits for them, so none is taken off.
    private var drawnSeerr = false
    private var judged: RemediaJudgedList?
    private var listRevision = 0
    /// How many times the page was read, for the tests.
    private(set) var reads = 0
    /// What the visit's answer was read for: a page come back to from a title's page keeps it, as the
    /// Apple TV's does, and reads again only for a watch mark or another sign-in.
    private var readRevision: Int?
    /// Held weakly and compared by identity: a sign-in that has gone is never another one's.
    private weak var readServer: JellyfinProvider?
    /// The judged list whose next page is being asked for: the grid reaches its end again meanwhile.
    /// Keyed to the list, so a list swapped in meanwhile still asks for its first page.
    private var askingMore: RemediaJudgedList?
    private var askingLogo = false

    init(subject: VisionRowsSubject) { self.subject = subject }

    deinit {
        let (seerr, visit) = (seerr, visit)
        Task { @MainActor in seerr.forget(visit: visit) }
    }

    /// Reads the page. `revision` is the watch state it is read for.
    func load(server: JellyfinProvider?, libraries all: [MediaLibrary], watching: [MediaItem], sort: LibrarySortOption,
              revision: Int) async {
        guard let server else {
            error = String(localized: "Server not available")
            return
        }
        if own != nil, readRevision == revision, readServer === server { return }
        reads += 1
        let libraries = RemediaNetworkCatalog.libraries(all, of: server)
        do {
            switch subject {
            case .network(let network): try await loadNetwork(network, server: server, libraries: libraries, watching: watching)
            case .way(let way): try await loadWay(way, server: server, libraries: libraries)
            }
            error = nil
            // A read cut short (the page left) is no answer to keep.
            if !Task.isCancelled { (readRevision, readServer) = (revision, server) }
        } catch where isCancellationError(error) {
            return
        } catch {
            if own == nil { self.error = error.localizedDescription }
            return
        }
        await makeList(by: sort)
    }

    private func loadNetwork(_ network: RemediaNetwork, server: JellyfinProvider, libraries: [MediaLibrary], watching: [MediaItem]) async throws {
        // Seerr is asked while the server is, and the page's patience for its rows runs from here.
        let (seerr, visit) = (seerr, visit)
        let lists = Task { await seerr.lists(of: network, visit: visit) }
        let patience = seerr.waiting()
        defer { patience.cancel() }
        // The logo comes when it comes: the page never waits on it.
        if logo == nil, !askingLogo {
            askingLogo = true
            Task {
                logo = await VisionNetworkLogo.url(for: network)
                askingLogo = false
            }
        }
        let found = try await RemediaNetworkCatalog.titles(in: libraries, of: server, from: [network.name] + network.spellings, lean: false)
        titles = RemediaNetworks.titles(of: network, among: RemediaNetworks.unique(found))
        let own = titles.map(\.item)
        let placing = Task { () -> (rows: [RemediaNetworkPage.Row], total: Int)? in
            guard let lists = await lists.value,
                  let placed = await VisionSeerrPlacing.placed(lists.popular + lists.new + lists.topRated, own: own, on: server) else { return nil }
            let rows = RemediaSeerrRows.rows(of: network, lists: lists, placed: placed) { lists.pictures?.url($0, size: $1) }
            return rows.isEmpty ? nil : (rows, lists.total)
        }
        let seerrs = drawnSeerr ? await placing.value : (await RemediaSeerrLists.first(placing, before: patience) ?? nil)
        if let seerrs {
            drawnSeerr = true
            rows = [RemediaNetworkPage.continueWatching(of: network, titles: titles, watching: watching)].compactMap { $0 } + seerrs.rows
            // How many the network has in all counts titles a profile with limits may not see.
            inAll = RemediaSeerrLimits.shared.judges ? nil : seerrs.total
        } else {
            seerr.leave(visit: visit)
            rows = VisionRowsPageModel.libraryRows(of: subject, titles: titles, watching: watching)
            inAll = nil
        }
        hero = VisionRowsPageModel.topPicture(of: titles)
        self.own = titles.count
        listed = drawnSeerr ? await everything(of: network, server: server) : titles
    }

    /// Every title Seerr lists for the network, the library's own among them, each placed by id. The
    /// library's own when Seerr's whole list cannot be read in its thirty seconds, or the server will
    /// not say which of its titles it has: no title is offered for a request on a guess.
    private func everything(of network: RemediaNetwork, server: JellyfinProvider) async -> [RemediaNetworkTitle] {
        let (seerr, visit, titles) = (seerr, visit, titles)
        guard let lists = await seerr.lists(of: network, visit: visit), !seerr.listsTheLibrarys(visit: visit) else { return titles }
        let making = Task { () -> (all: [RemediaNetworkTitle], said: String)? in
            let began = Date()
            guard let whole = await seerr.everything(of: network, visit: visit) else { return nil }
            let read = Date()
            guard let placed = await VisionSeerrPlacing.placed(whole, own: titles.map(\.item), on: server) else { return nil }
            let all = await VisionRowsPageModel.merged(own: titles, listed: whole, placed: placed, pictures: lists.pictures)
            return (all, String(format: "Network list: %d from Seerr in %.1f s, placed in %.1f s, %d listed",
                                whole.count, read.timeIntervalSince(began), Date().timeIntervalSince(read), all.count))
        }
        let patience = seerr.waitingForAList()
        defer { patience.cancel() }
        if let made = await RemediaSeerrLists.first(making, before: patience) ?? nil {
            DiagLog.notice(.home, made.said)
            return made.all
        }
        seerr.leaveList(visit: visit)
        DiagLog.notice(.home, "Network list: not made, so the library's \(titles.count) are listed")
        return titles
    }

    private func loadWay(_ way: RemediaWayIn, server: JellyfinProvider, libraries: [MediaLibrary]) async throws {
        let (seerr, visit) = (seerr, visit)
        let lists = Task { await seerr.more(of: way, visit: visit) }
        let patience = seerr.waiting()
        defer { patience.cancel() }
        let listing = try await RemediaLibraryListing.shared.titles(of: server, in: libraries)
        titles = way.titles(among: listing)
        let own = titles.map(\.item)
        let placing = Task { () -> RemediaNetworkPage.Row? in
            guard let lists = await lists.value, let placed = await VisionSeerrPlacing.placed(lists.films + lists.series, own: own, on: server) else { return nil }
            return RemediaSeerrRows.moreToRequest(id: "\(way.key).more", films: lists.films, series: lists.series, placed: placed) {
                lists.pictures?.url($0, size: $1)
            }
        }
        let more = drawnSeerr ? await placing.value : (await RemediaSeerrLists.first(placing, before: patience) ?? nil)
        // A visit drawn without the row stays without it: a row does not come in under him.
        if more == nil { seerr.leave(visit: visit) } else { drawnSeerr = true }
        rows = VisionRowsPageModel.libraryRows(of: subject, titles: titles, watching: []) + [more].compactMap { $0 }
        hero = VisionRowsPageModel.topPicture(of: titles)
        self.own = titles.count
        listed = titles
    }

    /// All Titles in `sort`'s order, made again.
    func makeList(by sort: LibrarySortOption) async {
        listRevision += 1
        let revision = listRevision
        let list = await VisionRowsPageModel.list(listed, by: sort)
        guard revision == listRevision else { return }
        await show(list)
    }

    /// All Titles as `list` has them.
    func show(_ list: VisionRowsList) async {
        switch list {
        case .plain(let all, let letters):
            judged = nil
            items = all
            self.letters = letters
        case .judged(let pages):
            judged = pages
            letters = []
            items = nil
            await more()
        }
    }

    /// The judged list's next page, as the grid reaches its end.
    func more() async {
        guard let judged, askingMore !== judged else { return }
        askingMore = judged
        defer { if askingMore === judged { askingMore = nil } }
        let page = await judged.page(Page(offset: items?.count ?? 0, limit: 60))
        guard judged === self.judged else { return }
        items = (items ?? []) + page.items
        // Judged to its end: nothing more to ask for.
        if page.nextPage == nil { self.judged = nil }
    }

    /// A judged list with pages still to ask for.
    var hasMore: Bool { judged != nil }

    /// The profile's limits arrived or changed: a list made before them is made again under them.
    func limitsChanged(sort: LibrarySortOption) async {
        guard own != nil else { return }
        await makeList(by: sort)
    }
}

/// A network's white logo, from the user's Seerr: its file, at Seerr's own picture address or TMDB's.
/// nil with no Seerr connected and for a network Seerr has no logo for: the badge says its name.
@MainActor
enum VisionNetworkLogo {
    // ponytail: kept in memory for the run, by Seerr and network. The Apple TV keeps them a week on disk
    // (`RemediaNetworkLogos`); move that store to RemediaCore if the second ask a run shows.
    private static var known: [String: URL?] = [:]

    static func url(for network: RemediaNetwork) async -> URL? {
        guard let client = RemediaSeerr.client, let seerr = RemediaSeerr.account?.serverURL else { return nil }
        let key = "\(seerr.absoluteString)|\(network.key)"
        if let known = known[key] { return known }
        async let way = RemediaSeerrPictures.way(of: client)
        // Seerr not answering is no answer: nothing is kept, and the next visit asks again.
        guard let answer = await RemediaNetworkLogoFiles.paths(of: [network], from: client).first,
              let relays = await way?.relays else { return nil }
        let url = answer.path.flatMap { RemediaSeerrPictures.url($0, size: RemediaSeerrPictures.whiteLogo, seerr: seerr, relays: relays) }
        known[key] = url
        return url
    }
}

/// A network's, a studio's, a genre's or a mood's page, as the Apple TV draws it: a top picture of
/// its newest titles under a badge that says whose page it is and how many titles the library has,
/// its rows, and All Titles from A to Z with letters. A network's list holds every title Seerr lists
/// for it when Seerr is connected. Pushed by `VisionRoute.network` and `VisionRoute.wayIn`.
struct VisionRowsPage: View {
    let subject: VisionRowsSubject
    let providerID: String
    @EnvironmentObject private var browse: BrowseStore
    @StateObject private var loader: VisionRowsPageLoader
    @State private var sort: LibrarySortOption
    @State private var jump: Int?

    init(subject: VisionRowsSubject, providerID: String) {
        self.subject = subject
        self.providerID = providerID
        _loader = StateObject(wrappedValue: VisionRowsPageLoader(subject: subject))
        _sort = State(initialValue: VisionLibraryModel.sort(for: subject.library(onServer: providerID)))
    }

    private var library: MediaLibrary { subject.library(onServer: providerID) }
    private var showsHero: Bool { (UserDefaults.standard.object(forKey: "showLibraryHero") as? Bool) ?? true }
    private var recentRows: Bool { (UserDefaults.standard.object(forKey: "showLibraryRecentRows") as? Bool) ?? true }
    private var hero: [MediaItem] { showsHero ? loader.hero : [] }
    private var jumpsByLetter: Bool {
        VisionLibraryModel.jumpsByLetter(sort: sort, filtered: false, collectionsView: false, letters: loader.letters)
    }

    var body: some View {
        Group {
            if loader.own == nil, let error = loader.error {
                VisionErrorView(title: "Couldn't Load", message: error) { await load() }
            } else if loader.own == nil {
                ProgressView()
            } else if loader.own == 0, loader.rows.isEmpty, loader.items?.isEmpty == true {
                ContentUnavailableView("No Titles", systemImage: "film.stack")
            } else {
                page
            }
        }
        .navigationTitle(subject.name)
        .toolbar { toolbar }
        .task(id: browse.watchStateRevision) { await load() }
        .onChange(of: sort) { _, new in
            VisionLibraryModel.setSort(new, for: library)
            Task { await loader.makeList(by: new) }
        }
        .onReceive(NotificationCenter.default.publisher(for: RemediaSeerr.changedNotification)) { _ in
            Task { await loader.limitsChanged(sort: sort) }
        }
    }

    private func load() async {
        await loader.load(server: browse.provider(for: providerID) as? JellyfinProvider, libraries: browse.sidebarLibraries,
                          watching: browse.continueWatching, sort: sort, revision: browse.watchStateRevision)
    }

    private var page: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    if hero.isEmpty {
                        badge.padding(.horizontal, VisionMetrics.pageMargin)
                    } else {
                        VisionHomeHero(items: hero)
                            .overlay(alignment: .topLeading) {
                                badge.padding(.leading, VisionMetrics.pageMargin + 32).padding(.top, 28).allowsHitTesting(false)
                            }
                    }
                    ForEach(VisionRowsPageModel.shown(loader.rows, of: subject, underAHero: !hero.isEmpty, recentRows: recentRows),
                            id: \.id) { row in
                        if VisionLibraryRow.isContinueWatching(id: row.id) {
                            VisionContinueRail(title: row.title, items: row.items)
                        } else {
                            VisionTitleRail(title: row.title, items: row.items)
                        }
                    }
                    Text("All Titles").font(.title2.bold())
                        .padding(.horizontal, VisionMetrics.pageMargin)
                        .accessibilityAddTraits(.isHeader)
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

    @ViewBuilder
    private var list: some View {
        if let items = loader.items {
            VisionLibraryGrid(slots: items.map(Optional.some), tile: .poster) { index in
                if loader.hasMore, index == items.count - 1 { Task { await loader.more() } }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(40)
        }
    }

    /// Whose page it is: the network's logo or the name, and how many titles the library has.
    private var badge: some View {
        HStack(spacing: 18) {
            if let logo = loader.logo {
                VisionLogoImage(url: logo).frame(maxWidth: 260, maxHeight: 53, alignment: .leading)
                    .accessibilityLabel(subject.name)
            } else {
                Text(subject.name).font(.largeTitle.bold())
            }
            if let own = loader.own {
                Rectangle().fill(.white.opacity(0.3)).frame(width: 2, height: 34)
                Text(VisionRowsPageModel.countLine(own: own, inAll: loader.inAll))
                    .font(.title3.weight(.medium)).foregroundStyle(.white.opacity(0.75))
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.5), radius: 8)
        .accessibilityElement(children: .combine)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem {
            if jumpsByLetter {
                Menu("Letter", systemImage: "textformat.abc") {
                    ForEach(VisionLibraryModel.letterEntries(loader.letters, descending: sort == .titleDesc), id: \.title) { entry in
                        Button(entry.title) { jump = entry.offset }
                    }
                }
            }
        }
        ToolbarItem {
            Menu("Sort", systemImage: "arrow.up.arrow.down") {
                Picker("Sort By", selection: $sort) {
                    ForEach(RemediaNetworkPage.sorts, id: \.self) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.inline)
            }
        }
    }
}

/// A logo, whole in its box.
private struct VisionLogoImage: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFit() } else { Color.clear }
        }
        .task(id: url) { image = await VisionArtworkCache.shared.image(for: url) }
    }
}
