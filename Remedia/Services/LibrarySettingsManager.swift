// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  LibrarySettingsManager.swift
//  Remedia
//
//  Manages library visibility and ordering preferences
//

import Foundation
import Combine

/// Manages user preferences for library visibility and ordering in the sidebar
@MainActor
class LibrarySettingsManager: ObservableObject {
    static let shared = LibrarySettingsManager()

    // MARK: - Published State

    /// Library keys that are hidden from the sidebar
    @Published var hiddenLibraryKeys: Set<String> {
        didSet {
            if !isLoading { saveHiddenLibraries() }
        }
    }

    /// Ordered list of library keys (libraries not in this list appear at the end in default order)
    @Published var libraryOrder: [String] {
        didSet {
            if !isLoading { saveLibraryOrder() }
        }
    }

    /// Per-library sort options (libraryKey -> sort option)
    @Published var librarySortOptions: [String: LibrarySortOption] = [:] {
        didSet {
            if !isLoading { saveSortOptions() }
        }
    }

    /// True while stored values are read into the properties above. Reading must not write: a fresh device's
    /// defaults would look like choices to iCloud and beat a configured device's.
    private var isLoading = false

    // MARK: - UserDefaults Keys (base keys - user ID is appended)

    private let userDefaults = UserDefaults.standard
    private let hiddenLibrariesBaseKey = "hiddenLibraryKeys"
    private let libraryOrderBaseKey = "libraryOrder"
    private let sortOptionsBaseKey = "librarySortOptions"
    /// The order across every server. Each server's own list keeps its libraries'
    /// relative order; this one says how they interleave.
    private let combinedOrderBaseKey = "libraryOrderAllServers"

    /// Retired. Kept only so `loadSettings`
    /// can delete what old builds wrote; see the Home Screen Visibility note.
    private let retiredHomeVisibilityBaseKeys =
        ["librariesShownOnHome", "homeVisibilityConfigured"]

    /// The signed-in servers whose libraries' settings are loaded. Their keys
    /// are saved under the server and its own signed-in user.
    private var providerScopes: [ProviderScope] = []

    struct ProviderScope: Equatable {
        let providerID: String
        /// The provider's signed-in user, nil when it has none.
        let accountID: String?
    }

    // MARK: - Initialization

    // Remedia: not private, so a test can build the settings again as a launch does.
    init() {
        // Initialize with empty values - will be loaded when user is set
        self.hiddenLibraryKeys = []
        self.libraryOrder = []
        // Remedia: no empty sort map is assigned here. The property has its value already, so the
        // assignment ran its didSet, which saved an empty map at every launch, over the saved sorts.
        loadSettings()
    }

    // MARK: - Stored keys

    /// Where one server's own hidden or order list is saved.
    private func providerKey(_ baseKey: String, _ scope: ProviderScope) -> String {
        "\(baseKey)_provider_\(scope.providerID)" + (scope.accountID.map { "_\($0)" } ?? "")
    }

    /// The server a provider key belongs to (`MediaLibrary.settingsKey` is
    /// "<providerID>/<library id>").
    private static func providerID(ofKey key: String) -> String {
        String(key.prefix { $0 != "/" })
    }

    /// The sidebar's own rows plus each loaded server's libraries.
    private func storedKeys(_ baseKey: String) -> [String] {
        let rows = (userDefaults.array(forKey: baseKey) as? [String] ?? [])
            .filter { !Self.isProviderKey($0) }
        let providers = providerScopes.flatMap {
            userDefaults.array(forKey: providerKey(baseKey, $0)) as? [String] ?? []
        }
        return rows + providers
    }

    /// Splits `keys` back into the sidebar's own rows and each server's.
    private func save(_ keys: [String], baseKey: String) {
        write(keys.filter { !Self.isProviderKey($0) }, forKey: baseKey)
        for scope in providerScopes {
            write(keys.filter { Self.isProviderKey($0) && Self.providerID(ofKey: $0) == scope.providerID },
                  forKey: providerKey(baseKey, scope))
        }
    }

    /// Writes a list only when it differs from what is stored (an unchanged rewrite is still a write to iCloud).
    private func write(_ list: [String], forKey key: String) {
        guard userDefaults.stringArray(forKey: key) != list else { return }
        userDefaults.set(list, forKey: key)
    }

    /// Called by `MediaProviderRegistry` whenever sign-ins change: loads the
    /// signed-in servers' library settings in place of the last set.
    func setProviderScopes(_ scopes: [ProviderScope]) {
        guard scopes != providerScopes else { return }
        providerScopes = scopes
        loadSettings()
    }

    /// Load settings from UserDefaults
    private func loadSettings() {
        isLoading = true
        defer { isLoading = false }
        self.hiddenLibraryKeys = Set(storedKeys(hiddenLibrariesBaseKey))
        let combined = userDefaults.array(forKey: combinedOrderBaseKey) as? [String] ?? []
        self.libraryOrder = Self.arrange(storedKeys(libraryOrderBaseKey), key: { $0 }, savedOrder: combined)
        seedSidebarOrderIfNeeded()

        pruneRetiredHomeVisibilityKeys()

        // Load per-library sort options
        if let sortData = userDefaults.data(forKey: sortOptionsBaseKey),
           let sortOptions = try? JSONDecoder().decode([String: LibrarySortOption].self, from: sortData) {
            self.librarySortOptions = sortOptions
        } else {
            self.librarySortOptions = [:]
        }

    }

    /// iCloud changed a key this manager caches.
    func reloadFromDefaults() {
        loadSettings()
    }

    // MARK: - Public Methods

    /// Sidebar visibility is this device's preference.
    func isLibraryVisible(_ libraryKey: String) -> Bool {
        !hiddenLibraryKeys.contains(libraryKey)
    }

    /// Toggle library visibility in the sidebar, and so on Home too.
    func toggleVisibility(for libraryKey: String) {
        if hiddenLibraryKeys.contains(libraryKey) {
            hiddenLibraryKeys.remove(libraryKey)
        } else {
            hiddenLibraryKeys.insert(libraryKey)
        }
    }

    /// Show a library in the sidebar, and so on Home too.
    func showLibrary(_ libraryKey: String) {
        hiddenLibraryKeys.remove(libraryKey)
    }

    /// Hide a library from sidebar
    func hideLibrary(_ libraryKey: String) {
        hiddenLibraryKeys.insert(libraryKey)
    }

    // MARK: - Home Screen Visibility
    //
    // Home visibility is the sidebar toggle, and per-row control is `HomeRowSettings`. Do not add
    // another.

    /// Move a library in the order list
    /// - Parameters:
    ///   - fromIndex: Source index in the ordered list
    ///   - toIndex: Destination index in the ordered list
    func moveLibrary(from fromIndex: Int, to toIndex: Int) {
        guard fromIndex != toIndex,
              fromIndex >= 0, fromIndex < libraryOrder.count,
              toIndex >= 0, toIndex <= libraryOrder.count else {
            return
        }

        let key = libraryOrder.remove(at: fromIndex)
        let adjustedIndex = toIndex > fromIndex ? toIndex - 1 : toIndex
        libraryOrder.insert(key, at: min(adjustedIndex, libraryOrder.count))
    }

    /// A server library's key (`MediaLibrary.settingsKey`), as opposed to an
    /// app row's.
    nonisolated static func isProviderKey(_ key: String) -> Bool {
        key.contains(":") && !SidebarArrangement.isAppRow(key)
    }

    /// A server's libraries as the sidebar lists them: hidden ones dropped,
    /// ordered ones first in their saved order, the rest in server order.
    func filterAndSort(_ libraries: [MediaLibrary]) -> [MediaLibrary] {
        sort(libraries).filter { isLibraryVisible($0.settingsKey) }
    }

    /// Saved order first, the rest in server order; hidden ones keep their place.
    func sort(_ libraries: [MediaLibrary]) -> [MediaLibrary] {
        let rank = Dictionary(libraryOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return libraries.enumerated()
            .sorted { (rank[$0.element.settingsKey] ?? .max, $0.offset) < (rank[$1.element.settingsKey] ?? .max, $1.offset) }
            .map(\.element)
    }

    /// Every server's libraries in the one sidebar and Home order. `items`
    /// come grouped by server.
    func arrange<T>(_ items: [T], key: (T) -> String) -> [T] {
        Self.arrange(items, key: key, savedOrder: libraryOrder)
    }

    /// Saved keys first, in saved order. An unsaved key (a new library) goes right
    /// after the last of its own server's, so it never splits a server's run; one
    /// whose server has none saved goes last.
    nonisolated static func arrange<T>(_ items: [T], key: (T) -> String, savedOrder: [String]) -> [T] {
        let rank = Dictionary(savedOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        var result = items.filter { rank[key($0)] != nil }.sorted { rank[key($0)]! < rank[key($1)]! }
        for item in items where rank[key(item)] == nil {
            let server = serverID(ofKey: key(item))
            if let last = result.lastIndex(where: { serverID(ofKey: key($0)) == server }) {
                result.insert(item, at: last + 1)
            } else {
                result.append(item)
            }
        }
        return result
    }

    /// The server a key belongs to: the provider id of a "<providerID>/<library id>"
    /// key, else "".
    nonisolated static func serverID(ofKey key: String) -> String {
        isProviderKey(key) ? String(key.prefix { $0 != "/" }) : ""
    }

    /// Whether each server's libraries sit together in `keys`, so the sidebar can
    /// head them with the server's name instead of badging each one.
    nonisolated static func isGroupedByServer(_ keys: [String]) -> Bool {
        var seen: Set<String> = []
        var current: String?
        for key in keys {
            let server = serverID(ofKey: key)
            guard server != current else { continue }
            guard seen.insert(server).inserted else { return false }
            current = server
        }
        return true
    }

    /// One step up or down within `keys` (the libraries in displayed order).
    /// Rewrites `libraryOrder` as that run followed by every other key, so
    /// nothing is dropped. A step off either end of the run does nothing.
    func moveLibrary(key: String, up: Bool, among keys: [String]) {
        var run = keys
        guard let i = run.firstIndex(of: key) else { return }
        let j = up ? i - 1 : i + 1
        guard run.indices.contains(j) else { return }
        run.swapAt(i, j)
        libraryOrder = run + libraryOrder.filter { !run.contains($0) }
    }

    /// Show every library in the sidebar, and so on Home too. Other rows keep theirs.
    func showAllLibraries() {
        hiddenLibraryKeys = hiddenLibraryKeys.filter(SidebarArrangement.isAppRow)
    }

    /// Hide every library from the sidebar. Other rows keep theirs.
    func hideAllLibraries(_ allLibraryKeys: [String]) {
        hiddenLibraryKeys = hiddenLibraryKeys.filter(SidebarArrangement.isAppRow).union(allLibraryKeys)
    }

    // MARK: - Sidebar rows

    /// One step up or down among the sidebar's shown rows (`visible`, in order).
    func moveSidebarRow(key: String, up: Bool, visible: [String]) {
        libraryOrder = SidebarArrangement.move(key, up: up, visible: visible, order: libraryOrder)
    }

    /// A Playlists row's visibility. The retired Show Playlists toggle hid them all.
    func isPlaylistsRowVisible(_ key: String) -> Bool {
        !hiddenLibraryKeys.contains(key) && !hiddenLibraryKeys.contains(SidebarArrangement.allPlaylistsHidden)
    }

    /// `allKeys`: every server's Playlists key, so turning one on keeps the others off.
    func setPlaylistsRow(_ key: String, visible: Bool, allKeys: [String]) {
        var hidden = hiddenLibraryKeys
        if hidden.remove(SidebarArrangement.allPlaylistsHidden) != nil { hidden.formUnion(allKeys) }
        if visible { hidden.remove(key) } else { hidden.insert(key) }
        hiddenLibraryKeys = hidden
    }

    /// Settings > Sidebar > Reset: the default order with every row shown.
    func resetSidebar() {
        hiddenLibraryKeys = []
        libraryOrder = SidebarArrangement.seed(libraryOrder: [], liveTVAbove: false)
    }

    /// The first load on a build with an arrangeable sidebar keeps today's layout.
    private func seedSidebarOrderIfNeeded() {
        guard !SidebarArrangement.isSeeded(libraryOrder) else { return }
        let flag = { (key: String, fallback: Bool) in self.userDefaults.object(forKey: key) as? Bool ?? fallback }
        libraryOrder = SidebarArrangement.seed(libraryOrder: libraryOrder,
                                               liveTVAbove: flag("liveTVAboveLibraries", false))
        if !flag("showPlaylistsTab", true) { hiddenLibraryKeys.insert(SidebarArrangement.allPlaylistsHidden) }
    }

    // MARK: - Sort Options

    /// Get the sort option for a specific library
    /// - Parameter libraryKey: The library key
    /// - Returns: The configured sort option, or `.addedAtDesc` as default
    func getSortOption(for libraryKey: String) -> LibrarySortOption {
        // Remedia: from A to Z until a sort is chosen for the library (RemediaLibrarySort).
        RemediaLibrarySort.opening(chosen: librarySortOptions[libraryKey])
    }

    /// Set the sort option for a specific library
    /// - Parameters:
    ///   - option: The sort option to use
    ///   - libraryKey: The library key
    func setSortOption(_ option: LibrarySortOption, for libraryKey: String) {
        librarySortOptions[libraryKey] = option
    }

    // MARK: - View mode

    private let viewModeBaseKey = "libraryViewMode"

    /// The view this profile last left the library on.
    func viewMode(_ libraryKey: String) -> LibraryViewMode {
        (userDefaults.dictionary(forKey: viewModeBaseKey)?[libraryKey] as? String)
            .flatMap(LibraryViewMode.init) ?? .titles
    }

    func setViewMode(_ mode: LibraryViewMode, for libraryKey: String) {
        var modes = userDefaults.dictionary(forKey: viewModeBaseKey) ?? [:]
        modes[libraryKey] = mode.rawValue
        userDefaults.set(modes, forKey: viewModeBaseKey)
    }

    // MARK: - MediaLibrary SortOption persistence
    //
    // Independent of LibrarySortOption above. Keyed by a distinct prefix so
    // they never collide. Stable string mapping (explicit switch) — NOT
    // String(describing:) which is unstable across compiler versions.

    private let mediaSortBaseKey = "mediaLibrarySort"

    private func mediaSortKey(for libraryKey: String) -> String {
        "\(mediaSortBaseKey).\(libraryKey)"
    }

    private func sortOptionString(_ option: SortOption) -> String {
        switch option {
        case .titleAsc:        return "titleAsc"
        case .titleDesc:       return "titleDesc"
        case .releaseDateDesc: return "releaseDateDesc"
        case .addedAtDesc:     return "addedAtDesc"
        case .addedAtAsc:      return "addedAtAsc"
        case .releaseDateAsc:  return "releaseDateAsc"
        case .lastContentAddedDesc: return "lastContentAddedDesc"
        case .ratingDesc:      return "ratingDesc"
        }
    }

    private func sortOptionFromString(_ string: String) -> SortOption? {
        switch string {
        case "titleAsc":        return .titleAsc
        case "titleDesc":       return .titleDesc
        case "releaseDateDesc": return .releaseDateDesc
        case "addedAtDesc":     return .addedAtDesc
        case "addedAtAsc":      return .addedAtAsc
        case "releaseDateAsc":  return .releaseDateAsc
        case "lastContentAddedDesc": return .lastContentAddedDesc
        case "ratingDesc":      return .ratingDesc
        default:                return nil
        }
    }

    /// Returns the persisted SortOption for a given library, or nil if none stored.
    func getMediaSortOption(for libraryKey: String) -> SortOption? {
        guard let raw = userDefaults.string(forKey: mediaSortKey(for: libraryKey)) else { return nil }
        return sortOptionFromString(raw)
    }

    /// Persists a SortOption for a given library.
    func setMediaSortOption(_ option: SortOption, for libraryKey: String) {
        userDefaults.set(sortOptionString(option), forKey: mediaSortKey(for: libraryKey))
    }

    // MARK: - Private Methods

    private func saveHiddenLibraries() {
        // Sorted: a Set's order changes per launch, which iCloud would read as an edit.
        save(hiddenLibraryKeys.sorted(), baseKey: hiddenLibrariesBaseKey)
    }

    private func saveLibraryOrder() {
        save(libraryOrder, baseKey: libraryOrderBaseKey)
        write(libraryOrder, forKey: combinedOrderBaseKey)
    }

    /// Drop what older builds wrote for the retired shown-on-Home set, so a
    /// long-lived install does not carry dead keys forever.
    private func pruneRetiredHomeVisibilityKeys() {
        for base in retiredHomeVisibilityBaseKeys {
            userDefaults.removeObject(forKey: base)
        }
    }

    private func saveSortOptions() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        if let data = try? encoder.encode(librarySortOptions), userDefaults.data(forKey: sortOptionsBaseKey) != data {
            userDefaults.set(data, forKey: sortOptionsBaseKey)
        }
    }
}

extension MediaLibrary {
    /// Key in `LibrarySettingsManager`'s hidden and order lists and its
    /// per-library sort. Carries the provider, so the same library id on two
    /// servers gives two keys (`isProviderKey`).
    var settingsKey: String { "\(providerID)/\(id)" }
}
