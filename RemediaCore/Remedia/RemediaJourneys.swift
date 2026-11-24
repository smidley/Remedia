// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaJourneys.swift
//  Remedia
//
//  Journeys: smart collections of films that have something in common and can take the viewer on
//  a journey. A server has no journey. A journey is a theme in the app, in a list like the list
//  of moods: the tags that put a film in it, a name and one sentence. Its films are the best
//  rated of the theme that the library has, in the order they were made, so the path has a first
//  stop and a next one, and what has been watched says how far along it is.
//
//  Nothing here asks a server. A journey's films are picked from a listing of the library
//  (`RemediaNetworkCatalog.listing`), which carries each title's tags, so no request names a tag
//  or a journey.
//
//  A library's tags are TMDB's keywords. Words for what a film is about read right; words for its
//  tone are filed on anything popular (`RemediaMoods`). So a theme is made only of words for what a
//  film is about. Tried on one real library on 2026-11-21 (counts only): each
//  theme had 28 films or more at the floor.
//

import Foundation

/// One journey: the theme a film is of or is not.
nonisolated struct RemediaJourney: Hashable, Sendable {
    /// Never changes once shipped: its tile is kept on disk by it.
    let key: String
    let name: String
    /// What holds it together, in one sentence.
    let sentence: String
    /// TMDB's keywords, in small letters. A film is of the theme when it carries any one of them.
    let tags: Set<String>

    /// A film, scored at the floor or better, that carries one of the theme's words.
    func fits(_ title: RemediaNetworkTitle) -> Bool {
        title.item.kind == .movie && (title.rating ?? 0) >= RemediaJourneys.floor
            && title.tags.contains { tags.contains($0.trimmingCharacters(in: .whitespaces).lowercased()) }
    }
}

nonisolated enum RemediaJourneys {
    /// The community rating, 0 to 10, a film of a journey has at least. A film nobody has scored is in none.
    static let floor = 6.5
    /// How many films a journey is, at most: few enough to finish.
    static let stops = 8
    /// And at least: with fewer the theme has no journey.
    static let fewest = 4

    // ponytail: English words, TMDB's keywords as a Jellyfin server files them. A server whose
    // films carry no such tags has no journey. A journey is a line in this list: add a word where a
    // film plainly belongs and is left out. The order is the cards' order among journeys that are
    // equally far along.
    static let all: [RemediaJourney] = [
        .init(key: "leaving-earth", name: String(localized: "Leaving Earth"),
              sentence: String(localized: "Your best films about going out there."),
              tags: ["space travel", "astronaut", "spacecraft", "space mission", "space station", "nasa", "moon landing", "mars",
                     "space exploration", "space colony", "outer space"]),
        .init(key: "out-of-time", name: String(localized: "Out of Time"),
              sentence: String(localized: "Your best films about time that will not stay put."),
              tags: ["time travel", "time loop", "time machine", "time warp", "time paradox", "time traveler"]),
        .init(key: "the-big-score", name: String(localized: "The Big Score"),
              sentence: String(localized: "Your best films about one last job."),
              tags: ["heist", "bank robbery", "bank heist", "con artist", "con man", "art thief", "jewel thief"]),
        .init(key: "cloak-and-dagger", name: String(localized: "Cloak and Dagger"),
              sentence: String(localized: "Your best films about spies and the secrets they keep."),
              tags: ["spy", "secret agent", "espionage", "central intelligence agency (cia)", "mi6", "double agent", "kgb", "cold war"]),
        .init(key: "thinking-machines", name: String(localized: "Thinking Machines"),
              sentence: String(localized: "Your best films about machines that think for themselves."),
              tags: ["artificial intelligence (a.i.)", "artificial intelligence", "robot", "android", "cyborg"]),
        .init(key: "against-the-odds", name: String(localized: "Against the Odds"),
              sentence: String(localized: "Your best films about staying alive when nothing helps."),
              tags: ["survival", "stranded", "castaway", "shipwreck", "deserted island", "lost at sea", "mountaineering"]),
        .init(key: "after-the-end", name: String(localized: "After the End"),
              sentence: String(localized: "Your best films about the world after it went wrong."),
              tags: ["dystopia", "post-apocalyptic future", "post-apocalyptic", "apocalypse", "end of the world"]),
        .init(key: "the-open-road", name: String(localized: "The Open Road"),
              sentence: String(localized: "Your best films about getting in the car and going."),
              tags: ["road trip", "road movie", "hitchhiker"]),
        .init(key: "whodunit", name: String(localized: "Whodunit"),
              sentence: String(localized: "Your best films about a crime and whoever works it out."),
              tags: ["detective", "whodunit", "murder mystery", "private detective", "private investigator", "police detective"]),
        .init(key: "family-business", name: String(localized: "Family Business"),
              sentence: String(localized: "Your best films about the mob and what it costs."),
              tags: ["mafia", "gangster", "organized crime", "mobster", "yakuza", "crime boss", "drug cartel", "drug lord"]),
        .init(key: "swords-and-sorcery", name: String(localized: "Swords and Sorcery"),
              sentence: String(localized: "Your best films about magic, quests and dragons."),
              tags: ["magic", "wizard", "witch", "sorcery", "dragon", "sword and sorcery", "elves", "knight", "quest"]),
        .init(key: "the-front-line", name: String(localized: "The Front Line"),
              sentence: String(localized: "Your best films about war and those sent to fight it."),
              tags: ["world war ii", "world war i", "vietnam war", "korean war", "american civil war", "war"]),
        // Twenty more, so the shown set can rotate (`shown`). Counted on one real library: 14 to 57 films
        // each at the floor.
        .init(key: "capes-and-cowls", name: String(localized: "Capes and Cowls"),
              sentence: String(localized: "Your best films about heroes with powers."),
              tags: ["superhero", "super power", "superhero team"]),
        .init(key: "the-big-game", name: String(localized: "The Big Game"),
              sentence: String(localized: "Your best films about sports and playing to win."),
              tags: ["sports", "boxing", "baseball", "american football", "basketball", "soccer", "olympic games", "ice hockey", "boxer"]),
        .init(key: "the-high-seas", name: String(localized: "On the High Seas"),
              sentence: String(localized: "Your best films about ships and the sea."),
              tags: ["pirate", "submarine", "sailing", "sailor", "ship", "navy"]),
        .init(key: "not-alone", name: String(localized: "We Are Not Alone"),
              sentence: String(localized: "Your best films about visitors from other worlds."),
              tags: ["alien", "alien invasion", "extraterrestrial", "first contact", "alien life-form", "ufo"]),
        .init(key: "heavy-crown", name: String(localized: "Heavy Is the Crown"),
              sentence: String(localized: "Your best films about kings, queens and their courts."),
              tags: ["king", "queen", "royalty", "monarchy", "royal family"]),
        .init(key: "settling-the-score", name: String(localized: "Settling the Score"),
              sentence: String(localized: "Your best films about getting even."),
              tags: ["revenge", "vengeance"]),
        .init(key: "the-big-stage", name: String(localized: "The Big Stage"),
              sentence: String(localized: "Your best films about musicians and the music they make."),
              tags: ["musician", "rock band", "band", "singer", "concert", "jazz", "rock 'n' roll", "music band"]),
        .init(key: "here-be-monsters", name: String(localized: "Here Be Monsters"),
              sentence: String(localized: "Your best films about creatures that should not exist."),
              tags: ["monster", "kaiju", "giant monster", "creature", "sea monster"]),
        .init(key: "behind-bars", name: String(localized: "Behind Bars"),
              sentence: String(localized: "Your best films about prison and getting out."),
              tags: ["prison", "prison escape", "escape from prison", "prisoner", "inmate"]),
        .init(key: "out-west", name: String(localized: "Out West"),
              sentence: String(localized: "Your best films about outlaws and the frontier."),
              tags: ["cowboy", "gunslinger", "outlaw", "wild west"]),
        .init(key: "stop-the-presses", name: String(localized: "Stop the Presses"),
              sentence: String(localized: "Your best films about reporters chasing a story."),
              tags: ["journalist", "newspaper", "reporter", "journalism", "investigative journalism"]),
        .init(key: "jacked-in", name: String(localized: "Jacked In"),
              sentence: String(localized: "Your best films about hackers and worlds inside the machine."),
              tags: ["hacker", "virtual reality", "cyberpunk", "hacking"]),
        .init(key: "order-in-the-court", name: String(localized: "Order in the Court"),
              sentence: String(localized: "Your best films about trials and those who argue them."),
              tags: ["courtroom", "lawyer", "trial", "jury", "courtroom drama", "attorney"]),
        .init(key: "on-the-trail", name: String(localized: "On the Trail of a Killer"),
              sentence: String(localized: "Your best films about hunting down a killer."),
              tags: ["serial killer", "psychopath"]),
        .init(key: "the-way-of-the-warrior", name: String(localized: "The Way of the Warrior"),
              sentence: String(localized: "Your best films about martial arts and those who master them."),
              tags: ["martial arts", "kung fu", "samurai", "ninja", "karate"]),
        .init(key: "when-nature-strikes", name: String(localized: "When Nature Strikes"),
              sentence: String(localized: "Your best films about disasters and surviving them."),
              tags: ["natural disaster", "earthquake", "tsunami", "volcano", "disaster", "tornado", "hurricane"]),
        .init(key: "things-that-go-bump", name: String(localized: "Things That Go Bump"),
              sentence: String(localized: "Your best films about ghosts and haunted houses."),
              tags: ["haunted house", "ghost", "possession", "exorcism", "haunting", "poltergeist"]),
        .init(key: "back-from-the-dead", name: String(localized: "Back from the Dead"),
              sentence: String(localized: "Your best films about zombies, vampires and the undead."),
              tags: ["zombie", "vampire", "werewolf", "undead", "zombie apocalypse"]),
        .init(key: "growing-up", name: String(localized: "Growing Up"),
              sentence: String(localized: "Your best films about coming of age."),
              tags: ["coming of age", "first love", "summer camp"]),
        .init(key: "best-friends", name: String(localized: "Best Friends"),
              sentence: String(localized: "Your best films about the animals we love."),
              tags: ["dog", "talking animal"]),
    ]

    // MARK: - The week's set

    /// How many journeys are shown at once: twelve, a new set each week, the journeys taking turns in
    /// the list's order (`shown`).
    static let shownAtOnce = 12
    /// How long a film watched keeps its journey in every week's set: four weeks.
    static let recently: TimeInterval = 28 * 24 * 60 * 60

    /// The week a cards' day is in: the day counts from Monday 1 January 2001 (`RemediaDiscoverPage.day`),
    /// so a week starts at Monday's midnight. None with no day.
    static func week(ofDay day: Int?) -> Int? {
        day.map { $0 >= 0 ? $0 / 7 : ($0 - 6) / 7 }
    }

    /// The keys of the week's journeys, of `journeys` (those the library has, in the list's order): every
    /// started one, then the turn of the rest, until `shownAtOnce`. The turn starts `shownAtOnce` further down
    /// the list each week, wrapping, and takes the journeys not started from there. It is counted on the whole
    /// list, so a journey started mid-week changes one card of the set at most. With no week, week 0.
    static func shown(_ journeys: [(key: String, started: Bool)], week: Int?) -> Set<String> {
        let started = journeys.filter(\.started).map(\.key)
        let room = max(0, shownAtOnce - started.count)
        guard journeys.count - started.count > room else { return Set(journeys.map(\.key)) }
        let first = (((week ?? 0) * shownAtOnce) % journeys.count + journeys.count) % journeys.count
        let turn = (0..<journeys.count).map { journeys[(first + $0) % journeys.count] }.filter { !$0.started }.prefix(room)
        return Set(started + turn.map(\.key))
    }

    static func journey(key: String) -> RemediaJourney? { all.first { $0.key == key } }

    /// A journey with its films, in the order they are watched.
    struct Path: Sendable {
        let journey: RemediaJourney
        let stops: [MediaItem]
        /// The pictures its card shows, one a day, as a mood's card does: the wide pictures of its
        /// best rated films, `RemediaGenres.picturesForATile` at most.
        var pictures: [URL] = []

        var watched: Int { stops.count { $0.userState.isPlayed } }
        var isComplete: Bool { watched == stops.count }
        /// A film of it watched or begun, and not every film watched: the page of journeys lists it first.
        var isBegun: Bool {
            !isComplete && stops.contains { $0.userState.isPlayed || WatchProgressPolicy.hasResumePoint(offsetSeconds: $0.userState.viewOffset) }
        }
        /// A film of it part-watched, or watched in the last `recently`, and not every film watched: it stays
        /// in every week's set, outside the turns, since somebody is watching it. A journey part way through
        /// and left alone longer takes its turn.
        func isStarted(at now: Date) -> Bool {
            !isComplete && stops.contains { film in
                WatchProgressPolicy.hasResumePoint(offsetSeconds: film.userState.viewOffset)
                    || film.userState.lastViewedAt.map { now.timeIntervalSince($0) < RemediaJourneys.recently } == true
            }
        }
        /// The film to watch next: the first that is not watched. nil once all are.
        var next: MediaItem? { stops.first { !$0.userState.isPlayed } }
        /// The film Play starts: the next one, or the first again once all are watched.
        var plays: MediaItem? { next ?? stops.first }
        /// The picture that stands for it: of the film Play starts.
        var picture: URL? { plays.flatMap { $0.artwork.backdrop ?? $0.artwork.thumbnail } }
        /// The years its first and last films were made, when both are known and differ.
        var years: (from: Int, to: Int)? {
            guard let from = stops.first?.year, let to = stops.last?.year, from < to else { return nil }
            return (from, to)
        }

        /// What Play says: which film it starts.
        var playLabel: String {
            guard let film = next else { return String(localized: "Start Over") }
            return watched == 0 ? String(localized: "Start with \(film.title)") : String(localized: "Continue with \(film.title)")
        }

        /// How far along it is, under its card: the films watched, or how many it has while none is.
        var progressLine: String {
            watched == 0 ? String(localized: "\(stops.count) films") : String(localized: "\(watched) of \(stops.count) watched")
        }

        /// How many films it has and the years they span, on its page.
        var factsLine: String {
            // The years as words: a number here would be written with a thousands mark.
            years.map { String(localized: "\(stops.count) films, \(String($0.from)) to \(String($0.to))") }
                ?? String(localized: "\(stops.count) films")
        }
    }

    /// A journey's films among `titles`: the `stops` best rated that fit, in the order they were
    /// made, a film of no known year last. None when fewer than `fewest` fit.
    static func stops(of journey: RemediaJourney, among titles: [RemediaNetworkTitle]) -> [MediaItem] {
        best(of: journey, among: titles).sorted { ($0.year ?? .max, $0.ref.itemID) < ($1.year ?? .max, $1.ref.itemID) }
    }

    /// A journey's films, the best rated first. None when fewer than `fewest` fit.
    private static func best(of journey: RemediaJourney, among titles: [RemediaNetworkTitle]) -> [MediaItem] {
        let fit = titles.filter(journey.fits)
        guard fit.count >= fewest else { return [] }
        // Ties go by id, so a journey is the same films each time it is made.
        return fit.sorted { ($0.rating ?? 0, $1.item.ref.itemID) > ($1.rating ?? 0, $0.item.ref.itemID) }.prefix(stops).map(\.item)
    }

    /// The journeys the library has, from a listing of it: those part way through first, then those
    /// not begun, then those that are finished, each group in the list's order.
    static func paths(from titles: [RemediaNetworkTitle]) -> [Path] {
        let films = titles.filter { $0.item.kind == .movie && !$0.tags.isEmpty }
        func place(_ path: Path) -> Int { path.isComplete ? 2 : path.isBegun ? 0 : 1 }
        let found = all.compactMap { journey -> (journey: RemediaJourney, best: [MediaItem])? in
            let best = best(of: journey, among: films)
            return best.isEmpty ? nil : (journey, best)
        }
        let pictures = dealt(found.map(\.best))
        return found.indices.map { Path(journey: found[$0].journey, stops: stops(of: found[$0].journey, among: films), pictures: pictures[$0]) }
            .enumerated().sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element)
    }

    /// Each journey's pictures, from its films the best rated first, and no two journey cards with the
    /// same picture. Dealt in rounds, in the list's order, as the mood cards' are
    /// (`RemediaGenres.pictures(for:)`): in each round a journey takes the picture of its best film no journey
    /// has taken, `RemediaGenres.picturesForATile` rounds at most. A film is taken by its name and year too, so its
    /// copy in a second library (Films and 4K Films) is not dealt again. A journey whose films others took has
    /// fewer pictures, or none.
    private static func dealt(_ journeys: [[MediaItem]]) -> [[URL]] {
        var waiting = journeys.map { $0.filter { $0.artwork.backdrop != nil }[...] }
        var taken = Set<String>(), dealt = [[URL]](repeating: [], count: journeys.count)
        for _ in 0..<RemediaGenres.picturesForATile {
            for journey in journeys.indices {
                while let film = waiting[journey].popFirst() {
                    guard let picture = film.artwork.backdrop, taken.insert("\(film.title.lowercased())|\(film.year ?? 0)").inserted
                    else { continue }
                    dealt[journey].append(picture)
                    break
                }
            }
        }
        return dealt
    }

    /// The keys of the week's journeys among `paths` (`shown(_:week:)`).
    static func shown(_ paths: [Path], week: Int?, now: Date = Date()) -> Set<String> {
        shown(paths.sorted { place(of: $0.journey) < place(of: $1.journey) }.map { (key: $0.journey.key, started: $0.isStarted(at: now)) },
              week: week)
    }

    // MARK: - Tiles

    /// One journey's tile in the Search page's row: how many films it has and its picture. Kept on
    /// disk, so it names its journey by key.
    struct Tile: Hashable, Sendable, Codable {
        let journey: String
        let count: Int
        /// Its first picture.
        let picture: URL?
        /// The pictures after it. nil: none, and in what build 31 kept.
        var more: [URL]?
        /// Whether it is started (`Path.isStarted(at:)`) as the tiles were made: the store makes them again at
        /// least each time the Networks row is asked, so four weeks run out late by that much. nil in what
        /// build 31 kept: not started.
        var started: Bool?

        var rule: RemediaJourney? { RemediaJourneys.journey(key: journey) }
        var pictures: [URL] { (picture.map { [$0] } ?? []) + (more ?? []) }
    }

    /// The tiles of the Search page's Journeys row, every journey the library has, in the list's order
    /// whatever has been watched, so a card keeps its place. The row draws the week's set of them
    /// (`shown(_:week:)`), so the set moves on with no new listing. A row from one journey: with the
    /// journeys switched out of the sidebar the row is the one way in.
    static func tiles(from titles: [RemediaNetworkTitle], now: Date = Date()) -> [Tile] {
        paths(from: titles).sorted { place(of: $0.journey) < place(of: $1.journey) }
            .map { Tile(journey: $0.journey.key, count: $0.stops.count, picture: $0.pictures.first,
                        more: $0.pictures.count > 1 ? Array($0.pictures.dropFirst()) : nil, started: $0.isStarted(at: now)) }
    }

    private static func place(of journey: RemediaJourney) -> Int { all.firstIndex(of: journey) ?? .max }
}
