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
                    if RemediaSeasons.isMore(item) {
                        let route = VisionHomeExtras.route(ofMore: item, providerID: VisionHomeExtras.server?.id ?? "")
                        Button { if let route { open(route) } } label: { VisionSeasonMoreCard(width: width) }
                            .buttonStyle(.plain)
                            .hoverEffect()
                            .disabled(route == nil)
                    } else {
                        VisionTileButton(item: item) { VisionPosterCard(item: item, width: width) }
                    }
                }
                .padding(.top, -24)
            }
        }
    }
}

/// The holiday row's last card when the holiday has more titles than its section shows: it opens the
/// holiday's page. A plain dark card with the word and a chevron, as the Apple TV's.
struct VisionSeasonMoreCard: View {
    let width: CGFloat

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "chevron.right.circle").font(.largeTitle)
            Text(String(localized: "season.more", defaultValue: "More")).font(.title3.bold())
        }
        .foregroundStyle(.white)
        // As tall as the row's posters beside it.
        .frame(width: width, height: width * 3 / 2)
        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A card of the row under the year's large card: a top kind's, the top mood's or the top show's.
struct VisionYearCard: Identifiable, Hashable {
    let id: String
    let name: String
    let line: String
    let picture: URL?
    let route: VisionRoute?
}

/// The year's cards, as the Apple TV's (`RemediaYearRow`): the large card opens the top kind's page,
/// and the row under it is the top kinds, the top mood and the top show, each opening its own page.
enum VisionYearCards {
    /// With no server (`providerID` empty) a page of a server opens nowhere; the show's own page still opens.
    static func large(of summary: RemediaYearSummary, providerID: String) -> VisionRoute? {
        guard !providerID.isEmpty else { return nil }
        return summary.kinds.first.flatMap { RemediaGenres.genre(key: $0.key) }.map { .wayIn(.genre($0), providerID: providerID) }
    }

    static func row(of summary: RemediaYearSummary, providerID: String) -> [VisionYearCard] {
        var cards = summary.kinds.prefix(RemediaYear.kindsInRow).map { kind in
            VisionYearCard(id: "kind.\(kind.key)", name: RemediaYearWords.name(of: kind), line: RemediaYearWords.line(of: kind),
                           picture: kind.picture,
                           route: providerID.isEmpty ? nil : RemediaGenres.genre(key: kind.key).map { .wayIn(.genre($0), providerID: providerID) })
        }
        if let mood = summary.mood {
            let way = RemediaMoods.mood(key: mood.key)
            cards.append(VisionYearCard(id: "mood.\(mood.key)", name: way?.name ?? "", line: RemediaYearWords.moodLine,
                                        picture: mood.picture,
                                        route: providerID.isEmpty ? nil : way.map { .wayIn(.mood($0), providerID: providerID) }))
        }
        if let show = summary.show {
            cards.append(VisionYearCard(id: "show", name: show.item.title, line: RemediaYearWords.line(of: show),
                                        picture: show.item.artwork.backdrop, route: .detail(show.item)))
        }
        return cards
    }
}

/// "Your 2026", as the Apple TV draws it: a holiday's section with other cards. One large card of
/// what was watched most, in words and a bar for each top kind, over a row of the top kinds, the top
/// mood and the top show.
struct VisionYearSection: View {
    let summary: RemediaYearSummary
    @Environment(\.visionOpen) private var open

    private var providerID: String { VisionHomeExtras.server?.id ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The year as text: as a number it is written "2,026".
            Text("Your \(String(summary.year))").font(.title2.bold()).padding(.horizontal, VisionMetrics.pageMargin)
                .accessibilityAddTraits(.isHeader)
            Button { if let route = VisionYearCards.large(of: summary, providerID: providerID) { open(route) } } label: {
                VisionYearLargeCard(summary: summary)
            }
            .buttonStyle(.plain)
            .hoverEffect()
            .padding(.horizontal, VisionMetrics.pageMargin)
            ScrollView(.horizontal) {
                LazyHStack(spacing: VisionMetrics.tileGap) {
                    ForEach(VisionYearCards.row(of: summary, providerID: providerID)) { card in
                        Button { if let route = card.route { open(route) } } label: {
                            VisionWayCardView(name: card.name, line: card.line, picture: card.picture)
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

/// The year's large card: at the left what was watched most, in words, and at the right a bar for
/// each top kind, over the wide picture of a title of the top kind.
private struct VisionYearLargeCard: View {
    let summary: RemediaYearSummary
    @EnvironmentObject private var browse: BrowseStore

    private var words: RemediaYearWords.Words { RemediaYearWords.words(of: summary) }

    var body: some View {
        let top = CGFloat(max(1, summary.kinds.first?.share ?? 1))
        ZStack(alignment: .leading) {
            VisionImage(url: browse.imageURL(summary.picture, providerID: VisionHomeExtras.server?.id ?? "", width: 2800, height: 680))
            LinearGradient(stops: [.init(color: .black.opacity(0.92), location: 0), .init(color: .black.opacity(0.72), location: 0.46),
                                   .init(color: .black.opacity(0.35), location: 1)], startPoint: .leading, endPoint: .trailing)
            HStack(alignment: .top, spacing: 48) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(words.caption).font(.callout.weight(.bold)).kerning(3).foregroundStyle(.white.opacity(0.7))
                    Text(words.name).font(.system(size: 72, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.5)
                    if let then = words.then { Text(then).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.9)) }
                    Spacer(minLength: 0)
                    if let counts = words.counts { Text(counts).font(.headline).foregroundStyle(.white.opacity(0.74)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(summary.kinds.prefix(RemediaYear.bars), id: \.key) { kind in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(RemediaYearWords.name(of: kind)).font(.callout.weight(.semibold))
                                Spacer()
                                Text(RemediaYearWords.share(of: kind)).font(.callout.bold())
                            }
                            GeometryReader { geometry in
                                Capsule().fill(.white.opacity(0.16))
                                    .overlay(alignment: .leading) {
                                        Capsule().fill(.white).frame(width: geometry.size.width * min(1, CGFloat(kind.share) / top))
                                    }
                            }
                            .frame(height: 8)
                        }
                    }
                }
                .frame(width: 320)
            }
            .foregroundStyle(.white)
            .padding(32)
        }
        .frame(height: 340)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words.spoken)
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
