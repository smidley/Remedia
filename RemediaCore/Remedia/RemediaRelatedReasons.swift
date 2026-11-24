// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// Facts returned with Jellyfin's Similar items. They belong to this response, not a global
/// title cache: a different server or profile must never inherit another response's facts.
nonisolated struct RemediaRelatedMetadata: Sendable {
    struct Person: Sendable {
        let id: String
        let name: String
    }

    var directors: [Person] = []
    var cast: [Person] = []
    var studios: [String] = []
    var genres: [String] = []

    static func fields(addingTo fields: URLQueryItem) -> URLQueryItem {
        var names = (fields.value ?? "").split(separator: ",").map(String.init)
        for name in ["People", "Studios", "Genres"] where !names.contains(name) { names.append(name) }
        return URLQueryItem(name: "fields", value: names.joined(separator: ","))
    }

    static func index(_ items: [JFItem], providerID: String) -> [MediaItemRef: Self] {
        var result: [MediaItemRef: Self] = [:]
        for item in items {
            guard let id = item.id, !id.isEmpty else { continue }
            let ref = MediaItemRef(providerID: providerID, itemID: id)
            guard result[ref] == nil else { continue }
            func people(_ types: Set<String>) -> [Person] {
                (item.people ?? []).compactMap { person in
                    guard types.contains(person.type ?? ""), let id = person.id,
                          !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                    return Person(id: id, name: person.name ?? "")
                }
            }
            result[ref] = Self(directors: people(["Director"]), cast: people(["Actor", "GuestStar"]),
                               studios: (item.studios ?? []).compactMap(\.name), genres: item.genres ?? [])
        }
        return result
    }
}

/// One verifiable connection, not a claim about Jellyfin's ranking algorithm. No theme or
/// franchise is inferred from title text. The existing collection tiles express membership.
nonisolated enum RemediaRelatedReason: Hashable, Sendable {
    case director(String)
    case cast(String)
    case studio(String)
    case genre(String)

    var text: String {
        switch self {
        case .director(let name): String(localized: "Same director: \(name)")
        case .cast(let name): String(localized: "With \(name)")
        case .studio(let name): String(localized: "Same studio: \(name)")
        case .genre(let name): String(localized: "Genre: \(name)")
        }
    }

    /// Keeps the server's order and leaves a title without enough evidence unlabelled.
    static func reasons(in related: RelatedContent, relativeTo detail: MediaItemDetail?) -> [MediaItemRef: Self] {
        guard let detail, detail.item.kind == .movie || detail.item.kind == .show else { return [:] }
        var result: [MediaItemRef: Self] = [:]
        for item in related.items {
            guard item.kind == .movie || item.kind == .show,
                  item.ref != detail.item.ref, item.ref.providerID == detail.item.ref.providerID,
                  let facts = related.remediaMetadata[item.ref] else { continue }
            result[item.ref] = reason(relativeTo: detail, facts: facts)
        }
        return result
    }

    private static func reason(relativeTo detail: MediaItemDetail, facts: RemediaRelatedMetadata) -> Self? {
        if let name = person(detail.directors, sharedWith: facts.directors, on: detail.item.ref.providerID) {
            return .director(name)
        }
        if let name = person(detail.cast, sharedWith: facts.cast, on: detail.item.ref.providerID) {
            return .cast(name)
        }
        if let name = shared(detail.studios, facts.studios) { return .studio(name) }
        if let name = shared(detail.genres, facts.genres) { return .genre(name) }
        return nil
    }

    /// Person IDs on the same server are evidence; equal names alone are not. Choosing in the
    /// anchor's credit order keeps the caption stable when a response reorders its people.
    private static func person(_ people: [MediaPerson], sharedWith candidates: [RemediaRelatedMetadata.Person],
                               on providerID: String) -> String? {
        let ids = Set(candidates.map(\.id).filter { !clean($0).isEmpty })
        return people.first { person in
            person.providerID == providerID
                && !clean(person.id).isEmpty && !clean(person.name).isEmpty && ids.contains(person.id)
        }.map { clean($0.name) }
    }

    private static func shared(_ names: [String], _ candidates: [String]) -> String? {
        let known = Set(candidates.map(key).filter { !$0.isEmpty })
        return names.first { !key($0).isEmpty && known.contains(key($0)) }.map(clean)
    }

    private static func clean(_ value: String) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func key(_ value: String) -> String {
        clean(value).lowercased(with: Locale(identifier: "en_US_POSIX"))
    }
}
