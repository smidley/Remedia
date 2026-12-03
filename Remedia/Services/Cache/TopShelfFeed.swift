// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  TopShelfFeed.swift
//  Remedia
//
//  The Top Shelf row: every server's Continue Watching in one list,
//  most recently watched first, then Recently Added (alone when there is none). The store calls `refresh` when its rows change.
//

import Foundation

@MainActor
enum TopShelfFeed {
    // The poster row shows all of them; the full screen carousel the first 5.
    static let limit = 10

    static func refresh() async {
        // Remedia: the TopShelfRefresh interval.
        let perf = PerfTrace.begin(.topShelfRefresh)
        var perfDetail = "dropped"
        defer { PerfTrace.end(perf, perfDetail) }
        let serverStore = ServerDataStore.shared
        let sources = serverStore.sources
        // Top Shelf shows the rows Home shows: a row hidden in Settings > Home Rows stays off it.
        let rows = serverStore.visibleHomeRows.filter(\.isContinueWatching).map { RemediaContinueWatching.listed($0.items) }
        var row = TopShelfMapper.merge(rows.flatMap { TopShelfMapper.items(from: $0, limit: limit * 2) }, limit: limit)
        let source = row.isEmpty ? "Recently Added" : "Continue Watching"
        // Remedia: the row is the ten newest of every library that the row above does not show.
        var recent = RemediaTopShelfCard.newest(in: serverStore.visibleHomeRows, besides: row, limit: limit)
        // No Continue Watching anywhere: Recently Added leads, and the carousel shows it.
        if row.isEmpty {
            row = recent
            recent = []
        }
        let cwKeys = Set(row.map(\.ratingKey))
        recent.removeAll { cwKeys.contains($0.ratingKey) }
        // Remedia: a show with an episode in Continue Watching is not listed again as new, where it would be the same card twice.
        recent = RemediaTopShelfCard.withoutShowsInProgress(recent, lead: row, titles: serverStore.visibleHomeRows.flatMap(\.items))
        var items = await TopShelfComposer.composite(items: row)
        // Remedia: in the Cards style every title on Top Shelf is a large art card, in both rows, each a picture made here.
        (items, recent) = await RemediaTopShelfCard.carded(items, recent)
        // A profile changed, locked or signed out during the composite.
        guard serverStore.sources == sources else {
            DiagLog.notice(.topShelf, "Dropped: sources changed while composing")
            return
        }
        DiagLog.notice(.topShelf, "Refresh: \(items.count) items from \(source), \(recent.count) recently added, \(items.filter { $0.compositeFileName != nil }.count) composites")
        perfDetail = "\(items.count) items, \(recent.count) recent"   // Remedia
        TopShelfCache.shared.writeItems(items, sectionTitle: source, recent: recent)
    }
}
