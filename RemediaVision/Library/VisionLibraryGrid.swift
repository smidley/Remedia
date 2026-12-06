// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// A titled row of Seerr's or a page's titles: wide cards when it is a row of shows, posters otherwise.
struct VisionTitleRail: View {
    let title: String
    let items: [MediaItem]

    var body: some View {
        if VisionShowCard.isRow(items, posters: RemediaLibrarySwitch.showsPosters.isOn()) {
            VisionShowRail(title: title, items: items)
        } else {
            VisionRail(title: title, items: items) { item, width in
                VisionTileButton(item: item) { VisionPosterCard(item: item, width: width) }
            }
        }
    }
}

/// A row of shows as wide cards, four across.
struct VisionShowRail: View {
    let title: String
    var hub: MediaHub?
    let items: [MediaItem]
    var badge: String?

    var body: some View {
        VisionRail(title: title, hub: hub, kind: .landscape, items: items, badge: badge,
                   across: RemediaLibraryList.cardsAcross) { item, width in
            VisionTileButton(item: item) { VisionShowCard(item: item, width: width) }
        }
    }
}

/// A show as a wide card: its backdrop, its logo or name in the lower left, and in the upper right
/// the episodes left or a tick. A show library lists its shows this way unless Poster View is on.
struct VisionShowCard: View {
    let item: MediaItem
    let width: CGFloat

    /// Whether a row of titles is drawn as these cards: only shows, each once (`RemediaLibraryList.isRowOfShows`),
    /// unless Poster View is on. Continue Watching, search results, a collection's page, Related and a
    /// person's films are never asked.
    static func isRow(_ items: [MediaItem], posters: Bool) -> Bool {
        !posters && RemediaLibraryList.isRowOfShows(items)
    }

    /// What the card draws for a title: a lone episode or season is its show, so its wide picture and
    /// name, never its own still. Its tick and plus stay the title's own.
    static func shown(_ item: MediaItem) -> MediaItem { item.showStub ?? item }

    var body: some View {
        let shown = Self.shown(item)
        ZStack(alignment: .bottomLeading) {
            VisionItemArtwork(item: shown, kind: .backdrop, width: width, aspectRatio: 16 / 9)
            LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            VisionResolvedLogo(item: shown, fallbackTitle: shown.showTitle, maxWidth: width * 0.5, maxHeight: 64,
                               fallbackFont: .headline, alignment: .bottomLeading, textAlignment: .leading)
                .padding(14)
        }
        .frame(width: width, height: width * 9 / 16)
        .overlay(alignment: .topTrailing) {
            VStack(alignment: .trailing, spacing: 6) { VisionRequestMark(item: item); badge }.padding(10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.showTitle)
        .accessibilityValue(item.watchStateDescription)
    }

    @ViewBuilder
    private var badge: some View {
        switch RemediaLibraryList.watching(item) {
        case .unwatched(let left):
            Text("\(left)").font(.caption.weight(.bold)).padding(.horizontal, 9).padding(.vertical, 3)
                .background(.black.opacity(0.55), in: .capsule)
        case .watched:
            Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.55))
        case .nothing:
            EmptyView()
        }
    }
}

/// The library's list. A nil slot is a title not fetched yet and draws a placeholder; `slotAppeared`
/// reports each place shown, so the page fetches the page under it.
struct VisionLibraryGrid: View {
    let slots: [MediaItem?]
    let tile: RemediaLibraryList.Tile
    let slotAppeared: (Int) -> Void

    private var minimum: CGFloat { tile == .card ? VisionMetrics.landscapeWidth : VisionMetrics.posterWidth }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: VisionMetrics.tileGap, alignment: .top)], spacing: 28) {
            ForEach(slots.indices, id: \.self) { index in
                Group {
                    if let item = slots[index] {
                        VisionTileButton(item: item) {
                            if tile == .card { VisionShowCard(item: item, width: minimum) } else { VisionPosterCard(item: item) }
                        }
                    } else {
                        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.quaternary)
                            .aspectRatio(tile == .card ? 16 / 9 : 2 / 3, contentMode: .fit)
                            .accessibilityHidden(true)
                    }
                }
                .id(index)
                .onAppear { slotAppeared(index) }
            }
        }
        .padding(.horizontal, VisionMetrics.pageMargin)
    }
}
