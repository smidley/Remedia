// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// The Search page while fewer than two letters are typed: a top picture of other good titles, then
/// the rows that help find something: Recently Searched, the holiday's section, Moods, Top
/// Unwatched Movies, Genres, Top Unwatched Shows, Seerr's rows, Networks and Studios.
struct VisionDiscoverView: View {
    let recents: [MediaItem]
    /// A card's menu takes its title out of Recently Searched.
    var removeRecent: (MediaItem) -> Void = { _ in }
    @EnvironmentObject private var browse: BrowseStore
    @StateObject private var loader = VisionDiscoverLoader()
    @ObservedObject private var store = VisionGenreCards.shared
    @Environment(\.visionOpen) private var open

    private var day: Int? { RemediaGenres.day(now: Date(), environment: ProcessInfo.processInfo.environment) }

    private var input: VisionDiscoverModel.Input {
        .init(recents: recents, hasHoliday: loader.extras.holiday != nil, hasYear: loader.extras.year != nil,
              moods: store.moods, genres: store.genres, journeys: store.journeys,
              journeysOnPage: !RemediaJourneyPlace.shared.inSidebar,
              topRows: loader.topRows, seerrRows: loader.seerrRows, networks: loader.networks, studios: loader.studios)
    }

    var body: some View {
        Group {
            if loader.isLoading {
                ProgressView()
            } else if let error = loader.error {
                VisionErrorView(title: "Couldn't Load", message: error) { await load() }
            } else {
                page
            }
        }
        // Emptied first at a switch of profile, and read again once the libraries land.
        .task(id: [String(browse.sessionGeneration)] + browse.sidebarLibraries.map(\.id)) { await load() }
        .task(id: browse.watchStateRevision) { await load() }
    }

    private func load() async {
        await loader.load(libraries: browse.sidebarLibraries, session: browse.sessionGeneration)
        store.refresh()
    }

    private var page: some View {
        let sections = VisionDiscoverModel.sections(input)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                if !loader.topPicture.isEmpty { VisionHomeHero(items: loader.topPicture) }
                if sections.isEmpty {
                    ContentUnavailableView("Nothing to Discover Yet", systemImage: "sparkles",
                                           description: Text("Find movies, TV shows, episodes, people, collections, and genres."))
                }
                ForEach(sections, id: \.self) { section in
                    view(of: section)
                }
            }
            .padding(.vertical, 28)
        }
    }

    @ViewBuilder
    private func view(of section: VisionDiscoverSection) -> some View {
        switch section {
        case .recents:
            VisionRail(title: String(localized: "Recently Searched"), items: recents) { item, width in
                VisionRecentTile(item: item, width: width) { removeRecent(item) }
            }
        case .holiday:
            if let holiday = loader.extras.holiday { VisionHolidaySection(holiday: holiday) }
        case .year:
            if let year = loader.extras.year { VisionYearSection(summary: year) }
        case .moods:
            VisionWayRow(title: String(localized: "Moods"), cards: VisionDiscoverModel.moodCards(store.moods, day: day))
        case .genres:
            VisionWayRow(title: String(localized: "Genres"), cards: VisionDiscoverModel.genreCards(store.genres, day: day))
        case .journeys:
            VisionJourneyRow(cards: VisionDiscoverModel.journeyCards(store.journeys, day: day))
        case .topRow(let row), .seerr(let row):
            VisionTitleRail(title: row.title, items: row.items)
        case .networks:
            VisionNetworksRow(tiles: loader.networks)
        case .studios:
            VisionNetworksRow(title: String(localized: "Studios"), tiles: loader.studios)
        }
    }
}

/// The genre, mood and Journeys cards the store keeps, as an observable the page redraws on. The
/// store tells when its tiles change; nothing is asked here.
@MainActor
final class VisionGenreCards: ObservableObject {
    static let shared = VisionGenreCards()
    @Published private(set) var moods: [RemediaMoods.Tile] = []
    @Published private(set) var genres: [RemediaGenres.Tile] = []
    @Published private(set) var journeys: [RemediaJourneys.Tile] = []
    private var hearing: NSObjectProtocol?

    init() {
        refresh()
        hearing = NotificationCenter.default.addObserver(forName: RemediaGenreStore.changedNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        let store = RemediaGenreStore.shared
        moods = store.moods
        genres = store.tiles
        journeys = store.journeys
    }
}

/// A row of way-in cards: a mood's or a genre's, each with the picture of the day.
struct VisionWayRow: View {
    let title: String
    let cards: [VisionWayCard]
    @Environment(\.visionOpen) private var open

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VisionShelfHeader(title: title)
                .padding(.horizontal, VisionMetrics.pageMargin)
            ScrollView(.horizontal) {
                LazyHStack(spacing: VisionMetrics.tileGap) {
                    ForEach(cards) { card in
                        Button { open(.wayIn(card.way, providerID: VisionHomeExtras.server?.id ?? "")) } label: {
                            VisionWayCardView(name: card.way.name, line: String(localized: "\(card.count) titles"), picture: card.picture)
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

struct VisionJourneyRow: View {
    let cards: [VisionJourneyCard]
    @Environment(\.visionOpen) private var open

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VisionShelfHeader(title: String(localized: "Journeys"))
                .padding(.horizontal, VisionMetrics.pageMargin)
            ScrollView(.horizontal) {
                LazyHStack(spacing: VisionMetrics.tileGap) {
                    ForEach(cards) { card in
                        Button { open(.journey(card.key)) } label: {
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

/// A wide card: a title's picture under its name, and a line of how many.
struct VisionWayCardView: View {
    let name: String
    let line: String
    let picture: URL?
    var width: CGFloat = VisionMetrics.landscapeWidth
    @EnvironmentObject private var browse: BrowseStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                VisionImage(url: browse.imageURL(picture, providerID: VisionHomeExtras.server?.id ?? "",
                                                 width: Int(width * 2), height: Int(width * 9 / 8)))
                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                Text(name).font(.title3.bold()).foregroundStyle(.white).lineLimit(2).padding(14)
            }
            .frame(width: width, height: width * 9 / 16)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text(line).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A card of Recently Searched. Its menu offers one thing, as the Apple TV's does: taking the title
/// out of the row.
struct VisionRecentTile: View {
    let item: MediaItem
    let width: CGFloat
    let remove: () -> Void
    @Environment(\.visionOpen) private var open

    var body: some View {
        Button { open(.detail(item)) } label: { VisionPosterCard(item: item, width: width) }
            .buttonStyle(.plain)
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 14, style: .continuous))
            .hoverEffect()
            .contextMenu {
                Button("Remove from Recently Searched", systemImage: "xmark", action: remove)
            }
    }
}
