// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaRecentlyAdded.swift
//  Remedia
//
//  What is new on a server, across its libraries: the list a corner notice of new content, and
//  Top Shelf's Recently Added, are made of. A Jellyfin server lists what is new one library at a
//  time (`Items/Latest`), each list newest first. Measured on 12.4.0: a film and a lone new
//  episode come with their own DateCreated, and a show that stands for several new episodes comes
//  as the show, whose own DateCreated is when the show was first added. Its newest episode's date
//  is DateLastMediaAdded, which the server sends only when it is asked for by that name. The
//  provider's own request asks for DateLastContentAdded, which is one of the server's sort orders
//  and no field.
//

import Foundation

nonisolated enum RemediaRecentlyAdded {
    /// Joined to the fields a library's newest titles are asked with: a show's newest episode's date.
    static let fields = ",DateLastMediaAdded"

    /// `items` with the date each was added, where its server said: `dtos` are what they were
    /// mapped from, one for one.
    static func dated(_ items: [MediaItem], from dtos: [JFItem]) -> [MediaItem] {
        zip(items, dtos).map { item, dto in
            var item = item
            item.addedAt = (dto.dateLastMediaAdded ?? dto.dateCreated).flatMap(JellyfinMediaMapper.parseDate)
            return item
        }
    }

    /// Every library's newest titles as one list, the newest first. `rows` are the libraries'
    /// own lists in the sidebar's order, each as its server sent it, newest first.
    ///
    /// A library's own order is kept: a title with no date, or one dated older than the title
    /// after it (a show the server gives no newest-episode date for), counts as new as the next
    /// title of its list that has a date. Equal dates stand in the libraries' order.
    ///
    /// One card a show and one a title. A show is listed once, as itself or by a new episode,
    /// and so is a title that sits in two libraries (Films and 4K Films): by the show's own id,
    /// or by a TMDB, IMDb or TVDB id that two titles of one kind share, never by name. The newer
    /// one stays.
    static func newest(_ rows: [[MediaItem]]) -> [MediaItem] {
        var dated: [(title: MediaItem, added: Date)] = []
        for row in rows {
            var floor = Date.distantPast
            let floors = row.reversed().map { title -> Date in
                floor = max(floor, title.addedAt ?? .distantPast)
                return floor
            }
            dated += zip(row, floors.reversed()).map { ($0, $1) }
        }
        let newestFirst = dated.enumerated()
            .sorted { ($0.element.added, $1.offset) > ($1.element.added, $0.offset) }
            .map(\.element.title)
        var listed = Set<String>()
        return newestFirst.filter { title in
            let marks = marks(of: title)
            guard listed.isDisjoint(with: marks) else { return false }
            listed.formUnion(marks)
            return true
        }
    }

    /// What says two entries are one card: the show an entry is, or is an episode or a season of,
    /// and each external id with the entry's kind.
    private static func marks(of title: MediaItem) -> [String] {
        let show = title.kind == .show ? "\(title.ref.providerID)|\(title.ref.itemID)" : title.showKey
        return (show.map { ["show|\($0)"] } ?? []) + ["tmdb", "imdb", "tvdb"].compactMap { source in
            title.externalIDs?[source].map { "\(title.kind)|\(source)|\($0)" }
        }
    }
}
