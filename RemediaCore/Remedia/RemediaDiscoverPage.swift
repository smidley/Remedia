// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaDiscoverPage.swift
//  Remedia
//
//  Discover: everything in one place, much like what Seerr shows by default, with rows of its
//  own (Top Unwatched Movies, Top Unwatched Shows). It is the app's library page, handed a
//  library that stands for Discover, as a network's page is. These are its rules: which library
//  that is, what "unwatched" means, which rows it has, and when it is loading or empty.
//

import Foundation

nonisolated enum RemediaDiscoverPage {
    // MARK: - The library that stands for Discover

    /// Its provider id reads as a Jellyfin one and names no server. The sidebar keeps the page it
    /// has built, so the page asks whichever Jellyfin server is signed in when it asks.
    static let providerID = "jellyfin:#discover"

    static let library = MediaLibrary(id: "discover", providerID: providerID, title: String(localized: "Discover"), kind: .mixed)

    static func isDiscover(_ library: MediaLibrary?) -> Bool {
        library?.providerID == providerID
    }

    // MARK: - Unwatched

    /// How many unplayed titles of a kind each library is asked for, the highest rated first.
    // ponytail: one page of a hundred. Jellyfin lists a series he has begun as unplayed, and the
    // app leaves those out, so somebody who has begun most of a library's hundred best gets a
    // row shorter than twenty. Ask for the next hundred while the row is short, if that shows.
    static let asked = 100

    /// A film he has neither played nor begun, and a series he has played no episode of. A film
    /// in progress is Continue Watching's. A series with no counts is taken at the server's word.
    static func unwatched(_ item: MediaItem) -> Bool {
        guard !item.userState.isPlayed else { return false }
        switch item.kind {
        case .movie: return !item.isInProgress
        case .show: return (item.childProgress?.played ?? 0) == 0
        default: return false
        }
    }

    /// The unwatched among what the libraries listed, a title that sits in two of them once.
    static func unwatched(among found: [RemediaNetworkTitle]) -> [RemediaNetworkTitle] {
        RemediaNetworks.unique(found.filter { unwatched($0.item) })
    }

    // MARK: - Rows

    /// Top Unwatched Movies, then Top Unwatched Shows: the highest rated first by the score
    /// Jellyfin holds, a title with none last, twenty at most. A row with none is no row.
    /// `prefix` leads both rows' ids: Discover's own, or the key of the genre whose page they are on.
    static func rows(of unwatched: [RemediaNetworkTitle], prefix: String = "discover") -> [RemediaNetworkPage.Row] {
        let kinds: [(MediaKind, String, String)] = [
            (.movie, "\(prefix).unwatchedMovies", String(localized: "Top Unwatched Movies")),
            (.show, "\(prefix).unwatchedShows", String(localized: "Top Unwatched Shows")),
        ]
        return kinds.compactMap { kind, id, title in
            let best = RemediaNetworkPage.listed(unwatched.filter { $0.item.kind == kind }, by: .ratingDesc)
            return best.isEmpty ? nil : .init(id: id, title: title, items: Array(best.prefix(RemediaNetworkPage.rowLength)))
        }
    }

    // MARK: - The top picture

    /// A title the top picture takes from outside the rows is rated this or better.
    static let topPictureFloor = 7.0
    static let topPictureCount = 10

    /// The same number from midnight to midnight where the device is, and the next number the next
    /// day. Counted in whole days from a fixed day: the calendar's own count of days in its era
    /// turns over a few minutes off midnight, where a place's clock was once set by the sun.
    static func day(_ date: Date, calendar: Calendar = .current) -> Int {
        let first = calendar.date(from: DateComponents(year: 2001, month: 1, day: 1)) ?? .distantPast
        return calendar.dateComponents([.day], from: first, to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// The top picture's titles: other good titles than the ten best, which the two rows under
    /// it list. Ten unwatched titles the rows do not list, each with a wide picture and rated
    /// `topPictureFloor` or better: the ten that stand first in `day`'s order (`place`), in
    /// whatever order the libraries answered, and another ten the next day. A title that is
    /// watched or added in the day moves no other: the rest of the ten stay. With fewer than ten
    /// such titles the rows' own best fill the places left, so a small library's picture is what
    /// it was before.
    static func topPicture(of unwatched: [RemediaNetworkTitle], day: Int) -> [MediaItem] {
        func hasWidePicture(_ item: MediaItem) -> Bool { (item.grandparentArtwork?.backdrop ?? item.artwork.backdrop) != nil }
        let inRows = Set(rows(of: unwatched).flatMap(\.items).map(\.ref))
        let others = unwatched
            .filter { !inRows.contains($0.item.ref) && hasWidePicture($0.item) && ($0.rating ?? 0) >= topPictureFloor }
            .map { (item: $0.item, place: place(of: $0.item.ref.itemID, on: day)) }
            .sorted { ($0.place, $0.item.ref.itemID) < ($1.place, $1.item.ref.itemID) }
            .map(\.item)
        let rowsBest = RemediaNetworkPage.listed(unwatched.filter { inRows.contains($0.item.ref) }, by: .ratingDesc)
            .filter(hasWidePicture)
        return Array((others + rowsBest).prefix(topPictureCount))
    }

    /// Where a title stands in a day's order: a number made of the title's own id and the day,
    /// the same on every device and every launch (the standard library's own hash is seeded anew
    /// each launch). It owes nothing to the other titles, so one that leaves them, or joins
    /// them, changes no other title's place. FNV-1a over the id, then SplitMix64's last step
    /// with the day stirred in.
    private static func place(of id: String, on day: Int) -> UInt64 {
        var z: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in id.utf8 { z = (z ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
        z ^= UInt64(truncatingIfNeeded: day) &* 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Seerr's rows, under the library's two: the lists Seerr's own Discover page opens with, in
    /// this order and under its names.
    static func named(_ lists: RemediaSeerrLists.Discovered) -> [(id: String, title: String, titles: [RemediaSeerrTitle])] {
        RemediaSeerrQuery.Discover.allCases.map { list in
            let title = switch list {
            // A key of its own: the app's "Trending" is the hero's choice, which Remedia shows as "Automatic".
            case .trending: String(localized: "discover.trending", defaultValue: "Trending")
            case .popularMovies: String(localized: "Popular Movies")
            case .popularSeries: String(localized: "Popular Series")
            case .upcomingMovies: String(localized: "Upcoming Movies")
            case .upcomingSeries: String(localized: "Upcoming Series")
            }
            return ("discover.\(list.rawValue)", title, lists.lists[list] ?? [])
        }
    }

    // MARK: - Loading, empty, failed

    /// What the page last learned of its rows.
    enum Outcome: Equatable, Sendable {
        case asking
        case answered(rows: Int)
        case failed(String)
    }

    /// Whether the page is loading, what went wrong, and whether it has nothing to show.
    ///
    /// A library page reads these off its list. Discover has rows and no list, so its rows say.
    /// The list's first page and the rows are one answer, and the list's reaches the page a step
    /// before the rows': between the two the page is still loading, not empty. `rows` is how
    /// many the page has drawn, `outcome` what the rows' request last said, `networks`
    /// whether the Networks row or the Studios row has a tile, and `recents` whether Recently
    /// Searched has a card. A recent search alone is a page, as a tile alone is. It does not end
    /// Loading, and it does not hide what went wrong.
    static func state(rows: Int, pageZero: (loading: Bool, error: String?), outcome: Outcome?,
                      networks: Bool, recents: Bool) -> (loading: Bool, error: String?, empty: Bool) {
        // Rows on the page stay, whatever is asked behind them and however that ends.
        if rows > 0 { return (false, nil, false) }
        if pageZero.loading { return (true, nil, true) }
        switch outcome {
        case nil, .asking: return (true, nil, true)
        case .answered(let answered) where answered > 0: return (true, nil, true)   // on their way to the page
        case .answered: return (false, nil, !networks && !recents)   // nothing unwatched: the Networks and Studios rows alone are a page, and so is Recently Searched
        case .failed(let message): return (false, message, true)
        }
    }

    static var emptyMessage: String { String(localized: "Nothing to discover yet.") }
}


/// A page Remedia makes of rows: a network's, a genre's, a mood's, a holiday's, or Discover.
nonisolated enum RemediaRowsPage {
    /// A network's page, a genre's, a mood's or a holiday's: opened over the page its tile is on, with
    /// its titles in a list under its rows. Discover is a tab's page, and has no list.
    static func isOpenedFromATile(_ library: MediaLibrary?) -> Bool {
        RemediaNetworkPage.isNetwork(library) || library.flatMap(RemediaWayIn.of) != nil
            || library.flatMap(RemediaSeasonPage.holiday) != nil
    }
}

/// What Jellyfin is asked for Discover's own rows.
nonisolated enum RemediaDiscoverCatalog {
    /// The unplayed films and series of `libraries`, as Jellyfin lists them by rating: one request
    /// for a film library's films, one for a TV library's series, both for a mixed one, and none
    /// for any other library. Sent together, and answered in the libraries' order. A library
    /// that fails fails the answer: half of one would show a row short, as if he had watched the rest.
    ///
    /// Measured on Jellyfin 12.4.0: `filters=IsUnplayed` with `sortBy=CommunityRating` answers for
    /// the signed-in user, the highest rated first, in 13 to 64 ms. A series with some episodes
    /// played is still listed, and so is a film in progress: `RemediaDiscoverPage.unwatched`
    /// leaves both out, which is why more than a row's twenty are asked for.
    @concurrent
    static func unplayed(in libraries: [MediaLibrary], of server: JellyfinProvider) async throws -> [RemediaNetworkTitle] {
        let asked = libraries.flatMap { library -> [(library: MediaLibrary, type: String)] in
            switch library.kind {
            case .movies: [(library, "Movie")]
            case .shows: [(library, "Series")]
            case .mixed: [(library, "Movie"), (library, "Series")]
            default: []
            }
        }
        return try await withThrowingTaskGroup(of: (Int, [RemediaNetworkTitle]).self) { group in
            for (place, one) in asked.enumerated() {
                group.addTask { (place, try await unplayed(one.type, in: one.library, of: server)) }
            }
            var answers: [(Int, [RemediaNetworkTitle])] = []
            for try await answer in group { answers.append(answer) }
            return answers.sorted { $0.0 < $1.0 }.flatMap(\.1)
        }
    }

    private static func unplayed(_ type: String, in library: MediaLibrary, of server: JellyfinProvider) async throws -> [RemediaNetworkTitle] {
        let fields = await JellyfinProvider.listFields.value ?? ""
        let result: JFQueryResult = try await server.client.get("Items", [
            URLQueryItem(name: "parentId", value: library.id),
            URLQueryItem(name: "recursive", value: "true"),
            URLQueryItem(name: "includeItemTypes", value: type),
            URLQueryItem(name: "filters", value: "IsUnplayed"),
            URLQueryItem(name: "sortBy", value: "CommunityRating,SortName"),
            URLQueryItem(name: "sortOrder", value: "Descending"),
            URLQueryItem(name: "limit", value: String(RemediaDiscoverPage.asked)),
            URLQueryItem(name: "enableTotalRecordCount", value: "false"),
            URLQueryItem(name: "fields", value: fields),
        ])
        let listed = result.items ?? []
        // The app's own items, as a library page lists them: their watch state, counts and pictures.
        let items = await server.map(listed)
        return zip(listed, items).map { dto, item in
            RemediaNetworkTitle(item: item, studios: [], added: nil, rating: dto.communityRating)
        }
    }
}
