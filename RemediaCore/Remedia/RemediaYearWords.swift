// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaYearWords.swift
//  Remedia
//
//  What the cards of "Your 2026" say (`RemediaYear`): the large card's words, a kind's share and
//  the lines of the row's cards. Every app that draws the section says the same.
//

import Foundation

nonisolated enum RemediaYearWords {
    /// What the large card says.
    struct Words {
        /// "YOU WATCHED MOSTLY".
        let caption: String
        /// The kind watched most.
        let name: String
        /// "then Drama and Sci-Fi & Fantasy". nil with no other kind.
        let then: String?
        /// "48 movies · 312 episodes · about 212 hours".
        let counts: String?
        /// The card as one sentence, for VoiceOver.
        let spoken: String
    }

    /// A kind's name: its genre family's.
    static func name(of kind: RemediaYearSummary.Kind) -> String {
        RemediaGenres.genre(key: kind.key)?.name ?? ""
    }

    static func words(of summary: RemediaYearSummary) -> Words {
        let names = summary.kinds.map { name(of: $0) }
        let top = names.first ?? ""
        let then: String?, first: String
        if names.count > 2 {
            then = String(localized: "then \(names[1]) and \(names[2])")
            first = String(localized: "You watched mostly \(top), then \(names[1]) and \(names[2]).")
        } else if names.count == 2 {
            then = String(localized: "then \(names[1])")
            first = String(localized: "You watched mostly \(top), then \(names[1]).")
        } else {
            then = nil
            first = String(localized: "You watched mostly \(top).")
        }
        // Each is one string of the catalog, which has its form for one in every language ("1 movie", "1 película").
        // A count of none is left out.
        let counts: [String] = ([
            summary.movies > 0 ? String(localized: "\(summary.movies) movies") : nil,
            summary.episodes > 0 ? String(localized: "\(summary.episodes) episodes") : nil,
            summary.hours > 0 ? String(localized: "about \(summary.hours) hours") : nil,
        ] as [String?]).compactMap { $0 }
        return Words(caption: String(localized: "You watched mostly").uppercased(with: .current), name: top, then: then,
                     counts: counts.isEmpty ? nil : counts.joined(separator: " · "),
                     spoken: counts.isEmpty ? first : first + " " + counts.joined(separator: ", ") + ".")
    }

    /// A kind's share as the device's language writes a percentage: "34%", and "34 %" in French.
    static func share(of kind: RemediaYearSummary.Kind) -> String {
        kind.share.formatted(.percent)
    }

    /// The line of a kind's card: "34% of your year".
    static func line(of kind: RemediaYearSummary.Kind) -> String {
        String(localized: "\(share(of: kind)) of your year")
    }

    /// The line of the mood's card.
    static let moodLine = String(localized: "Your top mood")

    /// The line of the show's card: "Your top show · 86 episodes". Watched in parts, with no
    /// episode played to its end, it says no number.
    static func line(of show: RemediaYearSummary.Show) -> String {
        // Two facts set side by side, as the counts are, each a string the catalog has in every language.
        let episodes = show.episodes > 0 ? String(localized: "\(show.episodes) episodes") : nil
        return [String(localized: "Your top show"), episodes].compactMap { $0 }.joined(separator: " · ")
    }
}
