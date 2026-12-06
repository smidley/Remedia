// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  MarkerRules.swift
//  Remedia
//
//  Which of a title's credits markers opens Up Next.
//

import Foundation

enum MarkerRules {
    /// The credits marker that opens Up Next: the earliest that reads as end credits.
    /// Not server order: an early "credits" marker would otherwise keep Up Next shut until the file ends.
    // Remedia: nonisolated, so where a title's credits start can be read off the main actor too.
    nonisolated static func upNextCredits(_ markers: [TitleMarker], duration: TimeInterval) -> TitleMarker? {
        markers
            .filter { $0.isCredits && $0.endTimeSeconds > $0.startTimeSeconds && readsAsEndCredits($0, duration: duration) }
            .min { $0.startTimeSeconds < $1.startTimeSeconds }
    }

    /// Credits starting in the second half, or under five minutes from the end. `duration` 0 is unknown.
    // Remedia: nonisolated, so the credits chapter rule can read it too.
    nonisolated static func readsAsEndCredits(_ marker: TitleMarker, duration: TimeInterval) -> Bool {
        guard duration > 0 else { return true }
        return marker.startTimeSeconds / duration >= 0.5 || duration - marker.startTimeSeconds < 300
    }

}
