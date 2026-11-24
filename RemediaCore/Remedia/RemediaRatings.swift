// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaRatings.swift
//  Remedia
//
//  The one score on the line under a title. `detailRating(in:)` gives the chosen source, or the
//  critic score, or nothing, and the app this one started from filled the gaps from its own
//  servers. Remedia has no such top-up, and a Jellyfin title often has only a community rating,
//  so it shows what the title has.
//

import Foundation

extension MediaRating {
    /// `detailRating(in:)`, then the title's first score in display order.
    static func remediaDetailRating(in ratings: [MediaRating]) -> MediaRating? {
        detailRating(in: ratings) ?? ratings.min { $0.source < $1.source }
    }
}
