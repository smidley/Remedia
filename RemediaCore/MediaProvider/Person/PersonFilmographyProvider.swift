// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

// Builds a PersonDetail: filmography from the person's own server (`MediaProvider.filmography`),
// biography from the server, else TMDB.

import Foundation

// MARK: - Default server filmography

/// The server a person's titles come from: their own, else (a TMDB person) the first signed-in server.
@MainActor
func personServer(for person: MediaPerson) -> (any MediaProvider)? {
    let registry = MediaProviderRegistry.shared
    if let id = person.providerID { return registry.provider(for: id) }
    return registry.secondaryProviders.first
}

/// The person's titles on their server. Returns [] on any failure.
nonisolated private let _defaultServerFilmography: @Sendable (_ person: MediaPerson) async -> [FilmographyEntry] = { person in
    guard let provider = await personServer(for: person) else { return [] }
    return (try? await provider.filmography(of: person)) ?? []
}

// MARK: - Default biography lookup

/// The server's summary, else TMDB's. The portrait stays the server's (see
/// TMDBClient.actorBiography). Returns nil if the person can't be resolved.
nonisolated private let _defaultBiography: @Sendable (MediaPerson) async -> String? = { person in
    if let provider = await personServer(for: person),
       let summary = await provider.biography(of: person), !summary.isEmpty {
        return summary
    }
    guard let titleTmdbId = person.titleTmdbId else { return nil }
    let type: TMDBMediaType = person.titleIsMovie ? .movie : .tv
    return await TMDBClient.shared.actorBiography(titleTmdbId: titleTmdbId, type: type, actorName: person.name)
}

// MARK: - Provider

@MainActor
final class PersonFilmographyProvider: PersonFilmographyProviding {

    /// Cross-section server filmography for the person (all on-server titles,
    /// any library). Injected for tests.
    private let serverFilmographyItems: @Sendable (_ person: MediaPerson) async -> [FilmographyEntry]
    private let biography: @Sendable (MediaPerson) async -> String?

    nonisolated init(
        serverFilmographyItems: @escaping @Sendable (_ person: MediaPerson) async -> [FilmographyEntry] = _defaultServerFilmography,
        biography: @escaping @Sendable (MediaPerson) async -> String? = _defaultBiography
    ) {
        self.serverFilmographyItems = serverFilmographyItems
        self.biography = biography
    }

    nonisolated func load(person: MediaPerson) async throws -> PersonDetail {
        async let serverTask = serverFilmographyItems(person)
        async let bioTask = biography(person)
        let (movies, shows) = Self.bucket(await serverTask)
        let bio = await bioTask
        return PersonDetail(
            id: person.tagKey ?? person.id,
            name: person.name,
            biography: bio,
            // Portrait is ALWAYS the server's role thumb (stable from first paint);
            // we never swap in a TMDB image. See TMDBClient.actorBiography.
            portraitURL: person.imageURL,
            movies: movies,
            shows: shows)
    }

    /// Server filmography bucketed by kind. All on-server.
    nonisolated private static func bucket(_ titles: [FilmographyEntry]) -> (movies: [FilmographyEntry], shows: [FilmographyEntry]) {
        var movies: [FilmographyEntry] = []
        var shows: [FilmographyEntry] = []
        for entry in titles {
            switch entry.item.kind {
            case .movie: movies.append(entry)
            case .show: shows.append(entry)
            default: break
            }
        }
        return (movies, shows)
    }
}
