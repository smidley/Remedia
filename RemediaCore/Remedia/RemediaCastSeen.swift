// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// Where the profile watching has seen a person: one other title they watched with that
/// person in it, the one a cast member in focus names beside "Cast & Crew". `item` is the title whose
/// poster shows (an episode's show, for a guest part), `role` the character the credit names.
nonisolated struct RemediaCastSeen: Equatable, Sendable {
    let item: MediaItem
    let title: String
    let role: String?

    /// Shows asked about for the date of their newest watched episode, at most: one request each.
    static let showsAsked = 3
    /// Watched episodes asked for, newest first, of the person's guest parts. Enough that a few of the
    /// page's own show, which never answer, leave one that may.
    static let episodesAsked = 5

    /// Whether a title counts as watched: a film or an episode marked watched, a show with any of its
    /// episodes watched (a Jellyfin server says so by `PlayedPercentage`, and a show has no date of its own).
    static func watched(_ title: JFItem) -> Bool {
        let data = title.userData
        switch title.type {
        case "Movie", "Episode": return data?.played == true
        case "Series": return data?.played == true || (data?.playedPercentage ?? 0) > 0
        default: return false
        }
    }

    /// The watched titles that may answer: never one of `excluding` (the page's title and its show),
    /// nor an episode of a show in it.
    static func candidates(_ titles: [JFItem], excluding: Set<String>) -> [JFItem] {
        titles.filter { title in
            guard let id = title.id, !excluding.contains(id) else { return false }
            if let show = title.seriesId, excluding.contains(show) { return false }
            return watched(title)
        }
    }

    /// The watched shows among the candidates, in the server's order, to be dated by their newest episode.
    static func shows(_ candidates: [JFItem]) -> [String] {
        Array(candidates.filter { $0.type == "Series" }.compactMap(\.id).prefix(showsAsked))
    }

    /// The one to show: a film or a show before an episode the person was a guest in (the more
    /// recognizable viewing), then the newest watch (a show by `showWatches`), undated last, then the
    /// server's order.
    static func pick(_ candidates: [JFItem], showWatches: [String: Date]) -> JFItem? {
        func date(_ title: JFItem) -> Date? {
            title.type == "Series" ? title.id.flatMap { showWatches[$0] }
                : title.userData?.lastPlayedDate.flatMap(JellyfinMediaMapper.parseDate)
        }
        return candidates.enumerated().min { a, b in
            let (ea, eb) = (a.element.type == "Episode", b.element.type == "Episode")
            if ea != eb { return !ea }
            let (da, db) = (date(a.element) ?? .distantPast, date(b.element) ?? .distantPast)
            if da != db { return da > db }
            return a.offset < b.offset
        }?.element
    }

    /// The character the person plays in `title`: only an actor's credit (a guest's too), and only
    /// when it names one.
    static func role(of personID: String, in title: JFItem) -> String? {
        let credit = title.people?.first { $0.id == personID && ["Actor", "GuestStar"].contains($0.type ?? "") }
        guard let role = credit?.role?.trimmingCharacters(in: .whitespacesAndNewlines), !role.isEmpty else { return nil }
        return role
    }
}

extension JellyfinProvider {
    /// Where the user has seen `person`, asked as the user, so the server lists only what this
    /// profile may see. Nil for a person of another server (a title from Seerr), or with no match.
    /// `title` is the page's own title and `show` its show, neither of which ever answers.
    func remediaCastSeen(_ person: MediaPerson, on title: MediaItemRef, show: String?) async throws -> RemediaCastSeen? {
        guard person.providerID == id, title.providerID == id, !person.id.isEmpty else { return nil }
        let user = URLQueryItem(name: "userId", value: userID)
        let excluding = [title.itemID, show].compactMap { $0 }.filter { !$0.isEmpty }
        let asked = [user, URLQueryItem(name: "personIds", value: person.id), URLQueryItem(name: "recursive", value: "true")]
        // The person's films and shows, any credit, with no credits of their own: only the one shown needs them.
        // ponytail: every film and show of the person, unsorted; a server sort that knows a show's last watch would let it be cut short.
        async let films: JFQueryResult = client.get("Items", asked + [
            URLQueryItem(name: "includeItemTypes", value: "Movie,Series"),
            URLQueryItem(name: "excludeItemIds", value: excluding.joined(separator: ",")),
        ])
        // An episode only for a part in it (a guest's), never one the person wrote or directed: the newest few watched.
        async let episodes: JFQueryResult = client.get("Items", asked + [
            URLQueryItem(name: "includeItemTypes", value: "Episode"),
            URLQueryItem(name: "personTypes", value: "Actor,GuestStar"),
            URLQueryItem(name: "isPlayed", value: "true"),
            URLQueryItem(name: "sortBy", value: "DatePlayed"),
            URLQueryItem(name: "sortOrder", value: "Descending"),
            URLQueryItem(name: "limit", value: String(RemediaCastSeen.episodesAsked)),
        ])
        let listed = try await (films.items ?? []) + (episodes.items ?? [])
        let candidates = RemediaCastSeen.candidates(listed, excluding: Set(excluding))
        guard !candidates.isEmpty else { return nil }
        let showWatches = try await withThrowingTaskGroup(of: (String, Date?).self) { group in
            for show in RemediaCastSeen.shows(candidates) {
                group.addTask { (show, try await self.remediaNewestWatch(of: show, user)) }
            }
            var dates: [String: Date] = [:]
            for try await (show, date) in group { dates[show] = date }
            return dates
        }
        try Task.checkCancellation()
        guard let picked = RemediaCastSeen.pick(candidates, showWatches: showWatches), let chosenID = picked.id else { return nil }
        // The title itself, with its credits, for the character.
        let chosen: JFItem = try await client.get("Items/\(chosenID)", [user])
        let role = RemediaCastSeen.role(of: person.id, in: chosen)
        // A guest part shows its show: its name and its poster.
        var shown = chosen
        if chosen.type == "Episode", let show = chosen.seriesId {
            shown = try await client.get("Items/\(show)", [user])
        }
        guard let item = await map([shown]).first else { return nil }
        return RemediaCastSeen(item: item, title: shown.name ?? chosen.name ?? chosenID, role: role)
    }

    /// When the user last watched an episode of `show`.
    private func remediaNewestWatch(of show: String, _ user: URLQueryItem) async throws -> Date? {
        let result: JFQueryResult = try await client.get("Items", [
            user,
            URLQueryItem(name: "parentId", value: show),
            URLQueryItem(name: "recursive", value: "true"),
            URLQueryItem(name: "includeItemTypes", value: "Episode"),
            URLQueryItem(name: "isPlayed", value: "true"),
            URLQueryItem(name: "sortBy", value: "DatePlayed"),
            URLQueryItem(name: "sortOrder", value: "Descending"),
            URLQueryItem(name: "limit", value: "1"),
        ])
        return result.items?.first?.userData?.lastPlayedDate.flatMap(JellyfinMediaMapper.parseDate)
    }
}

extension RemediaCastSeen {
    /// Asks the title's own Jellyfin server, as the profile watching, and gives the answer only while
    /// that sign-in is still the app's: an answer for a profile that has left throws.
    @MainActor
    static func answer(for person: MediaPerson, on title: MediaItem,
                       registry: MediaProviderRegistry = .shared) async throws -> RemediaCastSeen? {
        guard let server = registry.provider(for: title.ref.providerID) as? JellyfinProvider else { return nil }
        let show: String? = switch title.kind {
        case .episode: title.grandparentRef?.itemID
        case .season: title.parentRef?.itemID
        default: nil
        }
        let seen = try await server.remediaCastSeen(person, on: title.ref, show: show)
        guard MediaProviderRegistry.isSameSignIn(server, registry.provider(for: title.ref.providerID)) else {
            throw CancellationError()
        }
        return seen
    }
}
