// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// A show as a wide card: its backdrop, its logo or name in the lower left, and in the upper right
/// the episodes left or a tick. A show library lists its shows this way unless Poster View is on.
struct VisionShowCard: View {
    let item: MediaItem
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            VisionItemArtwork(item: item, kind: .backdrop, width: width, aspectRatio: 16 / 9)
            LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            VisionResolvedLogo(item: item, fallbackTitle: item.showTitle, maxWidth: width * 0.5, maxHeight: 64,
                               fallbackFont: .headline, alignment: .bottomLeading, textAlignment: .leading)
                .padding(14)
        }
        .frame(width: width, height: width * 9 / 16)
        .overlay(alignment: .topTrailing) { badge.padding(10) }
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
