// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNewTitleCard.swift
//  Remedia
//
//  Which of the titles added while the app is open get a card in the corner, and what a card
//  says. The card is a notice of new content, like the one the Apple TV app puts in a corner of
//  the screen when a sports event is starting.
//
//  Not every new title gets one, only the viewer's own: a new episode of a show the viewer is
//  watching, or of one the viewer asked for in Seerr. Films are watched differently, so every
//  new film gets one. So a card is for
//    - every new film,
//    - new episodes of a show he has played an episode of, and
//    - new episodes of a show he asked Seerr for,
//  and an episode of any other show has none: it is in Recently Added, as before.
//
//  A whole season of a show that is added does not flash the card over and over: episodes of
//  one show that land together are one card, and the show has no other until `quiet` has
//  passed with no new episode of it (`RemediaNewTitleCards`, in the app, keeps the time). More
//  than `most` cards at once are one card that counts them: fewer choices on screen.
//
//  A title he has already played or started has no card (`RemediaNewTitleCards`). A file that
//  is replaced by a better copy is a new title to a server (measured on a Jellyfin 12.4.0: a new
//  id and a new date, and for a film what he watched of it stays his), and it is not new to him.
//  And a film that sits in two libraries is one film: one card, whether its copies are found
//  together (`once`) or hours apart (`RemediaNewTitleCards` keeps which films had a card, by
//  `marks`, for as long as a show stays quiet).
//  ponytail: a better copy of a title he has not played, under another file name, is new to the
//  server and has a card as new, unless the film had one within `quiet`. Nothing the server lists
//  says the title was there before. If it is ever seen to bother, the look's count of all titles
//  does not grow at a replacement.
//
//  Everything here is the Jellyfin server's own list for whoever is signed in, so a user with
//  limits has a card only for what the server lists for that user. What Seerr says only decides
//  whether one of those titles has a card: nothing of Seerr's is shown.
//

import Foundation

/// What a card shows.
nonisolated struct RemediaNewTitleCard: Equatable, Sendable {
    /// What a card stands for. The log counts by it, and never names a title.
    enum Kind: Equatable, Sendable {
        case film
        /// New episodes of one show, by the show's id: its quiet time begins with the card.
        case show(String)
        /// More than `most` at once, counted.
        case several
    }

    let kind: Kind
    /// The film's name or the show's, or how many were added.
    let name: String
    let line: String
    let picture: URL?

    /// What a user asked Seerr for, by the ids Seerr and a Jellyfin server both know a title by:
    /// TMDB's, and for a show TheTVDB's too. A film's id and a show's are two lists: TMDB
    /// numbers each kind for itself.
    struct Asked: Equatable, Sendable {
        var films: Set<String> = []
        var shows: Set<String> = []
        var showsByTVDB: Set<String> = []
    }

    /// A show with new episodes, the newest first, and what the server says of the show itself:
    /// nil until it has said.
    struct Show: Sendable {
        let id: String
        let episodes: [MediaItem]
        var itself: MediaItem?
    }

    /// The most cards one find shows. With more, one card counts them.
    static let most = 3
    /// How long a show that had a card goes without another, counted from its last new episode.
    static let quiet: TimeInterval = 12 * 60 * 60
    /// How long a card stays on screen.
    static let stay: Duration = .seconds(6)
    /// How long a new title is waited for while the server has not read its details. Under the
    /// minute between two looks, so a title that never looks settled has its card at the look
    /// after the one that first listed it.
    static let settle: TimeInterval = 45
    /// How long a card waits for its picture, and for what Seerr says. A card is in no hurry,
    /// and a server takes a while over a picture it makes for the first time: measured on a
    /// Jellyfin 12.4.0, 3.2 seconds for a new film's wide picture while its rows were read.
    /// Top Shelf's cards wait as long for one picture.
    static let patience: Duration = .seconds(10)

    /// Whether the server has read a title's details. It lists a title before it has (measured
    /// on a Jellyfin 12.4.0: a film a quarter of a second into its scan, under its folder's
    /// name, with no picture and no id; an episode under its file's name, with no season and no
    /// number, a fifth of a second before it has them). A film whose details are read has an id
    /// and a picture. An episode has its season and its number, which its card says, and its
    /// show, which the card names and shows, has a picture.
    // ponytail: a library with no ids to give, an episode filed with no number, and a show with
    // no picture never look settled, so their cards come `settle` late. And a show's picture
    // stands for its ids, which Seerr knows it by: read from a file they came with it
    // (measured), fetched from the internet the ids are expected first, which nobody has
    // measured. Ask for the show's own ids in the list if a show he asked for is ever seen to
    // miss its card.
    static func looksSettled(_ item: MediaItem) -> Bool {
        if item.kind == .episode {
            return item.seasonNumber != nil && item.episodeNumber != nil
                && (item.grandparentArtwork?.poster != nil || item.grandparentArtwork?.backdrop != nil)
        }
        return !(item.externalIDs ?? [:]).isEmpty && (item.artwork.poster != nil || item.artwork.backdrop != nil)
    }

    /// What a film is known by wherever it sits: its TMDB, IMDb and TVDB ids, never its name.
    static func marks(of film: MediaItem) -> [String] {
        ["tmdb", "imdb", "tvdb"].compactMap { source in film.externalIDs?[source].map { "\(source)|\($0)" } }
    }

    /// `added` with a film that sits in two libraries (Films and 4K Films) once: the first of the
    /// films that share a TMDB, IMDb or TVDB id, never a name alone. The rule is the one
    /// Discover's rows list a title once by (`RemediaNetworks.unique`). An episode is left as it
    /// is: its show is told apart by its place on the server.
    static func once(_ added: [MediaItem]) -> [MediaItem] {
        var seen = Set<String>()
        return added.filter { item in
            guard item.kind == .movie else { return true }
            let marks = marks(of: item)
            guard !marks.isEmpty else { return true }
            guard seen.isDisjoint(with: marks) else { return false }
            seen.formUnion(marks)
            return true
        }
    }

    /// The shows that have an episode among `added`, in the order of their newest one.
    static func shows(in added: [MediaItem]) -> [Show] {
        var ids: [String] = []
        var episodes: [String: [MediaItem]] = [:]
        for item in added where item.kind == .episode {
            guard let id = item.grandparentRef?.itemID else { continue }
            if episodes[id] == nil { ids.append(id) }
            episodes[id, default: []].append(item)
        }
        return ids.map { Show(id: $0, episodes: episodes[$0] ?? []) }
    }

    /// The shows whose new episodes get a card: he has played an episode of the show, or he
    /// asked Seerr for it.
    // ponytail: a show whose only watched episode is still in progress is not one he is watching
    // yet, since the server counts an episode played from its end. Ask for the show's episodes
    // in progress too (`Items?ancestorIds=`, `filters=IsResumable`) if a card is ever missed for it.
    static func earning(_ shows: [Show], asked: Asked?) -> [Show] {
        shows.filter { show in
            guard let itself = show.itself else { return false }
            if (itself.childProgress?.played ?? 0) > 0 { return true }
            guard let asked else { return false }
            let ids = itself.externalIDs ?? [:]
            return ids["tmdb"].map(asked.shows.contains) == true || ids["tvdb"].map(asked.showsByTVDB.contains) == true
        }
    }

    /// The cards for what was added, the newest first: one for each film, one for each of the
    /// `earning` shows. More than `most` are one card that counts them. `full`: the list of what
    /// was added was full, so there may be more than the app has seen, and no card gives a number.
    static func cards(for added: [MediaItem], earning: [Show], asked: Asked?, full: Bool) -> [RemediaNewTitleCard] {
        var cards: [RemediaNewTitleCard] = []
        var told: Set<String> = []
        for item in added {
            if item.kind == .movie {
                cards.append(film(item, asked: asked))
            } else if let id = item.grandparentRef?.itemID, told.insert(id).inserted, let show = earning.first(where: { $0.id == id }) {
                cards.append(episodes(of: show, full: full))
            }
        }
        guard cards.count > most else { return cards }
        let films = cards.allSatisfy { $0.kind == .film }
        let name: String = switch (films, full) {
        case (true, true): String(localized: "New movies")
        case (true, false): String(localized: "\(cards.count) new movies")
        case (false, true): String(localized: "New titles")
        case (false, false): String(localized: "\(cards.count) new titles")
        }
        return [RemediaNewTitleCard(kind: .several, name: name, line: String(localized: "In Recently Added"), picture: cards.first?.picture)]
    }

    private static func film(_ item: MediaItem, asked: Asked?) -> RemediaNewTitleCard {
        let wasAsked = item.externalIDs?["tmdb"].map { asked?.films.contains($0) == true } == true
        let line = wasAsked ? String(localized: "You asked for it")
            : [String(localized: "Movie"), item.year.map { String($0) }].compactMap { $0 }.joined(separator: " · ")
        return RemediaNewTitleCard(kind: .film, name: item.title, line: line,
                                   picture: item.artwork.backdrop ?? item.artwork.thumbnail ?? item.artwork.poster)
    }

    /// The show's own card: its name and its wide picture, not the episode's, which can give
    /// away what happens in it.
    private static func episodes(of show: Show, full: Bool) -> RemediaNewTitleCard {
        let newest = show.episodes.first
        let line: String
        if show.episodes.count > 1 {
            line = full ? String(localized: "New episodes") : String(localized: "\(show.episodes.count) new episodes")
        } else {
            let number = newest?.seasonNumber.flatMap { season in newest?.episodeNumber.map { String(localized: "S\(season), E\($0)") } }
            line = [String(localized: "New episode"), number].compactMap { $0 }.joined(separator: " · ")
        }
        let art = newest?.grandparentArtwork
        return RemediaNewTitleCard(kind: .show(show.id), name: newest?.seriesTitle ?? show.itself?.title ?? "", line: line,
                                   picture: art?.backdrop ?? newest?.artwork.backdrop ?? art?.poster)
    }
}

extension RemediaSeerrClient {
    /// What the signed-in user asked Seerr for: that user's own requests, the hundred changed
    /// last. Seerr is asked who the user is there first, since an administrator is otherwise
    /// listed everyone's. Measured on Seerr 3.5.2: about two kilobytes a request, where the
    /// details of one title are a hundred.
    // ponytail: a title he asked for more than a hundred requests ago is not known as his. Page
    // through the list if a card is ever missed for one.
    func remediaAsked() async throws -> RemediaNewTitleCard.Asked {
        let me: RemediaSeerrUser = try await get("auth/me")
        let list: RemediaSeerrAsks = try await get("request", [
            URLQueryItem(name: "take", value: "100"), URLQueryItem(name: "skip", value: "0"),
            URLQueryItem(name: "sort", value: "modified"), URLQueryItem(name: "requestedBy", value: String(me.id)),
        ])
        var asked = RemediaNewTitleCard.Asked()
        for media in (list.results ?? []).compactMap(\.media) {
            guard let tmdb = media.tmdbId else { continue }
            if media.mediaType == "movie" {
                asked.films.insert(String(tmdb))
            } else {
                asked.shows.insert(String(tmdb))
                if let tvdb = media.tvdbId { asked.showsByTVDB.insert(String(tvdb)) }
            }
        }
        return asked
    }
}

/// Seerr's list of requests, as far as a card needs it.
private nonisolated struct RemediaSeerrAsks: Decodable, Sendable {
    let results: [Ask]?

    nonisolated struct Ask: Decodable, Sendable {
        let media: Media?
    }

    nonisolated struct Media: Decodable, Sendable {
        let mediaType: String?
        let tmdbId: Int?
        let tvdbId: Int?
    }
}
