// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// One server's video playlists as wide cards. Reached from a library's More menu and from Home's
/// pinned playlist rows.
struct VisionPlaylistsView: View {
    let providerID: String
    @EnvironmentObject private var browse: BrowseStore
    @Environment(\.visionOpen) private var open

    var body: some View {
        let lists = browse.playlists(providerID: providerID)
        Group {
            if lists.isEmpty {
                ContentUnavailableView("No Playlists", systemImage: "list.and.film",
                                       description: Text("Add titles from their menu with Add to Playlist."))
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: VisionMetrics.landscapeWidth), spacing: VisionMetrics.tileGap, alignment: .top)],
                              spacing: 28) {
                        ForEach(lists, id: \.item.ref) { playlist in
                            Button { open(.playlist(playlist)) } label: { VisionPlaylistCard(playlist: playlist) }
                                .buttonStyle(.plain)
                                .hoverEffect()
                        }
                    }
                    .padding(VisionMetrics.pageMargin)
                }
            }
        }
        .navigationTitle(browse.labels.title(String(localized: "Playlists"), providerID: providerID))
        .task { await browse.refreshPlaylists() }
    }
}

private struct VisionPlaylistCard: View {
    let playlist: MediaPlaylist

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VisionItemArtwork(item: playlist.item, kind: .backdrop, width: VisionMetrics.landscapeWidth, aspectRatio: 16 / 9)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text(playlist.item.title.isEmpty ? String(localized: "Untitled") : playlist.item.title)
                .font(.callout.weight(.semibold)).lineLimit(2)
            if let info = VisionPlaylistRules.length(of: playlist) {
                Text(info).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

enum VisionPlaylistRules {
    /// "3 hr 10 min": the list's length, when the server says.
    static func length(of playlist: MediaPlaylist) -> String? {
        playlist.item.runtime.flatMap { seconds in
            seconds > 0 ? Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)) : nil
        }
    }

    /// Play from the top asks first when the list is part watched: the index to continue from, nil to start at the top.
    static func continuePoint(_ items: [MediaItem]) -> Int? {
        PlayQueue.continuePoint(in: items, isPlayed: \.countsAsWatched, isStarted: \.isInProgress).flatMap { $0 > 0 ? $0 : nil }
    }
}

/// A playlist's rows with Play and Shuffle. A regular list also removes and reorders (Move Up and
/// Move Down in the row's menu); a smart list is the server's rules. Pushed by `VisionRoute.playlist`.
struct VisionPlaylistView: View {
    let playlist: MediaPlaylist
    @EnvironmentObject private var browse: BrowseStore
    @Environment(\.visionActions) private var actions
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [PlaylistEntry] = []
    @State private var smartContents: Bool?
    @State private var error: String?
    @State private var loadedRevision: String?
    @State private var asking: Int?
    @State private var renaming = false
    @State private var renameText = ""
    @State private var deleting = false
    @State private var failure: String?

    private var current: MediaPlaylist {
        browse.playlists(providerID: playlist.item.ref.providerID).first { $0.item.ref == playlist.item.ref } ?? playlist
    }
    private var isSmart: Bool { smartContents ?? current.isSmart }
    private var canPlay: Bool { IOSPlaybackGate.canPlay(playlist.item.ref) }
    private var items: [MediaItem] { entries.map(\.item) }
    private var revision: String { "\(browse.watchStateRevision)|\(browse.playlists(providerID: playlist.item.ref.providerID).count)" }

    var body: some View {
        Group {
            if entries.isEmpty, let error {
                VisionErrorView(title: "Couldn't Load Playlist", message: error) { await reload() }
            } else if entries.isEmpty, loadedRevision != nil {
                ContentUnavailableView("Empty Playlist", systemImage: "list.and.film")
            } else if entries.isEmpty {
                ProgressView()
            } else {
                list
            }
        }
        .navigationTitle(current.item.title.isEmpty ? String(localized: "Playlist") : current.item.title)
        .toolbar {
            if canPlay, !entries.isEmpty {
                ToolbarItemGroup {
                    Button("Play", systemImage: "play.fill") { start(shuffled: false) }
                    Button("Shuffle", systemImage: "shuffle") { start(shuffled: true) }
                }
            }
            ToolbarItem {
                Menu("More", systemImage: "ellipsis") {
                    if !isSmart { Button("Rename", systemImage: "pencil") { renameText = current.item.title; renaming = true } }
                    Button("Delete Playlist", systemImage: "trash", role: .destructive) { deleting = true }
                }
            }
        }
        .task(id: revision) {
            guard loadedRevision != revision else { return }
            await reload()
        }
        .confirmationDialog(
            "Continue where you left off?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
            titleVisibility: .visible
        ) {
            if let resume = asking {
                Button("Continue with \u{201C}\(items[resume].displayTitle)\u{201D}") { playQueue(from: resume) }
                Button("Play from Beginning") { playQueue(from: 0) }
            }
        }
        .alert("Rename Playlist", isPresented: $renaming) {
            TextField("Playlist Name", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, name != current.item.title else { return }
                run { try await browse.renamePlaylist(current, to: name) }
            }
        }
        .alert(String(localized: "Delete \u{201C}\(current.item.title)\u{201D}?"), isPresented: $deleting) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { run { try await browse.deletePlaylist(current); dismiss() } }
        } message: {
            Text("This removes the playlist from your server. The titles stay in your library.")
        }
        .alert("Couldn't Update the Playlist", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") {}
        } message: {
            Text(failure ?? "")
        }
    }

    private var list: some View {
        List {
            ForEach(Array(entries.enumerated()), id: \.element.entryID) { index, entry in
                HStack(spacing: 20) {
                    VisionItemArtwork(item: entry.item, kind: entry.item.kind == .episode ? .thumb : .backdrop, width: 240, aspectRatio: 16 / 9)
                        .frame(width: 240, height: 135)
                        .visionWatchState(entry.item)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.item.displayTitle).font(.headline).lineLimit(2)
                        if let subtitle = entry.item.subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                        if let detail = entry.item.timeLeftText ?? entry.item.runtimeText {
                            Text(detail).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 14, style: .continuous))
                .hoverEffect()
                .onTapGesture { canPlay ? playQueue(from: index) : actions.open(entry.item) }
                .contextMenu {
                    if canPlay { Button("Play from Here", systemImage: "play.fill") { playQueue(from: index) } }
                    if !isSmart, index > 0 { Button("Move Up", systemImage: "arrow.up") { move(from: index, to: index - 1) } }
                    if !isSmart, index < entries.count - 1 { Button("Move Down", systemImage: "arrow.down") { move(from: index, to: index + 1) } }
                    if !isSmart {
                        Button("Remove from Playlist", systemImage: "minus.circle", role: .destructive) { remove(index) }
                    }
                    Section { VisionItemMenu(item: entry.item) }
                }
            }
            .onMove(perform: isSmart ? nil : { (from: IndexSet, to: Int) in
                if let first = from.first { move(from: first, to: to > first ? to - 1 : to) }
            })
            .onDelete(perform: isSmart ? nil : { (offsets: IndexSet) in offsets.sorted(by: >).forEach(remove) })
        }
    }

    private func start(shuffled: Bool) {
        if shuffled {
            if let queue = PlayQueue.shuffled(items) { actions.playQueue(queue.playlistQueue) }
        } else if let resume = VisionPlaylistRules.continuePoint(items) {
            asking = resume
        } else {
            playQueue(from: 0)
        }
    }

    /// Starts on the picked row itself: never the list's Continue prompt.
    private func playQueue(from index: Int) {
        if let queue = PlayQueue(entries: items, startingAt: index) { actions.playQueue(queue.playlistQueue) }
    }

    /// The row moves at once; a refusal reloads the server's order.
    private func move(from: Int, to landed: Int) {
        guard landed >= 0, landed < entries.count, landed != from else { return }
        let before = entries
        entries.move(fromOffsets: IndexSet(integer: from), toOffset: landed > from ? landed + 1 : landed)
        let entry = before[from]
        Task {
            do { try await browse.movePlaylistEntry(current, entry: entry, toIndex: landed, in: before) } catch {
                failure = error.localizedDescription
                await reload()
            }
        }
    }

    private func remove(_ index: Int) {
        guard entries.indices.contains(index) else { return }
        let entry = entries.remove(at: index)
        Task {
            do { try await browse.removeFromPlaylist(current, entry: entry) } catch {
                failure = error.localizedDescription
                await reload()
            }
        }
    }

    private func run(_ edit: @escaping () async throws -> Void) {
        Task {
            do { try await edit() } catch let error where isCancellationError(error) {} catch { failure = error.localizedDescription }
        }
    }

    private func reload() async {
        let revision = revision
        do {
            let contents = try await browse.playlistContents(playlist)
            entries = contents.entries
            smartContents = contents.isSmart
            error = nil
            loadedRevision = revision
        } catch let error where isCancellationError(error) {
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Every server's favorite movies, then shows.
struct VisionFavoritesView: View {
    @EnvironmentObject private var browse: BrowseStore
    @State private var items: [MediaItem]?

    var body: some View {
        Group {
            if let items, items.isEmpty {
                ContentUnavailableView {
                    Label("No Favorites", systemImage: "heart")
                } description: {
                    Text("Press and hold a movie or show, then choose Add to Favorites.")
                }
            } else if let items {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        section("Movies", items.filter { $0.kind == .movie })
                        section("Shows", items.filter { $0.kind != .movie })
                    }
                    .padding(.vertical, 24)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Favorites")
        .task(id: browse.watchStateRevision) { items = await FavoritesFeed.load(from: browse.allProviders) }
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ items: [MediaItem]) -> some View {
        if !items.isEmpty {
            Text(title).font(.title3.bold()).padding(.horizontal, VisionMetrics.pageMargin)
            VisionPosterGrid(items: items, loadMore: nil)
        }
    }
}
