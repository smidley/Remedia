// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  MediaItemEntity.swift
//  Remedia
//
//  AppEntity representing a title for Siri integration.
//  Used by PlayMediaIntent and SearchMediaIntent for disambiguation and results.
//

import AppIntents
import Foundation

// MARK: - Media Item Entity

struct MediaItemEntity: AppEntity {
    var id: String
    var title: String
    var subtitle: String?
    var mediaType: String
    var thumbURL: URL?

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Media")
    static let defaultQuery = RemediaSiriQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(title)",
            subtitle: subtitle.map { LocalizedStringResource(stringLiteral: $0) },
            image: thumbURL.map { .init(url: $0) }
        )
    }

    /// Direct init for testing/manual construction
    init(id: String, title: String, subtitle: String? = nil, mediaType: String, thumbURL: URL? = nil) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.mediaType = mediaType
        self.thumbURL = thumbURL
    }
}
