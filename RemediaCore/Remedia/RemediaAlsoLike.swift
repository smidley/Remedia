// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaAlsoLike.swift
//  Remedia
//
//  One title to watch next, for a title that ends with nothing after it: one pick, under the
//  heading "You May Also Like".
//
//  The player offers a next episode and a collection's next film already. After any other film,
//  and after a show's last episode, it offered nothing. There the Up Next card now shows one
//  title of the library: the first of the server's similar titles that is of the same kind and
//  was never played, in the order the related map puts them (`RemediaRelatedMap.neighbours`),
//  with the Related row's line for why it is there. The server is asked as whoever is watching,
//  so a profile with limits is offered what Jellyfin lists for it. Nothing is asked of Seerr: a
//  title the library lacks cannot be played.
//

import Foundation

nonisolated enum RemediaAlsoLike {
    /// What the card offers.
    struct Pick: Sendable, Equatable {
        /// The film or the show.
        let title: MediaItem
        /// What Play starts: the film, or the episode the show's own page would start.
        let plays: MediaItem
        /// Why it is there, as under a poster of the Related row. nil when the server only calls it similar.
        let why: String?
    }

    /// How long a title that ends waits to hear of its pick. A title that is over would otherwise
    /// stand on its last frame for as long as a slow server takes.
    static let patience = Duration.seconds(4)

    /// The card's heading, where it says "Up Next" for a next episode. Also on the pill a folded card leaves.
    static var heading: String { String(localized: "You May Also Like") }
    /// The card's first button, where it says "Play Next": nothing was playing in a row.
    static var play: String { String(localized: "Play") }

    /// Where a lookup says how it went: the log, in counts and a reason's kind, never a title.
    static let log: @Sendable (String) -> Void = { DiagLog.notice(.playback, $0) }

    /// What ended, as the title whose similar titles are asked for: a film is itself, an episode
    /// its show. nil for anything else, which has no pick.
    static func ended(_ item: MediaItem) -> (ref: MediaItemRef, kind: MediaKind)? {
        switch item.kind {
        case .movie: (item.ref, .movie)
        case .episode: item.grandparentRef.map { ($0, .show) }
        default: nil
        }
    }

    /// The similar titles a pick can be: of the ended title's kind, never played and not begun
    /// (`RemediaDiscoverPage.unwatched`), and none of `besides`.
    static func fit(after detail: MediaItemDetail, related: RelatedContent, besides: Set<MediaItemRef>) -> [MediaItem] {
        related.items.filter {
            $0.kind == detail.item.kind && RemediaDiscoverPage.unwatched($0) && !besides.contains($0.ref)
        }
    }

    /// The pick among `related`, the similar titles of `detail`'s film or show: the first of those
    /// that fit, by the related map's turns of reason (director, cast, studio, genre, none).
    static func first(after detail: MediaItemDetail, related: RelatedContent,
                      besides: Set<MediaItemRef>) -> RemediaRelatedMap.Neighbour? {
        let narrowed = RelatedContent(items: fit(after: detail, related: related, besides: besides), collection: nil,
                                      remediaMetadata: related.remediaMetadata)
        return RemediaRelatedMap.neighbours(of: detail, related: narrowed, collections: []).first
    }

    /// The pick after the title `playing` is the details of, asked of its server as whoever is
    /// watching: the similar titles of the film, or of an episode's show. nil when nothing fits,
    /// when the server cannot say, and for a title that is neither a film nor an episode.
    /// `besides` are titles already offered or played in this player.
    static func load(after playing: MediaItemDetail, besides: Set<MediaItemRef>, from provider: any MediaProvider,
                     write: @escaping @Sendable (String) -> Void = log) async -> Pick? {
        guard let ended = ended(playing.item) else { return nil }
        do {
            async let similar = provider.related(for: ended.ref, kind: ended.kind)
            // A film's own details are in the player already. An episode's show is asked for.
            let detail = ended.ref == playing.item.ref ? playing : try await provider.fullDetail(for: ended.ref)
            let related = try await similar
            let fitting = fit(after: detail, related: related, besides: besides).count
            let counts = "You may also like: \(related.items.count) similar, \(fitting) of its kind never played"
            guard let first = first(after: detail, related: related, besides: besides) else {
                write("\(counts), none offered")
                return nil
            }
            guard let plays = await EpisodePicker.resolvePlayTarget(for: first.item, provider: provider) else {
                write("\(counts), none offered: the show's episode was not found")
                return nil
            }
            // A late answer is no answer: the player has moved on.
            guard !Task.isCancelled else { return nil }
            write("\(counts), one offered (\(kind(of: first.why)))")
            return Pick(title: first.item, plays: plays, why: sentence(of: first.why))
        } catch {
            if !Task.isCancelled { write("You may also like: not read: \(DiagLog.describe(error))") }
            return nil
        }
    }

    /// What `finding` found, when that is there within `patience`: else nothing, and the server's
    /// requests are cancelled.
    static func settled(_ finding: Task<Pick?, Never>, within patience: Duration = patience,
                        write: @escaping @Sendable (String) -> Void = log) async -> Pick? {
        let waiting = Task {
            guard (try? await Task.sleep(for: patience)) != nil else { return }
            finding.cancel()
        }
        let found = await finding.value
        waiting.cancel()
        if finding.isCancelled {
            write("You may also like: late, nothing is offered")
            return nil
        }
        return found
    }

    /// The line under the card's heading. A title the server only calls similar has none.
    private static func sentence(of why: RemediaRelatedMap.Why) -> String? {
        if case .shared(let reason) = why { reason.text } else { nil }
    }

    /// The reason's kind for the log, in a fixed word of the app's own.
    private static func kind(of why: RemediaRelatedMap.Why) -> String {
        switch why {
        case .collection: "collection"
        case .shared(.director): "director"
        case .shared(.cast): "cast"
        case .shared(.studio): "studio"
        case .shared(.genre): "genre"
        case .similar: "similar"
        }
    }
}
