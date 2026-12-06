// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// Search and Discover are one page: Discover while fewer than two letters are typed, results
/// after. The servers' results are drawn as soon as they answer; Seerr's part (what can be
/// requested) joins them when it comes, and never holds them up.
struct VisionSearchView: View {
    @EnvironmentObject private var browse: BrowseStore
    @Environment(\.visionOpen) private var open
    @State private var query = ""
    @State private var results = SearchHits()
    /// The query `results` answer, whose letters an episode's title draws heavier.
    @State private var searched = ""
    @State private var seerr = VisionSeerrSearchPart()
    @State private var isSearching = false
    @State private var error: String?
    @State private var recents = VisionSearchModel.recents()

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Group {
            if VisionSearchModel.showsDiscover(query) {
                VisionDiscoverView(recents: recents) { item in
                    recents = VisionSearchModel.removing(item, from: recents)
                    VisionSearchModel.save(recents)
                }
            } else {
                resultsPage
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, prompt: "Find Media")
        .task(id: trimmed) { await search() }
        // Opening a result is what makes it a recent search.
        .environment(\.visionOpen) { route in
            if case .detail(let item) = route, !VisionSearchModel.showsDiscover(query) {
                recents = VisionSearchModel.remembering(item, in: recents)
                VisionSearchModel.save(recents)
            }
            open(route)
        }
    }

    private var groups: [SearchResults.Group] {
        var groups = SearchResults.groups(results, scope: .all, providerOrder: browse.providerOrder)
        let joining = seerr.alsoHis
        if !joining.isEmpty, let index = groups.firstIndex(where: { $0.section == .movies }) {
            groups[index] = SearchResults.Group(providerID: groups[index].providerID, section: .movies,
                                                items: groups[index].items + joining.filter { $0.kind == .movie })
        }
        return groups
    }

    @ViewBuilder
    private var resultsPage: some View {
        if let error {
            VisionErrorView(title: "Couldn’t Search", message: error) { await search() }
        } else if groups.isEmpty, seerr.toRequest.isEmpty {
            if isSearching {
                ProgressView()
            } else {
                ContentUnavailableView.search(text: trimmed)
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 32) {
                    ForEach(groups) { group in
                        groupView(group)
                        // Right after Movies & TV, what the library lacks and Seerr can get.
                        if group.id == lastTitlesGroupID, !seerr.toRequest.isEmpty {
                            VisionRail(title: String(localized: "Available to Request"), items: seerr.toRequest) { item, width in
                                VisionTileButton(item: item) { VisionPosterCard(item: item, width: width) }
                            }
                        }
                    }
                    if lastTitlesGroupID == nil, !seerr.toRequest.isEmpty {
                        VisionRail(title: String(localized: "Available to Request"), items: seerr.toRequest) { item, width in
                            VisionTileButton(item: item) { VisionPosterCard(item: item, width: width) }
                        }
                    }
                }
                .padding(.vertical, 28)
            }
        }
    }

    private var lastTitlesGroupID: String? {
        groups.last { $0.section == .movies || $0.section == .shows }?.id
    }

    @ViewBuilder
    private func groupView(_ group: SearchResults.Group) -> some View {
        let title = title(of: group)
        switch group.section {
        case .people:
            VisionPeopleRow(title: title, people: group.people)
        case .episodes:
            VisionRail(title: title, kind: .landscape, items: group.items) { item, width in
                VisionTileButton(item: item) { VisionSearchEpisodeCard(item: item, width: width, query: searched) }
            }
        default:
            VisionRail(title: title, items: group.items) { item, width in
                VisionTileButton(item: item) { VisionPosterCard(item: item, width: width) }
            }
        }
    }

    private func title(of group: SearchResults.Group) -> String {
        let kind = switch group.section {
        case .movies: String(localized: "Movies")
        case .shows: String(localized: "TV Shows")
        case .episodes: String(localized: "Episodes")
        case .people: String(localized: "People")
        case .collection(let name): String(localized: "\(name) · Collection")
        case .genre(let name): String(localized: "\(name) · Genre")
        }
        return group.providerID.flatMap { browse.labels.badge(providerID: $0) }.map { "\(kind) · \($0)" } ?? kind
    }

    private func search() async {
        error = nil
        guard !VisionSearchModel.showsDiscover(query), browse.hasServers else {
            results = SearchHits()
            seerr = VisionSeerrSearchPart()
            isSearching = false
            return
        }
        let value = trimmed
        isSearching = true
        seerr = VisionSeerrSearchPart()
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        // Seerr is asked beside the servers, from the same moment.
        let asked = Task { await VisionSeerrSearchPart.matches(value) }
        do {
            results = try await SearchResults.search(value, providers: browse.searchProviders)
            searched = value
            isSearching = false
            let part = await VisionSeerrSearchPart.part(of: await asked.value, beside: results.titles)
            if !Task.isCancelled { seerr = part }
        } catch {
            asked.cancel()
            if Task.isCancelled || isCancellationError(error) { return }
            self.error = error.localizedDescription
            isSearching = false
        }
    }
}

/// Seerr's part of a search: what the server's own search missed, and what can be requested.
struct VisionSeerrSearchPart: Equatable {
    var alsoHis: [MediaItem] = []
    var toRequest: [MediaItem] = []

    /// Seerr's matches for the query: nil without Seerr, without a server, or when it fails.
    @MainActor
    static func matches(_ query: String) async -> RemediaSeerrLists.Searched? {
        guard VisionHomeExtras.server != nil, RemediaSeerr.client != nil else { return nil }
        return await RemediaSeerrLists.shared.search(query)
    }

    /// Where each match stands: what the server's own search listed is his, the rest is asked of the
    /// server by id.
    @MainActor
    static func part(of matches: RemediaSeerrLists.Searched?, beside titles: [MediaItem]) async -> VisionSeerrSearchPart {
        guard let server = VisionHomeExtras.server, let matches, !matches.titles.isEmpty else { return VisionSeerrSearchPart() }
        let own = titles.filter { $0.ref.providerID == server.id && ($0.kind == .movie || $0.kind == .show) }
        guard let placed = await VisionSeerrPlacing.placed(matches.titles, own: own, on: server) else { return VisionSeerrSearchPart() }
        let sorted = RemediaSeerrRows.searched(matches.titles, placed: placed, beside: own) { matches.pictures?.url($0, size: $1) }
        return VisionSeerrSearchPart(alsoHis: sorted.alsoHis, toRequest: sorted.toRequest)
    }
}

/// People found by name: a round portrait and the name under it.
struct VisionPeopleRow: View {
    let title: String
    let people: [MediaPerson]
    @Environment(\.visionOpen) private var open
    @EnvironmentObject private var browse: BrowseStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VisionShelfHeader(title: title).padding(.horizontal, VisionMetrics.pageMargin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: VisionMetrics.tileGap) {
                    ForEach(people) { person in
                        Button { open(.person(person, providerID: person.providerID ?? "")) } label: {
                            VStack(spacing: 8) {
                                VisionImage(url: browse.imageURL(person.imageURL, providerID: person.providerID ?? "", width: 360, height: 360))
                                    .overlay {
                                        if person.imageURL == nil { Image(systemName: "person.fill").font(.largeTitle).foregroundStyle(.secondary) }
                                    }
                                    .frame(width: 160, height: 160)
                                    .clipShape(Circle())
                                Text(verbatim: person.name).font(.callout.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                                if let role = person.role {
                                    Text(verbatim: role).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            .frame(width: 180)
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
