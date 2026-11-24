// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

nonisolated enum RemediaTimeAlmanac {
    /// Time zones apply to the viewer's "today". A Jellyfin release date is a civil date,
    /// even when the server serializes it at midnight UTC.
    static func anniversary(in titles: [RemediaNetworkTitle], on today: Date, timeZone: TimeZone) -> MediaItem? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.dateComponents([.year, .month, .day], from: today)
        guard let year = day.year, let month = day.month, let date = day.day else { return nil }
        let suffix = String(format: "-%02d-%02d", month, date)
        return titles.lazy.filter {
            guard $0.item.kind == .movie, let release = $0.item.releaseDate, release.count == 10,
                  release.hasSuffix(suffix), let then = Int(release.prefix(4)) else { return false }
            return then >= 1000 && then < year
        }.min {
            if $0.rating != $1.rating { return ($0.rating ?? -1) > ($1.rating ?? -1) }
            return $0.item.ref.itemID < $1.item.ref.itemID
        }?.item
    }

    @concurrent static func movieToday(_ source: RemediaTimeCatalog, on today: Date) async throws -> MediaItem? {
        let titles = try await RemediaLibraryListing.shared.titles(of: source.server, in: source.libraries)
        try Task.checkCancellation()
        return anniversary(in: titles, on: today, timeZone: .current)
    }

    static func fact(_ dto: JFItem) -> String? {
        let people = dto.people ?? []
        guard let director = people.first(where: { $0.type == "Director" && $0.name?.isEmpty == false }),
              let name = director.name else {
            return dto.studios?.first?.name.flatMap { $0.isEmpty ? nil : String(localized: "Production studio · \($0)") }
        }
        if let id = director.id, !id.isEmpty {
            let credits = people.filter { $0.id == id }.compactMap(\.type)
            if credits.contains("Actor") { return String(localized: "\(name) directed and appeared in the film.") }
            if credits.contains("Writer") { return String(localized: "\(name) wrote and directed the film.") }
        }
        return String(localized: "Directed by \(name).")
    }
}
