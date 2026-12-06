// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeerrSourceRows.swift
//  Remedia
//
//  The rows of a title's page that the Apple TV draws for a title the library does not have.
//

import Foundation

extension RemediaSeerrSource {
    /// The rows under such a title: its cast, and a film's directors. No detail goes with them,
    /// so the page has no About row and no Information: both would say what is above them.
    static func rows(under item: MediaItem) async -> BelowFoldContent {
        var content = BelowFoldContent()
        guard item.isMetadataOnly, let told = try? await shared.told(of: item.ref) else { return content }
        content.cast = RemediaSeerrDetails.people(told.details.cast, picture: told.picture)
        content.directors = RemediaSeerrDetails.people(told.details.directors, picture: told.picture)
        return content
    }
}
