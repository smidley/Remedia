// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaShortlist.swift
//  RemediaCore
//
//  Titles a viewer sets aside to choose between, each profile's own. A title stays on the shortlist
//  until it is watched after it was set aside, and then leaves by itself. One that was watched already
//  when it was set aside can be added too: it leaves the next time it is watched.
//
//  What is kept is the title as the server listed it (`MediaItem`, which is `Codable`: its
//  pictures are addresses, never copies), as one record in the settings under a key of the user's
//  own (`RemediaProfiles.scoped`), in the order the titles were set aside. A viewer's shortlist is
//  user data, so it lives in the settings and not in Caches, which tvOS may empty. It is the Apple
//  TV's own: iCloud does not carry it (`SyncCatalog` does not list it), and a sent log's snapshot of
//  the settings skips it, being `Data`.
//
//  Whether a title was watched is the server's word, asked again whenever the servers' rows are
//  read (`RemediaLinks.serversChanged`) and when the page opens (`refresh`). A title the server does
//  not list for whoever is watching leaves too: a profile with limits sees only what the server lists.
//
//  What each title was like when it was set aside is kept beside the list (`Marker`, under `markersKey`):
//  whether it was watched, and the server's last watch of it then. A list saved with no marks reads as
//  it did, and its titles leave when watched.
//

import Foundation

nonisolated enum RemediaShortlist {
    static let key = "remediaShortlist"
    /// The most titles it holds. Each is a few kilobytes in the settings, which tvOS bounds at 500 KB
    /// for the whole app. ponytail: the oldest goes when a thirty-first is set aside; page the list if
    /// anyone ever fills it.
    static let limit = 30

    /// Where a user's list is kept: the first user's under `key`, anyone else's under a key of their own.
    static var keptKey: String { RemediaProfiles.scoped(key) }

    // MARK: - Rules

    /// Only a film or a show: an episode is the show's, and a collection, a playlist and a title the
    /// library lacks (Seerr's) have nothing to watch from here.
    @MainActor
    static func offers(_ item: MediaItem) -> Bool {
        (item.kind == .movie || item.kind == .show) && !item.isMetadataOnly
    }

    /// What a title was like when it was set aside: whether the server called it watched, and the server's last watch
    /// of it (its own clock, so the Apple TV's is no part of the comparison) or, where it has none, the moment it was
    /// set aside. A show has no last watch of its own: it is the newest of its episodes' (`remediaLastWatch`).
    struct Marker: Codable, Equatable {
        var watched: Bool
        var since: Date
    }

    static func marker(for item: MediaItem) -> Marker {
        Marker(watched: item.isWatched, since: item.userState.lastViewedAt ?? Date())
    }

    /// Whether the title has been watched since it was set aside. One that was watched then leaves only once the server
    /// has a later watch of it, so its old watched flag changes nothing; any other leaves when the server calls it
    /// watched. With no mark (a list saved before marks) a watched title leaves.
    static func leaves(_ fresh: MediaItem, marker: Marker?) -> Bool {
        guard let marker, marker.watched else { return fresh.isWatched }
        return (fresh.userState.lastViewedAt ?? .distantPast) > marker.since
    }

    /// The show an episode or a season is of, where a search result for one is set aside as its show: an episode's
    /// own show, a season's parent. nil for anything else, and for one that does not say.
    static func showRef(of item: MediaItem) -> MediaItemRef? {
        let ref: MediaItemRef? = switch item.kind {
        case .episode: item.grandparentRef
        case .season: item.parentRef
        default: nil
        }
        guard let ref, !ref.itemID.isEmpty else { return nil }
        return ref
    }

    /// What a title is known by in every library it sits in: its kind with each TMDB, IMDb or TVDB id.
    private static func marks(_ item: MediaItem) -> Set<String> {
        Set(["tmdb", "imdb", "tvdb"].compactMap { source in
            item.externalIDs?[source].map { "\(item.kind)|\(source)|\($0)" }
        })
    }

    /// The same title: the same item, or its copy in another library (a shared id). A name alone proves nothing.
    private static func same(_ a: MediaItem, _ b: MediaItem) -> Bool {
        a.ref == b.ref || !marks(a).isDisjoint(with: marks(b))
    }

    static func contains(_ item: MediaItem, in list: [MediaItem]) -> Bool {
        list.contains { same($0, item) }
    }

    /// The title at the end of the list, once: a title that is on it already changes nothing.
    static func adding(_ item: MediaItem, to list: [MediaItem]) -> [MediaItem] {
        guard !contains(item, in: list) else { return list }
        return Array((list + [item]).suffix(limit))
    }

    static func removing(_ item: MediaItem, from list: [MediaItem]) -> [MediaItem] {
        list.filter { !same($0, item) }
    }

    /// The list after the server's answer for its titles: what was watched since it was set aside leaves (`leaves`),
    /// and so does what the answer does not list. The titles that stay are the server's current copies, in their own order.
    static func reconciled(_ list: [MediaItem], with answer: [MediaItem], markers: [String: Marker] = [:]) -> [MediaItem] {
        let current = Dictionary(answer.map { ($0.ref, $0) }, uniquingKeysWith: { first, _ in first })
        return list.compactMap { entry in
            guard let fresh = current[entry.ref], !leaves(fresh, marker: markers[entry.ref.itemID]) else { return nil }
            return fresh
        }
    }

    /// "1 hr 15 min left · Ends at 10:00 PM": the pause screen's own line, counted from where Play would
    /// start the title, which is its resume point (`WatchProgressPolicy`) or the beginning. nil when the
    /// runtime is not known. `endTime` formats the clock: a parameter so a test can pin it.
    static func finishLine(for item: MediaItem, now: Date,
                           endTime: ((Date) -> String)? = nil) -> String? {
        guard let runtime = item.runtime, runtime.isFinite, runtime > 0 else { return nil }
        let offset = item.userState.viewOffset
        let from = WatchProgressPolicy.hasResumePoint(offsetSeconds: offset, runtimeSeconds: runtime) ? offset : 0
        if let endTime { return PauseScreenText.timeLine(position: from, duration: runtime, now: now, endTime: endTime) }
        return PauseScreenText.timeLine(position: from, duration: runtime, now: now)
    }
}

// MARK: - What is kept

@MainActor
extension RemediaShortlist {
    /// The settings the list is kept in: the app's own unless a test sets a scratch suite.
    static var defaults: UserDefaults = .standard

    /// Whoever is watching's list.
    static func titles(in defaults: UserDefaults? = nil) -> [MediaItem] {
        titles(in: defaults ?? self.defaults, key: keptKey)
    }

    private static func titles(in defaults: UserDefaults, key: String) -> [MediaItem] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([MediaItem].self, from: data)) ?? []
    }

    static func save(_ list: [MediaItem]) { save(list, key: keptKey) }

    /// Where the marks of the list kept under `key` are.
    static var markersKey: String { markers(for: keptKey) }
    private static func markers(for key: String) -> String { key + ".since" }

    /// The marks of whoever is watching's list, by title id.
    static func markers() -> [String: Marker] { markers(in: defaults, key: keptKey) }

    private static func markers(in defaults: UserDefaults, key: String) -> [String: Marker] {
        guard let data = defaults.data(forKey: markers(for: key)) else { return [:] }
        return (try? JSONDecoder().decode([String: Marker].self, from: data)) ?? [:]
    }

    /// Writes the list, with the marks of the titles just set aside (`marking`). A mark whose title is no longer on the
    /// list goes with it.
    private static func save(_ list: [MediaItem], key: String, marking new: [String: Marker] = [:]) {
        let marks = markers(in: defaults, key: key).merging(new) { _, fresh in fresh }
            .filter { id, _ in list.contains { $0.ref.itemID == id } }
        if marks.isEmpty { defaults.removeObject(forKey: markers(for: key)) }
        else { defaults.set((try? JSONEncoder().encode(marks)) ?? Data(), forKey: markers(for: key)) }
        if list.isEmpty { defaults.removeObject(forKey: key) }
        else { defaults.set((try? JSONEncoder().encode(list)) ?? Data(), forKey: key) }
        // Home has a bar for the shortlist while it holds a title: it is drawn again.
        NotificationCenter.default.post(name: HomeRowSettings.changedNotification, object: nil)
    }

    static func contains(_ item: MediaItem) -> Bool { contains(item, in: titles()) }

    /// Whether the show with this id is on the list: what an episode or a season of it says.
    static func contains(show ref: MediaItemRef) -> Bool { titles().contains { $0.ref == ref } }

    static func remove(show ref: MediaItemRef) { save(titles().filter { $0.ref != ref }) }

    /// Sets a show aside from an episode or a season of it: the server is asked for the show itself, with the date of
    /// its last watch, and it is added when it is a show and the sign-in is still the one that asked.
    static func setAside(show ref: MediaItemRef, from server: JellyfinProvider) async {
        let found = try? await server.remediaItems(ids: [ref.itemID], datingShows: [ref.itemID]).first { $0.ref == ref }
        guard RemediaGenreStore.signedIn === server, let show = found, offers(show) else {
            note("Shortlist: a show was not set aside from an episode or a season (\(found == nil ? "the server did not give it" : "it is not a show"))")
            return
        }
        add(show)
    }

    /// Sets the title aside at the end of the list, with its mark (`marker(for:)`).
    private static func add(_ item: MediaItem) {
        save(adding(item, to: titles()), key: keptKey, marking: [item.ref.itemID: marker(for: item)])
    }

    /// Sets the title aside, or takes it off when it is on the list. Returns whether it is on it now.
    @discardableResult
    static func toggle(_ item: MediaItem) -> Bool {
        let list = titles()
        if contains(item, in: list) {
            save(removing(item, from: list))
            return false
        }
        add(item)
        return true
    }

    /// Asks the server (`fetch`, handed the ids of the list's titles) which of them are watched or gone,
    /// and takes those off. A server that does not answer changes nothing. The list is the one of whoever
    /// was watching when the question was asked: an answer that lands after another sign-in is dropped
    /// (`stillTheSameSignIn`), and what is written goes under the key read at the start.
    static func refresh(stillTheSameSignIn: () -> Bool, fetch: ([String]) async throws -> [MediaItem]) async {
        let key = keptKey
        let asked = titles(in: defaults, key: key)
        guard !asked.isEmpty else { return }
        let answer: [MediaItem]
        do { answer = try await fetch(asked.map(\.ref.itemID)) } catch {
            if !Task.isCancelled { note("Shortlist: the server's answer was not read (\(DiagLog.describe(error))), the list of \(asked.count) stays") }
            return
        }
        guard stillTheSameSignIn(), !Task.isCancelled else { return }
        // Read again: a title may have been set aside while the server was answering.
        let now = titles(in: defaults, key: key)
        let kept = reconciled(now.filter { entry in asked.contains { $0.ref == entry.ref } }, with: answer,
                              markers: markers(in: defaults, key: key))
            + now.filter { entry in !asked.contains { $0.ref == entry.ref } }
        guard kept != now else { return }
        note("Shortlist: the server's answer left \(kept.count) of \(now.count) titles (it listed \(answer.count) of \(asked.count) asked)")
        save(kept, key: key)
    }

    /// Counts only, never a title: Send Log carries it.
    static var note: (String) -> Void = { DiagLog.notice(.home, $0) }
}

@MainActor
extension RemediaShortlist {
    /// `refresh`, asked of this server for the sign-in it is.
    static func refresh(from server: JellyfinProvider) async {
        await refresh(stillTheSameSignIn: { RemediaGenreStore.signedIn === server }) { ids in
            // A show has no watch date of its own: the ones set aside watched are dated from their episodes.
            let watchedWhenAdded = Set(markers().filter(\.value.watched).keys)
            return try await server.remediaItems(ids: ids, datingShows: watchedWhenAdded)
        }
    }

    /// Called whenever the servers' rows are read (`RemediaLinks.serversChanged`): at launch, on a return to the
    /// app, after a title is watched (behind a film the servers wait for the player to close) and at a switch of
    /// profile. An empty list asks nothing.
    static func followTheServer() {
        guard !titles().isEmpty, let server = RemediaGenreStore.signedIn else { return }
        Task { await refresh(from: server) }
    }
}

extension JellyfinProvider {
    /// The server's copies of these titles, with whoever is signed in's watch state: one request. A title the
    /// server does not list for that user is not in the answer. A show in `datingShows` is given the date of its
    /// newest played episode, one small request for each: a series carries none of its own.
    // ponytail: one request after another, as many as the list holds shows set aside watched (thirty at most).
    func remediaItems(ids: [String], datingShows: Set<String> = []) async throws -> [MediaItem] {
        let result: JFQueryResult = try await client.get("Items", [
            URLQueryItem(name: "ids", value: ids.joined(separator: ",")), Self.listFields
        ])
        var items = await map(result.items)
        for index in items.indices where items[index].kind == .show && datingShows.contains(items[index].ref.itemID)
            && items[index].userState.lastViewedAt == nil {
            items[index].userState.lastViewedAt = await remediaLastWatch(ofShow: items[index].ref.itemID)
        }
        return items
    }
}
