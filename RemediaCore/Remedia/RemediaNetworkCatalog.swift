// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNetworkCatalog.swift
//  Remedia
//
//  What Jellyfin is asked for the networks: which of the listed studios a library has, then
//  that library's films and series from them, each with its studios. With `parentId` both keep
//  to that library, so a library hidden from the sidebar is simply not asked.
//
//  Titles are asked for by the server's own ids of the studios, never by name. Measured on
//  Jellyfin 12.4.0: asked `Items?studios=A|B`, the server writes a Studio record for every name
//  it has no title from, and an app that reads must not make a server write. `studioIds` writes
//  nothing. The ids are joined by commas: joined by a bar, or not ids at all, the server answers
//  with the whole library, so nothing is sent that does not look like one of its ids.
//
//  And a library whole (`listing`): every film and series of it, for the genres' and the moods'
//  tiles and pages, which are worked out in the app. No request names a genre, a tag or a mood.
//

import Foundation

/// A library's studios: the name of each, in small letters, to the id its server knows it by.
/// One lean request a library, 218 bytes a studio on Jellyfin 12.4.0. Home's row lists them
/// anew each time it is made, and a network's page reads what the row listed.
actor RemediaStudioIndex {
    static let shared = RemediaStudioIndex()

    private struct Listed {
        /// The sign-in that asked. Another one's list is not this one's.
        weak var server: JellyfinProvider?
        let ids: [String: String]
    }

    /// By library id.
    private var kept: [String: Listed] = [:]

    func ids(in library: MediaLibrary, of server: JellyfinProvider, fresh: Bool) async throws -> [String: String] {
        if !fresh, let listed = kept[library.id], listed.server === server { return listed.ids }
        let result: JFQueryResult = try await server.client.get("Studios", [
            URLQueryItem(name: "parentId", value: library.id),
            URLQueryItem(name: "enableImages", value: "false"),
            URLQueryItem(name: "enableUserData", value: "false"),
            URLQueryItem(name: "enableTotalRecordCount", value: "false"),
        ])
        var ids: [String: String] = [:]
        for studio in result.items ?? [] {
            guard let name = studio.name, let id = studio.id, !id.isEmpty,
                  id.allSatisfy({ $0.isHexDigit || $0 == "-" }) else { continue }
            let key = name.trimmingCharacters(in: .whitespaces).lowercased()
            if ids[key] == nil { ids[key] = id }
        }
        kept[library.id] = Listed(server: server, ids: ids)
        return ids
    }
}

nonisolated enum RemediaNetworkCatalog {
    /// The libraries that hold films and series.
    static let kinds: Set<MediaLibrary.LibraryKind> = [.movies, .shows, .mixed]

    /// The libraries of `server` among `libraries` that hold films or series.
    static func libraries(_ libraries: [MediaLibrary], of server: JellyfinProvider) -> [MediaLibrary] {
        libraries.filter { $0.providerID == server.id && kinds.contains($0.kind) }
    }

    /// The films and series from `names` in each of `libraries`, in the libraries' order. One
    /// request a library, sent together, and off the main actor: a large library answers with
    /// thousands of titles.
    @concurrent
    static func titles(in libraries: [MediaLibrary], of server: JellyfinProvider,
                       from names: [String], lean: Bool) async throws -> [RemediaNetworkTitle] {
        try await each(of: libraries) { try await titles(in: $0, of: server, from: names, lean: lean) }
    }

    /// Every film and series of each of `libraries`, in the libraries' order, as a library page
    /// lists them: the app's own items, with their genres, watch marks and pictures. One request
    /// a library, sent together, and one library that fails fails the lot: half a listing would
    /// show a genre short, as if he had fewer titles of it.
    ///
    /// Measured on Jellyfin 12.4.0 with 5,000 stub films: 8.5 MB and half a second.
    // ponytail: one request for a whole library, and the whole answer in memory. Page it, or ask
    // for less of each title, if a library of tens of thousands shows.
    @concurrent
    static func listing(in libraries: [MediaLibrary], of server: JellyfinProvider) async throws -> [RemediaNetworkTitle] {
        try await each(of: libraries) { try await listed(in: $0, of: server, studios: nil, lean: false) }
    }

    /// What a listing asks of each title: what a library page lists (`JellyfinProvider.listFields`),
    /// when it was added, and its tags, which a mood's rule reads (`RemediaMoods`). Measured on
    /// Jellyfin 12.4.0: with tags 5,000 stub films are 8.5 MB where they were 7.5, still half a
    /// second. A title's age rating and running time come without being asked for.
    static func listingFields(_ listFields: String) -> String { listFields + ",DateCreated,Tags" }

    /// What `asked` gives for each library, sent together and put in the libraries' order.
    private static func each(of libraries: [MediaLibrary],
                             _ asked: @escaping @Sendable (MediaLibrary) async throws -> [RemediaNetworkTitle]) async throws -> [RemediaNetworkTitle] {
        try await withThrowingTaskGroup(of: (Int, [RemediaNetworkTitle]).self) { group in
            for (place, library) in libraries.enumerated() {
                group.addTask { (place, try await asked(library)) }
            }
            var answers: [(Int, [RemediaNetworkTitle])] = []
            for try await answer in group { answers.append(answer) }
            return answers.sorted { $0.0 < $1.0 }.flatMap(\.1)
        }
    }

    /// The ids, among the films and series of `years`, that sit in one of `libraries`. One lean
    /// request a library, sent together. Jellyfin says whether it has a title for the whole
    /// server, and asked for titles by id it ignores the library (measured on 12.4.0), so the
    /// years narrow the question instead.
    static func shownIDs(in libraries: [MediaLibrary], of server: JellyfinProvider, years: [Int]) async throws -> Set<String> {
        guard !years.isEmpty else { return [] }
        let client = server.client
        let asked = Set(years).sorted().map(String.init).joined(separator: ",")
        return try await withThrowingTaskGroup(of: [String].self) { group in
            for library in libraries {
                group.addTask {
                    let result: JFQueryResult = try await client.get("Items", [
                        URLQueryItem(name: "parentId", value: library.id),
                        URLQueryItem(name: "recursive", value: "true"),
                        URLQueryItem(name: "includeItemTypes", value: "Movie,Series"),
                        URLQueryItem(name: "years", value: asked),
                        URLQueryItem(name: "enableImages", value: "false"),
                        URLQueryItem(name: "enableUserData", value: "false"),
                        URLQueryItem(name: "enableTotalRecordCount", value: "false"),
                    ])
                    return (result.items ?? []).compactMap(\.id)
                }
            }
            var ids = Set<String>()
            for try await some in group { ids.formUnion(some) }
            return ids
        }
    }

    /// The films and series of `library` from `names`. None, and no request for titles, when
    /// the library has none of those studios.
    ///
    /// `lean` is for Home's row, which reads counts and posters: no watch state, one picture
    /// tag, and titles put together here, off the main actor, since a large library answers
    /// with thousands. It lists the library's studios anew. Not lean is for a network's page,
    /// whose titles are the app's own, as a library page lists them, and which reads the
    /// studios the row listed.
    static func titles(in library: MediaLibrary, of server: JellyfinProvider,
                       from names: [String], lean: Bool) async throws -> [RemediaNetworkTitle] {
        let known = try await RemediaStudioIndex.shared.ids(in: library, of: server, fresh: lean)
        let studios = Set(names.compactMap { known[$0.trimmingCharacters(in: .whitespaces).lowercased()] }).sorted()
        guard !studios.isEmpty else { return [] }
        return try await listed(in: library, of: server, studios: studios, lean: lean)
    }

    /// The films and series of `library` from `studios`, the server's own ids of them. With nil,
    /// every film and series of the library, each without its studios.
    private static func listed(in library: MediaLibrary, of server: JellyfinProvider,
                               studios: [String]?, lean: Bool) async throws -> [RemediaNetworkTitle] {
        var query = [
            URLQueryItem(name: "parentId", value: library.id),
            URLQueryItem(name: "recursive", value: "true"),
            URLQueryItem(name: "includeItemTypes", value: "Movie,Series"),
        ]
        if let studios { query.append(URLQueryItem(name: "studioIds", value: studios.joined(separator: ","))) }
        query.append(URLQueryItem(name: "enableTotalRecordCount", value: "false"))
        if lean {
            query += [URLQueryItem(name: "fields", value: "Studios,DateCreated,ProviderIds,SortName"),
                      URLQueryItem(name: "enableUserData", value: "false"),
                      URLQueryItem(name: "enableImageTypes", value: "Primary"),
                      URLQueryItem(name: "imageTypeLimit", value: "1")]
        } else {
            let listFields = await JellyfinProvider.listFields.value ?? ""
            query.append(URLQueryItem(name: "fields", value: studios == nil ? listingFields(listFields) : listFields + ",Studios,DateCreated"))
        }
        let client = server.client
        let result: JFQueryResult = try await client.get("Items", query)
        let listed = result.items ?? []
        var items: [MediaItem] = []
        if lean {
            let providerID = server.id, baseURL = client.baseURL
            items = listed.map { leanItem($0, providerID: providerID, baseURL: baseURL) }
        } else {
            // The app's own mapping runs on the main actor. A hundred at a time, so a network
            // with hundreds of titles never holds it for long.
            for start in stride(from: 0, to: listed.count, by: 100) {
                items += await server.map(Array(listed[start..<min(start + 100, listed.count)]))
            }
        }
        return zip(listed, items).map { dto, item in
            RemediaNetworkTitle(item: item, studios: (dto.studios ?? []).compactMap(\.name),
                                added: dto.dateCreated, rating: dto.communityRating, tags: dto.tags ?? [])
        }
    }

    /// As much of a title as Home's row reads: what it is, its name, its ids, and its poster at
    /// the address the app gives a poster (`JellyfinMediaMapper.imageURL`).
    private static func leanItem(_ dto: JFItem, providerID: String, baseURL: URL) -> MediaItem {
        var poster: URL?
        if let id = dto.id, let tag = dto.imageTags?["Primary"],
           var components = URLComponents(url: baseURL.appending(path: "Items/\(id)/Images/Primary"),
                                          resolvingAgainstBaseURL: false) {
            components.queryItems = [URLQueryItem(name: "tag", value: tag)]
            poster = components.url
        }
        let ids = dto.providerIds.map { ids in
            Dictionary(ids.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        }
        return MediaItem(
            ref: MediaItemRef(providerID: providerID, itemID: dto.id ?? ""),
            kind: dto.type == "Movie" ? .movie : dto.type == "Series" ? .show : .unknown,
            title: dto.name ?? "", sortTitle: dto.sortName, overview: nil, year: dto.productionYear, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: poster, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil, externalIDs: ids)
    }
}
