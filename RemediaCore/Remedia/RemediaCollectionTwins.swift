// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCollectionTwins.swift
//  Remedia
//
//  A server can hold one collection twice: two box sets with the same titles in them. The app
//  lists what its server sends, so both showed. This is the rule that lists such a collection
//  once.
//
//  Counted on one real library on 2026-11-13: of 354 box sets 25 were a tile too many. Ten
//  shared their twin's name. The other fifteen went by another name, under the same TMDB id.
//

import Foundation

nonisolated enum RemediaCollectionTwins {
    /// `boxes` with each collection once. Two box sets are one collection when they hold as many
    /// titles and have one name, or one id that TMDB knows the collection by: a server sends all
    /// three with its list, so nothing more is asked of it. Of twins the first that has a wide
    /// picture stays, since a collection's page is made of that picture, and it stands where
    /// the first stood. A box set whose size the server did not send is nobody's twin: nothing
    /// is left out on a guess.
    // ponytail: as many titles, not the same titles. Two different collections of one size
    // under one name, or under one TMDB id, would be listed as one. Ask for each one's titles
    // if that ever shows.
    static func single(_ boxes: [JFItem]) -> [JFItem] {
        var kept: [JFItem] = []
        var places: [String: Int] = [:]
        for box in boxes {
            let own = marks(of: box)
            let place = own.lazy.compactMap { places[$0] }.first ?? kept.count
            if place == kept.count {
                kept.append(box)
            } else if !hasWidePicture(kept[place]), hasWidePicture(box) {
                kept[place] = box
            }
            // A twin's own marks count from here on: one that shares only its name is the same collection too.
            for mark in own { places[mark] = place }
        }
        return kept
    }

    private static func hasWidePicture(_ box: JFItem) -> Bool { box.backdropImageTags?.isEmpty == false }

    /// What a box set can share with a twin: its size with its name, whatever the name's
    /// capitals, and its size with its TMDB id, whatever capitals the server writes that key in.
    /// One id alone is not enough: measured on a Jellyfin 12.4, a list of eight titles made by
    /// hand and TMDB's own collection of two carried one id.
    private static func marks(of box: JFItem) -> [String] {
        guard box.type == "BoxSet", let size = box.recursiveItemCount else { return [] }
        let name = box.name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let tmdb = box.providerIds?.first { $0.key.lowercased() == "tmdb" }?.value ?? ""
        return (name.isEmpty ? [] : ["\(size)\nname\n\(name)"]) + (tmdb.isEmpty ? [] : ["\(size)\ntmdb\n\(tmdb)"])
    }
}
