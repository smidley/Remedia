// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// The holiday's section: its name, a large card of its best film and a row of the others.
struct VisionHolidaySection: View {
    let holiday: VisionHomeExtras.Holiday
    @Environment(\.visionOpen) private var open

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(holiday.holiday.name).font(.title2.bold()).padding(.horizontal, VisionMetrics.pageMargin)
            if let large = holiday.large {
                VisionTileButton(item: large) {
                    ZStack(alignment: .bottomLeading) {
                        VisionItemArtwork(item: large, kind: .backdrop, width: 1400, aspectRatio: 16 / 9)
                        LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                        VisionResolvedLogo(item: large, fallbackTitle: large.showTitle, maxWidth: 360, maxHeight: 110,
                                           fallbackFont: .title.bold(), alignment: .bottomLeading, textAlignment: .leading)
                            .padding(28)
                    }
                    .frame(height: 340)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .environment(\.colorScheme, .dark)
                }
                .padding(.horizontal, VisionMetrics.pageMargin)
            }
            if !holiday.row.isEmpty {
                VisionRail(title: "", kind: .landscape, items: holiday.row) { item, width in
                    VisionTileButton(item: item) { VisionPosterCard(item: item, width: width) }
                }
                .padding(.top, -24)
            }
        }
    }
}

/// "Your 2026": what the viewer watched most, as numbers and the kinds watched most.
struct VisionYearSection: View {
    let summary: RemediaYearSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your \(String(summary.year))").font(.title2.bold())
            Text("\(summary.hours) hours · \(summary.movies) movies · \(summary.episodes) episodes")
                .font(.title3)
            HStack(spacing: 12) {
                ForEach(summary.kinds, id: \.key) { kind in
                    Text("\(RemediaGenres.all.first { $0.key == kind.key }?.name ?? kind.key) \(kind.share)%")
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.quaternary, in: .capsule)
                }
            }
            if let show = summary.show {
                Text("Top show: \(show.item.title)").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassBackgroundEffect()
        .padding(.horizontal, VisionMetrics.pageMargin)
    }
}

/// The Find Something to Watch bar; its screen is another group's, behind `.findSomethingToWatch`.
struct VisionFunnelBar: View {
    @Environment(\.visionOpen) private var open

    var body: some View {
        Button { open(.findSomethingToWatch) } label: {
            HStack(spacing: 14) {
                Image(systemName: "sparkles.tv").font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Find Something to Watch").font(.headline)
                    Text("Three questions, then three picks.").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .glassBackgroundEffect()
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .padding(.horizontal, VisionMetrics.pageMargin)
    }
}

/// The Networks row: a card for each service the library has three titles of.
/// A card opens the network's page.
struct VisionNetworksRow: View {
    var title = String(localized: "Networks")
    let tiles: [RemediaNetworks.Tile]
    @Environment(\.visionOpen) private var open

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.bold()).padding(.horizontal, VisionMetrics.pageMargin)
            ScrollView(.horizontal) {
                LazyHStack(spacing: VisionMetrics.tileGap) {
                    ForEach(tiles, id: \.network.key) { tile in
                        Button { open(.network(tile.network, providerID: VisionHomeExtras.server?.id ?? "")) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ZStack {
                                if let poster = tile.posters.first { VisionImage(url: poster) } else { Rectangle().fill(.quaternary) }
                                Color.black.opacity(0.45)
                                Text(tile.network.name).font(.title3.bold()).foregroundStyle(.white).multilineTextAlignment(.center).padding()
                            }
                            .frame(width: VisionMetrics.landscapeWidth, height: VisionMetrics.landscapeWidth * 9 / 16)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            Text("\(tile.count) titles").font(.caption).foregroundStyle(.secondary)
                        }
                        }
                        .buttonStyle(.plain)
                        .hoverEffect()
                    }
                }
                .padding(.vertical, 12)
            }
            .contentMargins(.horizontal, VisionMetrics.pageMargin, for: .scrollContent)
            .scrollIndicators(.hidden)
        }
    }
}
