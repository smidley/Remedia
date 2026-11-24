// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  PlayMediaIntent.swift
//  Remedia
//
//  App Intent for "Play X on Remedia" Siri commands.
//  Uses MediaItemEntity for disambiguation when multiple matches are found.
//

import AppIntents
import Foundation

struct PlayMediaIntent: AppIntent {
    static let title: LocalizedStringResource = "Play Media"
    static let description = IntentDescription("Play a movie or TV show on Remedia")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Media", requestValueDialog: "What would you like to play?")
    var media: MediaItemEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        RemediaSiri.play(media.id)   // Remedia: the entity names its server, and so does its link
        return .result(dialog: IntentDialog(LocalizedStringResource("siri.playing", defaultValue: "Playing \(media.title)")))
    }
}
