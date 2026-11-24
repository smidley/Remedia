// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  ContinueWatchingMerge.swift
//  Remedia
//
//  One Continue Watching row across every server, for both apps. The same title on two
//  servers, or in two libraries of one server, becomes one card, matched only on ids (never on title: a wrong merge
//  hides a show, a duplicate is only untidy). Episodes collapse per SHOW, since
//  two servers keep separate watch state and one show can sit at a
//  different episode on each; the card shows the copy watched last.
//

import Foundation

enum ContinueWatchingMerge {
    /// One card: the copy shown, then the same title's copies on other servers.
    struct Card<Item> {
        var item: Item
        var others: [Item]
        var copies: [Item] { [item] + others }
    }

    /// Merges each server's row, `rows` in server order. `keys` gives an item's
    /// identity keys, `watched` its last watch.
    /// With one contributing row, that server's own order stands.
    static func merge<Item>(_ rows: [[Item]], keys: (Item) -> [String], watched: (Item) -> Date?) -> [Card<Item>] {
        let contributing = rows.filter { !$0.isEmpty }
        func date(_ item: Item) -> Date { watched(item) ?? .distantPast }
        // Union by shared key: the first group that holds any key wins.
        var groups: [[(item: Item, rank: Int)]] = []
        var groupForKey: [String: Int] = [:]
        var rank = 0
        for row in contributing {
            for item in row {
                defer { rank += 1 }
                let itemKeys = keys(item)
                let hits = Set(itemKeys.compactMap { groupForKey[$0] })
                let target: Int
                if let first = hits.min() {
                    target = first
                    // A bridge between two groups folds the later into the first.
                    for other in hits.subtracting([first]).sorted(by: >) {
                        groups[first] += groups[other]
                        groups[other] = []
                        for (key, index) in groupForKey where index == other { groupForKey[key] = first }
                    }
                } else {
                    target = groups.count
                    groups.append([])
                }
                groups[target].append((item, rank))
                for key in itemKeys { groupForKey[key] = target }
            }
        }
        let cards = groups.filter { !$0.isEmpty }.map { group -> (card: Card<Item>, rank: Int) in
            // Latest watch wins; a tie keeps server order.
            let ordered = group.sorted { (date($0.item), $1.rank) > (date($1.item), $0.rank) }
            return (Card(item: ordered[0].item, others: ordered.dropFirst().map(\.item)), group.map(\.rank).min() ?? 0)
        }
        if contributing.count == 1 { return cards.sorted { $0.rank < $1.rank }.map(\.card) }
        return cards.sorted { (date($0.card.item), $1.rank) > (date($1.card.item), $0.rank) }.map(\.card)
    }

    // MARK: - Identity keys

    /// Keys from external ids as Jellyfin names them ("Imdb", "Tmdb", "Tvdb").
    static func providerIDKeys(_ ids: [String: String], scope: String) -> [String] {
        ids.compactMap { name, value in
            guard !value.isEmpty else { return nil }
            switch name.lowercased() {
            case "imdb": return "\(scope):imdb:\(value)"
            case "tmdb": return "\(scope):tmdb:\(value)"
            case "tvdb": return "\(scope):tvdb:\(value)"
            default: return nil
            }
        }.sorted()
    }
}
