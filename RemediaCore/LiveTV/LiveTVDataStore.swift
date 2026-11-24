// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  LiveTVDataStore.swift
//  Remedia
//
//  Central state management for Live TV channels and EPG across all sources
//

import Foundation
import Combine
import CryptoKit

@MainActor
class LiveTVDataStore: ObservableObject {
    static let shared = LiveTVDataStore()

    // MARK: - Published State

    /// All channels from all sources, merged and sorted
    @Published var channels: [UnifiedChannel] = []

    /// Current EPG data (channelId -> programs)
    @Published var epg: [String: [UnifiedProgram]] = [:] {
        // Remedia: each write is counted, so whoever made something of the guide can tell whether it
        // is still of the guide (the Guide's rows; a merge made off the main thread).
        didSet { remediaEPGWrites &+= 1; rememberEventSlots() }
    }
    private(set) var remediaEPGWrites = 0
    // Remedia: what a guide update's write brought, for the event-slot scan to look through.
    private var remediaArriving: [String: [UnifiedProgram]]?

    /// Channels whose guide has carried an event slot (a pregame block or "No
    /// game scheduled"), so a guide gap on one means no game is on. Kept
    /// because midweek the loaded window holds no such block.
    private(set) var eventSlotIds: Set<String> = []

    /// End of the currently loaded EPG window. `fillGuide` moves it out to
    /// `epgMaxHoursAhead` after each `loadEPG`. nil until the first load completes.
    @Published private(set) var epgLoadedThrough: Date?

    /// How far ahead the guide fills, 8 days. Providers with less just return
    /// nothing past their end.
    nonisolated static let epgMaxHoursAhead = 192
    /// How far the launch preload fills, until a Live TV screen first appears.
    nonisolated static let epgLaunchHoursAhead = 24
    var liveTVScreenSeen = false  // Remedia: not private, so a test can say no Live TV screen is seen yet.

    /// The fill ceiling in hours ahead of now.
    nonisolated static func fillHorizonHours(liveTVScreenSeen: Bool) -> Int {
        liveTVScreenSeen ? epgMaxHoursAhead : epgLaunchHoursAhead
    }
    /// Hours per background fill request.
    private static let fillChunkHours = 12
    private var fillTask: Task<Void, Never>?
    private var keepFreshTask: Task<Void, Never>?
    /// VOD players currently up. While any is, the half-day fill holds: the far-off guide is not
    /// needed behind a film, and filling it then cost the player network and main-actor time. A
    /// count, not a flag, so a player that disappears after the next one started does not resume
    /// the fill under it.
    private var playersHoldingGuideFill = 0
    /// Remedia: Live TV pages and players up now. Each appear is matched by one disappear.
    var remediaLiveScreens = 0
    /// Last full `loadEPG`. Past 6 hours a refresh reloads every day, not
    /// just the next hours, so far-off schedule changes show up too.
    private var lastFullEPGLoad: Date?

    /// Channels played lately, newest first: What's On's Recently Watched row.
    @Published private(set) var recentChannelIds: [String] = []

    /// What For You learns from, oldest first. See `LiveSuggestions`.
    private(set) var viewings: [LiveViewing] = []

    /// The Live TV setting that turns For You and its learning on and off.
    static let suggestionsKey = "liveTVSuggestions"
    var suggestionsEnabled: Bool { userDefaults.object(forKey: Self.suggestionsKey) as? Bool ?? true }

    /// Channels favorited in the app, from any source, in the viewer's order.
    @Published private(set) var favoriteIds: [String] = [] {
        didSet {
            if !isLoadingFavorites { saveFavorites() }
        }
    }

    /// Reading the saved lists must not write them: an empty default would look like a choice to iCloud.
    private var isLoadingFavorites = false

    /// Source favorites (a server's own favorite channels) removed here. Hidden
    /// here only; the source's own list is left alone.
    @Published private(set) var unfavoritedIds: Set<String> = [] {
        didSet {
            guard !isLoadingFavorites else { return }
            userDefaults.set(unfavoritedIds.sorted(), forKey: unfavoritedKey)
        }
    }

    /// Loading states
    @Published var isLoadingChannels = false
    @Published var isLoadingEPG = false

    /// Error states
    @Published var channelsError: String?
    /// Per-source EPG failures. Populated after a `loadEPG` run that had at
    /// least one provider throw. Used by the Live TV guide to surface a
    /// user-readable "EPG unavailable" banner so users can tell that an empty
    /// guide is caused by a third-party / configuration problem rather than
    /// by the app itself.
    @Published var epgIssues: [EPGFetchIssue] = []

    /// Active provider configurations
    @Published private(set) var sources: [LiveTVSourceInfo] = []


    // MARK: - Private Properties

    private var providers: [String: any LiveTVProvider] = [:] {
        // Remedia: the logins of the sources in use are kept out of every log (`RemediaLogSecrets`).
        didSet { providersGeneration += 1; RemediaLogSecrets.shared.learn(from: providers.values) }
    }
    /// Bumped when the source set changes. A load started for an older set is
    /// cancelled; one for the current set is waited on (see `loadChannels`).
    private var providersGeneration = 0
    /// IPTV sources kept from a restricted profile; still saved, back on an unrestricted one.
    private var withheldIPTVProviders: [String: any LiveTVProvider] = [:]

    /// Remedia: the sources a form is saving (`RemediaSourceEdit.saving`), by id: from its check until its add has
    /// landed, the channels and the guide have loaded and the source it was has given way. While a source is here,
    /// no add counts its name as taken, and an add under its own id with no sign-in keeps the key it has. Empty on
    /// iPhone and Mac, where nothing changes a source.
    var remediaChanging: Set<String> = []

    /// Remedia: whether the last load or refresh of the channels brought none: every source failed, or answered
    /// with no channel. The guide's check used to stop there by finding the list empty. A source that failed
    /// keeps its channels now (`remediaStillHere`), so a full load of the guide asks this (`loadEPG`).
    /// An answer that brought none leaves it as it was while the store holds channels of a source that answer
    /// says nothing of: one added since the sources were asked, or a server's own Live TV set again.
    private var remediaLoadBroughtNone = false

    /// Remedia: the sources that failed in the last load or refresh of the channels. The Guide of one source says
    /// that its load failed only when that source is among them (`RemediaGuideFailed`).
    private(set) var remediaFailed: Set<String> = []

    private var channelLoad: (task: Task<Void, Never>, generation: Int)?
    private var epgLoad: (task: Task<Void, Never>, generation: Int, channelCount: Int, window: DateInterval)?
    private var backgroundPreloadTask: Task<Void, Never>?

    // MARK: - Freshness tracking

    /// When the channel list and the EPG grid were last successfully loaded.
    /// nil until the first successful load. These drive `refreshIfStale`, the
    /// single entry point every surface uses to decide whether the guide it is
    /// about to show is still trustworthy.
    private(set) var lastChannelsLoad: Date?
    private(set) var lastEPGLoad: Date?

    /// How old the guide may get before a visit re-fetches it. `nonisolated`
    /// because it is a default argument below, and default arguments are
    /// evaluated in the caller's context, so reaching a @MainActor constant
    /// from there is an error under the Swift 6 language mode.
    nonisolated static let defaultMaxAge: TimeInterval = 30 * 60

    /// EPG window a staleness refresh fetches. Matches the guide's own
    /// initial window (EPGTheme.initialGuideHours); `fillGuide` does the rest.
    static let refreshWindowHours = 6

    /// Guards `refreshIfStale` so several surfaces appearing at once (the tab
    /// switching in while a foreground notification lands) run ONE refresh.
    private var staleRefreshTask: Task<Void, Never>?

    let userDefaults = UserDefaults.standard
    private let favoritesKey = "liveTVFavoriteChannelIds"
    private let unfavoritedKey = "liveTVUnfavoritedChannelIds"
    private let recentsKey = "liveTVRecentChannelIds"
    private let eventSlotsKey = "liveTVEventSlotChannelIds"
    private let viewingsKey = "liveTVViewings"
    let sourcesKey = "liveTVSourceConfigurations"

    // MARK: - Source Configuration (Persistable)

    struct SourceConfiguration: Codable {
        var id: String
        let type: String  // "dispatcharr", "m3u", "xtream", "tvheadend"
        let name: String
        let baseURL: String?
        /// Kept in the Keychain (`playlistURLKey`); here only if the Keychain refused it.
        var m3uURL: String?
        var epgURL: String?
        var apiToken: String?

        /// Dispatcharr channel profile, nil for every channel. Optional so that
        /// source configurations written before this field existed still decode:
        /// a missing key leaves it nil, which is the previous all-channels
        /// behavior.
        var channelProfile: String?
        /// Xtream Codes or Tvheadend account name. Its password is in the Keychain (`apiTokenKey`).
        var username: String?
        /// Tvheadend: whether the login may record, nil when unknown.
        var canRecord: Bool?

        init(id: String, type: String, name: String, baseURL: String?, m3uURL: String?,
             epgURL: String?, apiToken: String?, channelProfile: String? = nil, username: String? = nil,
             canRecord: Bool? = nil) {
            self.username = username
            self.canRecord = canRecord
            self.id = id
            self.type = type
            self.name = name
            self.baseURL = baseURL
            self.m3uURL = m3uURL
            self.epgURL = epgURL
            self.apiToken = apiToken
            self.channelProfile = channelProfile
        }
    }

    // MARK: - Source Info

    struct LiveTVSourceInfo: Identifiable, Sendable {
        let id: String
        let sourceType: LiveTVSourceType
        let displayName: String
        let channelCount: Int
        let isConnected: Bool
        let lastSync: Date?

        /// Dispatcharr channel profile scoping this source, nil for all channels.
        /// Shown read-only on the source detail page so a user can tell at a
        /// glance why they are seeing a subset of their channels.
        var channelProfile: String?
    }

    // MARK: - EPG Errors

    /// A user-facing description of a single failed EPG fetch. Produced from
    /// the thrown error in `loadEPG` so the Live TV guide view can distinguish
    /// "third-party EPG server is down" from "the app is broken".
    struct EPGFetchIssue: Identifiable, Equatable, Sendable {
        let id = UUID()
        let sourceId: String
        let sourceName: String
        let reason: String
    }

    // MARK: - Computed Properties

    /// Check if any Live TV source is configured
    var hasConfiguredSources: Bool {
        !providers.isEmpty
    }

    // MARK: - Initialization

    private init() {
        secureSavedM3USources()
        loadFavorites()
        recentChannelIds = userDefaults.stringArray(forKey: recentsKey) ?? []
        eventSlotIds = Set(userDefaults.stringArray(forKey: eventSlotsKey) ?? [])
        viewings = userDefaults.data(forKey: viewingsKey)
            .flatMap { try? JSONDecoder().decode([LiveViewing].self, from: $0) } ?? []
        loadSavedSources()
        observeAppLifecycle()
    }

    // MARK: - Freshness / refresh

    /// True when the guide on screen can't be trusted: fetched more than `maxAge`
    /// ago, or the loaded EPG window no longer reaches now (after a long sleep the
    /// grid renders empty with `epg` non-empty). An empty store is always stale.
    func isStale(maxAge: TimeInterval = defaultMaxAge, now: Date = Date()) -> Bool {
        if channels.isEmpty || epg.isEmpty { return true }
        guard let lastEPGLoad, let lastChannelsLoad else { return true }
        if now.timeIntervalSince(lastEPGLoad) > maxAge { return true }
        if now.timeIntervalSince(lastChannelsLoad) > maxAge { return true }
        if let through = epgLoadedThrough, through <= now { return true }
        return false
    }

    /// Re-fetches channels and EPG when `isStale`; cheap to call on every arrival
    /// and foreground. Concurrent callers share one refresh, because two
    /// overlapping EPG fetches cancel each other through `epgLoad`.
    func refreshIfStale(maxAge: TimeInterval = defaultMaxAge) async {
        guard !providers.isEmpty else { return }
        if let staleRefreshTask {
            await staleRefreshTask.value
            return
        }
        guard isStale(maxAge: maxAge) else { return }

        let task = Task { [weak self] in
            guard let self else { return }
            // Channels first: the EPG fetch is keyed by the channel list, so
            // a source whose line-up changed needs the new list in hand.
            let count = self.channels.count
            await self.loadChannels()
            guard !self.channels.isEmpty else { return }
            let now = Date()
            let near = now.addingTimeInterval(Double(Self.refreshWindowHours) * 3600)
            if self.epg.isEmpty || self.channels.count != count || (self.epgLoadedThrough ?? now) <= near
                || now.timeIntervalSince(self.lastFullEPGLoad ?? .distantPast) > 6 * 3600 {
                await self.loadEPG(startDate: now, hours: Self.refreshWindowHours)
            } else if await self.mergeEPG(from: now, to: near) {
                // The far days stay; only the next hours are re-read for changes.
                self.lastEPGLoad = Date()
            }
        }
        staleRefreshTask = task
        await task.value
        staleRefreshTask = nil
    }

    /// Re-checks the guide every 10 minutes while Live TV is on screen, so a guide
    /// left on screen (or behind the live player) keeps moving forward.
    private func keepGuideFresh() {
        guard keepFreshTask == nil else { return }
        keepFreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.defaultMaxAge / 3))
                await self?.remediaKeepFresh()  // Remedia: only while Live TV is on screen.
            }
        }
    }

    /// Remedia: the loop's tick. It does its work only while a Live TV page or player is up and the app
    /// is in front: off Live TV it cost the network, the source and the main thread every
    /// half hour. An arrival on Live TV refreshes a stale guide by itself (`LiveTVContainerView`).
    func remediaKeepFresh(maxAge: TimeInterval = defaultMaxAge) async {
        guard remediaLiveScreens > 0, HostPlatform.isForeground() else { return }
        await refreshIfStale(maxAge: maxAge)
        fillGuide()
    }

    /// Remedia: the app came back to the front. Off Live TV the next arrival refreshes the guide.
    func remediaCameBack(maxAge: TimeInterval = defaultMaxAge) async {
        guard remediaLiveScreens > 0 else { return }
        await refreshIfStale(maxAge: maxAge)
    }

    /// Remedia: a Live TV page or player came on screen, or left it.
    func remediaLiveScreen(_ up: Bool) {
        remediaLiveScreens = max(remediaLiveScreens + (up ? 1 : -1), 0)
    }

    /// Pulls the rest of the guide in half-day requests after the first
    /// window paints. Stops at the ceiling or on a failure; the next refresh
    /// starts it again.
    private func fillGuide() {
        guard fillTask == nil, !epg.isEmpty, playersHoldingGuideFill == 0 else { return }
        fillTask = Task { [weak self] in
            while !Task.isCancelled, await self?.extendEPG() == true {}
            // A cancelled fill was already replaced by `loadEPG`, or paused for playback.
            if !Task.isCancelled { self?.fillTask = nil }
        }
    }

    /// Holds the half-day fill while a VOD title plays and picks it up where it stopped once the last
    /// player is gone. The near-term refresh keeps running, so a guide behind the player still moves
    /// forward. Each `beginPlaybackGuideHold` is matched by one `endPlaybackGuideHold`.
    func beginPlaybackGuideHold() {
        playersHoldingGuideFill += 1
        fillTask?.cancel()
        fillTask = nil
    }

    func endPlaybackGuideHold() {
        guard playersHoldingGuideFill > 0 else { return }
        playersHoldingGuideFill -= 1
        if playersHoldingGuideFill == 0 { fillGuide() }
    }

    /// Refresh the guide when the app returns to the foreground. tvOS suspends
    /// for long stretches, so this is the most common way the grid goes stale.
    private func observeAppLifecycle() {
        NotificationCenter.default.addObserver(
            forName: HostPlatform.willEnterForeground,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.remediaCameBack()  // Remedia: only while Live TV is on screen.
            }
        }
    }

    // MARK: - Source Management

    /// Add a Dispatcharr source
    func addDispatcharrSource(baseURL: URL, name: String, apiToken: String? = nil,
                              channelProfile: String? = nil) async {
        let sourceId = "dispatcharr:\(baseURL.absoluteString)"
        let provider = IPTVProvider(
            dispatcharrURL: baseURL,
            sourceId: sourceId,
            displayName: name,
            // Remedia: a source that is being changed, saved with no sign-in, keeps the key it has. The app never
            // kept the password, so its form has none to show.
            apiToken: apiToken ?? (remediaChanging.contains(sourceId) ? (providers[sourceId] as? IPTVProvider)?.apiToken : nil),
            channelProfile: channelProfile
        )
        providers[sourceId] = provider
        saveSources()
        await updateSourceInfo()
    }

    /// Add a generic M3U source
    func addM3USource(m3uURL: URL, epgURL: URL?, name: String) async {
        let sourceId = Self.m3uSourceId(for: m3uURL)
        let provider = IPTVProvider(
            m3uURL: m3uURL,
            epgURL: epgURL,
            sourceId: sourceId,
            displayName: uniqueName(name, replacing: sourceId)
        )
        providers[sourceId] = provider
        saveSources()
        await updateSourceInfo()
    }

    /// A second source with a taken name becomes "IPTV 2", so the two stay apart in lists.
    private func uniqueName(_ name: String, replacing id: String) -> String {
        // Remedia: a source that is being changed gives its name to what is saved in its place.
        let taken = Set(providers.filter { $0.key != id && !remediaChanging.contains($0.key) }.map(\.value.displayName))
        var candidate = name
        var n = 2
        while taken.contains(candidate) { candidate = "\(name) \(n)"; n += 1 }
        return candidate
    }

    /// Add an Xtream Codes source. Re-adding the same login replaces it.
    func addXtreamSource(account: XtreamAccount, name: String) async {
        let sourceId = Self.xtreamSourceId(for: account)
        providers[sourceId] = IPTVProvider(xtream: account, sourceId: sourceId, displayName: uniqueName(name, replacing: sourceId))
        saveSources()
        await updateSourceInfo()
    }

    /// Add a Tvheadend source. Re-adding the same login replaces it.
    func addTvheadendSource(account: TvheadendAccount, name: String, canRecord: Bool? = nil) async {
        let sourceId = Self.tvheadendSourceId(for: account)
        providers[sourceId] = IPTVProvider(tvheadend: account, sourceId: sourceId, displayName: name, canRecord: canRecord)
        saveSources()
        await updateSourceInfo()
    }

    /// From a hash of the server and username, so neither ends up in channel ids.
    /// Anonymous and signed-in sources on one server stay apart.
    static func tvheadendSourceId(for account: TvheadendAccount) -> String {
        let key = account.server.absoluteString.lowercased() + "\n" + (account.username ?? "")
        return "tvheadend:" + SHA256.hash(data: Data(key.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// From a hash of the server and username, so neither ends up in channel ids.
    static func xtreamSourceId(for account: XtreamAccount) -> String {
        let key = account.server.absoluteString.lowercased() + "\n" + account.username
        return "xtream:" + SHA256.hash(data: Data(key.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    #if DEBUG
    /// DEBUG launch hooks: a source for this run only, never saved.
    func debugAddTransientSource(_ provider: any LiveTVProvider) {
        providers[provider.sourceId] = provider
    }
    #endif

    /// Whether a source with this id is in use.
    func hasSource(id: String) -> Bool { providers[id] != nil }

    // Remedia: whether this source is kept from whoever is watching, a profile held to limits. It is still saved.
    func remediaIsWithheld(id: String) -> Bool { withheldIPTVProviders[id] != nil }

    /// Installs the source that follows a signed-in server (its own Live TV) in place of
    /// any of `type`, or just removes them. Never saved.
    func setServerSource(_ provider: (any LiveTVProvider)?, of type: LiveTVSourceType) {
        let stale = Set(providers.filter { $0.value.sourceType == type }.keys)
        guard provider != nil || !stale.isEmpty else { return }
        dropSources(stale)
        if let provider { providers[provider.sourceId] = provider }
        reloadSources()
    }

    /// Removes a source here. Without a scope, other devices keep it and it stays out of this one.
    func removeSource(id: String, scope: SignOutScope? = nil) async {
        // Remedia: a source kept from whoever is watching is not theirs to remove, here or on every device.
        // A removal another device asked for does not come this way (`removeSourceLocally`).
        guard !remediaIsWithheld(id: id) else { return }
        // First: the local removal ends in network probes, and a sync that runs before this is recorded would bring the source back.
        CloudSync.shared.signedOut(accountID: Self.syncID(forSource: id), identity: nil, scope: scope ?? .thisDevice)
        await removeSourceLocally(id: id)
    }

    /// Removes a source without telling iCloud (another device removed it).
    func removeSourceLocally(id: String) async {
        withheldIPTVProviders.removeValue(forKey: id)
        KeychainHelper.delete(Self.apiTokenKey(sourceId: id))
        KeychainHelper.delete(Self.playlistURLKey(sourceId: id))
        KeychainHelper.delete(Self.guideURLKey(sourceId: id))
        dropSources([id])
        saveSources()
        // Remedia: the list lets go of the source here. Before, this ended in a check of the sources that stay, a
        // request to each of them, and until the last had answered the list still held this one: a playlist
        // link can leave that request unanswered for a minute. What the last check found of the others stands.
        sources.removeAll { $0.id == id }
    }

    /// Remedia: a source saved under another address (`RemediaSourceEdit`) is still that source to its user. Its
    /// channels keep their place among the favourites, the recent channels, the event slots and what For You
    /// learnt, under the id the source has now. Asked before the old source is removed: its kind is read from it.
    func remediaMoveChannels(ofSource old: String, to new: String) {
        guard let type = providers[old]?.sourceType else { return }
        func start(_ source: String) -> String { UnifiedChannel.makeId(sourceType: type, sourceId: source, channelId: "") }
        // A place is a source's by the start of its id, and a Dispatcharr source's id is its address: one named
        // with no port is the start of another on the same host named with one, which the address this source is
        // saved under now can be too. A place that begins with the id of such a source that is there is that
        // source's, and stays. (`renameChannels` goes by the start alone, which is right for the ids it
        // renames.)
        // ponytail: only the sources that are there are asked. Places left by a removed server at such a longer
        // address move too, so that server, added again, would not find them.
        let (from, to) = (start(old), start(new))
        let longer = providers.keys.filter { $0.hasPrefix(old + ":") }.map(start)
        func moved(_ id: String) -> String {
            id.hasPrefix(from) && !longer.contains(where: id.hasPrefix) ? to + id.dropFirst(from.count) : id
        }
        // A list the move leaves as it is, is not written, and one that was never saved is not made.
        for key in [favoritesKey, unfavoritedKey, recentsKey, eventSlotsKey] {
            if let ids = userDefaults.stringArray(forKey: key), ids.map(moved) != ids { userDefaults.set(ids.map(moved), forKey: key) }
        }
        if let seen = userDefaults.data(forKey: viewingsKey).flatMap({ try? JSONDecoder().decode([LiveViewing].self, from: $0) }),
           seen.contains(where: { moved($0.channelId) != $0.channelId }),
           let data = try? JSONEncoder().encode(seen.map {
               LiveViewing(channelId: moved($0.channelId), at: $0.at, title: $0.title, labels: $0.labels, genre: $0.genre)
           }) {
            userDefaults.set(data, forKey: viewingsKey)
        }
        // Read again as `init` reads them, so what is in use is what is saved. A channel the new id already held a
        // place for (a source was at that address before, and a removed source's places are kept) is listed once.
        loadFavorites()
        let favourites = NSOrderedSet(array: favoriteIds).array as? [String] ?? favoriteIds
        if favourites != favoriteIds { favoriteIds = favourites }
        let recents = userDefaults.stringArray(forKey: recentsKey) ?? []
        recentChannelIds = NSOrderedSet(array: recents).array as? [String] ?? recents
        if recentChannelIds != recents { userDefaults.set(recentChannelIds, forKey: recentsKey) }
        eventSlotIds = Set(userDefaults.stringArray(forKey: eventSlotsKey) ?? [])
        viewings = userDefaults.data(forKey: viewingsKey)
            .flatMap { try? JSONDecoder().decode([LiveViewing].self, from: $0) } ?? []
    }

    /// Takes these sources' providers, channels and guide out of use.
    private func dropSources(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        for id in ids { providers.removeValue(forKey: id) }
        // Collected before the channels go, or there is nothing left to purge.
        let removed = Set(channels.lazy.filter { ids.contains($0.sourceId) }.map(\.id))
        channels.removeAll { ids.contains($0.sourceId) }
        if epg.keys.contains(where: removed.contains) {
            epg = epg.filter { !removed.contains($0.key) }
        }
        // Remedia: nor is a source that is gone still named on the Guide's banner ("Guide data unavailable"). The
        // banner is what the last load of the guide found, and that stood until the next full load, hours on.
        if epgIssues.contains(where: { ids.contains($0.sourceId) }) { epgIssues.removeAll { ids.contains($0.sourceId) } }
    }

    private func reloadSources() {
        listSources()
        Task {
            await loadChannels()
            await loadEPG()
        }
    }

    // MARK: - Source Persistence

    /// Load saved source configurations and recreate providers
    private func loadSavedSources() {
        guard let data = userDefaults.data(forKey: sourcesKey),
              var configs = try? JSONDecoder().decode([SourceConfiguration].self, from: data) else {
            print("📺 LiveTVDataStore: No saved sources found")
            return
        }
        if Self.moveAPITokensToKeychain(&configs), let data = try? JSONEncoder().encode(configs) {
            userDefaults.set(data, forKey: sourcesKey)
        }

        for config in configs {
            switch config.type {
            case "dispatcharr":
                if let urlString = config.baseURL, let url = URL(string: urlString) {
                    let provider = IPTVProvider(
                        dispatcharrURL: url,
                        sourceId: config.id,
                        displayName: config.name,
                        apiToken: KeychainHelper.get(Self.apiTokenKey(sourceId: config.id)) ?? config.apiToken,
                        channelProfile: config.channelProfile
                    )
                    providers[config.id] = provider
                }

            case "m3u":
                if let m3uString = KeychainHelper.get(Self.playlistURLKey(sourceId: config.id)) ?? config.m3uURL,
                   let m3uURL = URL(string: m3uString) {
                    let epgURL = (KeychainHelper.get(Self.guideURLKey(sourceId: config.id)) ?? config.epgURL)
                        .flatMap { URL(string: $0) }
                    let provider = IPTVProvider(
                        m3uURL: m3uURL,
                        epgURL: epgURL,
                        sourceId: config.id,
                        displayName: config.name
                    )
                    providers[config.id] = provider
                }

            case "xtream":
                if let server = config.baseURL.flatMap(URL.init(string:)), let username = config.username,
                   let password = KeychainHelper.get(Self.apiTokenKey(sourceId: config.id)) ?? config.apiToken {
                    providers[config.id] = IPTVProvider(
                        xtream: XtreamAccount(server: server, username: username, password: password),
                        sourceId: config.id, displayName: config.name)
                }

            case "tvheadend":
                if let server = config.baseURL.flatMap(URL.init(string:)) {
                    let password = config.username.flatMap { _ in
                        KeychainHelper.get(Self.apiTokenKey(sourceId: config.id)) ?? config.apiToken
                    }
                    providers[config.id] = IPTVProvider(
                        tvheadend: TvheadendAccount(server: server, username: config.username, password: password),
                        sourceId: config.id, displayName: config.name, canRecord: config.canRecord)
                }

            default:
                break  // A kind this build does not know.
            }
        }

        applyProfileRestrictions()
        listSources()
    }

    /// Moves IPTV sources out of a content-limited profile's reach, and back. True when that changed anything.
    // Remedia: a save passes `givingBack: false`. It only ever holds: sources come back when the store is told the
    // sign-in changed (`profileRestrictionsChanged`), which lists and loads them too.
    @discardableResult
    private func applyProfileRestrictions(givingBack: Bool = true) -> Bool {
        // A user with limits has none of the Apple TV's own sources: their channels carry no ratings.
        if RemediaProfiles.activeHasLimits {
            // A server's source leaves with the server, which such a profile does not see.
            let iptv = providers.filter { !$0.value.sourceType.followsServer }
            guard !iptv.isEmpty else { return false }
            withheldIPTVProviders.merge(iptv) { _, new in new }
            dropSources(Set(iptv.keys))
            // Remedia: off the list in the same turn. After a save the sources are listed again only once every
            // source has said whether it is connected, and the store, told next, finds nothing left to do.
            sources.removeAll { iptv[$0.id] != nil }
            return true
        }
        guard givingBack, !withheldIPTVProviders.isEmpty else { return false }   // Remedia: `givingBack`
        providers.merge(withheldIPTVProviders) { current, _ in current }
        withheldIPTVProviders = [:]
        return true
    }

    /// Lists the sources now, so the sidebar's Live TV tab exists at once; the
    /// connection probe behind `updateSourceInfo` can take tens of seconds.
    private func listSources() {
        sources = providers.map { id, provider in
            LiveTVSourceInfo(id: id, sourceType: provider.sourceType, displayName: provider.displayName,
                             channelCount: 0, isConnected: false, lastSync: nil,
                             channelProfile: (provider as? IPTVProvider)?.channelProfile)
        }.sorted { $0.displayName < $1.displayName }

        // Update source info (async but we don't wait)
        Task {
            await updateSourceInfo()
        }
    }

    /// The watching user's limits changed (a sign-in, a sign-out, a switch of user): the
    /// Apple TV's own sources leave a user with limits, and come back.
    func profileRestrictionsChanged() {
        if applyProfileRestrictions() { reloadSources() }
    }

    /// Save current source configurations to UserDefaults
    private func saveSources() {
        // Remedia: a source added, taken from iCloud or changed while a profile is held to limits is held at once,
        // as the sources it had are. While the app runs, every way a source of the device's own comes into use
        // ends here. The saved ones are held as they are loaded (`loadSavedSources`).
        applyProfileRestrictions(givingBack: false)
        var configs: [SourceConfiguration] = []

        for (id, provider) in providers.merging(withheldIPTVProviders, uniquingKeysWith: { current, _ in current }) {
            switch provider.sourceType {
            case .dispatcharr:
                if let iptvProvider = provider as? IPTVProvider {
                    configs.append(SourceConfiguration(
                        id: id,
                        type: "dispatcharr",
                        name: provider.displayName,
                        baseURL: iptvProvider.baseURL?.absoluteString,
                        m3uURL: nil,
                        epgURL: nil,
                        apiToken: Self.storeAPIToken(iptvProvider.apiToken, sourceId: id),
                        channelProfile: iptvProvider.channelProfile
                    ))
                }

            case .genericM3U:
                if let iptvProvider = provider as? IPTVProvider {
                    configs.append(SourceConfiguration(
                        id: id,
                        type: "m3u",
                        name: provider.displayName,
                        baseURL: nil,
                        m3uURL: Self.storeSecret(iptvProvider.m3uURL?.absoluteString,
                                                 key: Self.playlistURLKey(sourceId: id)),
                        epgURL: Self.storeSecret(iptvProvider.epgURL?.absoluteString,
                                                 key: Self.guideURLKey(sourceId: id)),
                        apiToken: nil
                    ))
                }

            case .xtream:
                if let iptvProvider = provider as? IPTVProvider, let account = iptvProvider.xtreamAccount {
                    configs.append(SourceConfiguration(
                        id: id,
                        type: "xtream",
                        name: provider.displayName,
                        baseURL: account.server.absoluteString,
                        m3uURL: nil,
                        epgURL: nil,
                        apiToken: Self.storeAPIToken(account.password, sourceId: id),
                        username: account.username
                    ))
                }

            case .tvheadend:
                if let iptvProvider = provider as? IPTVProvider, let account = iptvProvider.tvheadendAccount {
                    configs.append(SourceConfiguration(
                        id: id,
                        type: "tvheadend",
                        name: provider.displayName,
                        baseURL: account.server.absoluteString,
                        m3uURL: nil,
                        epgURL: nil,
                        apiToken: Self.storeAPIToken(account.password, sourceId: id),
                        username: account.username,
                        canRecord: iptvProvider.tvheadendCanRecord
                    ))
                }

            case .jellyfin:
                break  // Follows its server; not saved.
            }
        }

        if let data = try? JSONEncoder().encode(configs) {
            userDefaults.set(data, forKey: sourcesKey)
        }
        CloudSync.shared.accountsChanged()
    }

    /// Keychain account holding a source's Dispatcharr API key.
    static func apiTokenKey(sourceId: String) -> String { "liveTVSourceToken_\(sourceId)" }

    /// Puts `token` in the Keychain. Returns what the saved config must still
    /// hold: nil, unless the Keychain refused it and the key would be lost.
    private static func storeAPIToken(_ token: String?, sourceId: String) -> String? {
        storeSecret(token, key: apiTokenKey(sourceId: sourceId))
    }

    /// Puts `value` in the Keychain. Returns what the saved config must still
    /// hold: nil, unless the Keychain refused it and the value would be lost.
    private static func storeSecret(_ value: String?, key: String) -> String? {
        guard let value, !value.isEmpty else {
            KeychainHelper.delete(key)
            return nil
        }
        return KeychainHelper.set(value, forKey: key) ? nil : value
    }

    /// Keychain accounts for an M3U source's playlist and guide URLs, which
    /// often embed the provider's username and password.
    static func playlistURLKey(sourceId: String) -> String { "liveTVSourceM3U_\(sourceId)" }
    static func guideURLKey(sourceId: String) -> String { "liveTVSourceEPG_\(sourceId)" }

    /// An M3U source's id, from a hash of its playlist URL so the URL never
    /// becomes part of the channel ids saved in favorites and recents.
    static func m3uSourceId(for url: URL) -> String {
        "m3u:" + SHA256.hash(data: Data(url.absoluteString.utf8)).prefix(8)
            .map { String(format: "%02x", $0) }.joined()
    }

    private func secureSavedM3USources() {
        guard let data = userDefaults.data(forKey: sourcesKey),
              var configs = try? JSONDecoder().decode([SourceConfiguration].self, from: data),
              Self.secureM3USources(&configs, defaults: userDefaults,
                                    channelListKeys: [favoritesKey, unfavoritedKey, recentsKey, eventSlotsKey],
                                    viewingsKey: viewingsKey),
              let encoded = try? JSONEncoder().encode(configs) else { return }
        userDefaults.set(encoded, forKey: sourcesKey)
    }

    /// Older builds keyed an M3U source by its full playlist URL and saved both
    /// URLs in plain text. Re-keys such a source (renaming its channels in
    /// every saved list, so favorites survive) and moves the URLs into the
    /// Keychain. True when `configs` changed and must be written back.
    static func secureM3USources(_ configs: inout [SourceConfiguration], defaults: UserDefaults,
                                 channelListKeys: [String], viewingsKey: String) -> Bool {
        var changed = false
        for index in configs.indices where configs[index].type == "m3u" {
            guard let m3u = configs[index].m3uURL, let url = URL(string: m3u) else { continue }
            let oldId = configs[index].id
            let newId = m3uSourceId(for: url)
            if newId != oldId {
                renameChannels(from: "m3u:\(oldId):", to: "m3u:\(newId):", defaults: defaults,
                               channelListKeys: channelListKeys, viewingsKey: viewingsKey)
                configs[index].id = newId
            }
            configs[index].m3uURL = storeSecret(m3u, key: playlistURLKey(sourceId: newId))
            configs[index].epgURL = storeSecret(configs[index].epgURL, key: guideURLKey(sourceId: newId))
            changed = true
        }
        return changed
    }

    private static func renameChannels(from oldPrefix: String, to newPrefix: String, defaults: UserDefaults,
                                       channelListKeys: [String], viewingsKey: String) {
        func rename(_ id: String) -> String {
            id.hasPrefix(oldPrefix) ? newPrefix + id.dropFirst(oldPrefix.count) : id
        }
        for key in channelListKeys {
            if let ids = defaults.stringArray(forKey: key) { defaults.set(ids.map(rename), forKey: key) }
        }
        if let data = defaults.data(forKey: viewingsKey),
           let viewings = try? JSONDecoder().decode([LiveViewing].self, from: data) {
            let renamed = viewings.map {
                LiveViewing(channelId: rename($0.channelId), at: $0.at, title: $0.title, labels: $0.labels, genre: $0.genre)
            }
            if let encoded = try? JSONEncoder().encode(renamed) { defaults.set(encoded, forKey: viewingsKey) }
        }
    }

    /// Moves API keys saved in plain text by older builds into the Keychain.
    /// True when `configs` changed and must be written back.
    static func moveAPITokensToKeychain(_ configs: inout [SourceConfiguration]) -> Bool {
        var changed = false
        for index in configs.indices where configs[index].apiToken != nil {
            configs[index].apiToken = storeAPIToken(configs[index].apiToken, sourceId: configs[index].id)
            changed = changed || configs[index].apiToken == nil
        }
        return changed
    }

    // MARK: - Legacy iOS source

    /// The single source the old iOS Live TV store kept in its own keys.
    enum LegacyIOSSource: Equatable {
        case dispatcharr(baseURL: URL, channelProfile: String?, apiToken: String?)
        case m3u(m3uURL: URL, epgURL: URL?)
    }

    private static let legacyIOSKeys = ["m3uURL", "xmltvURL", "authorizationHeader", "userAgent", "referer"]
        .map { "ios.liveTV.\($0)" }

    /// What the old iOS store left in `defaults`. A Dispatcharr playlist URL
    /// becomes a Dispatcharr source; its fetch headers have nowhere to go.
    static func legacyIOSSource(in defaults: UserDefaults) -> LegacyIOSSource? {
        func value(_ key: String) -> String? {
            defaults.string(forKey: "ios.liveTV.\(key)")?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let m3uString = value("m3uURL"), let m3uURL = URL(string: m3uString), m3uURL.host != nil else {
            return nil
        }
        if m3uURL.path.range(of: "/output/m3u", options: .caseInsensitive) != nil {
            let split = DispatcharrService.splitEndpointPath(from: m3uString)
            guard let base = URL(string: split.baseURL) else { return nil }
            return .dispatcharr(baseURL: base, channelProfile: split.channelProfile,
                                apiToken: apiKey(fromAuthorization: value("authorizationHeader")))
        }
        let epg = value("xmltvURL").flatMap { $0.isEmpty ? nil : URL(string: $0) }
        return .m3u(m3uURL: m3uURL, epgURL: epg)
    }

    /// The key in an Authorization value, without its "ApiKey", "Bearer" or "Token" scheme.
    static func apiKey(fromAuthorization header: String?) -> String? {
        guard var value = header, !value.isEmpty else { return nil }
        for scheme in ["ApiKey ", "Bearer ", "Token "] where value.lowercased().hasPrefix(scheme.lowercased()) {
            value = value.dropFirst(scheme.count).trimmingCharacters(in: .whitespaces)
            break
        }
        return value.isEmpty ? nil : value
    }

    /// Adds the source the old iOS store kept, then deletes its keys, so this
    /// runs once. The iOS app calls it at launch.
    func migrateLegacyIOSSource(defaults: UserDefaults = .standard) async {
        let source = Self.legacyIOSSource(in: defaults)
        Self.legacyIOSKeys.forEach(defaults.removeObject(forKey:))
        switch source {
        case .dispatcharr(let baseURL, let profile, let token):
            await addDispatcharrSource(baseURL: baseURL, name: "Live TV", apiToken: token, channelProfile: profile)
        case .m3u(let m3uURL, let epgURL):
            await addM3USource(m3uURL: m3uURL, epgURL: epgURL, name: "IPTV")
        case nil:
            break
        }
    }

    private var sourceInfoRun = 0

    /// Update source info for UI
    private func updateSourceInfo() async {
        sourceInfoRun += 1
        let run = sourceInfoRun
        var infos: [LiveTVSourceInfo] = []

        // One pass instead of a filter per provider: on a large lineup the
        // per-provider filter is O(providers × channels) on the main actor,
        // a second main-thread sweep right behind the channel load.
        var channelCounts: [String: Int] = [:]
        for channel in channels {
            channelCounts[channel.sourceId, default: 0] += 1
        }

        // Probed together: a dead source's timeout no longer queues the others behind it.
        let probed = providers
        let connected = await withTaskGroup(of: (String, Bool).self) { group in
            for (id, provider) in probed {
                group.addTask { (id, await provider.isConnected) }
            }
            var found: [String: Bool] = [:]
            for await (id, isConnected) in group { found[id] = isConnected }
            return found
        }
        // A newer run supersedes this one, so a slow probe cannot overwrite fresher state.
        guard run == sourceInfoRun else { return }

        for (id, provider) in probed {
            infos.append(LiveTVSourceInfo(
                id: id,
                sourceType: provider.sourceType,
                displayName: provider.displayName,
                channelCount: channelCounts[id] ?? 0,
                isConnected: connected[id] ?? false,
                lastSync: nil,  // TODO: Track last sync time
                channelProfile: (provider as? IPTVProvider)?.channelProfile
            ))
        }

        // A source removed while the probes above were awaited must not come back.
        sources = infos.filter { providers[$0.id] != nil }.sorted { $0.displayName < $1.displayName }
    }

    // MARK: - Channel Loading

    /// Fetches every provider in parallel and merges one sorted lineup. Off the
    /// main actor: a 100k-channel M3U without `tvg-chno` sorts by Unicode collation.
    private nonisolated static func fetchAndMergeChannels(
        from providerEntries: [(key: String, value: any LiveTVProvider)],
        refreshing: Bool
    ) async -> (channels: [UnifiedChannel], errors: [String], failed: [String]) {   // Remedia: and which sources failed
        var allChannels: [UnifiedChannel] = []
        var errors: [String] = []
        var failed: [String] = []   // Remedia

        await withTaskGroup(of: (String, Result<[UnifiedChannel], Error>).self) { group in
            for (id, provider) in providerEntries {
                group.addTask {
                    do {
                        let channels = refreshing
                            ? try await provider.refreshChannels()
                            : try await provider.fetchChannels()
                        return (id, .success(channels))
                    } catch {
                        return (id, .failure(error))
                    }
                }
            }

            for await (sourceId, result) in group {
                switch result {
                case .success(let channels):
                    allChannels.append(contentsOf: LiveGroupOrder.ranked(channels))
                case .failure(let error):
                    errors.append("\(sourceId): \(error.localizedDescription)")
                    failed.append(sourceId)   // Remedia: a source that failed keeps the channels it had
                    DiagLog.error(.liveTV, "Channels failed for source \(sourceId.prefix(12)): \(DiagLog.describe(error))")
                }
            }
        }

        DiagLog.notice(.liveTV, "Channels loaded: \(allChannels.count), failed sources: \(errors.count)")
        // Sort channels by number, then name
        allChannels.sort { c1, c2 in
            if let n1 = c1.channelNumber, let n2 = c2.channelNumber {
                return n1 < n2
            } else if c1.channelNumber != nil {
                return true
            } else if c2.channelNumber != nil {
                return false
            } else {
                return c1.name < c2.name
            }
        }

        return (allChannels, errors, failed)   // Remedia
    }

    /// Load channels from all sources
    func loadChannels() async {
        guard !providers.isEmpty else {
            return
        }

        // Arriving on Live TV calls this from several places at once. They share
        // one load.
        if let loading = channelLoad, loading.generation == providersGeneration {
            await loading.task.value
            if channelLoad?.task == loading.task { channelLoad = nil }
            return
        }
        channelLoad?.task.cancel()

        isLoadingChannels = true
        channelsError = nil

        // Snapshot providers up-front so the task body never touches the
        // @MainActor-bound dictionary.
        let providerEntries = Array(providers)

        // Detached, not `Task {}`: a Task created inside a @MainActor method
        // inherits MainActor isolation, which would put the merge and sort back
        // on the main thread while the home screen is still loading. Priority
        // does not change isolation, so `Task(priority:)` is not a substitute.
        // The MainActor.run below is the only main hop.
        // Remedia: at the priority of whoever started it, as `Task {}` would be: the background preload's two seconds
        // into a start, where a detached task with no priority ran at the default, beside Home. Whoever then waits for
        // it raises it to their own.
        let task = Task.detached(priority: Task.currentPriority) { [providerEntries] in
            let merged = await Self.fetchAndMergeChannels(from: providerEntries, refreshing: false)

            // A cancelled (superseded) task must NOT publish: its partial
            // results would clobber whatever the newer loadChannels wrote, and
            // that newer task owns isLoadingChannels from here on.
            guard !Task.isCancelled else { return }

            await MainActor.run {
                // Remedia: a source taken away while this load was out does not get its channels back, and one
                // that did not answer keeps the channels it had.
                self.channels = self.remediaStillHere(merged.channels, askedOf: providerEntries, failed: merged.failed)
                self.isLoadingChannels = false
                if !merged.errors.isEmpty {
                    self.channelsError = merged.errors.joined(separator: "\n")
                }
                // Only a run that actually produced channels counts as fresh;
                // an all-providers-failed run must stay stale so the next
                // visit retries rather than sitting on an empty list for 30
                // minutes.
                if !merged.channels.isEmpty { self.lastChannelsLoad = Date() }
            }

            // Not awaited: nothing reads the probe result before it publishes `sources`.
            Task { await self.updateSourceInfo() }
        }
        channelLoad = (task, providersGeneration)

        await task.value
        if channelLoad?.task == task { channelLoad = nil }
    }

    /// Refresh channels from all sources
    func refreshChannels() async {
        guard !providers.isEmpty else { return }

        isLoadingChannels = true
        channelsError = nil

        // Detached for the same reason as loadChannels — this one is reached
        // from a Settings action, so the freeze would be squarely on a tap.
        let providerEntries = Array(providers)
        let merged = await Task.detached { [providerEntries] in
            await Self.fetchAndMergeChannels(from: providerEntries, refreshing: true)
        }.value

        // Remedia: nor does a refresh that was out, and a source it could not reach keeps its channels too.
        channels = remediaStillHere(merged.channels, askedOf: providerEntries, failed: merged.failed)
        isLoadingChannels = false
        if !merged.errors.isEmpty {
            channelsError = merged.errors.joined(separator: "\n")
        }

        await updateSourceInfo()
    }

    /// Remedia: what a load or a refresh of the channels writes. `fetched`, without the channels of
    /// a source that was taken away or set again while they were being fetched, and with the channels
    /// of a source that did not answer, or that was added since and so was not asked.
    /// Before, the lineup was made anew of the sources that answered, so one request that failed took a
    /// source's channels out of Live TV, a moment with no network emptied it, and a load that landed
    /// late took the channels of a source added meanwhile.
    ///
    /// An answer is the source's that was asked, and no other's. A server's own Live TV goes by its
    /// server's id whoever is signed in, and a switch of profile sets it again under that id. What
    /// a load or a refresh begun for the user before brings then, channels or a failure, is that
    /// user's: none of its channels is written, and the source that is there now keeps what the
    /// store holds for it, which is what its own load brought. The store's own flags of a load are
    /// still set by such an answer (`channelsError`, `isLoadingChannels`, `lastChannelsLoad`).
    ///
    /// Only a server's own Live TV is told apart that way. A source of the user's own is the same
    /// source under its id, whichever object stands for it: iCloud sets one again that was changed
    /// on another device and loads nothing after (`adoptSyncedSource`), so the answer of a load
    /// that was out is the only one on its way.
    ///
    /// What a failed source keeps is what the store holds for it as the answer lands, never what the
    /// store held when the sources were asked.
    ///
    /// The channels are gone through only when a source did go, was set again, was added or did
    /// fail. What the answer says of the sources that are still the ones asked is noted: whether it
    /// brought any channel, for a full load of the guide (`remediaLoadBroughtNone`), and which of
    /// them failed, for the Guide's card (`remediaFailed`). Of a source that was set again, or added
    /// since the sources were asked, it says nothing: that one keeps the channels the store holds
    /// for it and what was noted of whether it failed. And an answer that brought no channel says
    /// that the load brought none unless the store holds channels of such a source, which that
    /// source's own load brought: with none of them there, nothing is known to be up.
    private func remediaStillHere(_ fetched: [UnifiedChannel], askedOf asked: [(key: String, value: any LiveTVProvider)],
                                  failed: [String]) -> [UnifiedChannel] {
        let gone = Set(asked.filter { providers[$0.key] == nil }.map(\.key))
        // A server's own Live TV is told apart as the object it is: every source that follows a server is an
        // actor, or in a test a class.
        let setAgain = Set(asked.filter { entry in
            providers[entry.key].map { $0.sourceType.followsServer && $0 as AnyObject !== entry.value as AnyObject } ?? false
        }.map(\.key))
        let stale = gone.union(setAgain)
        // The sources that are there and that the answer says nothing of: a server's own Live TV set again, and
        // any source added since the sources were asked.
        let unspoken = setAgain.union(Set(providers.keys).subtracting(asked.map(\.key)))
        let here = stale.isEmpty ? fetched : fetched.filter { !stale.contains($0.sourceId) }
        let said = Set(asked.map(\.key)).subtracting(setAgain)
        remediaFailed = Set(failed).subtracting(stale).union(remediaFailed.filter { providers[$0] != nil && !said.contains($0) })
        let keeps = Set(failed).subtracting(gone).union(unspoken)
        let kept = keeps.isEmpty ? [] : channels.filter { keeps.contains($0.sourceId) }
        // An answer that brought no channel says that the load brought none, unless the store holds channels of
        // a source it says nothing of.
        let othersHaveSome = !unspoken.isEmpty && kept.contains { unspoken.contains($0.sourceId) }
        if !here.isEmpty || !othersHaveSome { remediaLoadBroughtNone = here.isEmpty }
        guard !kept.isEmpty, !here.isEmpty else { return kept.isEmpty ? here : kept }
        // ponytail: the lineup is put in order again on the main actor, but only in a load in which one
        // source failed, a server's own Live TV was set again or a source was added since, beside another
        // source that answered. Sort where the fetch does if that is ever slow.
        return (here + kept).sorted(by: Self.remediaLineupOrder)
    }

    /// Remedia: the lineup's order, as `fetchAndMergeChannels` sorts it: by number, a channel with a
    /// number before one with none, then by name.
    private nonisolated static func remediaLineupOrder(_ first: UnifiedChannel, _ second: UnifiedChannel) -> Bool {
        switch (first.channelNumber, second.channelNumber) {
        case let (one?, other?): one < other
        case (.some, nil): true
        case (nil, .some): false
        case (nil, nil): first.name < second.name
        }
    }

    // MARK: - EPG Loading

    /// How far before now a full EPG load keeps programmes: the live player's
    /// timeline splits a stream's rewind window at the programmes it reaches
    /// into, and those have ended (`LiveTimelineLayout.maximumLookback`).
    // Remedia: `nonisolated`, since a playlist's source reads it to keep what a full load asks for.
    nonisolated static let epgLookback: TimeInterval = 4 * 3_600

    /// Load EPG for the specified time range. The provider fetch also reaches
    /// back `epgLookback`; the guide drops whatever ended before its timeline.
    func loadEPG(startDate: Date = Date(), hours: Int = 24) async {
        guard !providers.isEmpty, !channels.isEmpty else {
            return
        }
        // Remedia: nor after a load of the channels that brought none. A source that failed keeps its channels,
        // and this load would write what arrived for them over the guide: nothing. Refresh Channels
        // and an add of a source come here after their own load, and so does the check of every ten minutes.
        // ponytail: the check's merge of the next hours (`mergeEPG`) still asks each source after such a load,
        // and writes nothing when none answers. Stop the check there too if those requests are ever a cost.
        guard !remediaLoadBroughtNone else { return }

        let endDate = Calendar.current.date(byAdding: .hour, value: hours, to: startDate) ?? startDate
        let window = DateInterval(start: startDate, end: max(startDate, endDate))

        // Same reason as loadChannels: a load in flight is waited out, never
        // abandoned, and answers this call when it covers the same window.
        while let loading = epgLoad, loading.generation == providersGeneration {
            let answers = loading.channelCount == channels.count
                && Self.epgWindow(loading.window, covers: window)
            await loading.task.value
            if epgLoad?.task == loading.task { epgLoad = nil }
            if answers { return }
        }
        epgLoad?.task.cancel()
        fillTask?.cancel()
        fillTask = nil

        isLoadingEPG = true
        // Remedia: the list of guides that failed stands until this load lands and takes its place. Before, it
        // was emptied here, so what the Guide says of a guide link that failed went and came back at each read:
        // at every visit to Live TV while no guide at all had loaded, since each visit then reads it again.

        // Snapshot provider display names up-front so the task group doesn't
        // need to touch the @MainActor-bound providers dictionary after
        // suspension.
        let sourceNames: [String: String] = providers.reduce(into: [:]) { acc, entry in
            acc[entry.key] = entry.value.displayName
        }

        // Snapshot providers so we can gather XMLTV channel logos after the EPG
        // fetch without touching the @MainActor providers dictionary post-suspension.
        let providerList = Array(providers.values)
        let providersById = providers

        // Grouping has to read `channels`, so it stays here on the main actor;
        // the merge of every source's programs below does not, and is the part
        // that scales with the lineup.
        let channelsBySource = Dictionary(grouping: channels, by: { $0.sourceId })
        // Remedia: each source is told how far the store fills its guide, and keeps no more of it.
        let fillsThrough = Date().addingTimeInterval(Double(Self.fillHorizonHours(liveTVScreenSeen: liveTVScreenSeen)) * 3600)

        // Detached for the same reason as loadChannels: `Task {}` would inherit
        // MainActor and put the EPG merge on the main thread.
        // Remedia: at the priority of whoever started it, as the load of the channels is.
        let task = Task.detached(priority: Task.currentPriority) { [channelsBySource, providersById, providerList, sourceNames] in
            var allEPG: [String: [UnifiedProgram]] = [:]
            var issues: [EPGFetchIssue] = []

            // Fetch EPG from each provider
            await withTaskGroup(of: (String, Result<[String: [UnifiedProgram]], Error>).self) { group in
                for (sourceId, sourceChannels) in channelsBySource {
                    guard let provider = providersById[sourceId] else {
                        DiagLog.error(.liveTV, "Guide: no provider for source \(sourceId.prefix(12))")
                        continue
                    }

                    group.addTask {
                        do {
                            let epg = try await provider.fetchEPG(
                                for: sourceChannels,
                                startDate: min(startDate, Date().addingTimeInterval(-Self.epgLookback)),
                                endDate: endDate,
                                fillsThrough: fillsThrough  // Remedia: how far the store fills.
                            )
                            return (sourceId, .success(epg))
                        } catch {
                            return (sourceId, .failure(error))
                        }
                    }
                }

                for await (sourceId, result) in group {
                    switch result {
                    case .success(let epg):
                        for (channelId, programs) in epg {
                            allEPG[channelId] = programs
                        }
                    case .failure(let error):
                        // A superseding loadEPG cancels this task, which
                        // surfaces as NSURLError -999 / CancellationError in
                        // the fetch. That's not a source failure — don't show
                        // it in the guide banner.
                        if error is CancellationError || (error as NSError).code == NSURLErrorCancelled {
                            continue
                        }
                        DiagLog.error(.liveTV, "Guide failed for source \(sourceId.prefix(12)): \(DiagLog.describe(error))")
                        // Remedia: a source that has no guide link has not failed, and nothing on the Guide
                        // names it. Its rows say they have no guide.
                        if case LiveTVProviderError.epgNotAvailable = error { continue }
                        let sourceName = sourceNames[sourceId] ?? sourceId
                        issues.append(EPGFetchIssue(
                            sourceId: sourceId,
                            sourceName: sourceName,
                            reason: Self.shortEPGFailureReason(for: error)
                        ))
                    }
                }
            }

            // Gather channel logos discovered in the XMLTV data so the guide can
            // show channel artwork even when the M3U had no `tvg-logo`.
            var xmltvLogos: [String: URL] = [:]
            for provider in providerList {
                let logos = await provider.channelLogosFromEPG()
                xmltvLogos.merge(logos) { existing, _ in existing }
            }

            // A cancelled (superseded) task must NOT publish: its empty/partial
            // results would clobber whatever the newer loadEPG task wrote.
            guard !Task.isCancelled else { return }

            DiagLog.notice(.liveTV, "Guide loaded: \(allEPG.count) channels, \(allEPG.values.reduce(0) { $0 + $1.count }) programs, issues: \(issues.count)")
            let finalEPG = allEPG
            let finalIssues = issues
            let finalLogos = xmltvLogos
            await MainActor.run {
                self.epg = finalEPG
                self.isLoadingEPG = false
                // Remedia: a source that was taken away while this load was out is not named on the Guide's banner.
                self.epgIssues = finalIssues.filter { self.providers[$0.sourceId] != nil }
                self.epgLoadedThrough = endDate
                self.applyXMLTVChannelLogos(finalLogos)
                // See the note in loadChannels: an empty grid is not "fresh".
                if !finalEPG.isEmpty { self.lastEPGLoad = Date(); self.lastFullEPGLoad = Date() }
            }
        }

        epgLoad = (task, providersGeneration, channels.count, window)

        await task.value
        if epgLoad?.task == task { epgLoad = nil }
        fillGuide()
        if !epg.isEmpty { keepGuideFresh() }
    }

    /// Whether a guide load for `loading` answers a request for `requested`.
    /// An hour of slack: callers arriving together read "now" at different
    /// moments, and the guide rounds its start down to the half hour.
    nonisolated static func epgWindow(_ loading: DateInterval, covers requested: DateInterval) -> Bool {
        loading.start <= requested.start.addingTimeInterval(3600)
            && loading.end >= requested.end.addingTimeInterval(-3600)
    }

    /// Extends the loaded window by one fill chunk. False when there is
    /// nothing left to fetch, no source answered, or a full load replaced the grid.
    private func extendEPG() async -> Bool {
        guard !isLoadingEPG, let from = epgLoadedThrough else { return false }
        let horizon = Self.fillHorizonHours(liveTVScreenSeen: liveTVScreenSeen)
        let ceiling = Date().addingTimeInterval(Double(horizon) * 3600)
        let to = min(from.addingTimeInterval(Double(Self.fillChunkHours) * 3600), ceiling)
        // An hour's minimum, so the moving ceiling doesn't buy a request per tick.
        guard to.timeIntervalSince(from) >= 3600, await mergeEPG(from: from, to: to),
              epgLoadedThrough == from, !Task.isCancelled
        else { return false }
        epgLoadedThrough = to
        return true
    }

    /// Fetches `from..<to` from every source and replaces that range of `epg`
    /// with it. Channels a source returned nothing for keep what they had.
    /// False when every source failed or a full load started meanwhile.
    private func mergeEPG(from: Date, to: Date) async -> Bool {
        guard !providers.isEmpty, !channels.isEmpty else { return false }
        let channelsBySource = Dictionary(grouping: channels, by: { $0.sourceId })
        // Remedia: each source is told how far the store fills its guide, and keeps no more of it.
        let fillsThrough = Date().addingTimeInterval(Double(Self.fillHorizonHours(liveTVScreenSeen: liveTVScreenSeen)) * 3600)

        var newEPG: [String: [UnifiedProgram]] = [:]
        var answered = 0

        await withTaskGroup(of: [String: [UnifiedProgram]]?.self) { group in
            for (sourceId, sourceChannels) in channelsBySource {
                guard let provider = providers[sourceId] else { continue }
                group.addTask {
                    try? await provider.fetchEPG(for: sourceChannels, startDate: from, endDate: to,
                                                 fillsThrough: fillsThrough)  // Remedia: how far the store fills.
                }
            }
            for await result in group {
                guard let result else { continue }
                answered += 1
                newEPG.merge(result) { _, new in new }
            }
        }
        guard !isLoadingEPG, !Task.isCancelled else { return false }
        // Remedia: an update that brought nothing writes nothing.
        guard !newEPG.isEmpty else { return answered > 0 }
        // No banner on failure: the guide already on screen stays usable.
        // Remedia: the merge is made off the main thread, and its write says what arrived.
        guard let merged = await RemediaGuideUpdate.merged(newEPG, from: from, to: to, into: self) else { return false }
        // Remedia: a source whose rows have a guide again is no longer listed as one whose guide failed. Before the
        // next line, since the read that finds a programme on at last can be one that leaves the guide as it was.
        RemediaGuideUpdate.cameBack(newEPG, in: self)
        // Remedia: an update that leaves the guide as it was writes nothing, and still counts as answered.
        guard merged != epg else { return answered > 0 }
        remediaArriving = newEPG
        epg = merged
        remediaArriving = nil
        return answered > 0
    }

    /// `incoming` replaces each of its channels' programmes overlapping
    /// `from..<to`; everything outside that range stays.
    nonisolated static func merging(_ incoming: [String: [UnifiedProgram]],
                                    into epg: [String: [UnifiedProgram]],
                                    from: Date, to: Date) -> [String: [UnifiedProgram]] {
        var merged = epg
        for (channelId, programs) in incoming {
            let kept = (merged[channelId] ?? []).filter { $0.endTime <= from || $0.startTime >= to }
            let ids = Set(programs.map(\.id))
            merged[channelId] = (kept.filter { !ids.contains($0.id) } + programs)
                .sorted { $0.startTime < $1.startTime }
        }
        return merged
    }

    /// Fills in channel artwork from XMLTV `<channel><icon>` logos for any
    /// channel that didn't get a logo from its M3U `tvg-logo`.
    private func applyXMLTVChannelLogos(_ logos: [String: URL]) {
        guard !logos.isEmpty else { return }
        var didChange = false
        let updated = channels.map { channel -> UnifiedChannel in
            guard channel.logoURL == nil, let logo = logos[channel.id] else { return channel }
            didChange = true
            return channel.withLogo(logo)
        }
        if didChange { channels = updated }
    }

    /// Converts a thrown EPG fetch error into a short, user-readable phrase
    /// for the guide banner. Keep these deliberately concrete — "EPG server
    /// returned HTTP 404" tells the user where to look, whereas the raw
    /// `error.localizedDescription` is often opaque.
    nonisolated static func shortEPGFailureReason(for error: Error) -> String {
        if let xmltv = error as? XMLTVParseError {
            switch xmltv {
            case .httpError(let code):
                return String(localized: "EPG server returned HTTP \(code)")
            case .parseFailed:
                return String(localized: "EPG data could not be parsed")
            case .tooLarge:
                return String(localized: "EPG data is too large")
            }
        }

        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorCancelled:
                return String(localized: "EPG request cancelled")
            case NSURLErrorTimedOut:
                return String(localized: "EPG server didn't respond in time")
            case NSURLErrorCannotFindHost:
                return String(localized: "EPG server hostname could not be resolved")
            case NSURLErrorCannotConnectToHost:
                return String(localized: "Could not connect to EPG server")
            case NSURLErrorNetworkConnectionLost:
                return String(localized: "Network connection was lost")
            case NSURLErrorDNSLookupFailed:
                return String(localized: "DNS lookup failed for EPG server")
            case NSURLErrorNotConnectedToInternet:
                return String(localized: "Not connected to the internet")
            case NSURLErrorBadServerResponse:
                return String(localized: "EPG server returned invalid data")
            case NSURLErrorSecureConnectionFailed,
                 NSURLErrorServerCertificateHasBadDate,
                 NSURLErrorServerCertificateUntrusted,
                 NSURLErrorServerCertificateHasUnknownRoot,
                 NSURLErrorServerCertificateNotYetValid:
                return String(localized: "EPG server TLS certificate issue")
            case NSURLErrorClientCertificateRejected,
                 NSURLErrorClientCertificateRequired:
                return String(localized: "EPG server requires a client certificate")
            default:
                break
            }
        }

        return error.localizedDescription
    }

    // MARK: - Background Preloading

    /// Start background preloading of channels and EPG data with low priority.
    /// Call this at app startup to have data ready when user visits Live TV.
    func startBackgroundPreload() {
        // Cancel any existing preload
        backgroundPreloadTask?.cancel()

        backgroundPreloadTask = Task(priority: .background) {

            // Wait a short delay to let critical startup tasks complete
            try? await Task.sleep(nanoseconds: 2_000_000_000)  // 2 seconds

            guard !Task.isCancelled else { return }

            // Only preload if we have sources configured
            guard hasConfiguredSources else {
                return
            }

            // Load channels first (if not already loaded)
            if channels.isEmpty && !isLoadingChannels {
                await loadChannels()
            }

            guard !Task.isCancelled else { return }

            // Then load EPG (if not already loaded)
            if epg.isEmpty && !isLoadingEPG && !channels.isEmpty {
                await loadEPG(startDate: Date(), hours: 6)
            }
        }
    }

    /// Elevate preload priority when user is about to view Live TV.
    /// If data is already loaded, this does nothing. Otherwise it cancels
    /// background task and starts high priority load.
    func elevatePreloadPriority() async {
        // First Live TV screen of the session: fetch the far days too.
        if !liveTVScreenSeen {
            liveTVScreenSeen = true
            fillGuide()
        }

        // If already loaded, nothing to do
        guard epg.isEmpty else {
            return
        }

        // Cancel background task
        backgroundPreloadTask?.cancel()
        backgroundPreloadTask = nil

        // Load with default (high) priority
        if channels.isEmpty && !isLoadingChannels {
            await loadChannels()
        }

        if epg.isEmpty && !isLoadingEPG && !channels.isEmpty {
            await loadEPG(startDate: Date(), hours: 6)
        }
    }

    // MARK: - Program Helpers

    /// Get the current program for a channel
    func getCurrentProgram(for channel: UnifiedChannel) -> UnifiedProgram? {
        guard let programs = epg[channel.id] else { return nil }
        let now = Date()
        return programs.first { $0.startTime <= now && $0.endTime > now }
    }

    /// The programme airing on `channel` at `date`. A timeshifted viewer is
    /// watching the past, so "current" is the programme at the playhead, not
    /// at the wall clock.
    func program(for channel: UnifiedChannel, at date: Date) -> UnifiedProgram? {
        epg[channel.id]?.first { $0.startTime <= date && $0.endTime > date }
    }

    /// Get the next program for a channel
    func getNextProgram(for channel: UnifiedChannel) -> UnifiedProgram? {
        guard let programs = epg[channel.id] else { return nil }
        let now = Date()
        return programs.first { $0.startTime > now }
    }

    /// Get programs for a channel within a time range
    func getPrograms(for channel: UnifiedChannel, startDate: Date, endDate: Date) -> [UnifiedProgram] {
        guard let programs = epg[channel.id] else { return [] }
        return programs.filter { $0.endTime > startDate && $0.startTime < endDate }
    }

    // MARK: - DVR

    /// Upcoming and in-progress recordings across every source that records.
    /// Drives the guide's recording marks and the Recordings page; refreshed
    /// when a Live TV surface appears and after every change made here.
    @Published private(set) var scheduledRecordings: [LiveTVScheduledRecording] = []

    private func recordingProvider(for sourceId: String) -> (any LiveTVRecordingProvider)? {
        providers[sourceId].flatMap(Self.recorder)
    }

    /// `provider` as a recorder, when it records. Every IPTV source has the
    /// recording methods (Dispatcharr and plain M3U share a type), but only
    /// Dispatcharr with an API key can use them; Jellyfin needs the user's right.
    private static func recorder(_ provider: any LiveTVProvider) -> (any LiveTVRecordingProvider)? {
        guard let recorder = provider as? any LiveTVRecordingProvider, recorder.supportsRecording else { return nil }
        return recorder
    }

    private var recordingProviders: [any LiveTVRecordingProvider] {
        providers.values.compactMap(Self.recorder)
    }

    /// Whether any configured source can record at all.
    var hasRecordingSources: Bool {
        !recordingProviders.isEmpty
    }

    /// Whether `channel`'s source can record.
    func canRecord(_ channel: UnifiedChannel) -> Bool {
        recordingProvider(for: channel.sourceId) != nil
    }

    /// The ways `channel`'s source can record `program`.
    func recordOptions(for program: UnifiedProgram, on channel: UnifiedChannel) async throws -> [LiveTVRecordOption] {
        guard let provider = recordingProvider(for: channel.sourceId) else {
            throw LiveTVRecordingError.notSupported
        }
        return try await provider.recordOptions(for: program, on: channel)
    }

    func record(_ option: LiveTVRecordOption, program: UnifiedProgram, on channel: UnifiedChannel) async throws {
        guard let provider = recordingProvider(for: channel.sourceId) else {
            throw LiveTVRecordingError.notSupported
        }
        try await provider.record(option, program: program, on: channel)
        await refreshScheduledRecordings()
    }

    /// The live recording (scheduled or in progress) that covers `program`.
    func activeRecording(for program: UnifiedProgram) -> LiveTVScheduledRecording? {
        Self.activeRecording(for: program, in: scheduledRecordings)
    }

    static func activeRecording(for program: UnifiedProgram,
                                in recordings: [LiveTVScheduledRecording]) -> LiveTVScheduledRecording? {
        recordings.first { ($0.status == .scheduled || $0.status == .recording) && $0.covers(program) }
    }

    /// Ids of the guide programmes set to record, for the guide's marks. Only
    /// the channels a recording names are looked at, so this stays cheap on
    /// a large lineup.
    func recordingProgramIds(in guide: [String: [UnifiedProgram]]) -> Set<String> {
        let active = scheduledRecordings.filter { $0.status == .scheduled || $0.status == .recording }
        guard !active.isEmpty else { return [] }
        var ids = Set<String>()
        for (channelId, recordings) in Dictionary(grouping: active, by: { $0.channelId ?? "" })
        where !channelId.isEmpty {
            for program in guide[channelId] ?? [] where recordings.contains(where: { $0.covers(program) }) {
                ids.insert(program.id)
            }
        }
        return ids
    }

    func refreshScheduledRecordings() async {
        let recorders = recordingProviders
        guard !recorders.isEmpty else {
            if !scheduledRecordings.isEmpty { scheduledRecordings = [] }
            return
        }
        var all: [LiveTVScheduledRecording] = []
        for provider in recorders {
            // One source failing must not blank the others' recordings.
            if let recordings = try? await provider.scheduledRecordings() {
                all.append(contentsOf: recordings)
            }
        }
        all.sort { $0.startTime < $1.startTime }
        if all != scheduledRecordings { scheduledRecordings = all }
    }

    func cancel(_ recording: LiveTVScheduledRecording) async throws {
        guard let provider = recordingProvider(for: recording.sourceId) else {
            throw LiveTVRecordingError.notSupported
        }
        try await provider.cancel(recording)
        await refreshScheduledRecordings()
    }

    /// Every standing rule, across sources.
    func recordingRules() async -> [LiveTVRecordingRule] {
        var rules: [LiveTVRecordingRule] = []
        for provider in recordingProviders {
            if let sourceRules = try? await provider.recordingRules() {
                rules.append(contentsOf: sourceRules)
            }
        }
        return rules
    }

    /// Cancel the series rule that made `recording`.
    func cancelSeries(of recording: LiveTVScheduledRecording) async throws {
        guard let ruleId = recording.ruleId,
              let provider = recordingProvider(for: recording.sourceId) else {
            throw LiveTVRecordingError.notSupported
        }
        try await provider.delete(LiveTVRecordingRule(id: ruleId, sourceId: recording.sourceId,
                                                      title: recording.title, detail: nil))
        await refreshScheduledRecordings()
    }

    func delete(_ rule: LiveTVRecordingRule) async throws {
        guard let provider = recordingProvider(for: rule.sourceId) else {
            throw LiveTVRecordingError.notSupported
        }
        try await provider.delete(rule)
        await refreshScheduledRecordings()
    }

    // MARK: - Favorites

    func toggleFavorite(_ channel: UnifiedChannel) {
        if isFavorite(channel) {
            favoriteIds.removeAll { $0 == channel.id }
            if channel.isFavourite { unfavoritedIds.insert(channel.id) }
        } else {
            favoriteIds.append(channel.id)
            unfavoritedIds.remove(channel.id)
        }
    }

    func isFavorite(_ channel: UnifiedChannel) -> Bool {
        favoriteIds.contains(channel.id) || (channel.isFavourite && !unfavoritedIds.contains(channel.id))
    }

    /// Moves a favorite one place earlier or later.
    func moveFavorite(_ channelId: String, up: Bool) {
        guard let index = favoriteIds.firstIndex(of: channelId) else { return }
        let target = up ? index - 1 : index + 1
        guard favoriteIds.indices.contains(target) else { return }
        favoriteIds.swapAt(index, target)
    }

    /// List-style reorder. Offsets index the favorites whose channel is loaded,
    /// which is what a reorder list shows (`favoriteIds` mapped through `channels`).
    func moveFavorites(fromOffsets source: IndexSet, toOffset destination: Int) {
        favoriteIds = Self.moving(favoriteIds, shown: Set(channels.map(\.id)),
                                  fromOffsets: source, toOffset: destination)
    }

    /// `ids` with the shown ones reordered; ids not shown keep their slots.
    static func moving(_ ids: [String], shown: Set<String>,
                       fromOffsets source: IndexSet, toOffset destination: Int) -> [String] {
        let slots = ids.indices.filter { shown.contains(ids[$0]) }
        let visible = slots.map { ids[$0] }
        guard source.allSatisfy(visible.indices.contains), (0...visible.count).contains(destination) else { return ids }
        var reordered = visible.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        reordered.insert(contentsOf: source.map { visible[$0] },
                         at: destination - source.count(in: 0..<destination))
        var result = ids
        for (slot, id) in zip(slots, reordered) { result[slot] = id }
        return result
    }

    /// The favorites among `channels`, in order.
    func favorites(in channels: [UnifiedChannel]) -> [UnifiedChannel] {
        Self.favorites(in: channels, order: favoriteIds, unfavorited: unfavoritedIds)
    }

    /// The app's favorites in the viewer's order, then any the source marks
    /// (a server's own favorite channels) in the source's order, less those removed here.
    static func favorites(in channels: [UnifiedChannel], order: [String],
                          unfavorited: Set<String> = []) -> [UnifiedChannel] {
        let position = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        // Typed key: the inline tuple comparison times out Xcode 26.3's type checker.
        let key = { (channel: UnifiedChannel) -> (Int, Int, ChannelNumber) in
            (position[channel.id] ?? .max, channel.favouriteRank ?? .max, channel.channelNumber ?? .max)
        }
        return channels
            .filter { position[$0.id] != nil || ($0.isFavourite && !unfavorited.contains($0.id)) }
            .sorted { key($0) < key($1) }
    }

    private func rememberEventSlots() {
        // Remedia: a guide update's write looks through what arrived, not the whole guide.
        let seen = RemediaGuideUpdate.looked(through: remediaArriving ?? epg).compactMap { id, programs in
            eventSlotIds.contains(id) ? nil
                : programs.contains { $0.isPregameBlock || $0.isEmptySlot } ? id : nil
        }
        guard !seen.isEmpty else { return }
        eventSlotIds.formUnion(seen)
        userDefaults.set(Array(eventSlotIds), forKey: eventSlotsKey)
    }

    func loadFavorites() {
        isLoadingFavorites = true
        defer { isLoadingFavorites = false }
        favoriteIds = userDefaults.stringArray(forKey: favoritesKey) ?? []
        unfavoritedIds = Set(userDefaults.stringArray(forKey: unfavoritedKey) ?? [])
    }

    private func saveFavorites() {
        userDefaults.set(favoriteIds, forKey: favoritesKey)
    }

    /// iCloud changed these keys under us: reread what is cached.
    func syncedPreferencesChanged(_ keys: Set<String>) {
        if keys.contains(favoritesKey) || keys.contains(unfavoritedKey) { loadFavorites() }
    }

    // MARK: - Recently watched

    /// `channel` started playing, full screen or in multiview: it heads
    /// Recently Watched now, and For You learns from it once it has played a
    /// minute, so channel surfing teaches nothing. Cancel the returned task
    /// when it stops playing.
    func beganWatching(_ channel: UnifiedChannel) -> Task<Void, Never> {
        noteWatched(channel)
        return Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled else { return }
            self?.recordViewing(channel)
        }
    }

    /// Erases what For You has learned. Recently Watched is untouched.
    func forgetViewings() {
        viewings = []
        userDefaults.removeObject(forKey: viewingsKey)
    }

    private func noteWatched(_ channel: UnifiedChannel) {
        var ids = recentChannelIds.filter { $0 != channel.id }
        ids.insert(channel.id, at: 0)
        recentChannelIds = Array(ids.prefix(12))
        userDefaults.set(recentChannelIds, forKey: recentsKey)
    }

    /// Learns from `channel`'s programme right now, when suggestions are on.
    private func recordViewing(_ channel: UnifiedChannel) {
        guard suggestionsEnabled else { return }
        let program = getCurrentProgram(for: channel).flatMap { $0.id.contains(":placeholder:") ? nil : $0 }
        viewings.append(LiveViewing(
            channelId: channel.id, at: Date(), title: program?.title,
            labels: LiveGenre.specificLabels(of: program).sorted(),
            genre: LiveGenre.of(channel, airing: program, guide: epg[channel.id] ?? [])?.rawValue))
        viewings = Array(viewings.suffix(300))
        if let data = try? JSONEncoder().encode(viewings) {
            userDefaults.set(data, forKey: viewingsKey)
        }
    }

    // MARK: - Stream URL

    /// The Dispatcharr server behind a channel and its proxy channel uuid, for
    /// stream switching. nil for any other source and for Xtream-form URLs.
    func dispatcharrChannel(for channel: UnifiedChannel) -> (service: DispatcharrService, uuid: String)? {
        guard let service = (providers[channel.sourceId] as? IPTVProvider)?.dispatcharrService,
              service.apiToken != nil,
              let uuid = channel.streamURL.flatMap(DispatcharrService.channelUUID(fromStreamURL:))
        else { return nil }
        return (service, uuid)
    }

    /// Resolve a PLAYABLE stream URL, performing any session setup on the
    /// provider's side first (a Jellyfin channel opens a live stream before it plays).
    func resolveStreamURL(for channel: UnifiedChannel) async throws -> URL? {
        guard let provider = providers[channel.sourceId] else {
            return channel.streamURL
        }
        return try await provider.resolveStreamURL(for: channel)
    }
}
