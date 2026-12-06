// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// Settings: the Jellyfin server and its users, Seerr, Live TV, Playback, Appearance, iCloud Sync
/// and About. Each row is one the Apple TV has and the Vision Pro reads; there is no row that sets
/// nothing here (no Top Shelf, Startup Video or input diagnostics).
struct VisionSettingsView: View {
    @EnvironmentObject private var browse: BrowseStore
    @ObservedObject private var sync = CloudSync.shared
    @ObservedObject var gate: VisionProfileGate

    var body: some View {
        let _ = gate.roster
        List {
            Section {
                NavigationLink { VisionJellyfinSettings(gate: gate) } label: {
                    LabeledContent { Text(JellyfinSession.account == nil ? String(localized: "Add") : String(localized: "Connected")) } label: {
                        Label("Jellyfin Server", systemImage: "server.rack")
                    }
                }
                if JellyfinSession.account != nil {
                    NavigationLink { VisionSeerrSettings() } label: {
                        LabeledContent { Text(RemediaSeerr.account == nil ? String(localized: "Add") : String(localized: "Connected")) } label: {
                            Label("Seerr", systemImage: "plus.magnifyingglass")
                        }
                    }
                }
            }
            Section {
                NavigationLink { VisionLiveTVSettingsView() } label: { Label("Live TV", systemImage: "play.tv") }
                NavigationLink { VisionPlaybackSettingsView() } label: { Label("Playback", systemImage: "play.rectangle") }
                NavigationLink { VisionAppearanceSettings() } label: { Label("Appearance", systemImage: "paintbrush") }
            }
            // A profile with limits does not decide for the other devices.
            if !RemediaProfiles.activeHasLimits {
                Section {
                    Toggle("iCloud Sync", isOn: Binding(get: { sync.isEnabled }, set: {
                        RemediaSyncReport.shared.forget()
                        sync.setEnabled($0)
                    }))
                } footer: {
                    Text(Self.syncWords(enabled: sync.isEnabled, status: sync.status, signIns: RemediaSyncReport.shared.signIns))
                }
            }
            Section {
                NavigationLink { VisionCacheSettings() } label: { Label("Cache & Storage", systemImage: "internaldrive") }
                NavigationLink { VisionAboutSettings() } label: { Label("About", systemImage: "info.circle") }
            }
        }
        .navigationTitle("Settings")
    }

    static func syncWords(enabled: Bool, status: CloudSyncStatus, signIns: RemediaSyncReport.SignIns) -> String {
        guard enabled else {
            return String(localized: "Keeps your settings, Seerr and Live TV sources the same on your other devices. Sign-ins are stored encrypted in iCloud.")
        }
        if status == .noAccount { return String(localized: "Sign in to iCloud on this device") }
        if case .refused = signIns { return String(localized: "On, Settings Only") }
        return String(localized: "On")
    }
}

/// Appearance: what the sidebar lists under a movie library, what Home shows and in what order,
/// what a library's page lists, and the sidebar's libraries and their order.
struct VisionAppearanceSettings: View {
    @EnvironmentObject private var browse: BrowseStore
    /// The Apple TV's keys for Appearance > Library.
    @AppStorage("showLibraryHero") private var libraryHero = true
    @AppStorage("showLibraryRecentRows") private var recentRows = true
    @State private var revision = 0
    @State private var confirmingSidebarReset = false

    var body: some View {
        let _ = revision
        Form {
            if JellyfinSession.account != nil {
                // A card in the corner when a title is added while the app is open.
                Section {
                    Toggle("New Title Cards", isOn: binding(get: { RemediaNewTitleCards.isSwitchedOn },
                                                            set: { RemediaNewTitleCards.isSwitchedOn = $0 }))
                }
                Section("Sidebar") {
                    Toggle("Collections in Sidebar", isOn: Bindable(RemediaSidebarSwitch.collections).isOn)
                    Toggle("Time Machine in Sidebar", isOn: Bindable(RemediaSidebarSwitch.timeMachine).isOn)
                    Toggle("Journeys in Sidebar", isOn: Bindable(RemediaJourneyPlace.shared).inSidebar)
                }
            }
            if JellyfinSession.account != nil {
                // A title's clips: in a top picture, and behind a title's own page (`RemediaTeasers`).
                Section("Teasers") {
                    Toggle("Hero Rotation", isOn: binding(get: { RemediaTeasers.inHeroRotation },
                                                          set: { RemediaTeasers.inHeroRotation = $0 }))
                    Toggle("Backdrop", isOn: binding(get: { RemediaTeasers.inBackdrop }, set: { RemediaTeasers.inBackdrop = $0 }))
                }
            }
            Section("Hero") {
                ForEach(HeroSources.Source.allCases.filter { !$0.isFavorites || browse.offersFavorites }, id: \.self) { source in
                    Toggle(source.title, isOn: binding(get: { HeroSources.isOn(source) }, set: { HeroSources.set(source, on: $0) }))
                }
            }
            Section("Home") {
                NavigationLink("Rows") { VisionHomeRowsSettings() }
            }
            // A library's, a network's, a genre's and a mood's page read both (`VisionRowsPage`).
            Section("Library") {
                Toggle("Hero", isOn: $libraryHero)
                Toggle("Recent Rows", isOn: $recentRows)
            }
            if JellyfinSession.account != nil {
                Section("Movie Libraries") {
                    libraryToggle("Continue Watching", .moviesContinueWatching)
                    libraryToggle("Collections Row", .moviesCollectionsRow)
                }
                Section("TV Show Libraries") {
                    libraryToggle("Continue Watching", .showsContinueWatching)
                    libraryToggle("Poster View", .showsPosters)
                }
            }
            if !browse.libraries.isEmpty {
                let libraries = VisionSidebarOrder.arranged(browse.libraries.sidebarOrder(servers: browse.providerOrder))
                Section {
                    Button("Reset", role: .destructive) { confirmingSidebarReset = true }
                    Button("Add All") { browse.setSidebarLibraries(browse.libraries, shown: true) }
                    Button("Remove All", role: .destructive) { browse.setSidebarLibraries(browse.libraries, shown: false) }
                }
                Section {
                    ForEach(libraries) { library in
                        Toggle(isOn: binding(get: { browse.isSidebarLibraryShown(library) },
                                             set: { browse.setSidebarLibrary(library, shown: $0) })) {
                            Text(verbatim: browse.labels.title(library.title, providerID: library.providerID))
                        }
                    }
                    .onMove { VisionSidebarOrder.move(from: $0, to: $1, among: libraries); revision += 1; browse.homeSettingsRevision += 1 }
                } header: {
                    Text("Sidebar Libraries")
                } footer: {
                    Text("Hidden libraries stay on the server and are left out of the sidebar and Home.")
                }
            }
        }
        .navigationTitle("Appearance")
        // The sidebar's libraries reorder only in edit mode, as a List's rows do on visionOS.
        .toolbar { if !browse.libraries.isEmpty { EditButton() } }
        .confirmationDialog("Reset the Sidebar?", isPresented: $confirmingSidebarReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) {
                VisionSidebarOrder.reset()
                browse.setSidebarLibraries(browse.libraries, shown: true)
                revision += 1
                browse.homeSettingsRevision += 1
            }
        } message: {
            Text("Every row comes back in the original order. Home follows the library order.")
        }
    }

    /// Home's Networks row, as Settings hides it on every device.
    static let networksID = "remedia.networks"

    private func libraryToggle(_ title: LocalizedStringKey, _ one: RemediaLibrarySwitch) -> some View {
        Toggle(title, isOn: binding(get: { one.isOn() }, set: { one.set($0) }))
    }

    /// What is kept outside SwiftUI is read again after each change.
    private func binding(get: @escaping () -> Bool, set: @escaping (Bool) -> Void) -> Binding<Bool> {
        Binding(get: get, set: { set($0); revision += 1; browse.homeSettingsRevision += 1 })
    }
}

private extension HeroSources.Source {
    var isFavorites: Bool { self == .favoriteMovies || self == .favoriteShows }

    var title: LocalizedStringKey {
        switch self {
        // The Apple TV calls it Automatic: with no backend it shows titles from Home's rows.
        case .trending: "Automatic"
        case .continueWatching: "Continue Watching"
        case .recentlyAdded: "Recently Added"
        case .favoriteMovies: "Favorite Movies"
        case .favoriteShows: "Favorite TV Shows"
        }
    }
}

/// About: the version, and the licenses every build has to carry.
struct VisionAboutSettings: View {
    private static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        List {
            LabeledContent("Version", value: Self.version)
            if JellyfinSession.account != nil { VisionSendLogRow() }
            Section("Remedia") {
                Text(OpenSourceLicenses.appLicense).font(.footnote).foregroundStyle(.secondary)
            }
            Section("Open Source Software") {
                ForEach(OpenSourceLicenses.entries, id: \.name) { entry in
                    NavigationLink(entry.name) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 20) {
                                Text(entry.summary).font(.subheadline)
                                Text(entry.licenseText).font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                            .padding()
                        }
                        .navigationTitle(entry.name)
                    }
                }
            }
            Section("Corresponding Source") {
                if let url = URL(string: OpenSourceLicenses.ffmpegSourceURL) { Link("FFmpeg Build Scripts and Sources", destination: url) }
                if let url = URL(string: OpenSourceLicenses.aetherSourceURL) { Link("AetherEngine", destination: url) }
            }
        }
        .navigationTitle("About")
    }
}
