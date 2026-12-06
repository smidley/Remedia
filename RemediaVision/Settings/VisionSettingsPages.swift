// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

// The Settings pages the Apple TV has under Appearance, Playback and Cache & Storage, with the
// Apple TV's keys and words: Home's rows and their order, the sidebar's library order, Content
// Filtering, and Cache & Storage.

// MARK: - Sidebar order

/// The sidebar's library order, kept in the list the Apple TV keeps its sidebar's order in
/// (`libraryOrderAllServers`, which iCloud Sync carries). That list also holds the Apple TV's own
/// rows (`#favorites`, `#libraries`, `#livetv`); they keep their places. With nothing saved, the
/// sidebar's own order stands.
enum VisionSidebarOrder {
    static let storageKey = "libraryOrderAllServers"

    private static var saved: [String] { UserDefaults.standard.stringArray(forKey: storageKey) ?? [] }

    /// `libraries` in the saved order; one the order does not hold goes after its server's last.
    static func arranged(_ libraries: [MediaLibrary]) -> [MediaLibrary] {
        let byKey = Dictionary(libraries.map { ($0.settingsKey, $0) }, uniquingKeysWith: { first, _ in first })
        return SidebarArrangement.arrange(libraries.map(\.settingsKey), order: saved).compactMap { byKey[$0] }
    }

    /// A drag in Settings over `libraries`, the list as it is shown: one step at a time, as the
    /// Apple TV's hold-to-move takes it.
    static func move(from source: IndexSet, to destination: Int, among libraries: [MediaLibrary]) {
        guard let from = source.first, libraries.indices.contains(from) else { return }
        let to = destination > from ? destination - 1 : destination
        let key = libraries[from].settingsKey
        var visible = libraries.map(\.settingsKey)
        var order = SidebarArrangement.isSeeded(saved) ? saved : SidebarArrangement.seed(libraryOrder: saved, liveTVAbove: false)
        for _ in 0..<abs(to - from) {
            order = SidebarArrangement.move(key, up: to < from, visible: visible, order: order)
            visible = SidebarArrangement.arrange(visible, order: order)
        }
        UserDefaults.standard.set(order, forKey: storageKey)
    }

    /// Every row back in its original order and shown, as the Apple TV's Reset puts it: the combined
    /// list seeded, and each signed-in server's own order and hidden list emptied
    /// (`LibrarySettingsManager.resetSidebar`, keys from its `providerKey`).
    static func reset() {
        let defaults = UserDefaults.standard
        defaults.set(SidebarArrangement.seed(libraryOrder: [], liveTVAbove: false), forKey: storageKey)
        for provider in MediaProviderRegistry.shared.secondaryProviders {
            let scope = "_provider_\(provider.id)" + (provider.accountID.map { "_\($0)" } ?? "")
            for base in ["libraryOrder", "hiddenLibraryKeys"] { defaults.set([String](), forKey: base + scope) }
        }
    }
}

// MARK: - Home rows

/// Settings > Appearance > Home > Rows: Home's rows in Home's order, the ones that are on first
/// (drag to move one), then under "Hidden from Home" the ones that are off; and Reset.
struct VisionHomeRowsSettings: View {
    @EnvironmentObject private var browse: BrowseStore
    @AppStorage(VisionHomeExtras.seasonalKey) private var seasonal = true
    @State private var revision = 0
    @State private var confirmingReset = false

    var body: some View {
        let _ = (revision, browse.homeSettingsRevision)
        let entries = browse.homeRowEntries
        let shown = entries.filter(\.isOn)
        let hidden = entries.filter { !$0.isOn }
        let switches = self.switches
        Form {
            Section {
                Button("Reset", role: .destructive) { confirmingReset = true }
            }
            Section {
                ForEach(shown) { row($0) }
                    .onMove { Self.move(from: $0, to: $1, among: shown + hidden); revision += 1 }
                ForEach(switches.filter { $0.isOn.wrappedValue }) { Toggle($0.title, isOn: $0.isOn) }
            } footer: {
                Text("Choose what appears on Home and in what order.")
            }
            if !hidden.isEmpty || switches.contains(where: { !$0.isOn.wrappedValue }) {
                Section("Hidden from Home") {
                    ForEach(hidden) { row($0) }
                    ForEach(switches.filter { !$0.isOn.wrappedValue }) { Toggle($0.title, isOn: $0.isOn) }
                }
            }
        }
        .navigationTitle("Rows")
        // A Form reorders only in edit mode on visionOS, as a List does (Apple's EditMode docs).
        .toolbar { EditButton() }
        .confirmationDialog("Reset Home Rows?", isPresented: $confirmingReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) { Self.reset(browse); revision += 1 }
        } message: {
            Text("Every row from your servers comes back in the original order. Favorites and playlists are turned off.")
        }
    }

    private struct Switch: Identifiable {
        let id: String
        let title: LocalizedStringKey
        let isOn: Binding<Bool>
    }

    /// The Apple TV's switches on this page: listed with the rows that are on or off, never moved.
    private var switches: [Switch] {
        var all: [Switch] = []
        if JellyfinSession.account != nil { all.append(Switch(id: "seasonal", title: "Seasonal", isOn: $seasonal)) }
        guard VisionHomeExtras.homeHasNetworks else { return all }
        all.append(Switch(id: "networks", title: "Networks", isOn: Binding(
            get: { !HomeRowSettings.isHidden(VisionAppearanceSettings.networksID) },
            set: { HomeRowSettings.setHidden(!$0, for: VisionAppearanceSettings.networksID); revision += 1 })))
        return all
    }

    private func row(_ entry: HomeRowEntry) -> some View {
        Toggle(isOn: Binding(get: { entry.isOn }, set: { browse.setHomeRow(entry, shown: $0); revision += 1 })) {
            Text(verbatim: entry.title)
        }
    }

    /// A drag among the rows that are on (`rows`: those, then the hidden ones, as the Apple TV
    /// passes them), saved as Home's order.
    static func move(from source: IndexSet, to destination: Int, among rows: [HomeRowEntry]) {
        guard let i = source.first, rows.indices.contains(i) else { return }
        HomeRowOrder.move(rows[i].id, to: destination > i ? destination - 1 : destination, among: rows.map(\.id))
    }

    /// Every row back in Home's own order, favorites and playlists off, and the holiday's section
    /// back on: the Apple TV's Reset.
    static func reset(_ browse: BrowseStore) {
        browse.resetHomeRows()
        UserDefaults.standard.set(true, forKey: VisionHomeExtras.seasonalKey)
        browse.homeSettingsRevision += 1
    }
}

// MARK: - Content Filtering

/// Settings > Playback > Content Filtering, the Apple TV's page: the filter, the language
/// categories with Profanity's strength and the user's own words, the scene categories, and the
/// filter list. Every key is `ContentFilterManager`'s, which the player reads.
struct VisionContentFilterSettings: View {
    @AppStorage(ContentFilterManager.Keys.enabled) private var filtering = false
    @AppStorage(ContentFilterManager.Keys.listSourceURL) private var filterList = ""
    @State private var revision = 0

    var body: some View {
        let _ = revision
        Form {
            Section {
                Toggle("Content Filter", isOn: $filtering)
            } footer: {
                Text("Mutes language and skips scenes on this device, without changing the file. Scene skips come from a filter list: a folder or address that holds a title's EDL list.")
            }
            Group {
                Section("Audio") {
                    Picker("Profanity", selection: Binding(get: { Self.profanity }, set: { Self.profanity = $0; revision += 1 })) {
                        Text("Off").tag(FilterSeverity?.none)
                        ForEach(FilterSeverity.allCases, id: \.self) { Text(Self.label($0)).tag(FilterSeverity?.some($0)) }
                    }
                    ForEach([FilterCategory.blasphemy, .slur, .sexualLanguage]) { category($0) }
                    NavigationLink { VisionCustomWordsSettings() } label: {
                        LabeledContent("Custom Words") {
                            let count = ContentFilterManager.customWords.count
                            Text(count == 0 ? String(localized: "None") : "\(count)")
                        }
                    }
                }
                Section("Visual") {
                    ForEach([FilterCategory.violence, .sexNudity, .frightening, .substances]) { category($0) }
                }
                Section {
                    TextField("Filter List URL", text: $filterList, prompt: Text("Optional"))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("Optional. A folder or address with per-title MCF or EDL filter files. From moviecontentfilter.com, download the EDL with your copy's times.")
                }
            }
            .disabled(!filtering)
        }
        .navigationTitle("Content Filtering")
        .onAppear { revision += 1 }
    }

    private func category(_ category: FilterCategory) -> some View {
        Toggle(category.displayName, isOn: Binding(
            get: { ContentFilterManager.Settings.load().isCategoryEnabled(category) },
            set: { UserDefaults.standard.set($0, forKey: category.enabledDefaultsKey); revision += 1 }))
    }

    /// Profanity's strength, the lowest severity that is muted; nil when the category is off.
    /// Picking a strength turns the category on, as on the Apple TV.
    static var profanity: FilterSeverity? {
        get {
            let settings = ContentFilterManager.Settings.load()
            return settings.isCategoryEnabled(.profanity) ? settings.profanityThreshold : nil
        }
        set {
            UserDefaults.standard.set(newValue != nil, forKey: FilterCategory.profanity.enabledDefaultsKey)
            if let newValue { UserDefaults.standard.set(newValue.rawValue, forKey: ContentFilterManager.Keys.profanityStrength) }
        }
    }

    static func label(_ severity: FilterSeverity) -> String {
        switch severity {
        case .mild: String(localized: "Mild and up")
        case .moderate: String(localized: "Moderate and up")
        case .strong: String(localized: "Strong only")
        }
    }
}

/// The user's own words to mute: a field to add one, then the words; swipe one to remove it.
struct VisionCustomWordsSettings: View {
    @State private var words = ContentFilterManager.customWords
    @State private var draft = ""

    var body: some View {
        Form {
            Section {
                TextField("Add Word", text: $draft, prompt: Text("Word or Phrase"))
                    .autocorrectionDisabled()
                    .onSubmit {
                        ContentFilterManager.addCustomWord(draft)
                        draft = ""
                        words = ContentFilterManager.customWords
                    }
            } footer: {
                Text("Your own words to mute, such as \"shut up\". Muted whenever the filter is on. A word matches only on its own, never inside another.")
            }
            if !words.isEmpty {
                Section {
                    ForEach(words, id: \.self) { Text(verbatim: $0) }
                        .onDelete { offsets in
                            let gone = Set(offsets.map { words[$0] })
                            ContentFilterManager.customWords.removeAll(where: gone.contains)
                            words = ContentFilterManager.customWords
                        }
                }
            }
        }
        .navigationTitle("Custom Words")
    }
}

// MARK: - Cache & Storage

/// Settings > Cache & Storage: reload every server's libraries, or drop the cached artwork too.
struct VisionCacheSettings: View {
    @EnvironmentObject private var browse: BrowseStore
    @State private var confirmingRefresh = false
    @State private var confirmingClear = false

    var body: some View {
        Form {
            Section {
                Button("Force Refresh Libraries") { confirmingRefresh = true }
            } footer: {
                Text("Reloads your libraries from all your servers. Cached images are kept.")
            }
            Section {
                Button("Clear All Cache", role: .destructive) { confirmingClear = true }
            } footer: {
                Text("Removes all cached images and metadata. They download again as needed.")
            }
        }
        .navigationTitle("Cache & Storage")
        .confirmationDialog("Force Refresh Libraries?", isPresented: $confirmingRefresh, titleVisibility: .visible) {
            Button("Refresh") { Task { await Self.reload(browse) } }
        } message: {
            Text("This clears the metadata cache and reloads your libraries from all your servers.")
        }
        .confirmationDialog("Clear All Cache?", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("Clear Cache", role: .destructive) { Task { await Self.clearAll(browse) } }
        } message: {
            Text("Removes all cached images and metadata. Content will be re-downloaded.")
        }
    }

    static func clearAll(_ browse: BrowseStore) async {
        await VisionArtworkCache.shared.clear()
        await reload(browse)
    }

    /// Every server read again, and every open page with it, as the Apple TV's reload does.
    static func reload(_ browse: BrowseStore) async {
        NotificationCenter.default.post(name: .watchStateChanged, object: nil)
        await browse.watchStateDidChange()
    }
}
