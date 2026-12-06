// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// What a movie library's Collections row in the sidebar opens: the library's collections from A to Z.
struct VisionCollectionsView: View {
    let library: MediaLibrary
    @EnvironmentObject private var browse: BrowseStore
    @State private var collections: [MediaItem]?
    @State private var error: String?

    var body: some View {
        Group {
            if let collections, collections.isEmpty {
                ContentUnavailableView("No Collections", systemImage: "square.stack")
            } else if let collections {
                ScrollView { VisionPosterGrid(items: collections, loadMore: nil).padding(.vertical, 24) }
            } else if let error {
                VisionErrorView(title: "Couldn't Load Collections", message: error) { await load() }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Collections")
        .task(id: browse.watchStateRevision) { await load() }
    }

    private func load() async {
        do {
            guard let provider = browse.provider(for: library.providerID) else { throw MediaProviderError.unreachable }
            collections = RemediaLibraryCollections.listed(try await provider.collections(in: library))
            error = nil
        } catch let error where isCancellationError(error) {
        } catch {
            if collections == nil { self.error = error.localizedDescription }
        }
    }
}

/// A collection: its wide picture with the name, facts, how far through it you are and Play and
/// Shuffle over its titles as rows of posters (a row for each decade past twelve). Play says what
/// it starts: Resume, Play or Play Again, and starts the title to watch next with the films after
/// it as a queue; a series plays by itself. Reached from any collection poster.
struct VisionCollectionView: View {
    let collection: MediaItem
    @EnvironmentObject private var browse: BrowseStore
    @Environment(\.visionActions) private var actions
    @State private var members: [MediaItem]?
    @State private var error: String?

    var body: some View {
        Group {
            if let members, !members.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        hero(members)
                        ForEach(RemediaCollection.rows(members), id: \.decade) { row in
                            VisionRail(title: RemediaCollection.title(of: row), items: row.members) { item, width in
                                VisionTileButton(item: item) {
                                    VisionPosterCard(item: item, width: width, showsCaption: true)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
            } else if members != nil {
                ContentUnavailableView("Empty Collection", systemImage: "square.stack")
            } else if let error {
                VisionErrorView(title: "Couldn't Load Collection", message: error) { await load() }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(collection.title)
        .task(id: browse.watchStateRevision) { await load() }
    }

    private func hero(_ members: [MediaItem]) -> some View {
        let lender = RemediaCollection.pictureLender(for: collection, members: members)
        let facts = RemediaCollection.facts(of: collection, members: members)
        let progress = RemediaCollection.progress(members)
        return ZStack(alignment: .bottomLeading) {
            VisionItemArtwork(item: lender, kind: .backdrop, width: 1400, aspectRatio: 16 / 9)
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 12) {
                Text(collection.title).font(.largeTitle.bold()).lineLimit(2)
                HStack(spacing: 10) {
                    Text(facts.text).font(.callout)
                    if let rating = facts.rating {
                        Text(rating).font(.caption.weight(.bold)).padding(.horizontal, 8).padding(.vertical, 2)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.white.opacity(0.7)))
                    }
                }
                if let overview = collection.overview, !overview.isEmpty {
                    Text(overview).font(.body).lineLimit(3).frame(maxWidth: 760, alignment: .leading)
                }
                if let progress {
                    HStack(spacing: 12) {
                        VisionProgressBar(fraction: progress.share).frame(width: 220)
                        Text(progress.text).font(.caption)
                    }
                }
                HStack(spacing: 16) {
                    Button { play(members) } label: {
                        Label(RemediaCollection.playTitle(members), systemImage: "play.fill").lineLimit(1)
                    }
                    if RemediaCollection.films(members).count >= 2 {
                        Button { shuffle(members) } label: { Label("Shuffle", systemImage: "shuffle") }
                    }
                }
                .padding(.top, 4)
            }
            .foregroundStyle(.white)
            .padding(36)
        }
        .frame(height: 460)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, VisionMetrics.pageMargin)
    }

    private func play(_ members: [MediaItem]) {
        switch RemediaCollection.start(members) {
        case .films(let films, let place):
            PlayQueue(entries: RemediaCollectionQueue.rows(of: films), startingAt: place).map(actions.playQueue)
        case .alone(let title): actions.play(title)
        case nil: break
        }
    }

    private func shuffle(_ members: [MediaItem]) {
        if let queue = PlayQueue.shuffled(RemediaCollectionQueue.rows(of: RemediaCollection.films(members))) { actions.playQueue(queue) }
    }

    /// The collection's titles in its own order: one request on a Jellyfin server, else its children.
    private func load() async {
        do {
            guard let provider = browse.provider(for: collection.ref.providerID) else { throw MediaProviderError.unreachable }
            if let lookup = provider as? any RemediaCollectionLookup, let found = await lookup.remediaMembers(of: collection.ref) {
                members = found
            } else {
                members = try await provider.children(of: collection.ref)
            }
            error = nil
        } catch let error where isCancellationError(error) {
        } catch {
            if members == nil { self.error = error.localizedDescription }
        }
    }
}
