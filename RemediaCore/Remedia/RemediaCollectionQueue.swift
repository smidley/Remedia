// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCollectionQueue.swift
//  Remedia
//
//  What plays after a film of a collection: when its credits start, Up Next comes up and asks
//  whether to play the collection's next title.
//
//  A film started on a collection's page already plays as a list of that collection's films,
//  and the player offers a list's next title at the credits. So a film started anywhere else is
//  given the same list when it starts: Up Next, its panel on the player's rail and the step to
//  the next film are then the ones a playlist has. One thing differs. After a film of a list
//  Remedia gave it, Up Next asks and waits for the remote (`asks`): it does not count down.
//
//  The list is found while the film's stream is, and a start never waits for it longer than a
//  moment (`finding`, then `settled`).
//

import Foundation

enum RemediaCollectionQueue {
    /// How long a start that has its stream waits to hear what follows. The server is asked
    /// beside the stream's own requests, so this shows only on a server slower at the one than
    /// at the other. A film whose answer is late starts with no list, and plays as it did.
    nonisolated static let grace = Duration.milliseconds(400)
    /// A film is asked of this many of its collections at most.
    static let asked = 4
    /// Where the lookup says how it went: the log, so a log that is sent says why a film had no
    /// Up Next. Counts only, and never a title.
    nonisolated static let log: @Sendable (String) -> Void = { DiagLog.notice(.playback, $0) }

    /// What the row ids of a list Remedia gave a film start with. A row's id only names the row
    /// (a playlist's is the server's, for taking a row out), so the list carries its own mark.
    private static let mark = "remedia.collection:"

    /// Whether Up Next asks after `queue`'s film and waits for the remote, where it would count
    /// down and start the next one by itself: true for a list Remedia gave a film. A list the
    /// user chose plays through.
    static func asks(_ queue: PlayQueue<PlaylistEntry>?) -> Bool {
        queue?.current.entryID.hasPrefix(mark) == true
    }

    /// What the row ids of a list a collection's own page starts begin with, its Play's and its
    /// Shuffle's. Not `mark`: that list is one the user chose, so Up Next plays it through.
    private static let pageMark = "remedia.collectionpage:"

    /// The rows of the list a collection's page starts with Play or Shuffle, marked as a
    /// collection's films so the player can tell them from a playlist's.
    static func rows(of films: [MediaItem]) -> [PlaylistEntry] {
        films.map { PlaylistEntry(entryID: pageMark + $0.ref.itemID, item: $0) }
    }

    /// Whether `rows` are the list a collection's own page starts. Its Play names the film it
    /// starts, so the page's start asks nothing about another: a first film that was being watched
    /// again was answered with a sheet that offered to continue with a later one.
    static func isAPages(_ rows: [PlaylistEntry]) -> Bool { rows.first?.entryID.hasPrefix(pageMark) == true }

    /// The word on the pill of the player's rail that opens the list `queue`'s title plays in,
    /// when that list is a collection's films, whoever started it: the rail then says Collection.
    /// nil for any other list, which keeps the rail's own word, "Playlist".
    static func railName(of queue: PlayQueue<PlaylistEntry>) -> String? {
        let row = queue.current.entryID
        return row.hasPrefix(mark) || row.hasPrefix(pageMark) ? String(localized: "Collection") : nil
    }

    /// Starts finding the list a film starts with, and does not wait for it: `given` when the
    /// film was started from one, else the films of a collection that holds it
    /// (`RemediaTitleCollections.queue`), at the film's own place. nil for anything but a film,
    /// a film nothing follows, and a server that cannot say.
    static func finding(startingAt film: MediaItem, given: PlayQueue<PlaylistEntry>?, provider: any MediaProvider,
                        write: @escaping @Sendable (String) -> Void = log) -> Task<PlayQueue<PlaylistEntry>?, Never> {
        Task {
            if let given { return given }
            guard film.kind == .movie, let lookup = provider as? any RemediaCollectionLookup else { return nil }
            let sets = Array(await lookup.remediaCollections(holding: film.ref).prefix(asked))
            // Asked together: a film in two collections waits for the slower answer, not for both in turn.
            let members = await withTaskGroup(of: (Int, [MediaItem]?).self) { group -> [[MediaItem]?] in
                for (place, set) in sets.enumerated() {
                    group.addTask { (place, await lookup.remediaMembers(of: set.ref)) }
                }
                var members = [[MediaItem]?](repeating: nil, count: sets.count)
                for await (place, found) in group { members[place] = found }
                return members
            }
            // A late answer is no answer: half of it could name the wrong collection.
            guard !Task.isCancelled else { return nil }
            let held = zip(sets, members).compactMap { set, members in members.map { (collection: set, members: $0) } }
            guard let following = RemediaTitleCollections.queue(after: film, in: held) else {
                write("Collection lookup: in \(sets.count) collections, no film after this one")
                return nil
            }
            write("Collection lookup: \(following.films.count) films, this is number \(following.place + 1)")
            return PlayQueue(entries: following.films.map { PlaylistEntry(entryID: mark + $0.ref.itemID, item: $0) },
                             startingAt: following.place)
        }
    }

    /// What `finding` found, for a film whose stream is ready: its answer when that is there
    /// within `grace`, else nothing. The server's requests end when they are cancelled, so a
    /// late answer holds the start no longer than that.
    static func settled(_ finding: Task<PlayQueue<PlaylistEntry>?, Never>, within grace: Duration = grace,
                        write: @escaping @Sendable (String) -> Void = log) async -> PlayQueue<PlaylistEntry>? {
        let waiting = Task {
            guard (try? await Task.sleep(for: grace)) != nil else { return }
            finding.cancel()
        }
        let found = await finding.value
        waiting.cancel()
        if found == nil, finding.isCancelled { write("Collection lookup: late, the film starts with no list") }
        return found
    }
}
