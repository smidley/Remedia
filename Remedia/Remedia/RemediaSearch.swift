// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSearch.swift
//  Remedia
//
//  A search that ends in a match: with Seerr connected a search also finds titles that can be
//  requested. What is on the server comes first, and what can be requested after it.
//
//  The search page asks the servers as before. With Seerr connected, Seerr is asked beside
//  them, once for each query. Its matches the library lacks make a row, Available to Request,
//  right after Movies & TV. A match the server has, which the server's own search missed, joins
//  Movies & TV as the server's own item.
//
//  The servers' results are drawn when the servers have answered, and Seerr's part joins them
//  when it comes: the user does not wait for Seerr. It has no time limit: it is drawn while
//  its query is still the one on screen. A row it comes in above stays where it is when that
//  row is in focus. With nothing on the server the page says "Searching" for Seerr's sake, for
//  two seconds: then "No Results", and Seerr's row still comes when Seerr answers.
//
//  The lines marked "Remedia:" in HomeViewController start Seerr beside the servers, draw
//  its part when it comes, and put it into the sections the page built.
//

import UIKit

@MainActor
enum RemediaSearch {
    /// How long a search with nothing on the server says "Searching" for Seerr's sake.
    static var patience: Duration = .seconds(2)

    /// Seerr's part of one query's results.
    struct Found: Equatable {
        var query = ""
        /// Seerr has been asked and the page still waits for its part: it says "Searching"
        /// where it would say there are no results. For `patience` at most.
        var pending = false
        /// Matches the server has that its own search did not list. They join Movies & TV.
        var alsoHis: [MediaItem] = []
        /// Matches the library lacks: the Available to Request row.
        var toRequest: [MediaItem] = []

        var isEmpty: Bool { alsoHis.isEmpty && toRequest.isEmpty }
    }

    /// Seerr, asked for a query beside the servers.
    struct Asked {
        let query: String
        fileprivate let provider: RemediaNetworkProvider?
        /// Whether Seerr was sent the query at all.
        fileprivate let sent: Bool
        /// Seerr's matches and where each stands on the server, once both have answered. nil: no
        /// Seerr, no match, a failure, or a server that will not say.
        fileprivate let settled: Task<Part?, Never>

        /// What the page holds until Seerr's part comes, and whether any is on its way. None is,
        /// beside a search of the servers' own that failed, or with Seerr not asked. `last` is
        /// what the page held: its rows stay while Seerr answers the same query again, as a space
        /// typed after a word asks it.
        func before(failed: Bool, after last: Found) -> Found {
            let waits = sent && !failed
            var found = waits && last.query == query ? last : Found(query: query)
            found.pending = waits
            return found
        }

        /// Seerr's part of the results, as the page is to hold it from now on. First `held`, no
        /// longer waited for, when Seerr has not answered within `patience`: the page then says
        /// what the servers found, "No Results" too. Then the part itself, whenever it comes.
        /// `titles` are what the servers' own search listed.
        func parts(after held: Found, beside titles: [MediaItem]) -> AsyncStream<Found> {
            AsyncStream { parts in
                let late = Task {
                    try? await Task.sleep(for: RemediaSearch.patience)
                    guard !Task.isCancelled else { return }
                    var held = held
                    held.pending = false
                    parts.yield(held)
                }
                Task {
                    let found = await found(beside: titles)
                    late.cancel()
                    parts.yield(found)
                    parts.finish()
                }
            }
        }

        /// Seerr's part of the results, once it is settled. `titles` are what the servers' own
        /// search listed: a title among them is in Movies & TV already.
        func found(beside titles: [MediaItem]) async -> Found {
            guard let provider, let part = await settled.value else { return Found(query: query) }
            let own = titles.filter { $0.ref.providerID == provider.server.id && ($0.kind == .movie || $0.kind == .show) }
            // What the server's own search listed is his, whatever the kept listing said when Seerr's
            // part was placed: that listing is up to ten minutes old, and a title added since is not in it.
            let listed = RemediaSeerrRows.placed(part.matches.titles, own: own, onServer: [], visible: nil)
            let placed = part.placed.merging(listed) { early, now in if case .his = now { now } else { early } }
            let sorted = RemediaSeerrRows.searched(part.matches.titles, placed: placed, beside: own) {
                part.matches.pictures?.url($0, size: $1)
            }
            let found = Found(query: query, alsoHis: sorted.alsoHis, toRequest: sorted.toRequest)
            if !found.toRequest.isEmpty { RemediaSeerrSource.install() }   // Seerr describes a title he opens
            return found
        }
    }

    fileprivate struct Part: Sendable {
        let matches: RemediaSeerrLists.Searched
        let placed: [String: RemediaSeerrRows.Placing]
    }

    /// Asks Seerr for `query`, beside the servers. `provider` is the signed-in Jellyfin server's,
    /// unless a test gives one. With no such server, or no Seerr, nothing is sent and nothing waits.
    ///
    /// Seerr's part is worked out from here, not from when the servers have answered: its
    /// matches, then which of them the server has. The server is asked about every match, the
    /// ones its own search will list too: they are told apart when the part is drawn.
    static func asked(_ query: String, of provider: RemediaNetworkProvider? = nil) -> Asked {
        guard let provider = provider ?? RemediaNetworkRow.provider(for: RemediaDiscoverPage.providerID) as? RemediaNetworkProvider else {
            return Asked(query: query, provider: nil, sent: false, settled: Task { nil })
        }
        let seerr = provider.seerr
        // A task of its own: the next key cancels the page's task, and that is no failure of Seerr's.
        return Asked(query: query, provider: provider, sent: seerr.takesSearches, settled: Task {
            guard let matches = await seerr.search(query), !matches.titles.isEmpty,
                  let placed = await provider.placed(matches.titles, own: []) else { return nil }
            return Part(matches: matches, placed: placed)
        })
    }

    /// The page's search sections with Seerr's part put in: what the server's search missed at the
    /// end of Movies & TV, and Available to Request right after it. "No results" gives way. The
    /// sections are as they were when `found` is empty, is another query's, or the search failed.
    static func sections(_ sections: [HomeSectionData], with found: Found, for query: String, failed: Bool) -> [HomeSectionData] {
        guard !failed, !found.isEmpty, found.query == query else { return sections }
        var sections = sections.filter { $0.kind != .searchState }
        var after = 0
        if let at = sections.firstIndex(where: { $0.id == titles }) {
            let listed = Set(sections[at].items.map(\.ref))
            sections[at].items += found.alsoHis.filter { !listed.contains($0.ref) }
            after = at + 1
        } else if !found.alsoHis.isEmpty {
            sections.insert(.searchGrid(id: titles, title: String(localized: "Movies & TV"), items: found.alsoHis), at: 0)
            after = 1
        }
        if !found.toRequest.isEmpty {
            sections.insert(.searchGrid(id: request, title: String(localized: "Available to Request"),
                                        items: found.toRequest), at: after)
        }
        return sections
    }

    private static let titles = HomeSectionID.searchGroup("titles")
    private static let request = HomeSectionID.searchGroup("request")

    /// The rows Seerr's part can put in after the page is drawn. One that comes in above the row
    /// in focus must not push it down the screen: the page holds that row where it is.
    static func comesLate(_ id: HomeSectionID) -> Bool { id == titles || id == request }
}
