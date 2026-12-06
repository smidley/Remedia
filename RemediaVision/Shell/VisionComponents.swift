// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

// Shared primitives for every Vision screen: artwork, cards, rails, grids, states.
// Look and pinch only: a hover effect lifts what the eyes rest on, a tap opens, a long press
// shows the item menu.

// MARK: - Artwork

/// Remote image through `VisionArtworkCache`. A cached image is in place on the first frame, so
/// recreated tiles do not flash; a new URL keeps the old image until its replacement arrives.
struct VisionImage: View {
    let url: URL?
    @State private var image: UIImage?

    init(url: URL?) {
        self.url = url
        _image = State(initialValue: url.flatMap(VisionArtworkCache.shared.cachedImage(for:)))
    }

    var body: some View {
        Rectangle()
            .fill(.quaternary)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
                }
            }
            .clipped()
            .accessibilityHidden(true)
            .task(id: url) {
                guard let url else { return }
                if let cached = VisionArtworkCache.shared.cachedImage(for: url) {
                    image = cached
                    return
                }
                guard let loaded = await VisionArtworkCache.shared.image(for: url), !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
    }
}

/// A MediaItem's artwork, resized by its server to the pixel size the tile draws at.
struct VisionItemArtwork: View {
    let item: MediaItem
    let kind: BrowseStore.ArtworkKind
    /// Display width in points.
    let width: CGFloat
    /// Width over height of the requested image.
    let aspectRatio: CGFloat
    @EnvironmentObject private var browse: BrowseStore
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        VisionImage(url: Self.url(browse, item: item, kind: kind, width: width, aspectRatio: aspectRatio, scale: displayScale))
    }

    /// The exact URL this view requests, so a prefetch warms the same cache entry. Widths round
    /// up to 120 px steps so nearby tile sizes share one cache entry.
    static func url(_ browse: BrowseStore, item: MediaItem, kind: BrowseStore.ArtworkKind,
                    width: CGFloat, aspectRatio: CGFloat, scale: CGFloat) -> URL? {
        let pixels = max(1, Int((width * scale / 120).rounded(.up))) * 120
        return browse.artworkURL(for: item, kind: kind, width: pixels, height: Int(CGFloat(pixels) / aspectRatio))
    }
}

/// Clear logo with a text fallback. Always drawn over a dark scrim, so white.
struct VisionResolvedLogo: View {
    let item: MediaItem
    let fallbackTitle: String
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    var fallbackFont: Font = .title3.bold()
    var alignment: Alignment = .center
    var textAlignment: TextAlignment = .center

    @EnvironmentObject private var browse: BrowseStore
    @State private var loaded: (identity: String, image: UIImage)?

    private var sourceIdentity: String {
        "\(item.logoOwner.providerID)|\(item.logoOwner.itemID)|\(item.artwork.logo?.absoluteString ?? "")"
    }

    var body: some View {
        let cached = browse.cachedLogoURL(for: item).flatMap(VisionArtworkCache.shared.cachedImage(for:))
        let logo = cached ?? (loaded?.identity == sourceIdentity ? loaded?.image : nil)
        ZStack(alignment: alignment) {
            if let logo {
                Image(uiImage: logo).resizable().scaledToFit()
                    .frame(maxWidth: maxWidth, maxHeight: maxHeight)
                    .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
            } else {
                Text(fallbackTitle)
                    .font(fallbackFont)
                    .lineLimit(2)
                    .multilineTextAlignment(textAlignment)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
            }
        }
        .frame(maxWidth: maxWidth, maxHeight: maxHeight, alignment: alignment)
        .animation(.easeInOut(duration: 0.2), value: logo != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fallbackTitle)
        .accessibilityAddTraits(.isHeader)
        .task(id: sourceIdentity) {
            let identity = sourceIdentity
            guard let url = await browse.logoURL(for: item), !Task.isCancelled,
                  let image = await VisionArtworkCache.shared.image(for: url), !Task.isCancelled else { return }
            loaded = (identity, image)
        }
    }
}

// MARK: - Watch state

/// A thin white bar on a translucent track.
struct VisionProgressBar: View {
    let fraction: Double
    var height: CGFloat = 5

    var body: some View {
        Capsule()
            .fill(.white.opacity(0.3))
            .frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule().fill(.white).frame(width: proxy.size.width * min(max(fraction, 0), 1))
                }
            }
            .accessibilityHidden(true)
    }
}

extension View {
    /// Progress bar along the bottom, or the watched check when there is no bar.
    func visionWatchState(_ item: MediaItem) -> some View {
        overlay(alignment: .bottom) {
            if let fraction = item.progressBarFraction {
                VisionProgressBar(fraction: fraction).padding(10)
            }
        }
        .overlay(alignment: .topTrailing) {
            if item.progressBarFraction == nil, item.isWatched {
                Image(systemName: "checkmark.circle.fill")
                    .font(.headline)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.55))
                    .padding(8)
            }
        }
    }
}

/// The mark on a title the library lacks: a plus, or a clock once it is asked for.
struct VisionRequestMark: View {
    enum State: Equatable { case plus, requested }

    /// Nil for a title the library has.
    static func state(for item: MediaItem, asked: Bool = false) -> State? {
        guard item.isMetadataOnly else { return nil }
        return item.isRequested == true || asked ? .requested : .plus
    }

    let item: MediaItem
    @State private var asked = false

    var body: some View {
        if let state = Self.state(for: item, asked: asked || RemediaSeerrSource.shared.wasAsked(item.ref)) {
            Image(systemName: state == .requested ? "clock" : "plus")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(.black.opacity(0.55), in: .circle)
                .accessibilityLabel(state == .requested ? String(localized: "Requested") : String(localized: "Not in your library"))
                .onReceive(NotificationCenter.default.publisher(for: RemediaSeerrSource.askedNotification)) { note in
                    if note.object as? MediaItemRef == item.ref { asked = true }
                }
        }
    }
}

// MARK: - Tiles

/// Opens a title's detail on a tap, with the item menu on a long press. Rest the eyes on it and it lifts.
struct VisionTileButton<Content: View>: View {
    let item: MediaItem
    @ViewBuilder let content: () -> Content
    @Environment(\.visionOpen) private var open

    var body: some View {
        Button { open(.detail(item)) } label: { content() }
            .buttonStyle(.plain)
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 14, style: .continuous))
            .hoverEffect()
            .visionContextMenu(item)
    }
}

struct VisionPosterCard: View {
    let item: MediaItem
    /// Fixed tile width, or nil to fill what the parent offers.
    var width: CGFloat?
    var showsCaption = true

    private var ratio: CGFloat { item.isMusicItem ? 1 : 2 / 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VisionPosterArtwork(item: item, kind: item.isMusicItem ? .thumb : .poster, width: width ?? 220, aspectRatio: ratio)
                .aspectRatio(ratio, contentMode: .fit)
                .visionWatchState(item)
                .overlay(alignment: .topTrailing) { VisionRequestMark(item: item).padding(8) }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            if showsCaption {
                Text(item.kind == .episode ? item.showTitle : item.displayTitle)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                if let caption = item.kind == .episode ? item.episodeCode : item.subtitle {
                    Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .frame(width: width, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.showTitle, item.kind == .episode ? item.episodeCode : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(item.watchStateDescription)
    }
}

/// Continue Watching: the wide still with the title in the corner and, along the bottom,
/// "S2, E5 · 12 min left" beside the progress.
struct VisionContinueCard: View {
    static let aspectRatio: CGFloat = 357 / 277

    let item: MediaItem
    let width: CGFloat
    /// A card of a Continue Watching row, the one row whose line says "Next" and "left".
    var inContinueWatching = false

    private var height: CGFloat { width / Self.aspectRatio }

    private var info: String {
        if inContinueWatching { return Self.line(of: item) }
        return [item.episodeCode, item.timeLeftText ?? item.runtimeText ?? item.year.map(String.init)]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// The line of a Continue Watching card, as the Apple TV's (`RemediaProgressLine`): "Next · S1, E2"
    /// for an episode not started, and what is left of a title with a position ("S1, E2 · 35m left").
    static func line(of item: MediaItem) -> String {
        RemediaProgressLine.text(season: item.seasonNumber, episode: item.episodeNumber, runtime: item.runtime,
                                 position: item.userState.viewOffset, inContinueWatching: true)
    }

    /// What VoiceOver says of a card. In a Continue Watching row the card's line is part of it
    /// ("Cold Front, Next · S1, E4"), and the line already says what is left, so nothing more is.
    static func spoken(_ item: MediaItem, inContinueWatching: Bool) -> (label: String, value: String) {
        guard inContinueWatching else {
            return ([item.showTitle, item.episodeCode].compactMap { $0 }.joined(separator: ", "), item.watchStateDescription)
        }
        let line = Self.line(of: item)
        return ([item.showTitle, line.isEmpty ? nil : line].compactMap { $0 }.joined(separator: ", "), "")
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            VisionItemArtwork(item: item, kind: .backdrop, width: width, aspectRatio: Self.aspectRatio)
            LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 6) {
                Text(item.showTitle).font(.headline).lineLimit(1)
                HStack(spacing: 8) {
                    if let fraction = item.progressBarFraction {
                        VisionProgressBar(fraction: fraction, height: 4).frame(width: 48)
                    }
                    Text(info).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
            }
            .foregroundStyle(.white)
            .padding(14)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(item, inContinueWatching: inContinueWatching).label)
        .accessibilityValue(Self.spoken(item, inContinueWatching: inContinueWatching).value)
    }
}

// MARK: - Rails

/// Shared page metrics. Tiles are large and well apart: eyes aim at them, not a pointer.
enum VisionMetrics {
    static let pageMargin: CGFloat = 40
    static let tileGap: CGFloat = 24
    static let posterWidth: CGFloat = 220
    static let landscapeWidth: CGFloat = 340
    /// Continue Watching cards are four across, as on the Apple TV.
    static let continueAcross = RemediaContinueWatching.across
}

/// "Title ›" heading that pushes the full grid.
struct VisionShelfHeader: View {
    let title: String
    var hub: MediaHub?
    /// The row's server, named while more than one is signed in.
    var badge: String?
    @Environment(\.visionOpen) private var open

    var body: some View {
        if let hub {
            Button { open(.hub(hub)) } label: { label(chevron: true) }
                .buttonStyle(.plain)
                .hoverEffect()
                .accessibilityHint("Shows all")
        } else {
            label(chevron: false)
        }
    }

    private func label(chevron: Bool) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.title2.bold())
            if let badge {
                Text(badge)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: .capsule)
            }
            if chevron { Image(systemName: "chevron.right").font(.headline).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 6)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A horizontal row of tiles under a header. `tile` receives the item and the tile width.
struct VisionRail<Tile: View>: View {
    enum Kind { case poster, landscape }

    let title: String
    var hub: MediaHub?
    var kind: Kind = .poster
    let items: [MediaItem]
    var badge: String?
    /// Tiles per screen width: the tile is sized from the rail's own width, so the row shows this many.
    var across: Int?
    @ViewBuilder let tile: (MediaItem, CGFloat) -> Tile

    @State private var railWidth: CGFloat = 0

    private var width: CGFloat {
        if let across, railWidth > 0 {
            return max(120, (railWidth - 2 * VisionMetrics.pageMargin - VisionMetrics.tileGap * CGFloat(across - 1)) / CGFloat(across))
        }
        return kind == .poster ? VisionMetrics.posterWidth : VisionMetrics.landscapeWidth
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VisionShelfHeader(title: title, hub: hub, badge: badge)
                .padding(.horizontal, VisionMetrics.pageMargin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: VisionMetrics.tileGap) {
                    ForEach(items) { tile($0, width) }
                }
                .padding(.vertical, 12)
            }
            .contentMargins(.horizontal, VisionMetrics.pageMargin, for: .scrollContent)
            .scrollIndicators(.hidden)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { railWidth = $0 }
    }
}

/// One Home hub as a titled row: Continue Watching as cards, anything else as posters.
struct VisionShelfView: View {
    let hub: MediaHub
    @EnvironmentObject private var browse: BrowseStore

    private var items: [MediaItem] { Array(hub.items.prefix(HomeFeed.railLimit)) }
    private var isMergedContinueWatching: Bool { hub.id == BrowseStore.continueWatchingID && hub.providerID.isEmpty }

    var body: some View {
        if isMergedContinueWatching || hub.isContinueWatchingFamily {
            VisionRail(title: hub.title, hub: hub.pagingKey != nil ? hub : nil, kind: .landscape,
                       items: VisionHomeModel.continueWatching(hub.items),
                       badge: isMergedContinueWatching ? nil : browse.labels.badge(providerID: hub.providerID),
                       across: VisionMetrics.continueAcross) { item, width in
                VisionTileButton(item: item) { VisionContinueCard(item: item, width: width, inContinueWatching: true) }
            }
        } else if VisionShowCard.isRow(items, posters: RemediaLibrarySwitch.showsPosters.isOn()) {
            VisionShowRail(title: hub.title, hub: hub.pagingKey != nil ? hub : nil, items: items,
                           badge: browse.labels.badge(providerID: hub.providerID))
        } else {
            VisionRail(title: hub.title, hub: hub.pagingKey != nil ? hub : nil, kind: .poster, items: items,
                       badge: browse.labels.badge(providerID: hub.providerID)) { item, width in
                VisionTileButton(item: item) { VisionPosterCard(item: item, width: width) }
            }
        }
    }
}

// MARK: - Grid

/// Adaptive poster grid for libraries and See All. A nil slot is an item not fetched yet and
/// draws as a placeholder; `slotAppeared` reports each index shown.
struct VisionPosterGrid: View {
    let slots: [MediaItem?]
    var slotAppeared: ((Int) -> Void)?

    init(slots: [MediaItem?], slotAppeared: ((Int) -> Void)?) {
        self.slots = slots
        self.slotAppeared = slotAppeared
    }

    /// A fully loaded list that pages by calling `loadMore` when the last tile appears.
    init(items: [MediaItem], loadMore: (() -> Void)?) {
        slots = items
        slotAppeared = { [count = items.count] index in
            if index == count - 1 { loadMore?() }
        }
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: VisionMetrics.posterWidth), spacing: VisionMetrics.tileGap, alignment: .top)],
                  spacing: 28) {
            ForEach(slots.indices, id: \.self) { index in
                Group {
                    if let item = slots[index] {
                        VisionTileButton(item: item) { VisionPosterCard(item: item) }
                    } else {
                        VisionPosterPlaceholder()
                    }
                }
                .onAppear { slotAppeared?(index) }
            }
        }
        .padding(.horizontal, VisionMetrics.pageMargin)
    }
}

/// A poster tile's shape while its item loads, captions included, so the grid doesn't shift.
private struct VisionPosterPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.quaternary).aspectRatio(2 / 3, contentMode: .fit)
            Text(" ").font(.callout.weight(.semibold))
            Text(" ").font(.caption)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - States

/// A server that failed to load, named, above the rows of the servers that answered.
struct VisionServerFailureBanner: View {
    let failure: BrowseStore.FailedServer
    @EnvironmentObject private var browse: BrowseStore

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Couldn't load \(failure.name)").font(.headline)
                Text(failure.message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Button("Retry") { Task { await browse.refresh() } }
        }
        .padding(.horizontal, VisionMetrics.pageMargin)
        .accessibilityElement(children: .combine)
    }
}

/// Error state with Retry, used by every content surface.
struct VisionErrorView: View {
    let title: LocalizedStringKey
    let message: String
    let retry: () async -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Retry") { Task { await retry() } }
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
