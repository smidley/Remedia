// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNewTitleCards.swift
//  Remedia
//
//  A small card in the corner when a title is added while the app is open: a notice of new
//  content, like the one the Apple TV app shows in the corner of the screen when a sports event
//  is starting. Which titles have one, and what it says,
//  is `RemediaNewTitleCard`; what it looks like is `RemediaNewTitleCardView`. This says when.
//
//  The look that reads the rows again (`RemediaNewTitlesLook`) tells this what the server holds:
//  as the rows are read, and at each look, a minute apart. The first time a sign-in is heard,
//  each film and TV library the sidebar shows is asked for its newest twenty films and episodes,
//  and none of them is new: what a server holds when the app first hears of it was there before.
//  After that, when the look hears something else than it did, the libraries are asked again,
//  and a title that was not there before is new. Only then is anything more asked: of the shows
//  among the new titles whether he is watching them, and Seerr for what he asked for.
//
//  Each library is asked for its own list. A card is for a title the app lists, so a library
//  the sidebar does not show is not asked. And a season of episodes that lands after a film
//  does not push the film out of what is read: every new film has a card, since films are
//  watched differently from episodes. When a library's twenty are all new there
//  may be more below them: its list is read on, `RemediaNewTitles.lists` lists at most.
//
//  New is told by a title's id, not by its date. A server dates a title by its file (measured on
//  a Jellyfin 12.4.0: a film whose file was a day old stood at place 39 of 78 by date), so a
//  title can come in dated before one that came earlier.
//
//  A server also lists a title before it has read its details: under its folder's name, with no
//  picture and no id (measured on 12.4.0: a quarter of a second into a scan, and whole a third
//  of a second later; a library that fetches its details from the internet has the same steps
//  further apart). A card made then would have the wrong name and no picture, and a title he
//  asked Seerr for is known by its id. So a new title waits until it looks settled
//  (`RemediaNewTitleCard.looksSettled`), for `settle` at most, and while one waits the libraries
//  are read at each hearing. The episodes of a show nobody would say of (the server did not
//  answer, or Seerr did not in time) wait the same way, and the show is asked about once more.
//
//  Nothing is known when the app first hears of a server: at launch, after a sign-in or a switch
//  of profile, and once the app has been in the background. So a card is for what is added
//  while the app is open: a title added while the Apple TV slept is on Home and on Top Shelf
//  when he comes back.
//
//  While a film, an episode or a channel has the screen, or Who's Watching, nothing is asked
//  and what is known stays, so what was added then has its card once a page is back. A card
//  that was found and could not be shown (a film started before its picture had come, or a
//  channel plays in the Guide's corner) waits with the presenter, and has its turn at a hearing
//  with a page on screen.
//
//  The cards can be switched off: the switch is Settings, Appearance, New Title Cards, on unless
//  switched off.
//

import UIKit

@MainActor
final class RemediaNewTitleCards {
    static let shared = RemediaNewTitleCards()

    /// The switch. The Apple TV's, not a user's.
    nonisolated static let settingKey = "remediaNewTitleCards"
    /// When each show last had a new episode that a card stood for, and when each film had its
    /// card, for the user who is watching (`RemediaProfiles.scoped`). A show's id on the server,
    /// a film's marks (`RemediaNewTitleCard.marks`) and times: no title, and nothing a sent log
    /// carries.
    nonisolated static let shownKey = "remediaNewTitleCardsShown"

    static var isSwitchedOn: Bool {
        get { UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: settingKey) }
    }

    var isOn: () -> Bool = { RemediaNewTitleCards.isSwitchedOn }
    /// The film and TV libraries of a server that the sidebar shows: the ones whose titles the
    /// app lists. None until the app has read the server's libraries.
    var libraries: (JellyfinProvider) -> [MediaLibrary] = { RemediaNetworkCatalog.libraries(ServerDataStore.shared.visibleLibraries, of: $0) }
    /// Whether the app is in front, or on its way there.
    var inFront: () -> Bool = { UIApplication.shared.applicationState != .background }
    /// Whether anything may be asked for a card now: the moment a look may be taken. In front,
    /// nobody asked who is watching, and no film, episode or channel on screen.
    var mayShow: () -> Bool = { RemediaNewTitlesLook.shared.mayLook() }
    var now: () -> Date = Date.init
    /// What the user asked Seerr for. With no Seerr, or one in its quiet time, nothing is asked
    /// of it and nothing is his. nil: it was asked, and did not say in time.
    var asked: @MainActor () async -> RemediaNewTitleCard.Asked? = {
        await RemediaNewTitleCards.askedOfSeerr(RemediaSeerrLists.shared.takesSearches ? RemediaSeerr.client : nil)
    }
    /// Shows cards, after any that wait for their turn. Handed none, it gives the ones that
    /// wait their turn.
    var present: ([RemediaNewTitleCard]) -> Void = { RemediaNewTitleCardPresenter.shared.show($0) }
    var clear: () -> Void = { RemediaNewTitleCardPresenter.shared.clear() }
    var shown: () -> [String: Double] = {
        UserDefaults.standard.dictionary(forKey: RemediaProfiles.scoped(RemediaNewTitleCards.shownKey)) as? [String: Double] ?? [:]
    }
    var keep: ([String: Double]) -> Void = { UserDefaults.standard.set($0, forKey: RemediaProfiles.scoped(RemediaNewTitleCards.shownKey)) }
    /// The log's line. Counts only: a card names no title there.
    var note: (String) -> Void = { DiagLog.notice(.servers, $0) }
    /// A hearing that cannot be acted on yet is heard once more, this long after. The read that
    /// follows a film can come while the player is still on its way off, and at launch the look
    /// hears before the app has read the server's libraries.
    var again: Duration = .seconds(3)

    /// What is known of the server of the sign-in that was heard last. Kept while the app is
    /// in front, and nowhere else: ids, dates and the look's stamp, in memory.
    private struct Known {
        /// The titles that are not new: listed when a library was first read, or told of since.
        var seen: Set<String> = []
        /// By library: when the oldest title of its first list was added, if that list was
        /// full. A title dated at or before it was there too, below the list. "" when the list
        /// held everything. A library with none here has not been read yet.
        var floors: [String: String] = [:]
        /// New titles that wait, and when each was first listed: the server had not read their
        /// details, or nobody would say of their show.
        var waiting: [String: Date] = [:]
        /// What the look heard when the libraries were last read.
        var stamp: String
    }

    /// A library's newest titles, as one read found them.
    private nonisolated struct Listed: Sendable {
        let library: String
        let entries: [RemediaNewTitles.Entry]
        /// The new ones among them, and among the lists read on. nil for a library that is read
        /// for the first time: what it holds was there before.
        let fresh: [RemediaNewTitles.Entry]?
        /// Every title of every list read was new: there may be more.
        let full: Bool
    }

    private var known: Known?
    private var whose: String?
    /// The one read of the libraries that is on its way.
    private var asking: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    /// Counted up when what was known is dropped: an answer asked for before is let go.
    private var visit = 0
    private var away: NSObjectProtocol?

    init(center: NotificationCenter = .default) {
        away = center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in
            // UIKit posts this on the main thread.
            MainActor.assumeIsolated { self?.forget() }
        }
    }

    /// Whether the libraries of this sign-in's server have been read, so that what is added
    /// from here on is new.
    func knows(_ server: JellyfinProvider) -> Bool { known != nil && whose == Self.signIn(of: server) }

    /// The sign-in a provider stands for: its server and its user, so two users of one server
    /// are two. The provider itself is no measure: the app makes it anew for the sign-in it has
    /// each time the registry is brought in line (`MediaProviderRegistry.populateFromCurrentAuth`),
    /// which the root view's task does again when a film closes onto Home.
    private static func signIn(of server: JellyfinProvider) -> String { "\(server.id)|\(server.userID)" }

    /// Drops what was known and takes the cards off the screen: when the look drops what it
    /// remembered (`RemediaNewTitlesLook.forgot`: at a switch of profile, and once nobody is
    /// signed in), when the app goes to the background, and when another sign-in is heard.
    func forget() {
        drop()
        whose = nil
        clear()
    }

    /// Drops what was known of the server, and lets go of an answer that is on its way.
    private func drop() {
        visit += 1
        known = nil
        asking?.cancel()
        retry?.cancel()
        (asking, retry) = (nil, nil)
    }

    /// What the server holds now, as the look heard it. The task is the work this starts, if any.
    @discardableResult
    func heard(_ stamp: String, from server: JellyfinProvider) -> Task<Void, Never>? {
        heard(stamp, from: server, askingAgain: true)
    }

    private func heard(_ stamp: String, from server: JellyfinProvider, askingAgain: Bool) -> Task<Void, Never>? {
        retry?.cancel()
        retry = nil
        // A read of the rows that was on its way as the app left can end in the background.
        // Nothing is heard there: it would be a first read, and what is added while the app is
        // away would be new when it is back.
        guard inFront() else { return nil }
        // Another sign-in: nothing of the one before is this one's, and a card on screen was that one's.
        if let whose, whose != Self.signIn(of: server) { forget() }
        whose = Self.signIn(of: server)
        // Switched off, nothing is asked, no card stays or waits, and nothing is known once the
        // cards are switched on: what was added meanwhile is not new then.
        guard isOn() else {
            drop()
            clear()
            return nil
        }
        // The cards that waited for a page have their turn, if one is back.
        present([])
        // One read at a time: what it does not cover is found at the next hearing.
        if let asking { return asking }
        let visit = visit
        let libraries = libraries(server)
        let ready: Bool
        if let known {
            // The look heard nothing else than last time, no title waits, and no library is unread.
            guard stamp != known.stamp || !known.waiting.isEmpty || libraries.contains(where: { known.floors[$0.id] == nil }) else { return nil }
            // A film that plays on is asked nothing until it is over.
            ready = mayShow()
        } else {
            // The first hearing. Whatever has the screen: the rows are being read at this moment
            // anyway. It needs the libraries, which the app may not have read yet.
            ready = !libraries.isEmpty
        }
        guard ready else {
            // Once more, and no oftener.
            guard askingAgain else { return nil }
            let once = Task { [weak self] in
                guard let self, (try? await Task.sleep(for: again)) != nil else { return }
                _ = heard(stamp, from: server, askingAgain: false)
            }
            retry = once
            return once
        }
        return ask { [weak self] in await self?.read(stamp, on: server, in: libraries.map(\.id), visit: visit) }
    }

    private func ask(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let visit = visit
        let task = Task { [weak self] in
            await work()
            guard let self else { return }
            if self.visit == visit { asking = nil }
        }
        asking = task
        return task
    }

    /// Whether an answer is still this sign-in's: nothing was dropped and nobody else signed in
    /// while the server was asked.
    private func isStill(_ visit: Int, of server: JellyfinProvider) -> Bool { self.visit == visit && whose == Self.signIn(of: server) }

    /// Reads each library's newest titles, and settles which of them are new and get a card.
    private func read(_ stamp: String, on server: JellyfinProvider, in libraries: [String], visit: Int) async {
        let before = known
        let lists: [Listed]
        do {
            lists = try await Self.newest(in: libraries, of: server, besides: before?.seen ?? [], after: before?.floors ?? [:])
        } catch {
            // Nothing is settled. A first hearing is a first one again at the next, and what is
            // known otherwise stays: the same titles are new at the next hearing.
            if isStill(visit, of: server) {
                note("New title cards: the server did not say what \(before == nil ? "it holds" : "was added"): \(DiagLog.describe(error))")
            }
            return
        }
        guard isStill(visit, of: server) else { return }
        var known = before ?? Known(stamp: stamp)
        var fresh: [RemediaNewTitles.Entry] = []
        var full = false
        for list in lists {
            guard let new = list.fresh else {
                // A library that is read for the first time: what it holds was there before.
                known.seen.formUnion(list.entries.map(\.item.ref.itemID))
                known.floors[list.library] = list.entries.count >= RemediaNewTitles.listed ? list.entries.last?.created ?? "" : ""
                continue
            }
            fresh += new
            full = full || list.full
        }
        guard before != nil else {
            // The first read: none of it is new, and there is nothing to say of it.
            self.known = known
            return
        }
        // The newest first, whatever library each is in.
        fresh = fresh.enumerated().sorted { $0.element.created != $1.element.created ? $0.element.created > $1.element.created : $0.offset < $1.offset }
            .map(\.element)

        let at = now()
        // A title the server has not read the details of waits for them, `settle` at most.
        var ripe: [MediaItem] = []
        var waiting: [String: Date] = [:]
        for entry in fresh {
            let id = entry.item.ref.itemID
            let since = known.waiting[id] ?? at
            if RemediaNewTitleCard.looksSettled(entry.item) || at.timeIntervalSince(since) >= RemediaNewTitleCard.settle {
                ripe.append(entry.item)
            } else {
                waiting[id] = since
            }
        }
        // A file replaced by a better copy is a new title to the server, and what he watched of
        // it stays his: a title he has played or started is not new to him. And a film that
        // sits in two libraries is one film.
        let unplayed = ripe.filter { !$0.userState.isPlayed && $0.userState.viewOffset <= 0 }
        var added = RemediaNewTitleCard.once(unplayed)
        let stamped = at.timeIntervalSince1970
        var times = shown()
        // A film that had a card lately has no second one. Its copy in another library (Films
        // and 4K Films) most often lands at a later look, and a better copy can follow in hours.
        var again = 0
        added.removeAll { film in
            guard film.kind == .movie, RemediaNewTitleCard.marks(of: film).contains(where: { stamped - (times[$0] ?? -RemediaNewTitleCard.quiet) < RemediaNewTitleCard.quiet })
            else { return false }
            again += 1
            return true
        }
        let shows = RemediaNewTitleCard.shows(in: added)
        // A show that had a card stays quiet while its episodes keep landing.
        var due = shows.filter { stamped - (times[$0.id] ?? -RemediaNewTitleCard.quiet) >= RemediaNewTitleCard.quiet }
        let lately = shows.count - due.count
        // The shows nobody would say of this time.
        var unsaid: Set<String> = []
        if !due.isEmpty {
            let said = try? await server.remediaShows(due.map(\.id))
            guard isStill(visit, of: server) else { return }
            if let said {
                due = due.map { show in
                    var show = show
                    show.itself = said.first { $0.ref.itemID == show.id }
                    return show
                }
            } else {
                unsaid = Set(due.map(\.id))
            }
        }
        // Seerr is asked only when its answer could change a card: a film's says so, and a show
        // he is not watching has one when he asked for it.
        let films = added.filter { $0.kind == .movie }
        let watching = RemediaNewTitleCard.earning(due, asked: nil)
        let open = due.filter { show in show.itself != nil && !watching.contains { $0.id == show.id } }
        var asked: RemediaNewTitleCard.Asked?
        if !films.isEmpty || !open.isEmpty {
            asked = await self.asked()
            if asked == nil { unsaid.formUnion(open.map(\.id)) }
        }
        // A film that started meanwhile has the screen: nothing is settled, so these are found when it is over.
        guard isStill(visit, of: server), mayShow() else { return }
        // The episodes of a show nobody would say of wait, as a title does whose details are not
        // read: the show is asked about at the next hearing, and after `settle` they are let go.
        var held: Set<String> = []
        for show in due where unsaid.contains(show.id) {
            for episode in show.episodes {
                let id = episode.ref.itemID
                let since = known.waiting[id] ?? at
                guard at.timeIntervalSince(since) < RemediaNewTitleCard.settle else { continue }
                waiting[id] = since
                held.insert(id)
            }
        }
        added.removeAll { held.contains($0.ref.itemID) }
        let earning = RemediaNewTitleCard.earning(due, asked: asked)
        let cards = RemediaNewTitleCard.cards(for: added, earning: earning, asked: asked, full: full)

        // A title can land between the look's answer and the lists': it is in a list, so it is
        // known from here on, and the next hearing, which names it, finds nothing new.
        known.seen.formUnion(ripe.map(\.ref.itemID).filter { !held.contains($0) })
        known.waiting = waiting
        known.stamp = stamp
        self.known = known
        for show in shows where !due.contains(where: { $0.id == show.id }) { times[show.id] = stamped }
        for show in earning { times[show.id] = stamped }
        for film in films { for mark in RemediaNewTitleCard.marks(of: film) { times[mark] = stamped } }
        keep(times.filter { stamped - $0.value < RemediaNewTitleCard.quiet })
        let episodes = added.filter { $0.kind == .episode }
        note("New title cards: added \(added.count)\(full ? " or more" : "") (movies \(films.count), "
            + "episodes \(episodes.count) of shows \(Set(episodes.compactMap { $0.grandparentRef?.itemID }).count)); "
            + "shows that earn a card \(earning.count), shows that had one lately \(lately); cards \(cards.count)"
            + (ripe.count > unplayed.count ? "; played or started before \(ripe.count - unplayed.count)" : "")
            + (again > 0 ? "; movies that had one lately \(again)" : "")
            + (waiting.count > held.count ? "; waiting for their details \(waiting.count - held.count)" : "")
            + (held.isEmpty ? "" : "; waiting to hear of their show \(held.count)"))
        if !cards.isEmpty { present(cards) }
    }

    /// Each library's newest titles: one read a library, sent together. One library that does
    /// not answer fails the lot: half an answer would settle a hearing the other half has not
    /// been asked about.
    private nonisolated static func newest(in libraries: [String], of server: JellyfinProvider, besides seen: Set<String>,
                                           after floors: [String: String]) async throws -> [Listed] {
        try await withThrowingTaskGroup(of: (Int, Listed).self) { group in
            for (place, library) in libraries.enumerated() {
                let floor = floors[library]
                group.addTask { (place, try await newest(in: library, of: server, besides: seen, after: floor)) }
            }
            var lists: [(Int, Listed)] = []
            for try await list in group { lists.append(list) }
            return lists.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// One library's newest titles, and the new ones among them. A library with no `floor` is
    /// read for the first time, once. Otherwise, when every title of the list is new there may
    /// be more below it: the list is read on, twenty at a time, until one holds a title that
    /// was there, `RemediaNewTitles.lists` lists at most.
    private nonisolated static func newest(in library: String, of server: JellyfinProvider, besides seen: Set<String>,
                                           after floor: String?) async throws -> Listed {
        let entries = try await server.remediaNewestTitles(in: library)
        guard let floor else { return Listed(library: library, entries: entries, fresh: nil, full: false) }
        var fresh = RemediaNewTitles.fresh(in: entries, besides: seen, after: floor)
        var full = entries.count >= RemediaNewTitles.listed && fresh.count == entries.count
        var read = 1
        while full, read < RemediaNewTitles.lists {
            let more = try await server.remediaNewestTitles(in: library, from: read * RemediaNewTitles.listed)
            let new = RemediaNewTitles.fresh(in: more, besides: seen, after: floor)
            // A title that landed meanwhile pushes one of the list before into this one.
            let had = Set(fresh.map(\.item.ref.itemID))
            fresh += new.filter { !had.contains($0.item.ref.itemID) }
            full = more.count >= RemediaNewTitles.listed && new.count == more.count
            read += 1
        }
        return Listed(library: library, entries: entries, fresh: fresh, full: full)
    }

    /// The user's own requests at `client`'s Seerr. With no Seerr (or one in its quiet time,
    /// which the caller hands in as none) nothing is asked and nothing is his. Seerr has
    /// `patience`, as a card's picture has: a card is in no hurry. Past that, or when it fails,
    /// it has not said: a film's card is its plain one, and a show he may have asked for waits
    /// for the next hearing. A failure here begins no quiet time for Seerr.
    static func askedOfSeerr(_ client: RemediaSeerrClient?, patience: Duration = RemediaNewTitleCard.patience) async -> RemediaNewTitleCard.Asked? {
        guard let client else { return RemediaNewTitleCard.Asked() }
        let asking = Task { try? await client.remediaAsked() }
        return await RemediaSeerrLists.first(asking, before: Task { try? await Task.sleep(for: patience) }) ?? nil
    }
}
