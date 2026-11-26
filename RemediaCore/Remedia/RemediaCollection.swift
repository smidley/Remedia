// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCollection.swift
//  Remedia
//
//  A collection's page: a hero with the collection's artwork over rows of posters, and what
//  more a Jellyfin server has for a collection (its running time with age rating and genres,
//  how far through it you are, a year under each poster). The collection's own poster is not
//  on the page: the logo of the title in focus took its place (`RemediaCollectionHeaderCell`).
//  Before, the page was the collection's name over a poster grid.
//
//  These are the rules, from the collection and its titles as a server lists them. A Jellyfin
//  box set gives its titles in release order, whatever order they were added in (measured, 12.4).
//

import Foundation

nonisolated enum RemediaCollection {
    // MARK: - Rows

    /// The most titles one row holds. Past it the page has a row for each decade.
    static let rowLimit = 12

    /// A row of the page: a decade's titles, or every title (`decade` nil).
    struct Row: Equatable, Sendable {
        let decade: Int?
        let members: [MediaItem]
    }

    /// One row in the server's order. Past `rowLimit` titles, a row for each decade, oldest
    /// first, the server's order kept inside a row. A title with no year stays with the title
    /// before it, and titles with none before them go with the first that has one.
    static func rows(_ members: [MediaItem]) -> [Row] {
        guard !members.isEmpty else { return [] }
        guard members.count > rowLimit, var decade = members.compactMap(\.year).first.map({ $0 / 10 * 10 }) else {
            return [Row(decade: nil, members: members)]
        }
        var byDecade: [Int: [MediaItem]] = [:]
        for member in members {
            if let year = member.year { decade = year / 10 * 10 }
            byDecade[decade, default: []].append(member)
        }
        return byDecade.keys.sorted().map { Row(decade: $0, members: byDecade[$0] ?? []) }
    }

    /// A row's name on the page. The decade goes in as text: as a number it would print "1,960".
    static func title(of row: Row) -> String {
        guard let decade = row.decade else { return String(localized: "In This Collection") }
        return String(localized: "\(String(decade))s")
    }

    /// A row's name in the page's snapshot.
    static func key(of row: Row) -> String { row.decade.map(String.init) ?? "titles" }

    // MARK: - What Play starts

    /// The title to watch next, by the season line's rule: the one in progress (the one watched
    /// last, if several), else the first unwatched after the last watched, else the first
    /// unwatched. nil once every title is watched.
    static func nextIndex(_ members: [MediaItem]) -> Int? {
        RemediaSeasonProgress.points(for: members).firstIndex(where: \.isNext)
    }

    /// The titles in the order the page shows them: `rows`' rows, one after the other. The title to
    /// watch next and the list Play starts go by it. It is the server's order unless the page has a
    /// row for each decade and the server lists a title among those of another one.
    static func shown(_ members: [MediaItem]) -> [MediaItem] { rows(members).flatMap(\.members) }

    /// What the Play button says: "Resume (title) · 48m left" for a title in progress, "Play
    /// (title)" for the next one not watched, and "Play Again" once all are. A series has no time
    /// left to say, and neither has a film with under a minute of it.
    ///
    /// `fits` says whether the button has room for a sentence. One too long gives its time left up
    /// first, so the title keeps its whole name. A name too long by itself is cut at its end, here
    /// and not by the button: a button cuts the end of its sentence, which in some languages is
    /// the action word ("(title) fortsetzen"). `bundle` holds the words: the app's own, unless a
    /// test hands in another language's.
    static func playTitle(_ members: [MediaItem], in bundle: Bundle = .main, fits: (String) -> Bool = { _ in true }) -> String {
        let shown = shown(members)
        guard let next = nextIndex(shown).map({ shown[$0] }) else { return String(localized: "Play Again", bundle: bundle) }
        let resumes = next.isInProgress
        if resumes, let left = duration((next.runtime ?? 0) - next.userState.viewOffset, in: bundle) {
            let whole = String(localized: "Resume \(next.title) · \(left) left", bundle: bundle)
            if fits(whole) { return whole }
        }
        func sentence(_ title: String) -> String {
            resumes ? String(localized: "Resume \(title)", bundle: bundle) : String(localized: "Play \(title)", bundle: bundle)
        }
        if fits(sentence(next.title)) { return sentence(next.title) }
        // The longest beginning of the name that fits, with no space or mark left before the dots.
        let marks = CharacterSet.whitespaces.union(.punctuationCharacters)
        var kept = Substring(next.title).dropLast()
        while !kept.isEmpty {
            while let last = kept.last, last.unicodeScalars.allSatisfy(marks.contains) { kept = kept.dropLast() }
            if !kept.isEmpty, fits(sentence(kept + "…")) { return sentence(kept + "…") }
            kept = kept.dropLast()
        }
        // Room for no part of it: the button cuts its sentence, as it always did.
        return sentence(next.title)
    }

    /// What Play starts.
    enum Start: Equatable {
        /// The collection's films as a queue, from the film at this place: it carries on through
        /// the films after it, as a playlist does.
        case films([MediaItem], from: Int)
        /// One title by itself. A series plays its next episode and carries on as a series.
        case alone(MediaItem)
    }

    /// Play starts the title to watch next, or the first once all are watched, in the page's order.
    static func start(_ members: [MediaItem]) -> Start? {
        let shown = shown(members)
        guard let title = (nextIndex(shown) ?? shown.indices.first).map({ shown[$0] }) else { return nil }
        let films = films(shown)
        guard title.kind == .movie, let place = films.firstIndex(where: { $0.ref == title.ref }) else { return .alone(title) }
        return .films(films, from: place)
    }

    /// The titles Shuffle plays. The page offers Shuffle with two or more.
    static func films(_ members: [MediaItem]) -> [MediaItem] { members.filter { $0.kind == .movie } }

    // MARK: - The line of facts

    struct Facts: Equatable, Sendable {
        /// "8 films · 2009–2023 · 14h 51m · Science Fiction · Adventure"
        let text: String
        /// The collection's age rating, drawn as the hero's badge.
        let rating: String?
    }

    /// What the collection holds, the years it spans, its whole running time and two of its
    /// genres. A box set carries its titles' genres put together, and an age rating.
    static func facts(of collection: MediaItem, members: [MediaItem]) -> Facts {
        var parts = [kinds(members)]
        let years = members.compactMap(\.year)
        if let first = years.min(), let last = years.max() {
            parts.append(first == last ? String(first) : "\(first)–\(last)")
        }
        if let whole = wholeRuntime(members), let length = duration(whole) { parts.append(length) }
        parts += (collection.genres ?? []).prefix(2)
        let rating = collection.contentRating.flatMap { $0.isEmpty ? nil : $0 }
        return Facts(text: parts.joined(separator: " · "), rating: rating)
    }

    private static func kinds(_ members: [MediaItem]) -> String {
        let films = members.filter { $0.kind == .movie }.count
        let series = members.filter { $0.kind == .show }.count
        guard films + series == members.count else {
            return members.count == 1 ? String(localized: "1 title") : String(localized: "\(members.count) titles")
        }
        let filmsText = films == 1 ? String(localized: "1 film") : String(localized: "\(films) films")
        let seriesText = series == 1 ? String(localized: "1 series") : String(localized: "\(series) series")
        if series == 0 { return filmsText }
        if films == 0 { return seriesText }
        return String(localized: "\(filmsText) and \(seriesText)")
    }

    /// The running time of the whole collection, when every title is a film with one. A sum of
    /// the ones the server knows would read as the whole.
    private static func wholeRuntime(_ members: [MediaItem]) -> TimeInterval? {
        guard !members.isEmpty, members.allSatisfy({ $0.kind == .movie && ($0.runtime ?? 0) > 0 }) else { return nil }
        return members.reduce(0) { $0 + ($1.runtime ?? 0) }
    }

    /// A length of time in the words `MediaItem.durationFormatted` gives a running time.
    private static func duration(_ seconds: TimeInterval, in bundle: Bundle = .main) -> String? {
        let minutes = Int(seconds / 60)
        guard minutes > 0 else { return nil }
        let (h, m) = (minutes / 60, minutes % 60)
        if h == 0 { return String(localized: "\(m)m", bundle: bundle) }
        return m > 0 ? String(localized: "\(h)h \(m)m", bundle: bundle) : String(localized: "\(h)h", bundle: bundle)
    }

    // MARK: - How far through

    struct Progress: Equatable, Sendable {
        /// The bar's fill, 0 to 1.
        let share: Double
        /// "3 of 8 watched · 8h 29m left"
        let text: String
    }

    /// How much of a title is watched, 0 to 1. A film as the season line reads an episode: a
    /// resume point outranks the watched flag. A series by its episodes.
    private static func share(_ member: MediaItem) -> Double {
        let part = member.watchProgress ?? 0
        if part > 0, part < 1 { return part }
        if member.isWatched { return 1 }
        guard let episodes = member.childProgress, episodes.unplayedOnly != true, episodes.total > 0 else { return 0 }
        return min(1, Double(episodes.played) / Double(episodes.total))
    }

    /// How far through the collection, or nil until a title is watched or started. By running
    /// time, with the time left, when every title is a film with one; else by titles.
    static func progress(_ members: [MediaItem]) -> Progress? {
        let shares = members.map(share)
        guard shares.contains(where: { $0 > 0 }) else { return nil }
        let watched = shares.filter { $0 >= 1 }.count
        let text = String(localized: "\(watched) of \(members.count) watched")
        guard let whole = wholeRuntime(members) else {
            return Progress(share: shares.reduce(0, +) / Double(shares.count), text: text)
        }
        let left = zip(members, shares).reduce(0) { $0 + ($1.0.runtime ?? 0) * (1 - $1.1) }
        // Under a minute left names no time. The bar still says how far.
        let timeLeft = duration(left).map { " · " + String(localized: "\($0) left") } ?? ""
        return Progress(share: 1 - left / whole, text: text + timeLeft)
    }

    // MARK: - A poster's caption

    /// Under a title's poster: its year and running time, or for a series how many episodes.
    static func caption(for member: MediaItem) -> String? {
        var parts = member.year.map { [String($0)] } ?? []
        if member.kind == .show, let episodes = member.childProgress, episodes.unplayedOnly != true, episodes.total > 0 {
            // A key the catalog already held, with its singular and its translations.
            parts.append(String(localized: "\(episodes.total) episodes"))
        } else if let length = member.durationFormatted {
            parts.append(length)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: - The picture

    /// Whose wide picture the page shows: the collection's own when it has one. A hand-made
    /// collection has none (measured), so a title lends its own: the one to watch next (the
    /// first, once all are watched), else the first title that has one. With none anywhere the
    /// collection is returned, and the page has no picture.
    static func pictureLender(for collection: MediaItem, members: [MediaItem]) -> MediaItem {
        let shown = shown(members)
        let next = (nextIndex(shown) ?? shown.indices.first).map { shown[$0] }
        return ([collection, next].compactMap { $0 } + members).first { $0.artwork.backdrop != nil } ?? collection
    }
}
