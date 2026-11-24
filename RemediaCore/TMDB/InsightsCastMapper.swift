// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  InsightsCastMapper.swift
//  Remedia
//
//  Maps TMDB credits into MediaPerson values for the
//  player's Insights cast panel (P1 of Insights feature).
//

import Foundation

enum InsightsCastMapper {

    private static let tmdbProfileBase = "https://image.tmdb.org/t/p/w342"

    static func mediaPeople(fromTMDB credits: [TMDBCredit], titleTmdbId: Int, titleIsMovie: Bool) -> [MediaPerson] {
        credits.compactMap { credit in
            guard let name = credit.name, !name.isEmpty else { return nil }
            return MediaPerson(
                id: credit.id.map { "tmdb-person-\($0)" } ?? "tmdb-person-\(name)",
                name: name,
                role: credit.character,
                imageURL: credit.profilePath.flatMap { URL(string: tmdbProfileBase + $0) },
                titleTmdbId: titleTmdbId,
                titleIsMovie: titleIsMovie
            )
        }
    }
}
