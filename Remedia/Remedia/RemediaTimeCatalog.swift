// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// The case is a visual interpretation of the release year, independent of the file's encoding.
nonisolated enum RemediaCaseFormat {
    case film, vhs, dvd, bluRay

    init(year: Int) {
        switch year {
        case ..<1977: self = .film
        case ..<1997: self = .vhs
        case ..<2006: self = .dvd
        default: self = .bluRay
        }
    }

    var label: String {
        switch self {
        case .film: "35 mm"
        case .vhs: "VHS"
        case .dvd: "DVD"
        case .bluRay: "Blu-ray"
        }
    }
}

nonisolated struct RemediaTimeCatalog: Sendable {
    let server: JellyfinProvider
    let libraries: [MediaLibrary]

    init(server: JellyfinProvider, visible: [MediaLibrary]) {
        self.server = server
        self.libraries = RemediaNetworkCatalog.libraries(visible, of: server)
    }

    nonisolated struct Title: Sendable {
        let id: String
        let year: Int
        let dto: JFItem

        init?(_ dto: JFItem, decade: Int) {
            guard let id = dto.id, !id.isEmpty, let year = dto.productionYear,
                  (decade..<(decade + 10)).contains(year), dto.type == "Movie" else { return nil }
            self.id = id
            self.year = year
            self.dto = dto
        }

        @MainActor func item(on server: JellyfinProvider) -> MediaItem {
            JellyfinMediaMapper.item(dto, providerID: server.id, baseURL: server.client.baseURL)
        }

        @MainActor func discURL(on server: JellyfinProvider) -> URL? {
            guard let tag = dto.imageTags?["Disc"], !tag.isEmpty,
                  let url = JellyfinMediaMapper.imageURL(server.client.baseURL, itemID: id, type: "Disc", tag: tag) else { return nil }
            return url.appending(queryItems: [URLQueryItem(name: "maxWidth", value: "512")])
        }

        static func ranksBefore(_ lhs: Self, _ rhs: Self) -> Bool {
            let plays = (lhs.dto.userData?.playCount ?? 0, rhs.dto.userData?.playCount ?? 0)
            if plays.0 != plays.1 { return plays.0 > plays.1 }
            let ratings = (lhs.dto.communityRating ?? -1, rhs.dto.communityRating ?? -1)
            if ratings.0 != ratings.1 { return ratings.0 > ratings.1 }
            let order = (lhs.dto.name ?? "").localizedStandardCompare(rhs.dto.name ?? "")
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
    }

    private func scope(_ library: MediaLibrary, user: String) -> [URLQueryItem] {
        [URLQueryItem(name: "parentId", value: library.id), URLQueryItem(name: "userId", value: user),
         URLQueryItem(name: "includeItemTypes", value: "Movie")]
    }

    @concurrent func years() async throws -> [Int] {
        let user = server.userID
        let client = server.client
        return try await withThrowingTaskGroup(of: [Int].self) { group in
            for library in libraries {
                group.addTask {
                    let filters: JFFilters = try await client.get("Items/Filters", scope(library, user: user))
                    return filters.years ?? []
                }
            }
            var years = Set<Int>()
            for try await values in group { years.formUnion(values.filter { (1000...9999).contains($0) }) }
            return years.sorted()
        }
    }

    /// One movie per release year. Its community score leads, then the visit's
    /// existing play-count and title ordering settles a tie.
    static func yearlyPicks(from ranked: [Title]) -> [Title] {
        var best: [Int: Title] = [:]
        for title in ranked {
            if let previous = best[title.year], (previous.dto.communityRating ?? -1) >= (title.dto.communityRating ?? -1) { continue }
            best[title.year] = title
        }
        return best.values.sorted { $0.year < $1.year }
    }

    @concurrent func titles(in decade: Int) async throws -> [Title] {
        let user = server.userID
        let client = server.client
        let years = (decade..<(decade + 10)).map(String.init).joined(separator: ",")
        return try await withThrowingTaskGroup(of: [Title].self) { group in
            for library in libraries {
                group.addTask {
                    let query = scope(library, user: user) + [
                        URLQueryItem(name: "years", value: years), URLQueryItem(name: "recursive", value: "true"),
                        URLQueryItem(name: "sortBy", value: "SortName,ProductionYear"), URLQueryItem(name: "isMissing", value: "false"),
                        URLQueryItem(name: "enableTotalRecordCount", value: "true"),
                        URLQueryItem(name: "enableImageTypes", value: "Primary,Disc"), URLQueryItem(name: "imageTypeLimit", value: "1")
                    ]
                    var titles: [Title] = []
                    var offset = 0
                    let limit = 200
                    while true {
                        try Task.checkCancellation()
                        let page: JFQueryResult = try await client.get("Items", query + [
                            URLQueryItem(name: "startIndex", value: String(offset)), URLQueryItem(name: "limit", value: String(limit))])
                        let items = page.items ?? []
                        titles.append(contentsOf: items.compactMap { Title($0, decade: decade) })
                        offset += items.count
                        if items.isEmpty || (page.totalRecordCount.map { offset >= $0 } ?? (items.count < limit)) { break }
                    }
                    return titles
                }
            }
            var all: [Title] = []
            for try await portion in group { all += portion }
            try Task.checkCancellation()
            var seen = Set<String>()
            return all.sorted(by: Title.ranksBefore).filter { seen.insert($0.id).inserted }
        }
    }
}
