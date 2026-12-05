// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCastAndCrew.swift
//  Remedia
//
//  How many people a title's Cast & Crew rail lists, and which. The rail lists the cast, then the
//  crew, and twelve people at most: each group takes the places the other leaves.
//

import Foundation

nonisolated enum RemediaCastAndCrew {
    /// How many people the rail lists: two screenfuls of six. Before, it listed everyone the server
    /// names.
    static let people = 12
    /// How many of those places the crew keeps when the cast could fill them all. The crew is at
    /// the end of the rail, so twelve of the cast would push it off.
    static let crewPlaces = 4

    /// The cast and the crew that fit: the crew keeps `crewPlaces` or what the cast leaves of the
    /// twelve, and the cast the rest.
    static func limit<T>(cast: [T], crew: [T]) -> (cast: [T], crew: [T]) {
        let crew = Array(crew.prefix(max(crewPlaces, people - cast.count)))
        return (Array(cast.prefix(people - crew.count)), crew)
    }
}
