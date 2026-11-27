// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNetworkProvider.swift
//  Remedia
//
//  What answers the library page for a library that stands for a network. The page asks for
//  its rows, its list and its letters. All three come from one answer: the network's titles,
//  asked of each film and TV library the sidebar shows, so a hidden library adds nothing and
//  the letters cost no request. A title is the server's own item, so its page, its play and
//  its watch state are asked of the server itself and never come through here.
//
//  With Seerr connected the rows are Seerr's: what is popular on the network, what is new and
//  what is rated highest, with the titles the library has as the server's own items. The rows
//  are part of that one answer, so the list never lands before them: with the list first the
//  page stood as a bare list while Seerr was asked, and jumped when the rows came. Seerr's
//  rows have two seconds in all. A visit they are not ready for draws the library's.
//
//  On a visit whose rows are Seerr's, the list holds every title Seerr lists for the network,
//  those the server does not have yet too, which can be requested from there, from A to Z with
//  the library's own among them. Seerr's whole list takes seconds to read for a large network,
//  so the list is made after the rows and the page's list and letters wait for it. The rows do not.
//
//  It answers for the library that stands for Discover too (`RemediaDiscover.swift`): Discover is
//  the same page with other rows and no list. And for one that stands for a genre or for a mood
//  (`RemediaGenreRow.swift`): such a page is a network's with other rows, worked out from a
//  listing of the libraries. And for one that stands for a holiday (`RemediaSeasonRow.swift`): every
//  title of it, as the server lists them for the holiday's section.
//

import Foundation

/// What a network's page is drawn from, kept while the page is open.
@MainActor
final class RemediaNetworkTitles {
    static let shared = RemediaNetworkTitles()

    /// The network's titles, and the rows made of them.
    nonisolated struct Answer: Sendable {
        var titles: [RemediaNetworkTitle]
        var rows: [RemediaNetworkPage.Row] = []
        /// The titles of the page's list, made once for this answer: whoever asks while they are
        /// made waits for the same ones. nil: `titles`.
        var list: Task<[RemediaNetworkTitle], Never>?
    }

    // ponytail: one answer, the last network's. One network's page is open at a time; keep
    // more if two ever are.
    private var kept: (key: String, answer: Answer)?
    /// The page's top picture, from the titles its rows were last made of. Kept apart from the
    /// titles: a watch-state change drops those, and the picture stays until the rows are made again.
    private var top: (key: String, items: [MediaItem])?
    private var asking: [String: Task<Answer, Error>] = [:]
    /// The last order a list was asked for in. A page of the list is a slice of it, so a list is
    /// sorted once for a sort, and not once for each sixty titles the page asks for.
    // ponytail: one order, the last sort's. Going back to a sort sorts again (off the main actor);
    // keep an order for each sort if that shows on a long list.
    private var order: (list: Task<[RemediaNetworkTitle], Never>, sort: SortOption, items: Task<[MediaItem], Never>)?
    private var hearing: NSObjectProtocol?
    /// How many times the profile was switched. Rows asked for before a switch and answered
    /// after it were the user before's: whoever asked compares this, and sets nothing.
    private(set) var switches = 0

    init() {
        // A watch-state change brings a page back for its list and its letters, and only then for
        // its rows. What is kept is from before the change, and so is an answer still on its way:
        // whoever asks first now asks the server, and the others wait on that.
        hearing = NotificationCenter.default.addObserver(forName: .watchStateChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.kept = nil
                self?.asking = [:]
                self?.judgedList = nil   // its titles carry their watch state
            }
        }
    }

    /// A switch of profile: everything kept was the user's before, and so is an answer on its way.
    func forgetAll() {
        switches += 1
        kept = nil
        top = nil
        asking = [:]
        order = nil
        judgedList = nil
    }

    /// A page opened anew starts from nothing: what is kept is from the visit before.
    func forget(_ key: String) {
        if kept?.key == key { kept = nil }
        if top?.key == key { top = nil }
        order = nil
        judgedList = nil
    }

    /// The list being judged, for the order a list was last asked in (`RemediaJudgedList`).
    private var judgedList: (items: [MediaItem], rule: RemediaSeerrLimits.Rule?, list: RemediaJudgedList)?

    /// `items`, judged a batch at a time as pages of it are asked for. The same list under the
    /// same rule keeps what was judged; a list in another order, of other titles or under
    /// another rule starts again (verdicts are kept while the rule is).
    func judged(_ items: [MediaItem], by judge: @escaping @MainActor ([MediaItem]) async -> Void) -> RemediaJudgedList {
        let rule = RemediaSeerrLimits.shared.rule
        if let judgedList, judgedList.rule == rule, judgedList.items.map(\.ref) == items.map(\.ref) { return judgedList.list }
        let list = RemediaJudgedList(items, judge: judge) { item in
            item.ref.providerID != RemediaSeerrRows.providerID
                || RemediaSeerrLimits.shared.mayRequest(item.ref.itemID, isFilm: item.kind == .movie)
        }
        judgedList = (items, rule, list)
        return list
    }

    /// The titles of `answer`'s list in `sort`'s order.
    func listed(_ answer: Answer, by sort: SortOption) async -> [MediaItem] {
        guard let list = answer.list else { return RemediaNetworkPage.listed(answer.titles, by: sort) }
        if let order, order.list == list, order.sort == sort { return await order.items.value }
        let items = Task { await RemediaNetworkProvider.sorted(await list.value, by: sort) }
        order = (list, sort, items)
        return await items.value
    }

    /// The top picture of the page under `key` is of these: the first by `sort` that have a wide
    /// picture, ten at most. A network's are its newest. Whatever the page's rows hold, it shows
    /// titles the library has.
    func show(onTop titles: [RemediaNetworkTitle], of key: String, by sort: SortOption = .addedAtDesc) {
        let first = RemediaNetworkPage.listed(titles, by: sort)
        show(onTop: Array(first.filter(HomeViewController.isHeroCandidate).prefix(10)), of: key)
    }

    /// The top picture of the page under `key` is these, as they come: Discover's, which its own
    /// rule has chosen (`RemediaDiscoverPage.topPicture`).
    func show(onTop items: [MediaItem], of key: String) {
        top = (key, items)
    }

    /// The top picture of `library`'s page, from the store that keeps it: Discover's own, or the
    /// networks'. nil for any other library, and for a page that has not had its rows yet.
    static func onTop(of library: MediaLibrary) -> [MediaItem]? {
        (RemediaDiscoverPage.isDiscover(library) ? RemediaDiscover.kept : shared).topPicture(of: library)
    }

    /// nil for a library that stands for no network, which keeps the page's own choice.
    func topPicture(of library: MediaLibrary) -> [MediaItem]? {
        top?.key == library.settingsKey ? top?.items : nil
    }

    /// Whether the page under `key` has drawn its rows since it was opened. Read off the top
    /// picture, which is set each time the rows are made and outlives a watch-state change.
    func hasDrawn(_ key: String) -> Bool { top?.key == key }

    /// The answer under `key`. `fresh` asks again even when an answer is kept. Whoever asks
    /// while an answer is on its way waits for that one, so a page that asks for its rows, its
    /// list and its letters at once sends its requests once, and gets all three together.
    func answer(of key: String, fresh: Bool, fetch: @escaping @Sendable () async throws -> Answer) async throws -> Answer {
        if let asking = asking[key] { return try await asking.value }
        if !fresh, let kept, kept.key == key { return kept.answer }
        let task = Task { try await fetch() }
        asking[key] = task
        defer { if asking[key] == task { asking[key] = nil } }
        let answer = try await task.value
        // An answer nobody is waiting on any more was asked for before a watch-state change.
        if asking[key] == task { kept = (key, answer) }
        return answer
    }
}

struct RemediaNetworkProvider: MediaProvider {
    let server: JellyfinProvider
    let kept: RemediaNetworkTitles
    /// The libraries the sidebar shows. Throws when the server will not say which it has.
    /// Not named `libraries`: the provider's own `libraries()` is every library of the server.
    let shown: @Sendable () async throws -> [MediaLibrary]
    /// Home's Continue Watching.
    let watching: @Sendable () async -> [MediaItem]
    /// Every library of the servers, the hidden ones too. Unset: the sidebar hides none.
    var everyLibrary: (@Sendable () async -> [MediaLibrary])?
    /// Seerr's lists, for a network and for Discover.
    var seerr = RemediaSeerrLists.shared
    /// The libraries whole, which a genre's page or a mood's is worked out from.
    var listing = RemediaLibraryListing.shared
    /// Where a line about the making of a list of every title is written: the app's log.
    var note: @Sendable (String) -> Void = { DiagLog.notice(.home, $0) }

    nonisolated var id: String { server.id + RemediaNetworkPage.providerSuffix }
    nonisolated var kind: MediaProviderKind { server.kind }
    nonisolated var displayName: String { server.displayName }
    var connectionState: ConnectionState { server.connectionState }

    // MARK: - The network's library

    /// The page's rows. Asked for when the page opens and each time it comes back, so this is
    /// where the server is asked again.
    func hubs(in library: MediaLibrary) async throws -> [MediaHub] {
        if RemediaDiscoverPage.isDiscover(library) { return try await discoverHubs(in: library) }
        let switches = kept.switches
        guard let answer = try await answer(in: library, fresh: true) else { return [] }
        // Another user was entered meanwhile: these rows were asked for as the user before, whose
        // page is gone. Its top picture is not put where the next user's page would read it.
        guard kept.switches == switches else { throw CancellationError() }
        if RemediaSeasonPage.holiday(of: library) != nil {
            // A holiday's top picture is its best rated films, as its section's large card is a film's.
            let films = answer.titles.filter { $0.item.kind == .movie }
            kept.show(onTop: films.isEmpty ? answer.titles : films, of: library.settingsKey, by: .ratingDesc)
        } else {
            kept.show(onTop: answer.titles, of: library.settingsKey)
        }
        return answer.rows.map {
            MediaHub(id: $0.id, providerID: library.providerID, title: $0.title, style: .shelf, items: $0.items)
        }
    }

    /// Continue Watching, then Seerr's rows when they are ready within the page's patience, else
    /// the library's.
    ///
    /// Seerr's rows need two answers: Seerr's lists, and the server saying which of their titles it
    /// has. The second lists every film and series on the server, so on a large library it can be
    /// the slow one. The page does not stand behind Loading for it: the visit draws the library's
    /// rows and keeps them, and what the server said is there for the next visit. A visit that
    /// has drawn Seerr's rows keeps those: back on screen it waits for the server (`inTime`).
    private func rows(of network: RemediaNetwork, titles: [RemediaNetworkTitle], lists: Task<RemediaSeerrLists.Lists?, Never>,
                      within patience: Task<Void, Never>, drawn: Bool, visit: String) async -> [RemediaNetworkPage.Row] {
        let page = self
        // Home's Continue Watching is asked for beside Seerr's rows, not before them.
        async let inProgress = watching()
        let placing = Task { await page.seerrRows(of: network, lists: await lists.value, titles: titles) }
        let seerrs = await inTime(placing, before: patience, drawn: drawn)
        let watched = await inProgress
        guard let seerrs else {
            seerr.leave(visit: visit)
            return RemediaNetworkPage.rows(of: network, titles: titles, watching: watched)
        }
        return [RemediaNetworkPage.continueWatching(of: network, titles: titles, watching: watched)].compactMap { $0 } + seerrs
    }

    /// Seerr's rows as a page takes them. Behind Loading the page waits its patience for them
    /// and no longer. A page that has drawn its rows is on screen: it waits for them, so a server
    /// slow to say what it has takes no row off a page he is looking at.
    func inTime(_ placing: Task<[RemediaNetworkPage.Row]?, Never>, before patience: Task<Void, Never>,
                drawn: Bool) async -> [RemediaNetworkPage.Row]? {
        drawn ? await placing.value : await RemediaSeerrLists.first(placing, before: patience) ?? nil
    }

    /// Popular, New and Top Rated from Seerr. nil when the page draws the library's rows: no
    /// Seerr, no answer in time, nothing listed, or a server that will not say which titles it
    /// has. A title is never offered as missing on a guess.
    private func seerrRows(of network: RemediaNetwork, lists: RemediaSeerrLists.Lists?,
                           titles: [RemediaNetworkTitle]) async -> [RemediaNetworkPage.Row]? {
        guard let lists, let placed = await placed(lists.popular + lists.new + lists.topRated, own: titles.map(\.item)) else { return nil }
        let rows = RemediaSeerrRows.rows(of: network, lists: lists, placed: placed) { lists.pictures?.url($0, size: $1) }
        return rows.isEmpty ? nil : rows
    }

    /// Where each of Seerr's titles stands: his, hidden, or not his. `own` are titles the page
    /// already has from the libraries the sidebar shows. nil when the server will not say which
    /// of the rest it has: a title is never offered as missing on a guess.
    func placed(_ listed: [RemediaSeerrTitle], own: [MediaItem]) async -> [String: RemediaSeerrRows.Placing]? {
        let placed = await Self.placing(listed, own: own, onServer: [], visible: nil)
        // Seerr does not know every title the server has, and the page's own are only some of the
        // server's. So the server is asked for the rest, by id.
        let rest = listed.filter { placed[$0.itemID] == .notHis || placed[$0.itemID] == .hidden }
        guard !rest.isEmpty else { return placed }
        var found: [MediaItem] = []
        // ponytail: the server's own id list (kept ten minutes) is walked once for each run of 150, twenty times
        // for Netflix, off the main actor. Hand it one lookup for the lot if the log's "placed in" time shows it.
        for start in stride(from: 0, to: rest.count, by: Self.askedAtOnce) {
            let run = rest[start..<min(start + Self.askedAtOnce, rest.count)]
            guard let some = try? await server.ownedItems(matching: run.map(RemediaSeerrRows.match), limit: run.count) else { return nil }
            found += some
        }
        var visible: Set<String>?
        // That answer is for the whole server. While a library is hidden, a title it found may sit only there.
        if !found.isEmpty {
            let shown: [MediaLibrary]?
            // When the libraries the sidebar shows cannot be read, whether one is hidden is not known.
            do { shown = try await shownWhileALibraryIsHidden() } catch { return nil }
            if let shown {
                guard let ids = try? await RemediaNetworkCatalog.shownIDs(in: shown, of: server, years: found.compactMap(\.year)) else { return nil }
                visible = ids
            }
        }
        return await Self.placing(listed, own: own, onServer: found, visible: visible)
    }

    /// How many titles the server is asked about at once. It answers with one request that carries
    /// the ids of what it found in its address, and an address has to stay short: 150 ids are 5 KB.
    nonisolated static let askedAtOnce = 150

    // MARK: - Thousands of titles

    // Netflix lists 2,938 titles. Placing them, merging them with the library's own, sorting them
    // and counting their letters is kept off the main actor: an unmarked function here runs on it.

    @concurrent
    static func placing(_ listed: [RemediaSeerrTitle], own: [MediaItem], onServer: [MediaItem],
                        visible: Set<String>?) async -> [String: RemediaSeerrRows.Placing] {
        RemediaSeerrRows.placed(listed, own: own, onServer: onServer, visible: visible)
    }

    @concurrent
    static func merged(own: [RemediaNetworkTitle], listed: [RemediaSeerrTitle], placed: [String: RemediaSeerrRows.Placing],
                       picture: @escaping @Sendable (_ path: String, _ size: String) -> URL?) async -> [RemediaNetworkTitle] {
        RemediaNetworkPage.everything(own: own, listed: listed, placed: placed, picture: picture)
    }

    @concurrent
    static func sorted(_ titles: [RemediaNetworkTitle], by sort: SortOption) async -> [MediaItem] {
        RemediaNetworkPage.listed(titles, by: sort)
    }

    @concurrent
    static func letters(of titles: [RemediaNetworkTitle]) async -> [LibraryFirstCharacter] {
        RemediaNetworkPage.letters(of: titles)
    }

    // MARK: - The list

    /// What became of a list of every title, with what the log is told of it.
    private enum Made: Sendable {
        case all([RemediaNetworkTitle], said: String)
        case own(why: String)
    }

    /// The titles of the page's list. On a visit whose rows are Seerr's they are every title Seerr
    /// lists for the network, each placed by id, with the library's own. On any other visit, and
    /// when Seerr's whole list cannot be read or the server will not say which of its titles it
    /// has, they are the library's own: no title is offered for a request on a guess.
    ///
    /// The list has thirty seconds to be made (`RemediaSeerrLists.listWait`). A Seerr that turns
    /// slow once it has answered the rows could take minutes over a large network, and the
    /// library's own titles would wait with the rest. A visit that falls back keeps to the
    /// library's titles, so a list does not grow under him. A read that is still going is kept
    /// when it ends, and the next visit lists every title.
    ///
    /// How long the read and the placing take on an Apple TV against a real Seerr is not known,
    /// so the log is told: counts and times, and no title.
    private func everything(of network: RemediaNetwork, own: [RemediaNetworkTitle], visit: String) async -> [RemediaNetworkTitle] {
        // A visit whose rows are the library's lists the library's titles, and so does one that fell back
        // before: when a change of watch state makes its list again, it has nothing to wait for or to say.
        guard let lists = await seerr.lists(of: network, visit: visit), !seerr.listsTheLibrarys(visit: visit) else { return own }
        let page = self
        let making = Task { () -> Made in
            let began = Date()
            guard let whole = await page.seerr.everything(of: network, visit: visit) else { return .own(why: "Seerr's whole list was not read") }
            let read = Date()
            guard let placed = await page.placed(whole, own: own.map(\.item)) else {
                return .own(why: "the server did not say which of \(whole.count) titles it has")
            }
            let all = await Self.merged(own: own, listed: whole, placed: placed) { lists.pictures?.url($0, size: $1) }
            return .all(all, said: String(format: "Network list: %d from Seerr in %.1f s, placed in %.1f s, %d listed",
                                          whole.count, read.timeIntervalSince(began), Date().timeIntervalSince(read), all.count))
        }
        let patience = seerr.waitingForAList()
        defer { patience.cancel() }
        let made = await RemediaSeerrLists.first(making, before: patience)
        if case .all(let all, let said)? = made {
            note(said)
            return all
        }
        seerr.leaveList(visit: visit)
        let why = if case .own(let why)? = made { why } else { "not made in \(Int(RemediaSeerrLists.listWait)) s" }
        note("Network list: \(why), so the library's \(own.count) are listed")
        return own
    }

    /// How many of the network's titles, the genre's or the mood's, the library has: the page's top line,
    /// whatever its list holds.
    func own(in library: MediaLibrary) async throws -> Int {
        try await answer(in: library, fresh: false)?.titles.count ?? 0
    }

    /// This server's film and TV libraries the sidebar shows, while it hides one. nil while it
    /// hides none. Throws when the libraries it shows cannot be read.
    private func shownWhileALibraryIsHidden() async throws -> [MediaLibrary]? {
        guard let everyLibrary else { return nil }
        let visible = RemediaNetworkCatalog.libraries(try await shown(), of: server)
        return visible.count < RemediaNetworkCatalog.libraries(await everyLibrary(), of: server).count ? visible : nil
    }

    func items(in library: MediaLibrary, sort: SortOption, page: Page) async throws -> PagedResult<MediaItem> {
        if RemediaDiscoverPage.isDiscover(library) { return try await discoverList(in: library) }
        guard let answer = try await answer(in: library, fresh: false) else { return PagedResult(items: [], total: 0, nextPage: nil) }
        let list = await kept.listed(answer, by: sort)
        // A user whose titles are judged: Seerr's are judged as far as the page asks (`RemediaJudgedList`).
        if Self.judgesSeerrs(list) {
            let seerr = seerr
            return await kept.judged(list) { await seerr.judge($0) }.page(page)
        }
        let items = Array(list.dropFirst(page.offset).prefix(page.limit))
        let next = page.offset + items.count
        return PagedResult(items: items, total: list.count,
                           nextPage: next < list.count ? Page(offset: next, limit: page.limit) : nil)
    }

    func letterCounts(in library: MediaLibrary) async throws -> [LibraryFirstCharacter] {
        guard let answer = try await answer(in: library, fresh: false) else { return [] }
        let titles = await answer.list?.value ?? answer.titles
        // A letter's place is not known until the titles before it are judged: no letters then.
        if Self.judgesSeerrs(titles.map(\.item)) { return [] }
        return await Self.letters(of: titles)
    }

    /// Whether the list holds titles of Seerr's that have to be judged before they are shown.
    private static func judgesSeerrs(_ list: [MediaItem]) -> Bool {
        RemediaSeerrLimits.shared.judges && list.contains { $0.ref.providerID == RemediaSeerrRows.providerID }
    }

    func sortOptions(for kind: MediaLibrary.LibraryKind) -> [LibrarySortOption] { RemediaNetworkPage.sorts }

    /// What the page of `library` is drawn from: a network's answer, a genre's or a mood's
    /// (`RemediaGenreRow.swift`), or a holiday's (`RemediaSeasonRow.swift`). nil for a library that
    /// stands for none of them.
    private func answer(in library: MediaLibrary, fresh: Bool) async throws -> RemediaNetworkTitles.Answer? {
        if let network = RemediaNetworkPage.network(of: library) { return try await answer(of: network, in: library, fresh: fresh) }
        if let way = RemediaWayIn.of(library) { return try await wayAnswer(of: way, in: library, fresh: fresh) }
        if let holiday = RemediaSeasonPage.holiday(of: library) { return try await seasonAnswer(of: holiday, in: library, fresh: fresh) }
        return nil
    }

    /// The network's titles in the libraries the sidebar shows, a title that is in two of them
    /// once, and the rows made of them.
    private func answer(of network: RemediaNetwork, in library: MediaLibrary, fresh: Bool) async throws -> RemediaNetworkTitles.Answer {
        let page = self, visit = library.settingsKey
        return try await kept.answer(of: visit, fresh: fresh) {
            let drawn = await page.kept.hasDrawn(visit)
            // Read first: in the first moment after launch this waits for the libraries to load.
            let asked = RemediaNetworkCatalog.libraries(try await page.shown(), of: page.server)
            // Seerr is asked while the server is, not after it has answered, and the page's patience
            // for Seerr's rows runs from here.
            let lists = Task { await page.seerr.lists(of: network, visit: visit) }
            let patience = await page.seerr.waiting()
            let found = try await RemediaNetworkCatalog.titles(in: asked, of: page.server, from: [network.name] + network.spellings, lean: false)
            let titles = RemediaNetworks.titles(of: network, among: RemediaNetworks.unique(found))
            let rows = await page.rows(of: network, titles: titles, lists: lists, within: patience, drawn: drawn, visit: visit)
            // The list is begun once the rows are made: they settle whether this visit's rows are Seerr's.
            return .init(titles: titles, rows: rows, list: Task { await page.everything(of: network, own: titles, visit: visit) })
        }
    }

    // MARK: - The server's own

    // A network's titles carry the server's id, so nothing asks these of a network's library.
    // They are here because a provider has to have them, and they say what the server says.

    func libraries() async throws -> [MediaLibrary] { try await server.libraries() }
    func children(of itemRef: MediaItemRef) async throws -> [MediaItem] { try await server.children(of: itemRef) }
    func search(_ query: String) async throws -> [MediaItem] { try await server.search(query) }
    func related(for ref: MediaItemRef, kind: MediaKind) async throws -> RelatedContent { try await server.related(for: ref, kind: kind) }
    func allEpisodes(of showRef: MediaItemRef) async throws -> [MediaItem] { try await server.allEpisodes(of: showRef) }
    func fullDetail(for itemRef: MediaItemRef) async throws -> MediaItemDetail { try await server.fullDetail(for: itemRef) }
    func continueWatching(limit: Int) async throws -> [MediaItem] { try await server.continueWatching(limit: limit) }
    func recentlyAdded(limit: Int) async throws -> [MediaItem] { try await server.recentlyAdded(limit: limit) }
    func resolveStream(for itemRef: MediaItemRef, sourceID: String?, maxBitrate: Int?) async throws -> StreamInfo {
        try await server.resolveStream(for: itemRef, sourceID: sourceID, maxBitrate: maxBitrate)
    }
    func progressReporter(for itemRef: MediaItemRef, sourceID: String?, playSessionID: String?) -> any ProgressReporter {
        server.progressReporter(for: itemRef, sourceID: sourceID, playSessionID: playSessionID)
    }
    func setSelectedAudioTrack(_ trackID: String, source sourceID: String, of itemRef: MediaItemRef) async throws {
        try await server.setSelectedAudioTrack(trackID, source: sourceID, of: itemRef)
    }
    func setSelectedSubtitleTrack(_ trackID: String?, source sourceID: String, of itemRef: MediaItemRef) async throws {
        try await server.setSelectedSubtitleTrack(trackID, source: sourceID, of: itemRef)
    }
    func markPlayed(_ itemRef: MediaItemRef) async throws { try await server.markPlayed(itemRef) }
    func markUnplayed(_ itemRef: MediaItemRef) async throws { try await server.markUnplayed(itemRef) }
    func updateProgress(_ itemRef: MediaItemRef, position: TimeInterval) async throws {
        try await server.updateProgress(itemRef, position: position)
    }
}
