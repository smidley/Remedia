// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  SearchMediaIntent.swift
//  Remedia
//
//  App Intent for "Search Remedia for X" Siri commands.
//  Returns rich results with thumbnails that the user can tap to open.
//

import AppIntents
import Foundation

struct SearchMediaIntent: AppIntent {
    static let title: LocalizedStringResource = "Search Media"
    static let description = IntentDescription("Search for movies and TV shows on Remedia")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Query")
    var query: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[MediaItemEntity]> & ProvidesDialog {
        // A user of the server is answered with its titles; with none signed in, to sign in.
        if let found = await RemediaSiri.found(query) { return .result(value: found.entities, dialog: found.dialog) }
        return .result(value: [], dialog: "Please sign in to Remedia first")
    }
}
