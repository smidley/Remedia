// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  BrowseStore.swift
//  Remedia
//
//  What the browse screens show, for every signed-in server: Home, libraries and playlists, read
//  through MediaProviderRegistry. The counterpart of tvOS's ServerDataStore. The assembly lives
//  in RemediaCore (HomeFeed); this publishes it and runs the actions the menus offer.
//

import Combine
import Foundation

@MainActor
final class BrowseStore: ObservableObject {
    @Published private(set) var libraries: [MediaLibrary] = []
    /// Photo libraries across servers, for the sidebar; never in `libraries`.
    @Published private(set) var photoLibraries: [MediaLibrary] = []
    /// Home rows after Continue Watching: each server's Recently Added rows.
    @Published private(set) var shelves: [MediaHub] = []
    /// One row across every server: the same title on two servers is one card.
    @Published private(set) var continueWatching: [MediaItem] = []
    /// Each server's video playlists by provider id; only servers that have any.
    @Published private(set) var playlists: [String: [MediaPlaylist]] = [:]
    /// Favorites and playlist rows, for Home and the hero (`PersonalRows`).
    @Published var personalRows: [PersonalRow] = []
    /// Bumped when a Home or hero setting changes, so Home redraws from `UserDefaults`.
    @Published var homeSettingsRevision = 0
    @Published private(set) var isLoadingContent = false
    /// Other servers still to answer; a tab on one of their libraries waits for this.
    @Published private(set) var isLoadingOtherServers = false
    @Published private(set) var contentError: String?
    /// Bumped after a watched-state change so open grids and detail pages reload.
    @Published private(set) var watchStateRevision = 0
    /// Favorites changed here this session, so menus and hearts are right before lists refetch.
    @Published private(set) var favoriteOverrides: [MediaItemRef: Bool] = [:]
    /// Libraries the profile hid from the sidebar (`SidebarLibraryVisibility`).
    @Published var hiddenSidebarLibraries: Set<String> = SidebarLibraryVisibility.stored() {
        didSet {
            guard hiddenSidebarLibraries != oldValue else { return }
            loader.hiddenLibraries = hiddenSidebarLibraries
            loader.publish()
            reloadPersonalRows()
        }
    }
    /// Bumped on a server or profile switch; the tab stacks rebuild on it.
    @Published private(set) var sessionGeneration = 0
    /// Providers where the account may delete media; asked once per session.
    @Published private(set) var deletableProviders: Set<String> = []
    /// Providers where the account may save files for offline use; asked once per session.
    @Published private(set) var downloadableProviders: Set<String> = []
    private var downloadPermissions = DownloadPermissions()
    @Published private(set) var labels = ServerLabels([])
    /// Any server to browse: Home shows content, not the sign-in prompt.
    @Published private(set) var hasServers = false
    /// Servers whose last fetch failed, by provider id, with the error's message.
    @Published private(set) var failures: [String: String] = [:]

    /// Run after each refresh that reached a server (offline progress is sent here).
    var afterRefresh: (() async -> Void)?
    /// Home as the user last read it, kept on this device and drawn at a start, or a switch back to
    /// that user, while the server is read (`RemediaHomeKeeping`). Nil keeps none.
    var homeKeep: RemediaHomeKeeping<HomeFeed.Kept>?

    let registry = MediaProviderRegistry.shared
    private let loader = HomeFeedLoader()
    private let heroSources = HomeHeroSources()
    private var cwRows: [[MediaItem]] = []
    /// A merged card's copies on other servers, by the card's ref.
    private var cwCopies: [MediaItemRef: [MediaItem]] = [:]
    private var refreshGeneration = 0
    private var lastContentRefresh: Date?
    private var signature = ""
    private var checkedPermissions: Set<String> = []
    private var refreshBlocked: Set<String> = []
    private var logos: [MediaItemRef: URL] = [:]
    var cancellables = Set<AnyCancellable>()
    var personalTask: Task<Void, Never>?

    init() {
        loader.onChange = { [weak self] home in self?.apply(home) }
        loader.onServerRead = { [weak self] id, rows in
            guard let keep = self?.homeKeep, let provider = MediaProviderRegistry.shared.provider(for: id) else { return }
            keep.keep(HomeFeed.Kept(rows), readBy: id, accountID: provider.accountID)
        }
        loader.hiddenLibraries = hiddenSidebarLibraries
        loader.onSecondaryFinished = { [weak self] in
            self?.isLoadingOtherServers = false
            self?.reloadPersonalRows()
        }
        observeHomeSettings()
        ContinueWatchingRow.shared.fetchShowKeys = { providerID, showIDs in
            await MediaProviderRegistry.shared.provider(for: providerID)?.showIdentityKeys(for: showIDs) ?? [:]
        }
        ContinueWatchingRow.shared.$version.dropFirst()
            .sink { [weak self] _ in self?.mergeContinueWatching() }
            .store(in: &cancellables)
    }

    // MARK: - Providers

    /// Every signed-in server, in the order tabs, search and groups keep.
    var allProviders: [any MediaProvider] { registry.secondaryProviders }

    func provider(for providerID: String) -> (any MediaProvider)? { registry.provider(for: providerID) }

    func provider(for ref: MediaItemRef) throws -> any MediaProvider {
        guard let provider = registry.provider(for: ref.providerID) else { throw MediaProviderError.unreachable }
        return provider
    }

    var providerOrder: [String] { allProviders.map(\.id) }

    /// Every server a search asks.
    var searchProviders: [any MediaProvider] { allProviders }

    // MARK: - Content

    func refresh() async {
        let providers = allProviders
        labels = ServerLabels(providers: providers)
        hasServers = !providers.isEmpty
        guard !providers.isEmpty else { return clearContent() }
        refreshGeneration += 1
        let generation = refreshGeneration
        let current = providers.map(\.id).joined(separator: ",")
        if current != signature {
            signature = current
            resetForNewSession()
        }
        drawKept(of: providers.map(\.id).filter { loader.servers[$0] == nil })
        isLoadingContent = true
        defer { if generation == refreshGeneration { isLoadingContent = false } }
        isLoadingOtherServers = true
        do {
            try await loader.load(providers)
            guard generation == refreshGeneration else { return }
            reloadPersonalRows()
            contentError = nil
            lastContentRefresh = .now
        } catch let error where isCancellationError(error) {
            return
        } catch {
            guard generation == refreshGeneration else { return }
            contentError = error.localizedDescription
            return
        }
        Task {
            let lists = await playlistsOf(providers)
            guard generation == refreshGeneration else { return }
            applyPlaylists(lists)
        }
        await afterRefresh?()
        await loadPermissions(providers)
    }

    /// A server with nothing loaded is drawn at once from the copy this device kept of it.
    private func drawKept(of providerIDs: [String]) {
        homeKeep?.drawKept(of: providerIDs, rows: { $0.rowCount },
                           draw: { [weak self] kept, id in self?.loader.draw(kept.serverRows, for: id) ?? false },
                           undraw: { [weak self] id in self?.loader.undraw(id) },
                           line: { "Home: drawn from the copy kept on this device, \($0) rows, while the server is read" })
    }

    /// Foreground return: refetch only when Home is more than five minutes old.
    func refreshIfStale() async {
        guard let lastContentRefresh, Date.now.timeIntervalSince(lastContentRefresh) > 300 else { return }
        await refresh()
    }

    /// A server or profile switch: open pages belong to the old one, so the tab stacks reset.
    func contentSessionChanged() {
        favoriteOverrides = [:]
        hiddenSidebarLibraries = SidebarLibraryVisibility.stored()
        sessionGeneration += 1
    }

    /// Called after playback or a watched toggle: repaint open pages, then Home.
    func watchStateDidChange() async {
        watchStateRevision += 1
        await refresh()
    }

    func clearContent() {
        resetForNewSession()
        signature = ""
        libraries = []
        photoLibraries = []
        shelves = []
        continueWatching = []
        playlists = [:]
        personalRows = []
        hasServers = false
        labels = ServerLabels([])
        failures = [:]
        contentError = nil
        lastContentRefresh = nil
        isLoadingOtherServers = false
    }

    private func resetForNewSession() {
        favoriteOverrides = [:]
        // A switch of profile: the copy being read is the user before's.
        homeKeep?.stop()
        loader.reset()
        heroSources.reset()
        personalTask?.cancel()
        personalRows = []
        cwRows = []
        cwCopies = [:]
        logos = [:]
        checkedPermissions = []
        downloadPermissions.reset()
        downloadableProviders = []
        deletableProviders = []
        refreshBlocked = []
        libraries = []
        photoLibraries = []
        shelves = []
        continueWatching = []
        failures = [:]
    }

    private func apply(_ home: HomeFeed.Assembled) {
        failures = home.failures
        libraries = home.libraries
        photoLibraries = RemediaScope.listed(home.photoLibraries)
        shelves = home.shelves
        cwRows = home.continueWatching
        mergeContinueWatching()
    }

    /// Re-merges the servers' rows; runs again when show identities arrive.
    private func mergeContinueWatching() {
        let cards = HomeFeed.continueWatchingCards(cwRows)
        cwCopies = Dictionary(cards.filter { !$0.others.isEmpty }.map { ($0.item.ref, $0.others) }, uniquingKeysWith: { first, _ in first })
        continueWatching = cards.map(\.item)
    }

    struct FailedServer: Identifiable {
        let id: String
        let name: String
        let message: String
    }

    /// The servers that failed, in server order, for the banners that name them.
    var failedServers: [FailedServer] {
        let order = providerOrder
        return failures.keys.sorted { (order.firstIndex(of: $0) ?? .max) < (order.firstIndex(of: $1) ?? .max) }.map { id in
            FailedServer(id: id, name: registry.provider(for: id)?.displayName
                         ?? MediaProviderKind(providerID: id)?.displayName ?? id, message: failures[id] ?? "")
        }
    }

    /// Continue Watching as a row with no key: a merged row has no one server to page from.
    var continueWatchingHub: MediaHub? {
        continueWatching.isEmpty ? nil : MediaHub(id: Self.continueWatchingID, providerID: "",
                                                  title: String(localized: "Continue Watching"), style: .shelf, items: continueWatching)
    }

    static let continueWatchingID = "continueWatching"

    // MARK: - Playlists

    private func playlistsOf(_ providers: [any MediaProvider]) async -> [String: [MediaPlaylist]?] {
        await withTaskGroup(of: (String, [MediaPlaylist]?).self) { group in
            for provider in providers where provider.supportsPlaylists {
                group.addTask { (provider.id, try? await provider.videoPlaylists()) }
            }
            var found: [String: [MediaPlaylist]?] = [:]
            for await (id, lists) in group { found[id] = .some(lists) }
            return found
        }
    }

    /// Nil keeps the server's last answer.
    private func applyPlaylists(_ answers: [String: [MediaPlaylist]?]) {
        let present = Set(allProviders.map(\.id))
        playlists = playlists.filter { present.contains($0.key) }
        for case let (id, lists?) in answers { playlists[id] = lists.isEmpty ? nil : lists }
    }

    /// After a playlist edit: the Library rows and sidebar tabs follow the new lists.
    func refreshPlaylists() async {
        applyPlaylists(await playlistsOf(allProviders))
        reloadPersonalRows()
    }

    func playlists(providerID: String) -> [MediaPlaylist] { playlists[providerID] ?? [] }

    // MARK: - Permissions

    /// Asks each provider not yet asked this session whether the account may delete or refresh there.
    private func loadPermissions(_ providers: [any MediaProvider]) async {
        for provider in providers where !checkedPermissions.contains(provider.id) {
            checkedPermissions.insert(provider.id)
            if await provider.canDeleteMedia() { deletableProviders.insert(provider.id) }
            if await !provider.canRefreshMetadata() { refreshBlocked.insert(provider.id) }
        }
        // Download is asked until a server answers, so one failed read never hides it for the session.
        var asked = downloadPermissions
        await asked.ask(providers)
        downloadPermissions = asked
        if asked.allowed != downloadableProviders { downloadableProviders = asked.allowed }
    }

    /// Whether the item can be downloaded: its server's account may.
    func canDownload(_ item: MediaItem) -> Bool {
        IOSDownloadGate.canDownload(item.ref) && downloadableProviders.contains(item.ref.providerID)
    }

    func canDelete(_ item: MediaItem) -> Bool {
        item.kind.isTitle && deletableProviders.contains(item.ref.providerID)
    }

    /// Refresh stays offered until a server says this account may not.
    func canRefreshMetadata(_ item: MediaItem) -> Bool {
        item.kind.isTitle && !refreshBlocked.contains(item.ref.providerID)
    }

    // MARK: - Actions on items

    /// Marks a show or season as a whole, like any client; a merged card reaches its other copies too.
    func setWatched(_ watched: Bool, for item: MediaItem) async throws {
        try await WatchStateRouting.setPlayed(watched, item: item, copies: cwCopies[item.ref] ?? [],
                                              provider: { MediaProviderRegistry.shared.provider(for: $0) })
        await watchStateDidChange()
    }

    /// Offered on a Continue Watching card whose server can drop it.
    func canRemoveFromContinueWatching(_ item: MediaItem) -> Bool {
        continueWatching.contains { $0.ref == item.ref } && registry.provider(for: item.ref.providerID)?.canRemoveFromContinueWatching(item) == true
    }

    /// Drops the card; a merged card's other copies go with it, or the row brings it back.
    func removeFromContinueWatching(_ item: MediaItem) async throws {
        try await provider(for: item.ref).removeFromContinueWatching(item)
        for copy in cwCopies[item.ref] ?? [] { try? await registry.provider(for: copy.ref.providerID)?.removeFromContinueWatching(copy) }
        await watchStateDidChange()
    }

    func refreshMetadata(_ item: MediaItem) async throws {
        try await provider(for: item.ref).refreshMetadata(item.ref)
        await watchStateDidChange()
    }

    func delete(_ item: MediaItem) async throws {
        try await provider(for: item.ref).deleteMedia(item.ref)
        await watchStateDidChange()
    }

    func deleteConfirmation(for item: MediaItem) async -> String {
        guard let provider = registry.provider(for: item.ref.providerID) else { return "" }
        return await provider.deleteConfirmation(for: item)
    }

    /// The item's favorite state, as changed here or as its list said.
    func isFavorite(_ item: MediaItem) -> Bool {
        favoriteOverrides[item.ref] ?? item.userState.isFavorite
    }

    func setFavorite(_ on: Bool, item: MediaItem) async throws {
        try await FavoritesFeed.set(on, for: item)
        favoriteOverrides[item.ref] = on
        await watchStateDidChange()
    }

    // MARK: - Hero

    func trendingHeroItems() async -> [MediaItem] {
        await heroSources.trending(providers: allProviders).filter(isShownOnHome)
    }

    /// False for an item from a hidden library; an item that names no library stays.
    func isShownOnHome(_ item: MediaItem) -> Bool {
        guard let libraryID = item.libraryID else { return true }
        return !hiddenSidebarLibraries.contains(SidebarLibraryVisibility.key(providerID: item.ref.providerID, libraryID: libraryID))
    }

    // MARK: - Artwork

    /// Which artwork a call site wants. `.thumb` on an episode is a 16:9 still, while `.poster` on the
    /// same episode is its show's 2:3 poster; the wrong one letterboxes or crops every tile in a rail.
    enum ArtworkKind {
        /// 2:3 tile art. Episodes resolve to the show poster (tvOS `PosterCell`).
        case poster
        /// The item's own image. 16:9 for episodes, square for music.
        case thumb
        /// Wide background art.
        case backdrop
    }

    func artworkURL(for item: MediaItem, kind: ArtworkKind = .thumb, width: Int = 900, height: Int = 1350) -> URL? {
        let url: URL? = switch kind {
        case .poster: item.grandparentArtwork?.poster ?? item.artwork.poster ?? item.parentArtwork?.poster
        case .thumb: item.artwork.thumbnail ?? item.artwork.poster
        case .backdrop: item.kind == .episode
            ? (item.grandparentArtwork?.backdrop ?? item.artwork.backdrop ?? item.artwork.thumbnail)
            : (item.artwork.backdrop ?? item.artwork.thumbnail)
        }
        return imageURL(url, providerID: item.ref.providerID, width: width, height: height)
    }

    /// `url` resized by its server at the given pixel size. A server no longer signed in leaves it as is.
    func imageURL(_ url: URL?, providerID: String, width: Int, height: Int) -> URL? {
        guard let url else { return nil }
        return registry.provider(for: providerID)?.imageURL(url, width: width, height: height) ?? url
    }

    /// Episodes and seasons take their show's logo, which list responses omit; the provider finds
    /// and remembers it. Kept here too so a view can draw it on its first frame.
    func logoURL(for item: MediaItem) async -> URL? {
        guard let provider = registry.provider(for: item.ref.providerID) else { return item.artwork.logo }
        let url = await provider.logoURL(for: item)
        if let url { logos[item.logoOwner] = url }
        return url
    }

    /// The logo if `logoURL(for:)` already resolved it.
    func cachedLogoURL(for item: MediaItem) -> URL? { logos[item.logoOwner] }

    /// Resolves logos and downloads them with the art, in row order, four at a time, so cards
    /// scrolled into view are already complete. Each `art` must be the URL the card itself requests.
    func prefetchArtwork(_ jobs: [(item: MediaItem, art: URL?)]) async {
        let prefetch = ClientHost.prefetchImage
        await withTaskGroup(of: Void.self) { group in
            for (index, job) in jobs.enumerated() {
                if Task.isCancelled { break }
                if index >= 4 { await group.next() }
                group.addTask {
                    if let logo = await self.logoURL(for: job.item) { await prefetch(logo) }
                    if let art = job.art { await prefetch(art) }
                }
            }
        }
    }
}
