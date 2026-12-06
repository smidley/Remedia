// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// What a tile, hero, detail page or menu can do with an item. Provided by `visionActionHost()`;
/// the default does nothing. Playback goes through `VisionPlaybackController`. The app deletes no
/// media (`RemediaScope.deleteMedia`), so there is no delete here.
struct VisionActions {
    /// Plays from a tile, the top picture or a menu: behind the Resume or Restart Prompt.
    var play: (MediaItem) -> Void = { _ in }
    /// Plays at once, asking nothing: a title page's own Play, with From Beginning beside it.
    var playNow: (MediaItem) -> Void = { _ in }
    var playFromBeginning: (MediaItem) -> Void = { _ in }
    /// Plays a list's current title, behind its Resume or Restart Prompt, and carries on through the
    /// rest: a playlist, a collection's films.
    /// A list's rows say what it is: a collection's are `RemediaCollectionQueue.rows`, a playlist's `playlistQueue`.
    var playQueue: (PlayQueue<PlaylistEntry>) -> Void = { _ in }
    /// Pushes the item's detail page.
    var open: (MediaItem) -> Void = { _ in }
    var setWatched: (MediaItem, Bool) -> Void = { _, _ in }
    var removeFromContinueWatching: (MediaItem) -> Void = { _ in }
    var setFavorite: (MediaItem, Bool) -> Void = { _, _ in }
    /// Adds to `playlist`, or asks for a name and makes a new one seeded with the item when nil.
    var addToPlaylist: (MediaItem, MediaPlaylist?) -> Void = { _, _ in }
}

extension EnvironmentValues {
    @Entry var visionActions = VisionActions()
}

extension View {
    /// The one place item actions run. Applied to each page: a sidebar row's (`VisionSidebarPage`)
    /// and each pushed one (`VisionDestination`).
    func visionActionHost() -> some View { modifier(VisionActionHost()) }

    /// Long-press menu shared by every poster, card and row.
    func visionContextMenu(_ item: MediaItem) -> some View {
        contextMenu { VisionItemMenu(item: item) }
    }
}

private struct VisionActionHost: ViewModifier {
    @EnvironmentObject private var browse: BrowseStore
    @EnvironmentObject private var playback: VisionPlaybackController
    @Environment(\.visionOpen) private var openRoute
    @State private var failure: (title: String, message: String)?
    @State private var newPlaylistSeed: MediaItem?
    @State private var newPlaylistName = ""
    /// The Resume or Restart Prompt waiting for an answer: where the title resumes, and its start.
    @State private var resumeAsk: (offset: TimeInterval, start: (Bool) -> Void)?

    func body(content: Content) -> some View {
        content
            .environment(\.visionActions, VisionActions(
                play: { item in
                    guard IOSPlaybackGate.canPlay(item.ref) else { return }
                    askToResume(item) { play(item, fromBeginning: $0) }
                },
                playNow: { play($0) },
                playFromBeginning: { play($0, fromBeginning: true) },
                playQueue: { queue in
                    let item = queue.current.item
                    guard IOSPlaybackGate.canPlay(item.ref) else { return }
                    askToResume(item) { playback.play(item, fromBeginning: $0, queue: queue) }
                },
                open: { openRoute(.detail($0)) },
                setWatched: { item, watched in
                    run(String(localized: "Couldn't Update")) { try await browse.setWatched(watched, for: item) }
                },
                removeFromContinueWatching: { item in
                    run(String(localized: "Couldn't Update")) { try await browse.removeFromContinueWatching(item) }
                },
                setFavorite: { item, on in
                    run(String(localized: "Couldn't Update Favorites")) { try await browse.setFavorite(on, item: item) }
                },
                addToPlaylist: { item, playlist in
                    if let playlist {
                        run(String(localized: "Couldn't Add to Playlist")) { try await browse.addToPlaylist(playlist, item: item) }
                    } else {
                        newPlaylistName = ""
                        newPlaylistSeed = item
                    }
                }
            ))
            .alert("New Playlist", isPresented: Binding(get: { newPlaylistSeed != nil },
                                                        set: { if !$0 { newPlaylistSeed = nil } })) {
                TextField("Playlist Name", text: $newPlaylistName)
                Button("Cancel", role: .cancel) {}
                Button("Create") {
                    let name = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let item = newPlaylistSeed, !name.isEmpty else { return }
                    run(String(localized: "Couldn't Create Playlist")) { try await browse.createPlaylist(title: name, seededWith: item) }
                }
            }
            .confirmationDialog("Resume Playback?", isPresented: Binding(get: { resumeAsk != nil },
                                                                         set: { if !$0 { resumeAsk = nil } }),
                                titleVisibility: .visible) {
                if let ask = resumeAsk {
                    Button("Resume from \(TitleMetadata.formatResumeTime(Int(ask.offset * 1000)))") { ask.start(false) }
                    Button("Start from Beginning") { ask.start(true) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert(
                failure?.title ?? "",
                isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
                actions: { Button("OK") {} },
                message: { Text(failure?.message ?? "") }
            )
    }

    /// The Apple TV's prompt for a title in progress, when it is switched on; else plays at once.
    private func askToResume(_ item: MediaItem, then start: @escaping (Bool) -> Void) {
        guard let offset = VisionResumePrompt.asks(item) else { return start(false) }
        resumeAsk = (offset, start)
    }

    private func play(_ item: MediaItem, fromBeginning: Bool = false) {
        guard IOSPlaybackGate.canPlay(item.ref) else { return }
        playback.play(item, fromBeginning: fromBeginning)
    }

    private func run(_ title: String, _ work: @escaping () async throws -> Void) {
        Task {
            do { try await work() } catch let error where isCancellationError(error) {} catch {
                failure = (title, error.localizedDescription)
            }
        }
    }
}

/// Menu items for one item: Play, Watched, Favorites, playlists, Go to Show. What the Apple TV's
/// menu leaves out (upkeep of the server, Delete) is not offered.
struct VisionItemMenu: View {
    let item: MediaItem
    @Environment(\.visionActions) private var actions
    @EnvironmentObject private var browse: BrowseStore

    private var canPlay: Bool { IOSPlaybackGate.canPlay(item.ref) }

    var body: some View {
        if canPlay {
            Button(item.isInProgress ? String(localized: "Resume") : String(localized: "Play"), systemImage: "play.fill") { actions.play(item) }
        }
        if item.kind.isTitle, canPlay {
            Button("Watch from Beginning", systemImage: "arrow.counterclockwise") { actions.playFromBeginning(item) }
        }
        Button("Details", systemImage: "info.circle") { actions.open(item) }
        Section {
            // A rewatch in progress is not watched yet: the menu offers Mark as Watched.
            Button(
                item.countsAsWatched ? String(localized: "Mark as Unwatched") : String(localized: "Mark as Watched"),
                systemImage: item.countsAsWatched ? "circle" : "checkmark.circle"
            ) { actions.setWatched(item, !item.countsAsWatched) }
            if browse.canRemoveFromContinueWatching(item) {
                Button("Remove from Continue Watching", systemImage: "xmark.circle") { actions.removeFromContinueWatching(item) }
            }
            if FavoritesFeed.canFavorite(item) {
                let isFavorite = browse.isFavorite(item)
                Button(
                    isFavorite ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites"),
                    systemImage: isFavorite ? "heart.slash" : "heart"
                ) { actions.setFavorite(item, !isFavorite) }
            }
        }
        if browse.supportsPlaylists(item) {
            Menu("Add to Playlist", systemImage: "text.badge.plus") {
                Button("New Playlist", systemImage: "plus") { actions.addToPlaylist(item, nil) }
                Section {
                    ForEach(browse.addTargets(for: item), id: \.item.ref) { playlist in
                        Button(playlist.item.title.isEmpty ? String(localized: "Untitled") : playlist.item.title) {
                            actions.addToPlaylist(item, playlist)
                        }
                    }
                }
            }
        }
        if item.kind == .episode || item.kind == .season {
            Section {
                if let show = item.showStub {
                    Button("Go to Show", systemImage: "tv") { actions.open(show) }
                }
                if let season = item.seasonStub {
                    Button("Go to Season", systemImage: "square.stack") { actions.open(season) }
                }
            }
        }
    }
}
