// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSpoilerSafeMenu.swift
//  Remedia
//
//  The long-press menu of an episode that is held back (`RemediaSpoilerSafe`): More Info opens the
//  episode's own page, which says everything the card does not, so the row that stood for it asks
//  to show the episode instead. Once the episode is shown the menu is as it was.
//

import Foundation

extension RemediaSpoilerSafe {
    /// `sections` with More Info turned into Reveal Episode while the episode is held back.
    static func menu(_ sections: [[TileMenuAction]], concealed: Bool, reveal: @escaping () -> Void) -> [[TileMenuAction]] {
        guard concealed else { return sections }
        let moreInfo = String(localized: "More Info")
        return sections.map { group in
            group.map { action in
                action.title == moreInfo
                    ? TileMenuAction(title: "Reveal Episode", systemImage: "eye", handler: reveal)
                    : action
            }
        }
    }
}
