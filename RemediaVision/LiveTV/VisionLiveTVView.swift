// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// Live TV: the Guide over every source in use, as on the Apple TV (What's On is off there). The
/// guide is refreshed only while a Live TV screen is up (`LiveTVDataStore.remediaLiveScreen`).
/// Adapted from the Mac's Live TV page.
struct VisionLiveTVView: View {
    @ObservedObject private var store = LiveTVDataStore.shared
    @StateObject private var recorder = LiveRecorder()
    @AppStorage("visionLiveTVGuideFilter") private var guideFilter = ""
    @State private var selection: LiveProgrammeSelection?
    @State private var pendingPlay: UnifiedChannel?
    @State private var jumpToken = 0
    @State private var isRetrying = false
    @EnvironmentObject private var playback: VisionPlaybackController
    @EnvironmentObject private var multiview: VisionMultiview
    @Environment(\.visionOpen) private var open
    @Environment(\.openWindow) private var openWindow

    private static let favoritesFilter = "Favorites"

    private var state: VisionLiveGuide.State {
        VisionLiveGuide.state(hasSources: store.hasConfiguredSources, channels: store.channels.count,
                              isLoading: store.isLoadingChannels || isRetrying, error: store.channelsError)
    }

    var body: some View {
        content
            .navigationTitle("Live TV")
            .toolbar { toolbar }
            .sheet(item: $selection, onDismiss: playPending) { selection in
                VisionLiveProgrammeSheet(selection: selection) { pendingPlay = $0 }
            }
            .visionLiveRecorder(recorder)
            .onAppear { store.remediaLiveScreen(true) }
            .onDisappear { store.remediaLiveScreen(false) }
            .task(id: store.hasConfiguredSources) {
                guard store.hasConfiguredSources else { return }
                await store.elevatePreloadPriority()
                await store.refreshIfStale()
                await store.refreshScheduledRecordings()
            }
    }

    // MARK: States

    @ViewBuilder
    private var content: some View {
        switch state {
        case .noSource:
            ContentUnavailableView {
                Label("No Live TV Source", systemImage: "play.tv")
            } description: {
                Text("Sign in to a Jellyfin server with Live TV, or add Dispatcharr or a playlist from your provider in Settings.")
            }
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            // A fixed sentence: the store's own error text can hold an address.
            ContentUnavailableView {
                Label("Unable to Load", systemImage: "exclamationmark.triangle")
            } description: {
                Text("Check the connection to your server and try again.")
            } actions: {
                Button("Try Again") { Task { await retry() } }
            }
        case .noChannels:
            ContentUnavailableView {
                Label("No Channels", systemImage: "antenna.radiowaves.left.and.right.slash")
            } description: {
                Text("Your Live TV sources returned no channels.")
            } actions: {
                Button("Try Again") { Task { await retry() } }
            }
        case .guide:
            VStack(spacing: 0) {
                note
                guide
            }
        }
    }

    /// Asks every source again though what the store holds is fresh; the spinner shows meanwhile.
    private func retry() async {
        isRetrying = true
        await store.refreshIfStale(maxAge: 0)
        isRetrying = false
    }

    // MARK: Guide

    private var guide: some View {
        let channels = guideChannels
        return VisionLiveGuideView(
            channels: channels,
            epg: store.epg,
            loadedThrough: store.epgLoadedThrough,
            recordingIds: store.recordingProgramIds(in: store.epg),
            playingRow: VisionLiveGuide.playingRow(in: channels, playing: playback.channel?.channel),
            jumpToken: jumpToken,
            actions: VisionLiveGuideView.Actions(
                play: play,
                details: { selection = $0 },
                menu: menu
            )
        )
    }

    private func menu(_ channel: UnifiedChannel, _ program: UnifiedProgram?) -> [[LiveMenuAction]] {
        var sections = LiveMenu.sections(channel: channel, program: program, recorder: recorder,
                                         watch: play, details: { selection = $0 })
        if multiview.tiles.count < VisionMultiview.limit, !multiview.tiles.contains(where: { $0.id == channel.id }) {
            sections.append([LiveMenuAction(id: "multiview", title: String(localized: "Add to Multiview"),
                                            systemImage: "rectangle.split.2x2") { addToMultiview(channel) }])
        }
        return sections
    }

    private var groups: [String] {
        LiveGroupOrder.titles(in: store.channels, sourceOrder: store.sources.map(\.id))
    }

    /// The filtered lineup. A filter whose channels vanished falls back to all.
    private var guideChannels: [UnifiedChannel] {
        if guideFilter == Self.favoritesFilter {
            let favorites = store.favorites(in: store.channels)
            return favorites.isEmpty ? store.channels : favorites
        }
        guard !guideFilter.isEmpty else { return store.channels }
        let matching = store.channels.filter {
            $0.groupTitle?.trimmingCharacters(in: .whitespacesAndNewlines) == guideFilter
        }
        return matching.isEmpty ? store.channels : matching
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if state == .guide {
            ToolbarItem {
                Button { jumpToken += 1 } label: { Label("Now", systemImage: "clock") }
            }
            ToolbarItem { filterMenu }
            if !multiview.tiles.isEmpty {
                ToolbarItem {
                    Button { openWindow(id: VisionMultiview.windowID) } label: {
                        Label("Multiview", systemImage: "rectangle.split.2x2")
                    }
                }
            }
        }
        if store.hasRecordingSources {
            ToolbarItem {
                Button { open(.liveRecordings) } label: { Label("Recordings", systemImage: "recordingtape") }
            }
        }
    }

    private var filterMenu: some View {
        let hasFavorites = !store.favorites(in: store.channels).isEmpty
        let active = guideChannels.count != store.channels.count || guideFilter == Self.favoritesFilter
        return Menu {
            Picker("Channels", selection: $guideFilter) {
                Text("All Channels").tag("")
                if hasFavorites {
                    Label("Favorites", systemImage: "star").tag(Self.favoritesFilter)
                }
                ForEach(groups, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Label("Filter", systemImage: active
                  ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
    }

    // MARK: Note

    /// A guide link that failed, named once in a small note over the grid. A source that has no
    /// guide link is named nowhere: the store does not list it.
    @ViewBuilder
    private var note: some View {
        if let note = VisionLiveGuide.note(of: store.epgIssues) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(note.lead).font(.callout.weight(.semibold))
                    Text(note.why).font(.callout).foregroundStyle(.secondary).truncationMode(.middle)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, VisionMetrics.pageMargin)
            .padding(.vertical, 10)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Actions

    private func play(_ channel: UnifiedChannel) {
        playback.playLive(channel)
    }

    private func playPending() {
        guard let channel = pendingPlay else { return }
        pendingPlay = nil
        play(channel)
    }

    /// The grid takes the sound: a title or a channel in the player is closed first.
    private func addToMultiview(_ channel: UnifiedChannel) {
        if playback.session != nil { playback.close() }
        if multiview.add(channel) { openWindow(id: VisionMultiview.windowID) }
    }
}
