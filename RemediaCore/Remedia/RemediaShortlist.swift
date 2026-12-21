// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaShortlist.swift
//  RemediaCore
//
//  Titles a viewer sets aside to choose between, each profile's own. A film or a show stays on the
//  shortlist until it has been watched, and then leaves by itself.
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

    /// A title the server calls watched already would leave at the next read: it is not set aside until it is
    /// watched no more. One that is on the list is still offered (to take off).
    @MainActor
    static func canAdd(_ item: MediaItem) -> Bool { offers(item) && !item.isWatched }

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

    /// The list after the server's answer for its titles: what was watched leaves, and so does what the
    /// answer does not list. The titles that stay are the server's current copies, in their own order.
    static func reconciled(_ list: [MediaItem], with answer: [MediaItem]) -> [MediaItem] {
        let current = Dictionary(answer.map { ($0.ref, $0) }, uniquingKeysWith: { first, _ in first })
        return list.compactMap { entry in
            guard let fresh = current[entry.ref], !fresh.isWatched else { return nil }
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

    private static func save(_ list: [MediaItem], key: String) {
        if list.isEmpty { defaults.removeObject(forKey: key) }
        else { defaults.set((try? JSONEncoder().encode(list)) ?? Data(), forKey: key) }
        // Home has a bar for the shortlist while it holds a title: it is drawn again.
        NotificationCenter.default.post(name: HomeRowSettings.changedNotification, object: nil)
    }

    static func contains(_ item: MediaItem) -> Bool { contains(item, in: titles()) }

    /// Whether the show with this id is on the list: what an episode or a season of it says.
    static func contains(show ref: MediaItemRef) -> Bool { titles().contains { $0.ref == ref } }

    static func remove(show ref: MediaItemRef) { save(titles().filter { $0.ref != ref }) }

    /// Sets a show aside from an episode or a season of it: the server is asked for the show itself, and it is
    /// added only when it is an unwatched show (`canAdd`) and the sign-in is still the one that asked.
    static func setAside(show ref: MediaItemRef, from server: JellyfinProvider) async {
        let found = try? await server.remediaItems(ids: [ref.itemID]).first { $0.ref == ref }
        guard RemediaGenreStore.signedIn === server, let show = found, canAdd(show) else {
            note("Shortlist: a show was not set aside from an episode or a season (\(found == nil ? "the server did not give it" : "it is watched or not a show"))")
            return
        }
        save(adding(show, to: titles()))
    }

    /// Sets the title aside, or takes it off when it is on the list. Returns whether it is on it now.
    @discardableResult
    static func toggle(_ item: MediaItem) -> Bool {
        let list = titles()
        if contains(item, in: list) {
            save(removing(item, from: list))
            return false
        }
        save(adding(item, to: list))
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
        let kept = reconciled(now.filter { entry in asked.contains { $0.ref == entry.ref } }, with: answer)
            + now.filter { entry in !asked.contains { $0.ref == entry.ref } }
        guard kept != now else { return }
        let watched = answer.filter(\.isWatched).count
        note("Shortlist: the server's answer left \(kept.count) of \(now.count) titles (it listed \(answer.count) of \(asked.count) asked, \(watched) of them watched)")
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
            try await server.remediaItems(ids: ids)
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
    /// server does not list for that user is not in the answer.
    func remediaItems(ids: [String]) async throws -> [MediaItem] {
        let result: JFQueryResult = try await client.get("Items", [
            URLQueryItem(name: "ids", value: ids.joined(separator: ",")), Self.listFields
        ])
        return await map(result.items)
    }
}
