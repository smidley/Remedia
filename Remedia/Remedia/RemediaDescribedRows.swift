// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// What a search adds from the library's own list: the films and shows whose titles stand a symbol in for a
/// letter, and, from three words, those whose descriptions hold its words and a named show's episodes. All
/// join once they are worked out; the name search does not wait for them.
enum RemediaDescribedRows {
    struct Found {
        var query = ""
        var pending = false
        var showName: String?
        var episodes: [MediaItem] = []
        var described: [MediaItem] = []
        var spelled: [MediaItem] = []

        var isEmpty: Bool { episodes.isEmpty && described.isEmpty && spelled.isEmpty }
    }

    private nonisolated static let limit = 12

    /// What the page holds while a query is worked out. `last`'s rows stay while the same query is asked
    /// again, as a space typed after it does.
    static func waiting(_ query: String, after last: Found = Found(), failed: Bool) -> Found {
        var found = last.query == query && !failed ? last : Found(query: query)
        found.pending = !failed
        return found
    }

    /// From the signed-in server: the listing of the film and TV libraries the sidebar shows (the one the
    /// Genres row reads, descriptions and all), and one request for a named show's episodes.
    @MainActor
    static func found(_ query: String) async -> Found {
        guard let server = RemediaNetworkStore.signedIn else { return Found(query: query) }
        return await found(query, titles: {
            let shown = try await RemediaNetworkRow.shownLibraries(of: server)
            return try await RemediaLibraryListing.shared.titles(of: server, in: RemediaNetworkCatalog.libraries(shown, of: server))
        }, episodes: { try await server.allEpisodes(of: $0.ref) })
    }

    @MainActor
    static func found(_ query: String, titles: () async throws -> [RemediaNetworkTitle],
                      episodes: (MediaItem) async throws -> [MediaItem]) async -> Found {
        var found = Found(query: query)
        guard let all = try? await titles() else { return found }
        let (spelled, described, show) = await matched(query, in: all)
        found.spelled = spelled
        found.described = described
        guard let show, let theirs = try? await episodes(show) else { return found }
        found.episodes = await matched(query, episodes: theirs, of: show.title)
        if !found.episodes.isEmpty { found.showName = show.title }
        return found
    }

    /// Off the main actor: a listing runs to thousands of descriptions.
    @concurrent
    private nonisolated static func matched(_ query: String, in titles: [RemediaNetworkTitle]) async
        -> (spelled: [MediaItem], described: [MediaItem], named: MediaItem?) {
        let spelled = Array(titles.lazy.map(\.item).filter { RemediaDescribedSearch.spelled($0.title, matches: query) }.prefix(limit))
        guard RemediaDescribedSearch.isDescription(query) else { return (spelled, [], nil) }
        let entries = titles.map { title in
            RemediaDescribedSearch.Entry(title: title.item.title,
                                         body: ([title.item.overview ?? ""] + title.tags + (title.item.genres ?? [])).joined(separator: " "))
        }
        let described = RemediaDescribedSearch.ranked(RemediaDescribedSearch.words(query), in: entries, minimum: 2, limit: limit)
        let shows = titles.map(\.item).filter { $0.kind == .show }
        let named = RemediaDescribedSearch.show(in: query, among: shows.map(\.title))
        return (spelled, described.map { titles[$0].item }, named.map { shows[$0] })
    }

    @concurrent
    private nonisolated static func matched(_ query: String, episodes: [MediaItem], of show: String) async -> [MediaItem] {
        let entries = episodes.map { RemediaDescribedSearch.Entry(title: $0.title, body: $0.overview ?? "") }
        return RemediaDescribedSearch.ranked(RemediaDescribedSearch.words(query, without: show), in: entries,
                                             minimum: 1, limit: limit).map { episodes[$0] }
    }

    private static let episodesRow = HomeSectionID.searchGroup("episodesOf")
    private static let describedRow = HomeSectionID.searchGroup("described")

    static func comesLate(_ id: HomeSectionID) -> Bool { id == episodesRow || id == describedRow }

    /// The page's search sections with these rows put in after the name matches. A film the names already
    /// found is not listed twice.
    static func sections(_ sections: [HomeSectionData], with found: Found, for query: String, failed: Bool) -> [HomeSectionData] {
        guard !failed, !found.isEmpty, found.query == query else { return sections }
        var sections = sections.filter { $0.kind != .searchState }
        // A title spelled with a symbol is a name match, so it joins the names the server found.
        let shown = Set(sections.flatMap(\.items).map(\.ref))
        let spelled = found.spelled.filter { !shown.contains($0.ref) }
        if !spelled.isEmpty {
            let titles = HomeSectionID.searchGroup("titles")
            let at = sections.firstIndex { $0.id == titles }
            let row = HomeSectionData.searchGrid(id: titles, title: String(localized: "Movies & TV"),
                                                 items: (at.map { sections[$0].items } ?? []) + spelled)
            if let at { sections[at] = row } else { sections.insert(row, at: 0) }
        }
        let top = [HomeSectionID.searchGroup("titles"), .searchGroup("request")]
        var after = (sections.lastIndex { top.contains($0.id) }).map { $0 + 1 } ?? 0
        if let name = found.showName, !found.episodes.isEmpty {
            sections.insert(.searchGrid(id: episodesRow, title: String(localized: "Episodes of \(name)"), items: found.episodes),
                            at: after)
            after += 1
        }
        let listed = Set(sections.filter { top.contains($0.id) }.flatMap(\.items).map(\.ref))
        let described = found.described.filter { !listed.contains($0.ref) }
        if !described.isEmpty {
            sections.insert(.searchGrid(id: describedRow, title: String(localized: "Matches by Description"), items: described),
                            at: after)
        }
        return sections
    }
}
