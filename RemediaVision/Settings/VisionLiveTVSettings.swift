// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// Settings > Live TV: sources, favorites and suggestions. Live TV has one layout, the guide, so
/// there is no layout row. A profile with limits is offered no source to add, and cannot remove a
/// source the store holds back from it.
struct VisionLiveTVSettingsView: View {
    @ObservedObject private var store = LiveTVDataStore.shared
    @AppStorage(LiveTVDataStore.suggestionsKey) private var suggestions = true
    @AppStorage(VisionPlaybackController.keepPlayingInGuideKey) private var keepPlayingInGuide = true
    @AppStorage(VisionMultiview.confirmExitKey) private var confirmExitMultiview = true
    @State private var showingAddSource = false
    @State private var showingFavorites = false
    @State private var detailSourceID: String?
    @State private var askingToErase = false
    /// Bumped after a server's Live TV is shown or hidden, to re-read the hidden sources.
    @State private var hiddenRevision = 0

    var body: some View {
        let _ = hiddenRevision
        Form {
            Section {
                ForEach(VisionLiveSourceList.all(store)) { source in
                    LabeledContent {
                        HStack {
                            Text(VisionLiveSourceList.isHidden(source, store) ? String(localized: "Off")
                                 : source.isConnected ? String(localized: "\(source.channelCount) channels") : String(localized: "Offline"))
                                .foregroundStyle(.secondary)
                            Button("Details…") { detailSourceID = source.id }
                        }
                    } label: {
                        Label(source.displayName, systemImage: source.sourceType.iconName)
                    }
                }
                if !RemediaProfiles.activeHasLimits { Button("Add Source…") { showingAddSource = true } }
            } header: {
                Text("Sources")
            }

            Section {
                LabeledContent("Favorites") {
                    HStack {
                        if !store.favoriteIds.isEmpty { Text("\(store.favoriteIds.count)").foregroundStyle(.secondary) }
                        Button("Edit…") { showingFavorites = true }
                    }
                }
            }

            Section {
                Toggle("Keep Playing in Guide", isOn: $keepPlayingInGuide)
            } footer: {
                Text("When you close a live channel's window, it keeps playing with its sound in the corner of the Guide. Select it to return to its window.")
            }

            Section {
                Toggle("Confirm Exit Multiview", isOn: $confirmExitMultiview)
            } footer: {
                Text("Asks before closing multiview, so one press can't end every stream.")
            }

            Section {
                Toggle("Suggestions", isOn: $suggestions)
            } footer: {
                Text("For You picks channels from what you watch. It learns on this Vision Pro only.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Live TV")
        .sheet(isPresented: $showingAddSource) { VisionLiveAddSourceSheet() }
        .sheet(isPresented: $showingFavorites) { VisionLiveFavoritesSheet() }
        .sheet(isPresented: Binding(get: { detailSourceID != nil }, set: { if !$0 { detailSourceID = nil } })) {
            if let id = detailSourceID { VisionLiveSourceDetailSheet(sourceId: id, onVisibilityChange: { hiddenRevision += 1 }) }
        }
        .onChange(of: suggestions) { _, on in
            if !on { askingToErase = true }
        }
        .confirmationDialog("Erase What For You Learned?", isPresented: $askingToErase, titleVisibility: .visible) {
            Button("Erase", role: .destructive) { store.forgetViewings() }
            Button("Keep", role: .cancel) {}
        }
    }
}

/// One source: status, channel count, refresh and remove.
/// Sources for Settings: the active ones plus a server's Live TV the user hid, listed as Off.
@MainActor
enum VisionLiveSourceList {
    static func all(_ store: LiveTVDataStore) -> [LiveTVDataStore.LiveTVSourceInfo] {
        store.sources + [JellyfinLiveTVProvider.hiddenSource].compactMap { $0 }
    }

    static func isHidden(_ source: LiveTVDataStore.LiveTVSourceInfo, _ store: LiveTVDataStore) -> Bool {
        !store.sources.contains { $0.id == source.id }
    }
}

private struct VisionLiveSourceDetailSheet: View {
    let sourceId: String
    var onVisibilityChange: () -> Void = {}
    @ObservedObject private var store = LiveTVDataStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingRemove = false
    @State private var isRefreshing = false
    /// The save Edit Source opened, kept while its form is up.
    @State private var editing: RemediaSourceSave?

    private var source: LiveTVDataStore.LiveTVSourceInfo? { VisionLiveSourceList.all(store).first { $0.id == sourceId } }

    private var shownInLiveTV: Binding<Bool> {
        Binding(
            get: {
                switch source?.sourceType {
                case .jellyfin: !UserDefaults.standard.bool(forKey: JellyfinLiveTVProvider.hiddenKey)
                default: true
                }
            },
            set: { shown in
                switch source?.sourceType {
                case .jellyfin:
                    let sync = JellyfinLiveTVProvider.setHidden(!shown)
                    Task { await sync?.value; onVisibilityChange() }
                default: break
                }
            })
    }
    private var synced: Bool { CloudSync.shared.isSynced(accountID: LiveTVDataStore.syncID(forSource: sourceId)) }

    private func remove(_ scope: SignOutScope?) {
        Task {
            await store.removeSource(id: sourceId, scope: scope)
            dismiss()
        }
    }

    var body: some View {
        NavigationStack {
        VStack(spacing: 0) {
            Form {
                if let source {
                    Section(source.displayName) {
                        LabeledContent("Status", value: source.isConnected ? String(localized: "Connected") : String(localized: "Offline"))
                        LabeledContent("Channels", value: "\(source.channelCount)")
                        if let profile = source.channelProfile, !profile.isEmpty {
                            LabeledContent("Channel Profile", value: profile)
                        }
                    }
                    if source.sourceType.followsServer {
                        Section {
                            Toggle("Show in Live TV", isOn: shownInLiveTV)
                        }
                    }
                    Section {
                        Button {
                            isRefreshing = true
                            Task {
                                await store.refreshChannels()
                                await store.loadEPG(startDate: Date(), hours: LiveTVDataStore.refreshWindowHours)
                                isRefreshing = false
                            }
                        } label: {
                            HStack {
                                Text("Refresh Channels")
                                if isRefreshing { ProgressView() }
                            }
                        }
                        .disabled(isRefreshing)
                    }
                    // A server's own Live TV leaves with its sign-in.
                    if !source.sourceType.followsServer, !store.remediaIsWithheld(id: source.id) {
                        Section {
                            if RemediaSourceSave.saved()[source.id].flatMap({ VisionLiveSourceEdit.form(for: $0.type) }) != nil {
                                // Read as the form opens, once: the source can have changed since this page drew it,
                                // and the save keeps for the form's life whether its password is still the saved one.
                                Button("Edit Source") { editing = RemediaSourceSave(sourceID: source.id) }
                            }
                            Button("Remove Source…", role: .destructive) { confirmingRemove = true }
                                .confirmationDialog("Remove Source?", isPresented: $confirmingRemove, titleVisibility: .visible) {
                                    if synced {
                                        Button("This Device Only") { remove(.thisDevice) }
                                        Button("All Devices", role: .destructive) { remove(.everywhere) }
                                    } else {
                                        Button("Remove", role: .destructive) { remove(nil) }
                                    }
                                } message: {
                                    Text(synced
                                         ? String(localized: "\"\(source.displayName)\" is shared through iCloud. Remove it from this device only, or from every device?")
                                         : String(localized: "This will remove \"\(source.displayName)\" and all its channels from Live TV."))
                                }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
            }
            .padding(12)
        }
        .navigationDestination(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            if let editing, let form = VisionLiveSourceEdit.form(for: editing.was.type) {
                VisionLiveSourceEdit.view(form, edit: editing) { dismiss() }
            }
        }
        }
    }
}

/// Edit Source: a saved source's own form, filled in with what it was saved with, whose button saves.
/// Saving is adding, through the same check and add, run as that source's save (`RemediaSourceSave`):
/// a source saved under another address takes the old one's place and its channels' places; a
/// second save while one is out, a source that has gone and an address another source has are
/// refused; and a saved password goes only to the scheme, host and port it was saved for.
@MainActor
enum VisionLiveSourceEdit {
    enum Form: Equatable { case dispatcharr, xtream, tvheadend, playlist }

    /// The form a kind of source is added with. A Threadfin server is saved as its playlist. A
    /// server's own Live TV is changed on the server.
    static func form(for type: String) -> Form? {
        switch type {
        case "m3u": .playlist
        case "xtream": .xtream
        case "dispatcharr": .dispatcharr
        case "tvheadend": .tvheadend
        default: nil
        }
    }

    /// A save that fails says so: the source was being changed, not added.
    static func failure(_ error: Error, editing: Bool) -> LiveTVConnectError {
        let error = error as? LiveTVConnectError ?? .source(LiveTVSourceConnector.failureCopy(for: error))
        return editing ? LiveTVConnectError(title: String(localized: "Couldn't Save Source"), message: error.message) : error
    }

    @ViewBuilder
    static func view(_ form: Form, edit: RemediaSourceSave, saved: @escaping () -> Void) -> some View {
        switch form {
        case .dispatcharr: VisionLiveDispatcharrForm(edit: edit, onAdded: saved)
        case .xtream: VisionLiveXtreamForm(edit: edit, onAdded: saved)
        case .tvheadend: VisionLiveTvheadendForm(edit: edit, onAdded: saved)
        case .playlist: VisionLivePlaylistForm(edit: edit, onAdded: saved)
        }
    }
}

/// The app's own Live TV favorites in order: drag to reorder, Delete to remove.
private struct VisionLiveFavoritesSheet: View {
    @ObservedObject private var store = LiveTVDataStore.shared
    @Environment(\.dismiss) private var dismiss

    /// What `moveFavorites` offsets index: favorites whose channel is loaded.
    private var favorites: [UnifiedChannel] {
        let byId = Dictionary(store.channels.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return store.favoriteIds.compactMap { byId[$0] }
    }

    var body: some View {
        let favorites = favorites
        VStack(spacing: 0) {
            Text("Favorites").font(.headline).padding(.top, 16)
            List {
                ForEach(favorites) { channel in
                    HStack(spacing: 12) {
                        VisionImage(url: channel.logoURL).frame(width: 52, height: 32)
                        Text(channel.numberAndName)
                        Spacer()
                        Button { store.toggleFavorite(channel) } label: { Image(systemName: "star.slash") }
                                            .accessibilityLabel("Remove from Favorites")
                    }
                }
                .onMove { store.moveFavorites(fromOffsets: $0, toOffset: $1) }
                .onDelete { offsets in offsets.map { favorites[$0] }.forEach(store.toggleFavorite) }
            }
            .overlay {
                if favorites.isEmpty {
                    ContentUnavailableView("No Favorites Yet", systemImage: "star",
                                           description: Text("Touch and hold a channel in Live TV to add it."))
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
            }
            .padding(12)
        }
    }
}

// MARK: - Add Source

/// Picker named after what the user has, then a short form. Closes on success.
struct VisionLiveAddSourceSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            // No row for the Jellyfin server's own Live TV: it comes with the sign-in.
            List {
                Section("Your Server") {
                    NavigationLink {
                        VisionLiveDispatcharrForm { dismiss() }
                    } label: {
                        row("Dispatcharr", detail: "Channels, guide and recordings", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    NavigationLink {
                        VisionLiveTvheadendForm { dismiss() }
                    } label: {
                        row("Tvheadend", detail: "Channels, guide and recordings", systemImage: "tv")
                    }
                    NavigationLink {
                        VisionLiveThreadfinForm { dismiss() }
                    } label: {
                        row("Threadfin", detail: "Channels and guide", systemImage: "server.rack")
                    }
                }
                Section("Provider") {
                    NavigationLink {
                        VisionLiveXtreamForm { dismiss() }
                    } label: {
                        row("Xtream Codes", detail: "A server, username and password from your provider",
                            systemImage: "person.badge.key")
                    }
                    NavigationLink {
                        VisionLivePlaylistForm { dismiss() }
                    } label: {
                        row("Playlist URL", detail: "An M3U link from your provider", systemImage: "list.bullet")
                    }
                }
            }
            .navigationTitle("Add Source")
            .safeAreaInset(edge: .bottom, alignment: .trailing) {
                Button("Cancel") { dismiss() }.padding(12)
            }
        }
    }

    private func row(_ title: LocalizedStringKey, detail: LocalizedStringKey, systemImage: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: systemImage)
        }
        .padding(.vertical, 2)
    }
}

/// Runs a source check with the busy and failure state every add form shares. Under Edit Source
/// (`edit`) the check and add run as that source's save, and `password` is the form's field, which
/// the save empties once the address has changed.
@MainActor
private func addSource(
    isChecking: Binding<Bool>, failure: Binding<LiveTVConnectError?>, edit: RemediaSourceSave? = nil,
    password: Binding<String>? = nil, onAdded: @escaping () -> Void,
    build: () throws -> (request: Any, connect: () async throws -> Void)
) {
    do {
        let (request, connect) = try build()
        isChecking.wrappedValue = true
        Task {
            defer { isChecking.wrappedValue = false }
            do {
                if let edit {
                    try await edit.save(as: request, password: password?.wrappedValue ?? "",
                                        emptyPassword: { password?.wrappedValue = "" }, add: connect)
                } else {
                    try await connect()
                }
                onAdded()
            } catch {
                failure.wrappedValue = VisionLiveSourceEdit.failure(error, editing: edit != nil)
            }
        }
    } catch {
        failure.wrappedValue = VisionLiveSourceEdit.failure(error, editing: edit != nil)
    }
}

private struct VisionLiveDispatcharrForm: View {
    var edit: RemediaSourceSave?
    let onAdded: () -> Void
    @State private var address: String
    @State private var name: String
    @State private var username: String
    @State private var password: String
    @State private var profile: String
    @State private var isChecking = false
    @State private var failure: LiveTVConnectError?

    init(edit: RemediaSourceSave? = nil, onAdded: @escaping () -> Void) {
        self.edit = edit
        self.onAdded = onAdded
        _address = State(initialValue: edit?.was.baseURL ?? LiveTVSourceConnector.defaultAddress(for: .dispatcharr))
        _name = State(initialValue: edit?.was.name ?? "")
        _username = State(initialValue: edit?.was.username ?? "")
        _password = State(initialValue: edit?.password ?? "")
        _profile = State(initialValue: edit?.was.channelProfile ?? "")
    }

    var body: some View {
        Form {
            Section {
                VisionFormField("Address", text: $address, prompt: "Required", kind: .url)
            } header: {
                Text("Server")
            } footer: {
                Text("Your Dispatcharr server's address on your network, with its port.")
            }

            Section {
                VisionFormField("Username", text: $username, prompt: "Optional", kind: .username)
                VisionFormField("Password", text: $password, prompt: "Optional", kind: .password)
            } header: {
                Text("Dispatcharr Sign-In")
            } footer: {
                Text("Only needed to record. Leave both empty to just watch.")
            }

            Section {
                VisionFormField("Channel Profile", text: $profile, prompt: "All Channels", kind: .username)
                VisionFormField("Name", text: $name, prompt: LocalizedStringKey(LiveTVSourceConnector.defaultServerName))
            } header: {
                Text("Options")
            } footer: {
                Text("A channel profile shows only that profile's channels. The name is how this source appears in Live TV.")
            }

            VisionLiveAddButton(isChecking: isChecking, saves: edit != nil, action: add)
        }
        .formStyle(.grouped)
        .navigationTitle("Dispatcharr")
        .disabled(isChecking)
        .connectFailureAlert($failure)
    }

    private func add() {
        addSource(isChecking: $isChecking, failure: $failure, edit: edit, password: $password, onAdded: onAdded) {
            var request = try LiveTVSourceConnector().serverRequest(
                address: address, username: username, password: password, channelProfile: profile)
            // An edit hands a source over by its kind's id: an Xtream source saved from here would be left beside it.
            request.remediaTriesXtream = edit == nil
            let name = name.trimmingCharacters(in: .whitespaces)
            return (request, { try await LiveTVSourceConnector().connect(request, name: name) })
        }
    }
}

private struct VisionLiveXtreamForm: View {
    var edit: RemediaSourceSave?
    let onAdded: () -> Void
    @State private var address: String
    @State private var username: String
    @State private var password: String
    @State private var name: String
    @State private var isChecking = false
    @State private var failure: LiveTVConnectError?

    init(edit: RemediaSourceSave? = nil, onAdded: @escaping () -> Void) {
        self.edit = edit
        self.onAdded = onAdded
        _address = State(initialValue: edit?.was.baseURL ?? "")
        _username = State(initialValue: edit?.was.username ?? "")
        _password = State(initialValue: edit?.password ?? "")
        _name = State(initialValue: edit?.was.name ?? "")
    }

    var body: some View {
        Form {
            Section {
                VisionFormField("Server", text: $address, prompt: "http://provider.example:8080", kind: .url)
            } footer: {
                Text("The server address from your provider, with its port. You can also paste a get.php link: Remedia fills in the username and password from it.")
            }
            Section {
                VisionFormField("Username", text: $username, prompt: "Required", kind: .username)
                VisionFormField("Password", text: $password, prompt: "Required", kind: .password)
            } header: {
                Text("Account")
            }
            Section {
                VisionFormField("Name", text: $name, prompt: LocalizedStringKey(LiveTVSourceConnector.defaultPlaylistName))
            } footer: {
                Text("How this source appears in Live TV.")
            }
            VisionLiveAddButton(isChecking: isChecking, saves: edit != nil, action: add)
        }
        .formStyle(.grouped)
        .navigationTitle("Xtream Codes")
        .disabled(isChecking)
        .connectFailureAlert($failure)
        .onChange(of: address) { _, new in fillLogin(from: new) }
    }

    /// A pasted get.php link carries the login: move it into its own fields.
    private func fillLogin(from text: String) {
        let parsed = XtreamService.parseAddress(text)
        guard let user = parsed.username, let pass = parsed.password else { return }
        username = user
        password = pass
        address = parsed.server
    }

    private func add() {
        addSource(isChecking: $isChecking, failure: $failure, edit: edit, password: $password, onAdded: onAdded) {
            let request = try LiveTVSourceConnector().xtreamRequest(address: address, username: username, password: password)
            let name = name.trimmingCharacters(in: .whitespaces)
            return (request, { try await LiveTVSourceConnector().connect(request, name: name) })
        }
    }
}

private struct VisionLiveTvheadendForm: View {
    var edit: RemediaSourceSave?
    let onAdded: () -> Void
    @State private var address: String
    @State private var username: String
    @State private var password: String
    @State private var name: String
    @State private var isChecking = false
    @State private var failure: LiveTVConnectError?

    init(edit: RemediaSourceSave? = nil, onAdded: @escaping () -> Void) {
        self.edit = edit
        self.onAdded = onAdded
        _address = State(initialValue: edit?.was.baseURL ?? LiveTVSourceConnector.defaultAddress(for: .tvheadend))
        _username = State(initialValue: edit?.was.username ?? "")
        _password = State(initialValue: edit?.password ?? "")
        _name = State(initialValue: edit?.was.name ?? "")
    }

    var body: some View {
        Form {
            Section {
                VisionFormField("Address", text: $address, prompt: "Required", kind: .url)
            } header: {
                Text("Server")
            } footer: {
                Text("Your Tvheadend server's address on your network, with its port.")
            }
            Section {
                VisionFormField("Username", text: $username, prompt: "Optional", kind: .username)
                VisionFormField("Password", text: $password, prompt: "Optional", kind: .password)
            } header: {
                Text("Tvheadend Sign-In")
            } footer: {
                Text("Only needed if your server asks for a login, and to record. Leave both empty to just watch.")
            }
            Section {
                VisionFormField("Name", text: $name, prompt: LocalizedStringKey(LiveTVSourceConnector.defaultTvheadendName))
            } footer: {
                Text("How this source appears in Live TV.")
            }
            VisionLiveAddButton(isChecking: isChecking, saves: edit != nil, action: add)
        }
        .formStyle(.grouped)
        .navigationTitle("Tvheadend")
        .disabled(isChecking)
        .connectFailureAlert($failure)
    }

    private func add() {
        addSource(isChecking: $isChecking, failure: $failure, edit: edit, password: $password, onAdded: onAdded) {
            let request = try LiveTVSourceConnector().tvheadendRequest(address: address, username: username, password: password)
            let name = name.trimmingCharacters(in: .whitespaces)
            return (request, { try await LiveTVSourceConnector().connect(request, name: name) })
        }
    }
}

private struct VisionLiveThreadfinForm: View {
    let onAdded: () -> Void
    @State private var address = LiveTVSourceConnector.defaultAddress(for: .threadfin)
    @State private var name = ""
    @State private var isChecking = false
    @State private var failure: LiveTVConnectError?

    var body: some View {
        Form {
            Section {
                VisionFormField("Address", text: $address, prompt: "Required", kind: .url)
            } header: {
                Text("Server")
            } footer: {
                Text("Your Threadfin server's address on your network, with its port.")
            }
            Section {
                VisionFormField("Name", text: $name, prompt: LocalizedStringKey(LiveTVSourceConnector.defaultThreadfinName))
            } footer: {
                Text("How this source appears in Live TV.")
            }
            VisionLiveAddButton(isChecking: isChecking, action: add)
        }
        .formStyle(.grouped)
        .navigationTitle("Threadfin")
        .disabled(isChecking)
        .connectFailureAlert($failure)
    }

    private func add() {
        addSource(isChecking: $isChecking, failure: $failure, onAdded: onAdded) {
            let request = try LiveTVSourceConnector.threadfinRequest(address: address)
            let name = name.trimmingCharacters(in: .whitespaces)
            return (request, { try await LiveTVSourceConnector().connect(
                request, name: name.isEmpty ? LiveTVSourceConnector.defaultThreadfinName : name) })
        }
    }
}

private struct VisionLivePlaylistForm: View {
    var edit: RemediaSourceSave?
    let onAdded: () -> Void
    @State private var m3u: String
    @State private var epg: String
    @State private var name: String
    @State private var isChecking = false
    @State private var failure: LiveTVConnectError?

    init(edit: RemediaSourceSave? = nil, onAdded: @escaping () -> Void) {
        self.edit = edit
        self.onAdded = onAdded
        _m3u = State(initialValue: edit?.was.m3uURL ?? "")
        _epg = State(initialValue: edit?.was.epgURL ?? "")
        _name = State(initialValue: edit?.was.name ?? "")
    }

    var body: some View {
        Form {
            Section {
                VisionFormField("Playlist", text: $m3u, prompt: "http://provider.example/playlist.m3u", kind: .url)
            } footer: {
                Text("The M3U link from your provider.")
            }
            Section {
                VisionFormField("Guide", text: $epg, prompt: "Optional", kind: .url)
            } footer: {
                Text("An XMLTV link for what's on. Leave it empty if the playlist names its own guide.")
            }
            Section {
                VisionFormField("Name", text: $name, prompt: LocalizedStringKey(LiveTVSourceConnector.defaultPlaylistName))
            } footer: {
                Text("How this source appears in Live TV.")
            }
            VisionLiveAddButton(isChecking: isChecking, saves: edit != nil, action: add)
        }
        .formStyle(.grouped)
        .navigationTitle("Playlist URL")
        .disabled(isChecking)
        .connectFailureAlert($failure)
    }

    private func add() {
        addSource(isChecking: $isChecking, failure: $failure, edit: edit, onAdded: onAdded) {
            let request = try LiveTVSourceConnector.playlistRequest(m3uURL: m3u, epgURL: epg)
            let name = name.trimmingCharacters(in: .whitespaces)
            return (request, { try await LiveTVSourceConnector().connect(request, name: name) })
        }
    }
}

private struct VisionLiveAddButton: View {
    let isChecking: Bool
    /// Under Edit Source the button saves.
    var saves = false
    let action: () -> Void

    var body: some View {
        Section {
            HStack {
                Spacer()
                Button(action: action) {
                    if isChecking {
                        ProgressView()
                        Text("Checking…")
                    } else if saves {
                        Text("Save")
                    } else {
                        Text("Add Source")
                    }
                }
                
            }
        }
    }
}

private extension View {
    func connectFailureAlert(_ failure: Binding<LiveTVConnectError?>) -> some View {
        alert(
            failure.wrappedValue?.title ?? "",
            isPresented: Binding(get: { failure.wrappedValue != nil }, set: { if !$0 { failure.wrappedValue = nil } }),
            presenting: failure.wrappedValue
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.message)
        }
    }
}
