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
    /// `sections` with More Info turned into Reveal Episode while the episode is held back, and, for an episode that
    /// is protected and has been revealed (`hide` is set), Hide Episode after More Info.
    static func menu(_ sections: [[TileMenuAction]], concealed: Bool, reveal: @escaping () -> Void,
                     hide: (() -> Void)? = nil) -> [[TileMenuAction]] {
        let moreInfo = String(localized: "More Info")
        if concealed {
            return sections.map { group in
                group.map { action in
                    action.title == moreInfo
                        ? TileMenuAction(title: "Reveal Episode", systemImage: "eye", handler: reveal)
                        : action
                }
            }
        }
        guard let hide else { return sections }
        let hideRow = TileMenuAction(title: "Hide Episode", systemImage: "eye.slash", handler: hide)
        var placed = false
        var result = sections.map { group -> [TileMenuAction] in
            guard !placed, let at = group.firstIndex(where: { $0.title == moreInfo }) else { return group }
            placed = true
            var group = group
            group.insert(hideRow, at: at + 1)
            return group
        }
        if !placed, !result.isEmpty { result[0].insert(hideRow, at: 0) }
        return result
    }
}
