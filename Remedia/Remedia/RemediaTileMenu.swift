// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaTileMenu.swift
//  Remedia
//
//  The menu that holding Select opens on a tile, or on an episode of a show's or a season's
//  page, as Remedia shows it, with fewer choices on screen but better choices at every
//  step: what to do with the title, and no upkeep of the server.
//  The menus are built as before. This is called where one is presented.
//
//  Delete is not taken out here. It is never built (`RemediaScope.deleteMedia`): by its name it
//  could not be told from a playlist's Delete, which deletes a list and no file.
//

import Foundation

enum RemediaTileMenu {

    /// The rows left out of the menus as built, each by the name it is shown under.
    /// Refresh Metadata is upkeep of the server. Go to Episode opens the season's list at the
    /// episode, and the row before it, More Info, opens the episode itself.
    static var leftOut: Set<String> {
        [String(localized: "Refresh Metadata"), String(localized: "Go to Episode")]
    }

    /// A built menu as it is shown: without those rows, and without a group they leave empty.
    static func shown(_ sections: [[TileMenuAction]]) -> [[TileMenuAction]] {
        let leftOut = leftOut
        return sections.map { $0.filter { !leftOut.contains($0.title) } }.filter { !$0.isEmpty }
    }
}
