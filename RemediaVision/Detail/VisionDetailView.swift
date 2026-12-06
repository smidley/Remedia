// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// A film's, show's, season's or episode's page: a large backdrop with the title block over it,
/// then the episodes, the cast and crew and what is related. A title the library lacks shows
/// Seerr's words and a Request button.
struct VisionDetailView: View {
    @StateObject private var model: VisionDetailModel
    @EnvironmentObject private var browse: BrowseStore

    init(item: MediaItem, providerFor: @escaping (MediaItemRef) throws -> any MediaProvider) {
        _model = StateObject(wrappedValue: VisionDetailModel(item: item, providerFor: providerFor))
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    VisionDetailHeader(model: model, width: proxy.size.width)
                    if model.detail == nil, let error = model.error {
                        VisionErrorView(title: "Couldn't Load", message: error) { await model.load(revision: browse.watchStateRevision) }
                    } else {
                        VisionDetailSections(model: model, width: proxy.size.width)
                    }
                }
                .padding(.bottom, 40)
            }
        }
        .navigationTitle(model.shown.showTitle)
        .task(id: browse.watchStateRevision) {
            guard model.loadedRevision != browse.watchStateRevision else { return }
            await model.load(revision: browse.watchStateRevision)
        }
        .task(id: model.seasonKey) { await model.loadEpisodes() }
        .task(id: model.seasonKey) { await model.loadSeasonExtras() }
    }
}

/// Backdrop with the title block over it: logo, facts line, score and the buttons. A film's or a
/// show's clips play over the backdrop (`VisionClipPreview`), with a sound button on the row while
/// one does; a season's or an episode's theme video loops there.
struct VisionDetailHeader: View {
    @ObservedObject var model: VisionDetailModel
    let width: CGFloat
    @StateObject private var preview: VisionClipPreview
    @State private var appeared = false
    @Environment(\.scenePhase) private var scenePhase

    init(model: VisionDetailModel, width: CGFloat) {
        self.model = model
        self.width = width
        _preview = StateObject(wrappedValue: VisionClipPreview(place: VisionClipPreview.place(for: model.shown.kind)))
    }

    @Environment(\.visionActions) private var actions
    @Environment(\.visionOpen) private var open
    @EnvironmentObject private var browse: BrowseStore
    @EnvironmentObject private var playback: VisionPlaybackController
    @State private var requestingMore = false
    @State private var askingShowWatched = false
    @State private var shuffleFailure: String?

    private var item: MediaItem { model.shown }
    private var height: CGFloat { min(max(width * 0.42, 420), 640) }
    private var canPlay: Bool { IOSPlaybackGate.canPlay(item.ref) }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            VisionItemArtwork(item: item, kind: .backdrop, width: width, aspectRatio: 16 / 9)
                .overlay { VisionClipView(backdrop: preview.backdrop) }
                .overlay {
                    LinearGradient(stops: [.init(color: .clear, location: 0.2), .init(color: .black.opacity(0.7), location: 0.7),
                                           .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
                }
                .overlay { LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing) }
            titleBlock
                .frame(maxWidth: 720, alignment: .leading)
                .padding(.horizontal, VisionMetrics.pageMargin)
                .padding(.bottom, 28)
        }
        .frame(height: height)
        .clipped()
        .onAppear { appeared = true }
        .onDisappear { appeared = false }
        // The clip plays on behind the page; its title leaving the screen is moving away, and mutes it.
        .onScrollVisibilityChange(threshold: 0.2) { if !$0 { preview.movedAway() } }
        .onChange(of: "\(item.id)|\(appeared && scenePhase == .active)", initial: true) {
            preview.show(item.isMetadataOnly ? nil : item.ref, onScreen: appeared && scenePhase == .active)
        }
    }

    private var facts: String {
        let date = item.kind == .episode ? item.releaseDate.map { String($0.prefix(10)) } : item.year.map(String.init)
        let genres = (model.detail?.genres.nilIfEmpty ?? item.genres)?.prefix(2).joined(separator: ", ")
        return [date, item.runtimeText, genres, item.editionTitle].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            VisionResolvedLogo(item: item, fallbackTitle: item.showTitle, maxWidth: 480, maxHeight: 140,
                               fallbackFont: .largeTitle.bold(), alignment: .bottomLeading, textAlignment: .leading)
            if item.kind == .episode || item.kind == .season {
                Text([item.episodeCode, item.displayTitle].compactMap { $0 }.joined(separator: " · ")).font(.headline)
            }
            HStack(spacing: 10) {
                Text(facts)
                if let rating = model.detail?.contentRating ?? item.contentRating, !rating.isEmpty {
                    Text(rating).font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 2)
                        .overlay(Capsule().stroke(.white.opacity(0.6)))
                }
                if let score = model.detail.flatMap({ MediaRating.remediaDetailRating(in: $0.ratings) }) {
                    Text(verbatim: score.badgeText + (score.scale ?? "")).font(.subheadline.weight(.semibold))
                }
            }
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1)
            if let cuts = model.cuts { cutLine(cuts) }
            actionRow.padding(.top, 4)
            if let target = model.playTarget, target.id != item.id, let code = target.episodeCode {
                Text([code, target.title].joined(separator: " · ")).font(.footnote).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            }
        }
        .foregroundStyle(.white)
    }

    // MARK: - Buttons

    private var facts_: VisionDetailRules.Facts {
        var facts = VisionDetailRules.Facts(kind: item.kind, canPlay: canPlay)
        facts.isMetadataOnly = item.isMetadataOnly
        facts.inProgress = model.playTarget?.isInProgress ?? false
        facts.canFavorite = FavoritesFeed.canFavorite(item)
        facts.supportsPlaylists = browse.supportsPlaylists(item)
        facts.hasPlainVersions = model.cuts == nil && item.isPlayable && versions.count > 1
        facts.canRequestMore = model.more.map {
            VisionSeerrOffer.moreSeasons(for: item, connected: RemediaSeerr.client != nil,
                                         mayRequest: RemediaSeerr.mayRequest(films: false), open: $0.open)
        } ?? false
        facts.hasShow = item.kind == .episode || item.kind == .season
        facts.hasSeason = item.kind == .episode
        return facts
    }

    private var versions: [MediaSource] { model.detail.map(VersionPicker.versions(in:)) ?? [] }

    @ViewBuilder
    private var actionRow: some View {
        if item.isMetadataOnly {
            if VisionSeerrOffer.request(for: item, connected: RemediaSeerr.client != nil,
                                        mayRequest: RemediaSeerr.mayRequest(films: item.kind == .movie)) {
                VisionRequestButton(item: item)
            }
        } else {
            let row = VisionDetailRules.actions(facts_)
            HStack(spacing: 12) {
                ForEach(row.shown, id: \.self) { button($0) }
                if !row.more.isEmpty { moreMenu(row.more) }
                if preview.showsSoundButton { VisionSoundButton(on: preview.sound) { preview.soundPressed() } }
                // A refused mark says why, beside the row, for as long as it is said.
                if let failure = model.watchFailure {
                    Text(verbatim: failure).font(.subheadline.weight(.medium)).transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: model.watchFailure)
            .buttonStyle(.bordered)
            .controlSize(.large)
            .modifier(MoreSeasonsHost(model: model.more, choosing: $requestingMore))
            .alert("Couldn't Play", isPresented: Binding(get: { shuffleFailure != nil }, set: { if !$0 { shuffleFailure = nil } }),
                   actions: { Button("OK") {} }, message: { Text(verbatim: shuffleFailure ?? "") })
        }
    }

    @ViewBuilder
    private func button(_ action: VisionDetailRules.Action) -> some View {
        switch action {
        case .play:
            Button { play() } label: {
                let target = model.playTarget
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                    Text(target?.isInProgress == true ? String(localized: "Resume") : String(localized: "Play"))
                    if let target, target.isInProgress, let left = target.timeLeftText { Text(left).font(.subheadline) }
                }
                .lineLimit(1)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.playTarget == nil)
        case .watched:
            // The label says what a press will do, and the mark changes at once (`setWatched`).
            let watched = model.watched
            Button { watchedPressed() } label: {
                Label(watched ? String(localized: "Mark as Unwatched") : String(localized: "Mark as Watched"), systemImage: watched ? "checkmark.circle.fill" : "checkmark.circle")
            }
            .accessibilityValue(watched ? String(localized: "Watched") : String(localized: "Unwatched"))
            .confirmationDialog(item.title, isPresented: $askingShowWatched, titleVisibility: .visible) {
                ForEach(model.showWatchPrompt.choices, id: \.title) { choice in
                    Button(choice.title) { mark(choice.markWatched) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let message = model.showWatchPrompt.message { Text(verbatim: message) }
            }
        default:
            EmptyView()
        }
    }

    private func moreMenu(_ more: [VisionDetailRules.Action]) -> some View {
        Menu {
            ForEach(more, id: \.self) { action in
                switch action {
                case .shuffle:
                    Button("Shuffle", systemImage: "shuffle") { shuffle() }
                case .watchFromBeginning:
                    Button("Watch from Beginning", systemImage: "arrow.counterclockwise") {
                        if let target = model.playTarget { fromBeginning(target) }
                    }
                case .versions:
                    Menu("Play Version", systemImage: "square.stack") {
                        ForEach(Array(zip(versions, VersionPicker.labels(for: versions))), id: \.0.id) { source, label in
                            Button(label) {
                                if let target = model.playTarget, IOSPlaybackGate.canPlay(target.ref) {
                                    playback.play(target, sourceID: source.id)
                                }
                            }
                        }
                    }
                case .favorite:
                    let on = browse.isFavorite(item)
                    Button(on ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites"), systemImage: on ? "heart.slash" : "heart") {
                        actions.setFavorite(item, !on)
                    }
                case .addToPlaylist:
                    Menu("Add to Playlist", systemImage: "text.badge.plus") {
                        Button("New Playlist", systemImage: "plus") { actions.addToPlaylist(item, nil) }
                        ForEach(browse.addTargets(for: item), id: \.item.ref) { playlist in
                            Button(playlist.item.title.isEmpty ? String(localized: "Untitled") : playlist.item.title) {
                                actions.addToPlaylist(item, playlist)
                            }
                        }
                    }
                case .exploreRelated:
                    Button("Explore Related", systemImage: "point.3.connected.trianglepath.dotted") { open(.relatedMap(item)) }
                case .requestMoreSeasons:
                    Button("Request More Seasons…", systemImage: "plus.rectangle.on.rectangle") { requestingMore = true }
                case .goToShow:
                    if let show = item.showStub { Button("Go to Show", systemImage: "tv") { actions.open(show) } }
                case .goToSeason:
                    if let season = item.seasonStub { Button("Go to Season", systemImage: "square.stack") { actions.open(season) } }
                case .play, .watched:
                    EmptyView()
                }
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        .menuIndicator(.hidden)
    }

    // MARK: - Cuts

    /// "Theatrical · 1h 57m ›", under the buttons: the cut the page shows, and a choice of the others.
    private func cutLine(_ cuts: RemediaCuts) -> some View {
        Menu {
            Section("Versions") {
                ForEach(cuts.versions, id: \.id) { version in
                    Button {
                        model.cuts?.choose(version.id)
                    } label: {
                        let line = VisionDetailRules.cutLine(version)
                        if version.id == cuts.chosen.id { Label(line, systemImage: "checkmark") } else { Text(verbatim: line) }
                    }
                }
            }
        } label: {
            Label(VisionDetailRules.cutLine(cuts.chosen), systemImage: "chevron.down")
                .labelStyle(.titleAndIcon)
                .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.bordered)
    }

    // MARK: - Watched and Shuffle

    /// A show's Watched changes every episode, so it asks first and says how many are watched.
    private func watchedPressed() {
        guard !model.isWritingWatched else { return }
        if item.kind == .show { askingShowWatched = true } else { mark(!model.watched) }
    }

    private func mark(_ watched: Bool) {
        let item = self.item
        model.setWatched(watched, write: { try await browse.setWatched($0, for: item) },
                         refreshAfterRefusal: { await browse.watchStateDidChange() })
    }

    private func shuffle() {
        Task {
            do {
                if let queue = try await model.shuffleQueue() { actions.playQueue(queue) }
            } catch let error where isCancellationError(error) {
            } catch {
                shuffleFailure = error.localizedDescription
            }
        }
    }

    // MARK: - Playing

    private func play() {
        if let cuts = model.cuts, item.isPlayable {
            playCut(cuts, fromBeginning: false)
        } else if let target = model.playTarget {
            actions.playNow(target)
        }
    }

    private func fromBeginning(_ target: MediaItem) {
        if let cuts = model.cuts, target.id == item.id { playCut(cuts, fromBeginning: true) } else { actions.playFromBeginning(target) }
    }

    private func playCut(_ cuts: RemediaCuts, fromBeginning: Bool) {
        guard IOSPlaybackGate.canPlay(item.ref) else { return }
        let start = VisionDetailRules.playStart(cuts: cuts, fromBeginning: fromBeginning)
        playback.play(item, fromBeginning: start.fromBeginning, sourceID: start.sourceID, startOffset: start.offset)
    }
}

/// Hosts Request More Seasons… once Seerr has been asked about the show.
private struct MoreSeasonsHost: ViewModifier {
    let model: VisionRequestModel?
    @Binding var choosing: Bool

    func body(content: Content) -> some View {
        if let model { content.modifier(VisionRequestMoreSeasons(model: model, choosing: $choosing)) } else { content }
    }
}
