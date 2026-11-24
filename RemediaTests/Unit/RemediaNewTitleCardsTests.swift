// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
import UIKit
@testable import Remedia

/// A small card in the corner when a title is added while the app is open, like the one the
/// Apple TV app shows in the corner of the screen when a sports event is starting.
///
/// Which titles: every new film, since films are watched differently, and a new episode only
/// of a show the viewer is watching or asked Seerr for. The cards can be switched on and off in
/// Settings. Several new episodes of one show within a certain time show the card once, so that
/// a whole season of a show arriving does not keep flashing it.
///
/// No test here reaches a network: the Jellyfin server and the Seerr are stand-ins handed to the
/// code under test.
@MainActor
final class RemediaNewTitleCardsTests: XCTestCase {
    private var savedJellyfin: Data?

    override func setUp() async throws {
        try await super.setUp()
        savedJellyfin = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
    }

    override func tearDown() async throws {
        UserDefaults.standard.removeObject(forKey: RemediaNewTitleCards.settingKey)
        UserDefaults.standard.removeObject(forKey: RemediaProfiles.scoped(RemediaNewTitleCards.shownKey))
        if let savedJellyfin {
            UserDefaults.standard.set(savedJellyfin, forKey: JellyfinSession.accountKey)
        } else {
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        }
        try await super.tearDown()
    }

    // MARK: - Stand-ins

    /// A stand-in Jellyfin server that titles are added to. It answers what the app asks of one
    /// for a card: its newest title and how many it holds, a library's newest films and episodes,
    /// and what it says of a show. Each title is dated a second after the one before, unless a
    /// test gives it an older file, and the newest are listed by their dates, as a server lists
    /// them. A title is in the library "lib" unless a test puts it in another.
    private nonisolated final class TitleServer: @unchecked Sendable {
        enum Ask { case newest, list, shows }

        private let lock = NSLock()
        private var titles: [[String: Any]] = []
        private var shows: [String: [String: Any]] = [:]
        private var asked: [(ask: Ask, request: URLRequest)] = []
        private var refused: Set<Ask> = []
        private var held: Set<Ask> = []
        private var added = 0
        private var lands: (() -> Void)?

        static func id(of show: String) -> String { "show-" + show }

        /// A film whose details the server has read: its name, an id and its pictures.
        /// `minutesOld`: its file is that much older than now, and the server dates it by its file.
        @discardableResult
        func film(_ name: String, year: Int = 2026, tmdb: String? = nil, wide: Bool = true, played: Bool = false,
                  started: Bool = false, minutesOld: Int = 0, in library: String = "lib") -> String {
            var ids = ["Imdb": "tt-" + name]
            ids["Tmdb"] = tmdb
            // The same film in another library is another title to the server, with the same ids.
            return add(["Id": "film-" + name + (library == "lib" ? "" : "@" + library), "Name": name, "Type": "Movie",
                        "ProductionYear": year, "Library": library,
                        "ProviderIds": ids, "ImageTags": ["Primary": "p"], "BackdropImageTags": wide ? ["b"] : [],
                        "UserData": ["Played": played, "PlaybackPositionTicks": started ? 6_000_000_000 : 0] as [String: Any]],
                       minutesOld: minutesOld)
        }

        /// A film as a server lists it before it has read its details (measured on 12.4.0): under
        /// its folder's name, with no id and no picture.
        @discardableResult
        func rawFilm(_ folder: String) -> String {
            add(["Id": "film-" + folder, "Name": folder, "Type": "Movie", "ProviderIds": [String: String](),
                 "ImageTags": [String: String](), "BackdropImageTags": [String]()])
        }

        /// `settled` false: its show is one the server has not read the details of, so the
        /// episode names no picture of the show's. `numbered` false: the server has not read the
        /// episode itself (measured on 12.4.0: listed under its file's name, with no season and
        /// no number, a fifth of a second before it has them).
        @discardableResult
        func episode(of show: String, _ season: Int, _ number: Int, played: Bool = false, settled: Bool = true,
                     numbered: Bool = true, in library: String = "lib") -> String {
            var title: [String: Any] = [
                "Id": "\(show)-s\(season)e\(number)", "Name": numbered ? "Chapter \(season).\(number)" : "\(show) S0\(season)E0\(number)",
                "Type": "Episode", "Library": library, "SeriesId": Self.id(of: show), "SeriesName": show,
                "UserData": ["Played": played],
            ]
            if numbered { title.merge(Self.numbers(season, number)) { _, new in new } }
            if settled { title.merge(Self.showsPictures(show)) { _, new in new } }
            return add(title)
        }

        /// What an episode says of itself once the server has read it.
        static func numbers(_ season: Int, _ number: Int) -> [String: Any] {
            ["Name": "Chapter \(season).\(number)", "ParentIndexNumber": season, "IndexNumber": number]
        }

        /// What an episode says of its show's pictures once the server has them.
        static func showsPictures(_ show: String) -> [String: Any] {
            ["ParentBackdropItemId": id(of: show), "ParentBackdropImageTags": ["b"], "SeriesPrimaryImageTag": "p"]
        }

        /// The server has read more of a title: the same title, with what it now says of it.
        func read(_ id: String, _ details: [String: Any]) {
            lock.withLock {
                guard let at = titles.firstIndex(where: { $0["Id"] as? String == id }) else { return }
                titles[at].merge(details) { _, new in new }
            }
        }

        /// A home video: the look counts it, and no card is of one.
        @discardableResult
        func video(_ name: String) -> String {
            add(["Id": "video-" + name, "Name": name, "Type": "Video"])
        }

        /// What the server says of a show: how many of its episodes the user has played, and
        /// the ids Seerr knows it by. A show it is told nothing of, it lists nothing for.
        func show(_ name: String, played: Int, of total: Int = 8, tmdb: String? = nil, tvdb: String? = nil) {
            var ids: [String: String] = [:]
            ids["Tmdb"] = tmdb
            ids["Tvdb"] = tvdb
            lock.withLock {
                shows[Self.id(of: name)] = [
                    "Id": Self.id(of: name), "Name": name, "Type": "Series", "RecursiveItemCount": total,
                    "UserData": ["UnplayedItemCount": total - played], "ProviderIds": ids,
                ]
            }
        }

        func remove(_ id: String) { lock.withLock { titles.removeAll { $0["Id"] as? String == id } } }
        func refuse(_ ask: Ask, _ refuses: Bool = true) { lock.withLock { _ = refuses ? refused.insert(ask).inserted : refused.remove(ask) != nil } }
        func hold(_ ask: Ask) { lock.withLock { _ = held.insert(ask) } }
        func release(_ ask: Ask) { lock.withLock { _ = held.remove(ask) } }

        /// Runs once, as a list is asked for that is read on from the one before: a title can
        /// land while a library's lists are read.
        func whenAListIsReadOn(_ lands: @escaping () -> Void) { lock.withLock { self.lands = lands } }

        func requests(_ ask: Ask) -> [URLRequest] { lock.withLock { asked.filter { $0.ask == ask }.map(\.request) } }
        /// How many times a library's newest titles were read: its first list, not the lists
        /// read on from it.
        func reads(of library: String = "lib") -> Int {
            requests(.list).filter { Self.query(of: $0)["parentId"] == library && Self.query(of: $0)["startIndex"] == "0" }.count
        }
        /// The libraries the list requests named.
        var librariesAsked: Set<String> { Set(requests(.list).compactMap { Self.query(of: $0)["parentId"] }) }
        static func query(of request: URLRequest) -> [String: String] {
            let items = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
            return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        }
        /// The parameters of the last request of a kind.
        func query(_ ask: Ask) -> [String: String] { requests(ask).last.map(Self.query(of:)) ?? [:] }

        private func add(_ title: [String: Any], minutesOld: Int = 0) -> String {
            lock.withLock {
                added += 1
                // Tenths of a second since midnight: noon, and a second on for each title. An
                // older file is dated half a second off, so no two titles share a date.
                let tenths = 12 * 36_000 + added * 10 - (minutesOld > 0 ? minutesOld * 600 + 5 : 0)
                var title = title
                if title["Library"] == nil { title["Library"] = "lib" }
                title["DateCreated"] = String(format: "2026-11-16T%02d:%02d:%02d.%d000000Z",
                                              tenths / 36_000, tenths / 600 % 60, tenths / 10 % 60, tenths % 10)
                titles.append(title)
                return title["Id"] as? String ?? ""
            }
        }

        var transport: JellyfinClient.Transport {
            { [self] request in
                let sent = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let query = Dictionary(sent.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
                let ask: Ask = query["ids"] != nil ? .shows : (query["limit"] == "1" ? .newest : .list)
                lock.withLock { asked.append((ask, request)) }
                if ask == .list, (query["startIndex"] ?? "0") != "0" {
                    let lands: (() -> Void)? = lock.withLock {
                        defer { self.lands = nil }
                        return self.lands
                    }
                    lands?()
                }
                while lock.withLock({ held.contains(ask) }) { try await Task.sleep(for: .milliseconds(5)) }
                let body: [String: Any] = try lock.withLock {
                    if refused.contains(ask) { throw URLError(.cannotConnectToHost) }
                    if let ids = query["ids"] {
                        let found = ids.split(separator: ",").compactMap { shows[String($0)] }
                        return ["Items": found, "TotalRecordCount": found.count]
                    }
                    let kinds = Set((query["includeItemTypes"] ?? "").split(separator: ",").map(String.init))
                    let listed = titles.filter { kinds.contains($0["Type"] as? String ?? "") }
                        .filter { query["parentId"] == nil || $0["Library"] as? String == query["parentId"] }
                        .sorted { ($0["DateCreated"] as? String ?? "") > ($1["DateCreated"] as? String ?? "") }
                    let page = listed.dropFirst(Int(query["startIndex"] ?? "") ?? 0).prefix(Int(query["limit"] ?? "") ?? 100)
                    return ["Items": Array(page), "TotalRecordCount": listed.count]
                }
                return (try JSONSerialization.data(withJSONObject: body),
                        HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
        }
    }

    /// A provider for a sign-in to `server`: each call is a provider of its own, as the app makes
    /// one anew for the sign-in it has. The sign-in is the server and the user.
    private func signIn(to server: TitleServer, as user: String = "user-1") -> JellyfinProvider {
        JellyfinProvider(serverID: "srv", displayName: "NAS", userID: user,
                         client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "tok", transport: server.transport))
    }

    /// The app's cards for one sign-in to a stand-in server, with what they would show, what they
    /// would write to the log, and everything they go by in a test's hands.
    @MainActor
    private final class Watch {
        let server = TitleServer()
        let jellyfin: JellyfinProvider
        let cards: RemediaNewTitleCards
        /// Each card the app would show, in order.
        var shown: [RemediaNewTitleCard] = []
        var lines: [String] = []
        var cleared = 0
        /// What Seerr says the user asked for. Nothing, as with no Seerr, unless a test says
        /// otherwise. nil: Seerr did not say.
        var asked: RemediaNewTitleCard.Asked? = RemediaNewTitleCard.Asked()
        var seerrAsks = 0
        /// Seerr is slow: it says nothing until this is false again.
        var seerrWaits = false
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        var times: [String: Double] = [:]
        /// Whether a page of the app has the screen: no film, no Who's Watching, in front.
        var onScreen = true
        /// How many times the cards asked whether one has.
        var screenAsks = 0
        var on = true
        /// Whether the app is in front, or on its way there.
        var inFront = true
        /// The server's libraries that the sidebar shows. One, which holds everything, unless a
        /// test says otherwise.
        var libraries: [MediaLibrary]
        private var readsAtStart = 0
        /// How many times the library's newest titles were read since the watch started: the
        /// read at the first hearing, which says what is not new, is not counted.
        var finds: Int { server.reads() - readsAtStart }

        func library(_ id: String, _ kind: MediaLibrary.LibraryKind = .mixed) -> MediaLibrary {
            MediaLibrary(id: id, providerID: jellyfin.id, title: id, kind: kind)
        }

        init(center: NotificationCenter = NotificationCenter()) {
            let server = server
            jellyfin = JellyfinProvider(serverID: "srv", displayName: "NAS", userID: "user-1",
                                        client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "tok", transport: server.transport))
            cards = RemediaNewTitleCards(center: center)
            libraries = [MediaLibrary(id: "lib", providerID: jellyfin.id, title: "Library", kind: .mixed)]
            cards.libraries = { [unowned self] _ in libraries }
            cards.inFront = { [unowned self] in inFront }
            cards.isOn = { [unowned self] in on }
            cards.mayShow = { [unowned self] in
                screenAsks += 1
                return onScreen
            }
            cards.now = { [unowned self] in clock }
            cards.asked = { [unowned self] in
                seerrAsks += 1
                while seerrWaits { await Task.yield() }
                return asked
            }
            cards.present = { [unowned self] in shown += $0 }
            cards.clear = { [unowned self] in cleared += 1 }
            cards.shown = { [unowned self] in times }
            cards.keep = { [unowned self] in times = $0 }
            cards.note = { [unowned self] in lines.append($0) }
        }

        /// The look hears what the server holds now, and whatever that starts has ended.
        func hear() async throws {
            let stamp = try await jellyfin.remediaNewestStamp()
            await cards.heard(stamp, from: jellyfin)?.value
        }

        /// A watch that has heard what its server holds: whatever is added from here on is new.
        static func started(_ setUp: (TitleServer) -> Void = { _ in }) async throws -> Watch {
            let watch = Watch()
            watch.server.film("Old Harbor")
            setUp(watch.server)
            try await watch.hear()
            watch.readsAtStart = watch.server.reads()
            return watch
        }
    }

    private func eventually(_ what: String, within seconds: Double = 3, _ holds: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !holds(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(holds(), what)
    }

    // MARK: - What was added

    /// One request reads a library's newest films and episodes, with the pictures a card shows,
    /// the ids Seerr knows a title by, and whether he has played or started each. A home video
    /// is no film, and an episode the server has a record of and no file for is no new episode.
    func test_aLibrarysNewestTwentyFilmsAndEpisodes_areReadInOneRequest_withTheirPictures() async throws {
        let server = TitleServer()
        for number in 1...25 { server.film("Film \(number)", tmdb: "\(number)") }
        server.video("A Day at the Lake")
        server.film("Elsewhere", in: "other")

        let entries = try await signIn(to: server).remediaNewestTitles(in: "lib")

        XCTAssertEqual(server.requests(.list).count, 1, "one request")
        XCTAssertTrue(try XCTUnwrap(server.requests(.list).first?.url).path.hasSuffix("/Items"))
        let query = server.query(.list)
        XCTAssertEqual(query["parentId"], "lib", "the library's own: a title of a library the sidebar does not show is not asked for")
        XCTAssertEqual(query["isMissing"], "false", "an episode with no file is not new")
        XCTAssertEqual(query["startIndex"], "0")
        XCTAssertEqual(query["recursive"], "true")
        XCTAssertEqual(query["includeItemTypes"], "Movie,Episode", "films and episodes: nothing else has a card")
        XCTAssertEqual(query["sortBy"], "DateCreated")
        XCTAssertEqual(query["sortOrder"], "Descending")
        XCTAssertEqual(query["limit"], "20")
        XCTAssertEqual(RemediaNewTitles.listed, 20)
        XCTAssertEqual(Set((query["fields"] ?? "").split(separator: ",").map(String.init)), ["DateCreated", "ProviderIds"])
        XCTAssertEqual(query["enableUserData"], "true", "whether he has played or started it: such a title is not new to him")
        XCTAssertEqual(query["enableTotalRecordCount"], "false", "the library is not counted again")
        XCTAssertNil(query["enableImages"], "a card shows the title's picture")

        XCTAssertEqual(entries.map(\.item.title), (6...25).reversed().map { "Film \($0)" }, "the newest twenty, newest first")
        XCTAssertEqual(entries.first?.created, "2026-11-16T12:00:25.0000000", "each with its date, in a form that sorts")
        XCTAssertEqual(entries.first?.item.externalIDs?["tmdb"], "25")
        XCTAssertNotNil(entries.first?.item.artwork.backdrop)

        let below = try await signIn(to: server).remediaNewestTitles(in: "lib", from: 20)
        XCTAssertEqual(server.query(.list)["startIndex"], "20", "the list is read on from where it ended")
        XCTAssertEqual(below.map(\.item.title), (1...5).reversed().map { "Film \($0)" })
    }

    /// A Jellyfin server leaves the zeros off the end of a second's fraction (measured on 12.4.0:
    /// dates of 25 to 28 characters in one list). As text a short date sorts after a longer one
    /// of the same second, whichever came first. So a date is compared in a form of one length.
    func test_aDateTheServerWritesShort_sortsAsTheMomentItIs() async throws {
        let short = "2026-11-16T17:24:36.4Z", long = "2026-11-16T17:24:36.40001Z"
        XCTAssertGreaterThan(short, long, "premise: as the server writes them, the earlier one sorts last")
        XCTAssertLessThan(RemediaNewTitles.sortable(short), RemediaNewTitles.sortable(long))
        XCTAssertEqual(RemediaNewTitles.sortable("2026-11-16T17:24:36.45412Z"), "2026-11-16T17:24:36.4541200")
        XCTAssertEqual(RemediaNewTitles.sortable("2026-11-16T17:24:36.4541200Z"), "2026-11-16T17:24:36.4541200", "one moment, one text")
        XCTAssertEqual(RemediaNewTitles.sortable("2026-11-16T17:24:36Z"), "2026-11-16T17:24:36.0000000", "a whole second")
        XCTAssertEqual(RemediaNewTitles.sortable(""), "", "no date is no date")

        let server = TitleServer()
        let film = server.film("Low Tide")
        server.read(film, ["DateCreated": "2026-11-16T17:24:36.5Z"])
        let entries = try await signIn(to: server).remediaNewestTitles(in: "lib")
        XCTAssertEqual(entries.first?.created, "2026-11-16T17:24:36.5000000", "a title's date is kept in that form")
    }

    /// New is what the server lists that it did not list before, whatever its date. A server
    /// dates a title by its file (measured on 12.4.0), so a title can come in dated before the
    /// newest. A title dated at or before the oldest of a full first list is another matter: it
    /// was there all along, below the list.
    func test_whatIsNew_isWhatWasNotListedBefore_whateverItsDate_unlessItWasThereBelowTheList() async throws {
        let server = TitleServer()
        for number in 1...3 { server.film("Film \(number)") }
        let jellyfin = signIn(to: server)
        let first = try await jellyfin.remediaNewestTitles(in: "lib")
        let seen = Set(first.map(\.item.ref.itemID))
        XCTAssertEqual(RemediaNewTitles.fresh(in: first, besides: seen, after: "").count, 0, "what was listed before is not new")

        let late = server.film("Low Tide")
        let old = server.film("Old File", minutesOld: 30)
        let listed = try await jellyfin.remediaNewestTitles(in: "lib")

        XCTAssertEqual(listed.last?.item.title, "Old File", "premise: the server lists it by its file's date, last")
        XCTAssertEqual(RemediaNewTitles.fresh(in: listed, besides: seen, after: "").map(\.item.ref.itemID), [late, old])
        let oldest = try XCTUnwrap(first.last?.created)
        XCTAssertEqual(RemediaNewTitles.fresh(in: listed, besides: seen, after: oldest).map(\.item.ref.itemID), [late],
                       "dated before the first list's oldest: it was there, below the list")
    }

    // MARK: - Which titles get a card

    /// Nothing is known when the app first hears of a server: at launch, on coming back to the
    /// front, after a switch of profile. Its newest titles are read then, once, and none of
    /// them is new.
    func test_whenTheAppFirstHears_theServersNewestTitlesAreReadOnce_andNoneOfThemIsNew() async throws {
        let watch = Watch()
        for number in 1...3 { watch.server.film("Film \(number)") }
        XCTAssertFalse(watch.cards.knows(watch.jellyfin))

        try await watch.hear()

        XCTAssertEqual(watch.shown, [])
        XCTAssertEqual(watch.server.requests(.list).count, 1, "one read of the newest titles")
        XCTAssertEqual(watch.server.requests(.shows).count, 0)
        XCTAssertEqual(watch.seerrAsks, 0)
        XCTAssertEqual(watch.lines, [], "and nothing to say of it")
        XCTAssertTrue(watch.cards.knows(watch.jellyfin))

        try await watch.hear()
        XCTAssertEqual(watch.shown, [], "and a second hearing with nothing added is the same")
        XCTAssertEqual(watch.server.requests(.list).count, 1, "with nothing more read")
    }

    /// Each film and TV library the sidebar shows is asked for its own newest titles, and a
    /// library it does not show is not asked: a card is for a title the app lists. A title added
    /// to such a library moves what the look hears, and has no card.
    func test_eachLibraryTheSidebarShows_isAskedForItsOwnNewest_andATitleOfALibraryItDoesNotShow_hasNoCard() async throws {
        let watch = Watch()
        watch.libraries = [watch.library("films", .movies), watch.library("shows", .shows)]
        watch.server.film("Old Harbor", in: "films")
        watch.server.film("Kept Apart", in: "hidden")
        watch.server.show("Pine Hollow", played: 3)
        watch.server.episode(of: "Pine Hollow", 1, 1, in: "shows")

        try await watch.hear()
        XCTAssertEqual(watch.server.librariesAsked, ["films", "shows"], "one read a library, and none of the library that is not shown")
        XCTAssertEqual(watch.server.requests(.list).count, 2)

        watch.server.film("Out of Sight", in: "hidden")
        try await watch.hear()
        XCTAssertEqual(watch.server.reads(of: "films"), 2, "premise: the look heard a change, and the libraries were read")
        XCTAssertEqual(watch.shown, [], "a film of a library the sidebar does not show")
        XCTAssertEqual(watch.server.librariesAsked, ["films", "shows"])

        watch.server.film("Low Tide", in: "films")
        watch.server.episode(of: "Pine Hollow", 1, 2, in: "shows")
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Pine Hollow", "Low Tide"], "the newest first, whatever library each is in")
    }

    /// Every new film has a card. A film library is asked for
    /// its own newest, so a season of episodes that lands after a film does not push the film
    /// out of what the app reads: with one list for the whole server it would have.
    func test_aFilm_behindASeasonOfNewEpisodes_hasItsCard() async throws {
        let watch = Watch()
        watch.libraries = [watch.library("films", .movies), watch.library("shows", .shows)]
        watch.server.film("Old Harbor", in: "films")
        watch.server.show("Outpost Nine", played: 0)
        try await watch.hear()

        watch.server.film("Low Tide", in: "films")
        for number in 1...22 { watch.server.episode(of: "Outpost Nine", 1, number, in: "shows") }
        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])
    }

    /// When a library's twenty newest are all new, there may be more below them: its list is
    /// read on, twenty at a time, until one holds a title that was there. So a new episode of a
    /// show he is watching has its card though a season of another show landed after it.
    func test_whenALibrarysTwentyNewestAreAllNew_itsListIsReadOn_untilATitleThatWasThere() async throws {
        let watch = try await Watch.started { server in
            server.show("Pine Hollow", played: 3)
            server.show("Outpost Nine", played: 0)
        }
        watch.server.episode(of: "Pine Hollow", 1, 8)
        for number in 1...22 { watch.server.episode(of: "Outpost Nine", 1, number) }

        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.name), ["Pine Hollow"])
        XCTAssertEqual(watch.shown.first?.line, "New episode · S1, E8")
        XCTAssertEqual(watch.server.requests(.list).suffix(2).map { TitleServer.query(of: $0)["startIndex"] }, ["0", "20"],
                       "the twenty newest, and the twenty below them, which held a title that was there")
        XCTAssertEqual(watch.lines.last, "New title cards: added 23 (movies 0, episodes 23 of shows 2); shows that earn a card 1, "
            + "shows that had one lately 0; cards 1")
    }

    /// A list is read on only while every title read is new. A library of many titles is read
    /// once for one new film, and twice for twenty-five, which the card then counts: the second
    /// list held titles that were there, so all of the new ones were seen.
    func test_aLibrarysListIsReadOn_onlyWhileEveryTitleReadIsNew() async throws {
        let watch = try await Watch.started { server in
            for number in 1...45 { server.film("Shelf \(number)") }
        }
        var before = watch.server.requests(.list).count
        watch.server.film("Low Tide")
        try await watch.hear()
        XCTAssertEqual(watch.server.requests(.list).count - before, 1, "one new film: its list held titles that were there")
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])

        before = watch.server.requests(.list).count
        for number in 1...25 { watch.server.film("Film \(number)") }
        try await watch.hear()
        XCTAssertEqual(watch.server.requests(.list).count - before, 2, "twenty-five: the second list held titles that were there")
        XCTAssertEqual(watch.shown.last?.name, "25 new movies", "and so every new one was seen: the card counts them")
        XCTAssertTrue(try XCTUnwrap(watch.lines.last).hasPrefix("New title cards: added 25 (movies 25, "), "\(watch.lines)")
    }

    /// A title that lands while a library's lists are read pushes the last title of one list
    /// into the next. That title is read twice, and counted once.
    func test_aTitleThatLandsWhileTheListsAreRead_makesNoTitleCountTwice() async throws {
        let watch = try await Watch.started { $0.show("Pine Hollow", played: 3) }
        for number in 1...25 { watch.server.episode(of: "Pine Hollow", 3, number) }
        watch.server.whenAListIsReadOn { [server = watch.server] in server.episode(of: "Pine Hollow", 3, 26) }

        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.line), ["25 new episodes"], "the twenty-sixth landed after the newest twenty were read")
    }

    /// A library that the sidebar shows later (one switched on in Settings, or one the app had
    /// not loaded) is read once first: what it holds then was there before, and is not new.
    func test_aLibraryThatIsShownLater_isReadOnceFirst_andWhatItHoldsIsNotNew() async throws {
        let watch = try await Watch.started { $0.film("Kept Apart", in: "more") }

        watch.libraries.append(watch.library("more", .movies))
        try await watch.hear()
        XCTAssertEqual(watch.server.reads(of: "more"), 1, "read though the look heard nothing new")
        XCTAssertEqual(watch.shown, [], "what it held was there before")
        try await watch.hear()
        XCTAssertEqual(watch.server.reads(of: "more"), 1, "and once")

        watch.server.film("Low Tide", in: "more")
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"], "what is added to it from then on is new")
    }

    /// At launch the look hears before the app has read the server's libraries. Nothing can be
    /// read then, so the app asks itself once more, shortly after: the first read is not left
    /// for the first look, a minute on.
    func test_whenTheAppHasNotReadTheServersLibrariesYet_theFirstReadIsAskedForOnceMore_shortlyAfter() async throws {
        let watch = Watch()
        watch.cards.again = .milliseconds(200)
        watch.server.film("Old Harbor")
        let libraries = watch.libraries
        watch.libraries = []

        watch.cards.heard(try await watch.jellyfin.remediaNewestStamp(), from: watch.jellyfin)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(watch.server.requests(.list).count, 0, "no library to ask")
        XCTAssertFalse(watch.cards.knows(watch.jellyfin), "and nothing is known yet")

        watch.libraries = libraries
        await eventually("the first read is taken with no other hearing") { watch.cards.knows(watch.jellyfin) }
        XCTAssertEqual(watch.shown, [])
        watch.server.film("Low Tide")
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])
    }

    /// The first read is taken whatever is on screen: the rows are being read at that moment
    /// anyway. So when a film that was starting then is over, what was added during it is new.
    func test_theFirstRead_isTakenThoughAFilmHasTheScreen() async throws {
        let watch = Watch()
        watch.server.film("Old Harbor")
        watch.onScreen = false

        try await watch.hear()

        XCTAssertEqual(watch.server.requests(.list).count, 1)
        watch.server.film("Low Tide")
        watch.onScreen = true
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])
    }

    /// A server that does not say what it holds at the first hearing is asked again at the next.
    func test_aServerThatDoesNotSayWhatItHolds_atTheFirstHearing_isAskedAgainAtTheNext() async throws {
        let watch = Watch()
        watch.server.film("Old Harbor")
        watch.server.refuse(.list)
        let stamp = try await watch.jellyfin.remediaNewestStamp()
        await watch.cards.heard(stamp, from: watch.jellyfin)?.value
        XCTAssertFalse(watch.cards.knows(watch.jellyfin))
        XCTAssertEqual(watch.lines.count, 1)
        XCTAssertTrue(try XCTUnwrap(watch.lines.first).hasPrefix("New title cards: the server did not say what it holds: "), "\(watch.lines)")

        watch.server.refuse(.list, false)
        await watch.cards.heard(stamp, from: watch.jellyfin)?.value
        XCTAssertTrue(watch.cards.knows(watch.jellyfin))
        XCTAssertEqual(watch.shown, [], "and what it holds then is not new")
    }

    /// Films are watched differently from shows, so every new film has a card, every time: its
    /// name, that it is a film and its year, and its wide picture.
    func test_everyNewMovie_getsACard_ofItsName_itsYear_andItsWidePicture() async throws {
        let watch = try await Watch.started()
        watch.server.film("Low Tide", year: 2024)

        try await watch.hear()

        XCTAssertEqual(watch.shown.count, 1)
        let card = try XCTUnwrap(watch.shown.first)
        XCTAssertEqual(card.kind, .film)
        XCTAssertEqual(card.name, "Low Tide")
        XCTAssertEqual(card.line, "Movie · 2024")
        XCTAssertTrue(try XCTUnwrap(card.picture).absoluteString.contains("film-Low%20Tide/Images/Backdrop"), "\(String(describing: card.picture))")
        XCTAssertEqual(watch.finds, 1, "one request for what was added")
        XCTAssertEqual(watch.server.requests(.shows).count, 0, "no show is asked about for a film")

        try await watch.hear()
        XCTAssertEqual(watch.shown.count, 1, "and it has its card once")
        XCTAssertEqual(watch.finds, 1)
    }

    /// A server dates a title by its file, not by when it found it (measured on 12.4.0: a film
    /// whose file was a day old stood at place 39 of 78 by date). A film that comes in dated
    /// before the server's newest is as new as any other: its card comes.
    func test_aFilmTheServerDatesBeforeItsNewest_hasItsCard() async throws {
        let watch = try await Watch.started()
        watch.server.film("Low Tide")
        try await watch.hear()
        watch.server.film("Yesterdays File", minutesOld: 30)

        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide", "Yesterdays File"])
    }

    /// A title from below the list comes into it when a newer one is taken away. It was there
    /// when the app first heard, dated before everything the list held then: it is not new.
    func test_aTitleThatComesIntoTheList_whenANewerOneIsTakenAway_isNotNew() async throws {
        var films: [String] = []
        let watch = try await Watch.started { server in
            films = (1...25).map { server.film("Film \($0)") }
        }

        watch.server.remove(films[24])
        try await watch.hear()

        XCTAssertEqual(watch.finds, 1, "premise: the newest titles were read again")
        XCTAssertEqual(watch.shown, [], "Film 5 was there all along, below the list")
        watch.server.film("Low Tide")
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"], "and a film added then is new")
    }

    /// A film with no wide picture shows its poster.
    func test_aFilmWithNoWidePicture_showsItsPoster() async throws {
        let watch = try await Watch.started()
        watch.server.film("Low Tide", wide: false)

        try await watch.hear()

        XCTAssertTrue(try XCTUnwrap(watch.shown.first?.picture).absoluteString.contains("Images/Primary"))
    }

    /// Episodes have a card only where the show is the viewer's own: a card for a new episode of
    /// a show he is watching, and none for an episode of a show he is not. The server is asked
    /// about the shows in one request: he is watching a show once he has played an episode of it.
    func test_aNewEpisode_ofAShowHeIsWatching_getsACard_andOneOfAShowHeIsNot_getsNone() async throws {
        let watch = try await Watch.started { server in
            server.show("Pine Hollow", played: 3)
            server.show("Outpost Nine", played: 0)
        }
        watch.server.episode(of: "Outpost Nine", 1, 5)
        watch.server.episode(of: "Pine Hollow", 1, 8)

        try await watch.hear()

        XCTAssertEqual(watch.shown.count, 1, "\(watch.shown)")
        let card = try XCTUnwrap(watch.shown.first)
        XCTAssertEqual(card.kind, .show("show-Pine Hollow"))
        XCTAssertEqual(card.name, "Pine Hollow", "the card is the show's")
        XCTAssertEqual(card.line, "New episode · S1, E8")
        XCTAssertTrue(try XCTUnwrap(card.picture).absoluteString.contains("show-Pine%20Hollow/Images/Backdrop"),
                      "with the show's wide picture: \(String(describing: card.picture))")

        XCTAssertEqual(watch.server.requests(.shows).count, 1, "one request for both shows")
        let query = watch.server.query(.shows)
        XCTAssertEqual(Set((query["ids"] ?? "").split(separator: ",").map(String.init)), ["show-Pine Hollow", "show-Outpost Nine"])
        XCTAssertEqual(query["enableUserData"], "true", "whether he has played an episode")
        XCTAssertEqual(query["enableImages"], "false")
        XCTAssertEqual(Set((query["fields"] ?? "").split(separator: ",").map(String.init)), ["ProviderIds", "RecursiveItemCount"])

        try await watch.hear()
        XCTAssertEqual(watch.finds, 1, "with no Seerr the show he is not watching is settled: nothing waits for an answer")
    }

    /// A show the server says nothing of is not one he is watching.
    func test_aShowTheServerSaysNothingOf_getsNoCard() async throws {
        let watch = try await Watch.started()
        watch.server.episode(of: "Pine Hollow", 1, 8)

        try await watch.hear()

        XCTAssertEqual(watch.shown, [])
    }

    /// Several new episodes of one show within a certain time show the card once. Episodes that
    /// land together are one card.
    func test_severalNewEpisodesOfOneShow_areOneCard_thatCountsThem() async throws {
        let watch = try await Watch.started { $0.show("Pine Hollow", played: 3) }
        for number in 5...7 { watch.server.episode(of: "Pine Hollow", 1, number) }

        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.name), ["Pine Hollow"])
        XCTAssertEqual(watch.shown.first?.line, "3 new episodes")
    }

    /// The card does not keep flashing while a whole season of a show arrives. A show
    /// that had a card has no other while its episodes keep landing: only after twelve hours
    /// with no new episode of it. Nothing is asked about a show that is in that quiet time.
    func test_aShowThatHadACard_getsNoOther_untilTwelveHoursHavePassedWithNoNewEpisodeOfIt() async throws {
        XCTAssertEqual(RemediaNewTitleCard.quiet, 12 * 60 * 60)
        let watch = try await Watch.started { $0.show("Pine Hollow", played: 3) }
        watch.server.episode(of: "Pine Hollow", 2, 1)
        try await watch.hear()
        XCTAssertEqual(watch.shown.count, 1, "the first of the season has its card")

        watch.clock += 3600
        watch.server.episode(of: "Pine Hollow", 2, 2)
        try await watch.hear()
        XCTAssertEqual(watch.shown.count, 1, "an hour on: no second card")
        XCTAssertEqual(watch.server.requests(.shows).count, 1, "and the server is not asked about the show again")

        watch.clock += 11.5 * 3600
        watch.server.episode(of: "Pine Hollow", 2, 3)
        try await watch.hear()
        XCTAssertEqual(watch.shown.count, 1, "twelve and a half hours after the card, but under twelve after the last episode: none")

        watch.clock += 12 * 3600
        watch.server.episode(of: "Pine Hollow", 2, 4)
        try await watch.hear()
        XCTAssertEqual(watch.shown.count, 2, "twelve hours with no new episode: the next one has a card")
    }

    /// The quiet time is the show's: a film has its card every time, and so has another show.
    func test_aShowsQuietTime_holdsBackNoFilm_andNoOtherShow() async throws {
        let watch = try await Watch.started { server in
            server.show("Pine Hollow", played: 3)
            server.show("Harbor Lights", played: 1)
        }
        watch.server.episode(of: "Pine Hollow", 2, 1)
        try await watch.hear()

        watch.server.episode(of: "Pine Hollow", 2, 2)
        watch.server.episode(of: "Harbor Lights", 3, 1)
        watch.server.film("Low Tide")
        watch.server.film("High Water")
        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.name), ["Pine Hollow", "High Water", "Low Tide", "Harbor Lights"], "newest first")
    }

    /// A film or a show he asked Seerr for is the viewer's own too. A film has its card
    /// anyway, and the card of one he asked for says so.
    func test_aFilmHeAskedSeerrFor_saysSo() async throws {
        let watch = try await Watch.started()
        watch.asked = RemediaNewTitleCard.Asked(films: ["603"], shows: [], showsByTVDB: [])
        watch.server.film("Low Tide", tmdb: "603")
        watch.server.film("High Water", tmdb: "604")

        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.line), ["Movie · 2026", "You asked for it"])
    }

    /// A show he asked for has a card when its episodes arrive, though he has watched none of it.
    /// Seerr and the Jellyfin server know a show by its TMDB id, and by its TVDB id.
    func test_aShowHeAskedSeerrFor_getsACard_thoughHeHasWatchedNoneOfIt() async throws {
        let watch = try await Watch.started { server in
            server.show("Outpost Nine", played: 0, tmdb: "1399")
            server.show("Tiny Giants", played: 0, tvdb: "81189")
            server.show("Harbor Lights", played: 0, tmdb: "777")
        }
        watch.asked = RemediaNewTitleCard.Asked(films: ["1399", "777"], shows: ["1399"], showsByTVDB: ["81189"])
        watch.server.episode(of: "Harbor Lights", 1, 1)
        watch.server.episode(of: "Tiny Giants", 1, 1)
        watch.server.episode(of: "Outpost Nine", 1, 1)

        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.name), ["Outpost Nine", "Tiny Giants"],
                       "by TMDB id and by TVDB id; a film's id is no show's")
    }

    /// Seerr is asked only when its answer could change a card: for a film, whose card says so,
    /// and for a show he is not watching. With no Seerr, or one that does not say, a film still
    /// has its card.
    func test_seerrIsAsked_onlyWhenItsAnswerCouldChangeACard() async throws {
        let watch = try await Watch.started { $0.show("Pine Hollow", played: 3) }
        watch.server.episode(of: "Pine Hollow", 1, 8)
        try await watch.hear()
        XCTAssertEqual(watch.seerrAsks, 0, "he is watching the show: Seerr has nothing to add")

        watch.server.film("Low Tide", tmdb: "603")
        try await watch.hear()
        XCTAssertEqual(watch.seerrAsks, 1)
        XCTAssertEqual(watch.shown.last?.line, "Movie · 2026", "he did not ask for it: the film's card is its plain one")

        watch.asked = nil
        watch.server.film("High Water", tmdb: "604")
        try await watch.hear()
        XCTAssertEqual(watch.shown.last?.name, "High Water", "Seerr did not say: a film's card comes all the same, as its plain one")
        try await watch.hear()
        XCTAssertEqual(watch.finds, 3, "and a film waits for nobody")
    }

    /// Fewer choices on screen: more than three cards at once are one card that counts them and
    /// says where they are.
    func test_moreThanThreeCardsAtOnce_areOneCard_thatCountsThem() async throws {
        XCTAssertEqual(RemediaNewTitleCard.most, 3)
        let watch = try await Watch.started { $0.show("Pine Hollow", played: 3) }
        for number in 1...3 { watch.server.film("Film \(number)") }
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Film 3", "Film 2", "Film 1"], "three are three cards")

        for number in 4...7 { watch.server.film("Film \(number)") }
        try await watch.hear()
        XCTAssertEqual(watch.shown.count, 4)
        let films = try XCTUnwrap(watch.shown.last)
        XCTAssertEqual(films.kind, .several)
        XCTAssertEqual(films.name, "4 new movies")
        XCTAssertEqual(films.line, "In Recently Added")
        XCTAssertNotNil(films.picture, "with the newest one's picture")

        for number in 8...10 { watch.server.film("Film \(number)") }
        watch.server.episode(of: "Pine Hollow", 1, 8)
        try await watch.hear()
        XCTAssertEqual(watch.shown.last?.name, "4 new titles", "films and a show together are titles")
        XCTAssertEqual(watch.times["show-Pine Hollow"], watch.clock.timeIntervalSince1970, "and the show's quiet time has begun")
    }

    /// A library's list is read on for five lists at most, a hundred titles. When more than that
    /// was added the app has not seen all of it: no card gives a number it cannot know.
    func test_whenMoreWasAddedThanTheListsReadHold_noCardGivesANumber() async throws {
        XCTAssertEqual(RemediaNewTitles.lists, 5)
        let watch = try await Watch.started { $0.show("Pine Hollow", played: 3) }
        for number in 1...25 { watch.server.film("Film \(number)") }
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["25 new movies"], "more than one list holds, and all of them seen")

        let before = watch.server.requests(.list).count
        for number in 1...101 { watch.server.film("More \(number)") }
        try await watch.hear()
        XCTAssertEqual(watch.shown.last?.name, "New movies")
        XCTAssertEqual(watch.server.requests(.list).count - before, 5, "five lists, and no further")
        XCTAssertTrue(try XCTUnwrap(watch.lines.last).hasPrefix("New title cards: added 100 or more (movies 100, "), "\(watch.lines)")
    }

    /// A show's card counts its new episodes, and gives no number when there may be more.
    func test_aShowWithMoreNewEpisodesThanTheListsReadHold_saysNewEpisodes() async throws {
        let watch = try await Watch.started { $0.show("Pine Hollow", played: 3) }
        for number in 1...22 { watch.server.episode(of: "Pine Hollow", 3, number) }
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Pine Hollow"])
        XCTAssertEqual(watch.shown.last?.line, "22 new episodes")

        watch.clock += 13 * 3600
        for number in 1...101 { watch.server.episode(of: "Pine Hollow", 4, number) }
        try await watch.hear()
        XCTAssertEqual(watch.shown.last?.line, "New episodes")
    }

    /// A film that sits in two libraries (Films and 4K Films) is two titles to the server and one
    /// film to him: one card, as Discover's rows list it once.
    func test_aFilmThatSitsInTwoLibraries_hasOneCard() async throws {
        let watch = Watch()
        watch.libraries = [watch.library("films", .movies), watch.library("films4k", .movies)]
        watch.server.film("Old Harbor", in: "films")
        try await watch.hear()

        watch.server.film("Low Tide", tmdb: "603", in: "films")
        watch.server.film("Low Tide", tmdb: "603", in: "films4k")
        watch.server.film("High Water", in: "films")
        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.name), ["High Water", "Low Tide"])
        XCTAssertEqual(watch.lines.last, "New title cards: added 2 (movies 2, episodes 0 of shows 0); shows that earn a card 0, "
            + "shows that had one lately 0; cards 2")
        try await watch.hear()
        XCTAssertEqual(watch.shown.count, 2, "and the other copy is not new later")
    }

    /// The usual way two copies of a film arrive: one library has it at one look, and the other
    /// at a later one. The film has had its card.
    func test_aFilmsCopy_thatLandsInAnotherLibraryAtALaterLook_hasNoSecondCard() async throws {
        let watch = Watch()
        watch.libraries = [watch.library("films", .movies), watch.library("films4k", .movies)]
        watch.server.film("Old Harbor", in: "films")
        try await watch.hear()
        watch.server.film("Low Tide", tmdb: "603", in: "films")
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"], "premise: the film has its card")

        watch.clock += 40 * 60
        watch.server.film("Low Tide", tmdb: "603", in: "films4k")
        watch.server.film("High Water", in: "films4k")
        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide", "High Water"], "its copy has none, and another film has its own")
        XCTAssertEqual(watch.lines.last, "New title cards: added 1 (movies 1, episodes 0 of shows 0); shows that earn a card 0, "
            + "shows that had one lately 0; cards 1; movies that had one lately 1")
    }

    /// Which films had a card is kept as the shows are: by the ids a film is known by wherever
    /// it sits, with the time, for as long as a show stays quiet. After that a copy is new.
    func test_aFilmThatHadACard_isKeptByItsIds_andHasACardAgainTwelveHoursOn() async throws {
        let watch = Watch()
        watch.libraries = [watch.library("films", .movies), watch.library("films4k", .movies)]
        watch.server.film("Old Harbor", in: "films")
        try await watch.hear()
        watch.server.film("Low Tide", tmdb: "603", in: "films")
        try await watch.hear()
        let carded = watch.clock.timeIntervalSince1970
        XCTAssertEqual(watch.times, ["tmdb|603": carded, "imdb|tt-Low Tide": carded], "no name, and no id of the server's")

        watch.clock += 12 * 3600
        watch.server.film("Low Tide", tmdb: "603", in: "films4k")
        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide", "Low Tide"])
    }

    /// A title that is neither a film nor an episode has no card. A home video moves the
    /// server's newest title on, and nothing a card is for was added.
    func test_aHomeVideo_getsNoCard_andTheFilmAfterItHasItsOwn() async throws {
        let watch = try await Watch.started()
        watch.server.video("A Day at the Lake")
        try await watch.hear()
        XCTAssertEqual(watch.shown, [])

        watch.server.film("Low Tide")
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])
    }

    // MARK: - A title the server has not read the details of

    /// What tells that a server has read a title's details: a film has an id and a picture, and
    /// an episode has its season and number and its show has a picture.
    func test_aFilmLooksSettled_withAnIdAndAPicture_andAnEpisode_withItsNumbers_andItsShowsPicture() async throws {
        let server = TitleServer()
        let jellyfin = signIn(to: server)
        func settled() async throws -> Bool {
            let newest = try await jellyfin.remediaNewestTitles(in: "lib").first?.item
            return RemediaNewTitleCard.looksSettled(try XCTUnwrap(newest))
        }

        let film = server.rawFilm("Low Tide (2026)")
        let asFirstListed = try await settled()
        XCTAssertFalse(asFirstListed)
        server.read(film, ["ImageTags": ["Primary": "p"]])
        let withAPicture = try await settled()
        XCTAssertFalse(withAPicture, "a picture and no id")
        server.read(film, ["ImageTags": [String: String](), "ProviderIds": ["Imdb": "tt1"]])
        let withAnID = try await settled()
        XCTAssertFalse(withAnID, "an id and no picture")
        server.read(film, ["BackdropImageTags": ["b"]])
        let withBoth = try await settled()
        XCTAssertTrue(withBoth, "an id and a wide picture")

        let episode = server.episode(of: "Pine Hollow", 1, 1, settled: false)
        let ofARawShow = try await settled()
        XCTAssertFalse(ofARawShow, "its show has no picture yet")
        server.read(episode, ["SeriesPrimaryImageTag": "p"])
        let ofAShowWithAPoster = try await settled()
        XCTAssertTrue(ofAShowWithAPoster, "its show has a poster")

        let unread = server.episode(of: "Pine Hollow", 1, 2, numbered: false)
        let underItsFilesName = try await settled()
        XCTAssertFalse(underItsFilesName, "listed under its file's name, with no season and no number")
        server.read(unread, TitleServer.numbers(1, 2))
        let withItsNumbers = try await settled()
        XCTAssertTrue(withItsNumbers)
    }

    /// A server lists an episode before it has read it (measured on 12.4.0: for a fifth of a
    /// second under its file's name, with no season and no number). Its card waits until it has,
    /// so the card says which episode it is.
    func test_anEpisodeTheServerHasNotRead_waits_andItsCardSaysWhichEpisodeItIs() async throws {
        let watch = try await Watch.started { $0.show("Pine Hollow", played: 3) }
        let episode = watch.server.episode(of: "Pine Hollow", 1, 8, numbered: false)

        try await watch.hear()
        XCTAssertEqual(watch.shown, [], "no card yet")
        XCTAssertEqual(watch.server.requests(.shows).count, 0, "and nothing is asked about its show yet")

        watch.server.read(episode, TitleServer.numbers(1, 8))
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.line), ["New episode · S1, E8"])
    }

    /// A server lists a title before it has read its details. Measured on a Jellyfin 12.4.0: a
    /// film was listed a quarter of a second into its scan, under its folder's name, with no
    /// picture and no id, and had them a third of a second later. Its card waits until it has:
    /// it then says the film's name, shows its picture, and knows that he asked for it.
    func test_aFilmTheServerHasNotReadTheDetailsOf_waits_andHasItsCardOnceItHas() async throws {
        let watch = try await Watch.started()
        watch.asked = RemediaNewTitleCard.Asked(films: ["603"], shows: [], showsByTVDB: [])
        let film = watch.server.rawFilm("Low Tide (2026)")

        try await watch.hear()
        XCTAssertEqual(watch.shown, [], "listed under its folder's name, with no picture: no card yet")
        XCTAssertEqual(watch.seerrAsks, 0, "and Seerr is not asked about it yet")
        XCTAssertEqual(watch.lines, ["New title cards: added 0 (movies 0, episodes 0 of shows 0); shows that earn a card 0, "
            + "shows that had one lately 0; cards 0; waiting for their details 1"])

        watch.server.read(film, ["Name": "Low Tide", "ProductionYear": 2026, "ProviderIds": ["Tmdb": "603"],
                                 "ImageTags": ["Primary": "p"], "BackdropImageTags": ["b"]])
        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])
        XCTAssertEqual(watch.shown.first?.line, "You asked for it", "by the id it now has")
        XCTAssertNotNil(watch.shown.first?.picture)

        try await watch.hear()
        XCTAssertEqual(watch.shown.count, 1, "and it has its card once")
    }

    /// While a title waits, the server's newest titles are read again at each hearing, though
    /// the look found nothing new: an id is no part of what the look goes by.
    func test_whileATitleWaits_theNewestTitlesAreReadAtEachHearing_thoughTheLookFoundNothingNew() async throws {
        let watch = try await Watch.started()
        let film = watch.server.rawFilm("Low Tide")
        watch.server.read(film, ["ImageTags": ["Primary": "p"]])
        try await watch.hear()
        XCTAssertEqual(watch.finds, 1)
        XCTAssertEqual(watch.shown, [], "its name and its poster are there: its id is still to come")

        let stamp = try await watch.jellyfin.remediaNewestStamp()
        watch.server.read(film, ["ProviderIds": ["Imdb": "tt1"]])
        let after = try await watch.jellyfin.remediaNewestStamp()
        XCTAssertEqual(after, stamp, "premise: the look sees no change")
        try await watch.hear()

        XCTAssertEqual(watch.finds, 2)
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])

        try await watch.hear()
        XCTAssertEqual(watch.finds, 2, "nothing waits and nothing changed: nothing more is read")
    }

    /// A title whose details do not come is not held back for ever: after `settle` it has its
    /// card as the server lists it. A library can have no id to give.
    func test_aFilmWhoseDetailsDoNotCome_hasItsCardAsItIs_afterTheWait() async throws {
        XCTAssertEqual(RemediaNewTitleCard.settle, 45, "under the minute between two looks, so the look after the first shows it")
        XCTAssertLessThan(RemediaNewTitleCard.settle, TimeInterval(RemediaNewTitles.every.components.seconds))
        let watch = try await Watch.started()
        watch.server.rawFilm("Home Movie")
        try await watch.hear()
        XCTAssertEqual(watch.shown, [])

        watch.clock += 44
        try await watch.hear()
        XCTAssertEqual(watch.shown, [], "44 seconds on")

        watch.clock += 1
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Home Movie"])
        XCTAssertEqual(watch.shown.first?.line, "Movie")
        XCTAssertNil(watch.shown.first?.picture)

        try await watch.hear()
        XCTAssertEqual(watch.shown.count, 1, "once")
    }

    /// A new show's episodes are listed before the server has read the show's details. A show he
    /// asked Seerr for is known by its ids. Asked about too soon, it would have no card, and its
    /// episodes would not be new a second time: so they wait for the show's details.
    func test_anEpisodeOfAShowTheServerHasNotReadTheDetailsOf_waits_andAShowHeAskedForHasItsCard() async throws {
        let watch = try await Watch.started { $0.show("Outpost Nine", played: 0) }
        watch.asked = RemediaNewTitleCard.Asked(films: [], shows: ["1399"], showsByTVDB: [])
        let episode = watch.server.episode(of: "Outpost Nine", 1, 1, settled: false)

        try await watch.hear()
        XCTAssertEqual(watch.shown, [])
        XCTAssertEqual(watch.server.requests(.shows).count, 0, "nothing is asked about the show yet")

        watch.server.show("Outpost Nine", played: 0, tmdb: "1399")
        watch.server.read(episode, TitleServer.showsPictures("Outpost Nine"))
        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.name), ["Outpost Nine"])
    }

    /// A title that waits is no reason to hold the others back: a film whose details are there
    /// has its card at once, and the one that waits has its own later.
    func test_aTitleThatWaits_holdsNoOtherBack() async throws {
        let watch = try await Watch.started()
        let raw = watch.server.rawFilm("High Water (2025)")
        watch.server.film("Low Tide")

        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])

        watch.server.read(raw, ["Name": "High Water", "ProviderIds": ["Imdb": "tt2"], "ImageTags": ["Primary": "p"]])
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide", "High Water"])
    }

    /// A title that waited and then went away, or was pushed out of the list, is waited for no
    /// longer: nothing is read at each hearing for its sake.
    func test_aTitleThatWaited_andWentAway_isWaitedForNoLonger() async throws {
        let watch = try await Watch.started()
        let raw = watch.server.rawFilm("Low Tide (2026)")
        try await watch.hear()
        XCTAssertEqual(watch.finds, 1)

        watch.server.remove(raw)
        try await watch.hear()
        XCTAssertEqual(watch.finds, 2, "the look saw it go")
        try await watch.hear()
        XCTAssertEqual(watch.finds, 2, "and nothing waits")
        XCTAssertEqual(watch.shown, [])
    }

    // MARK: - A title he has seen

    /// A file replaced by a better copy is a new title to the server (measured on 12.4.0: a new
    /// id and a new date), and what he watched of it stays his. A title he has played, or
    /// started, is not new to him: it has no card.
    func test_aTitleHeHasPlayedOrStarted_isNotNewToHim_andHasNoCard() async throws {
        let watch = try await Watch.started { $0.show("Pine Hollow", played: 3) }
        watch.server.film("Seen Before", played: true)
        watch.server.film("Half Seen", started: true)
        watch.server.episode(of: "Pine Hollow", 1, 2, played: true)
        watch.server.film("Low Tide")

        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])
        XCTAssertEqual(watch.server.requests(.shows).count, 0, "nothing is asked about a show for an episode he has seen")
        XCTAssertEqual(watch.lines, ["New title cards: added 1 (movies 1, episodes 0 of shows 0); shows that earn a card 0, "
            + "shows that had one lately 0; cards 1; played or started before 3"])

        try await watch.hear()
        XCTAssertEqual(watch.shown.count, 1)
        XCTAssertEqual(watch.finds, 1, "and they are not looked at again")
    }

    // MARK: - When a card is shown

    /// The cards can be switched on and off in Settings.
    /// Switched off, nothing more is asked of the server and nothing is shown. What was added
    /// meanwhile is not new when the cards are switched on again.
    func test_withTheCardsSwitchedOff_nothingIsAsked_andNothingShown_andWhatWasAddedMeanwhileIsNotNewLater() async throws {
        let watch = try await Watch.started()
        watch.on = false
        watch.server.film("Low Tide")
        try await watch.hear()
        XCTAssertEqual(watch.shown, [])
        XCTAssertEqual(watch.finds, 0)
        XCTAssertFalse(watch.cards.knows(watch.jellyfin), "what was known is dropped")
        XCTAssertEqual(watch.cleared, 1, "and a card that was on screen, or waited for its turn, is taken away")

        watch.on = true
        try await watch.hear()
        XCTAssertEqual(watch.shown, [], "added while the cards were off")
        XCTAssertEqual(watch.lines, [], "the newest titles are read as at a first hearing: none of them is new")
        watch.server.film("High Water")
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["High Water"])
    }

    /// While a film has the screen, or Who's Watching, nothing is asked and nothing is shown.
    /// What was added is still new when a page is back: its card comes then.
    func test_whileAFilmHasTheScreen_nothingIsAsked_andTheCardComesWhenAPageIsBack() async throws {
        let watch = try await Watch.started()
        watch.cards.again = .seconds(3600)
        watch.onScreen = false
        watch.server.film("Low Tide")
        watch.cards.heard(try await watch.jellyfin.remediaNewestStamp(), from: watch.jellyfin)
        XCTAssertEqual(watch.shown, [])
        XCTAssertEqual(watch.finds, 0, "nothing is read while the film plays")

        watch.onScreen = true
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])
    }

    /// The read that follows a film can come while the player is still on its way off the
    /// screen. So the app asks itself once more, shortly after, and the card comes then: not a
    /// minute later, at the next look.
    func test_aHearingAsAFilmCloses_isAskedOnceMore_shortlyAfter() async throws {
        let watch = try await Watch.started()
        watch.cards.again = .milliseconds(30)
        watch.onScreen = false
        watch.server.film("Low Tide")
        watch.cards.heard(try await watch.jellyfin.remediaNewestStamp(), from: watch.jellyfin)
        XCTAssertEqual(watch.shown, [])

        watch.onScreen = true

        await eventually("the card comes with no other hearing") { !watch.shown.isEmpty }
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])
        XCTAssertEqual(RemediaNewTitleCards(center: NotificationCenter()).again, .seconds(3), "three seconds, as the app comes")
    }

    /// Once more, and no oftener: while a film plays on, nothing asks every few seconds whether
    /// it is over. The read that follows the film is the next hearing.
    func test_aHearingWhileAFilmPlaysOn_isAskedOnceMore_andNoOftener() async throws {
        let watch = try await Watch.started()
        watch.cards.again = .milliseconds(20)
        watch.onScreen = false
        watch.server.film("Low Tide")
        watch.screenAsks = 0

        watch.cards.heard(try await watch.jellyfin.remediaNewestStamp(), from: watch.jellyfin)
        await eventually("asked once more") { watch.screenAsks == 2 }
        try await Task.sleep(for: .milliseconds(200))

        XCTAssertEqual(watch.screenAsks, 2, "and then no more")
        XCTAssertEqual(watch.finds, 0)
    }

    /// The server's answers take a while. A film started meanwhile has the screen: no card is
    /// shown over it, and the titles are still new when it is over.
    func test_aFilmThatStartsWhileTheServerIsAsked_hasNoCardOverIt_andTheCardComesAfter() async throws {
        let watch = try await Watch.started()
        watch.cards.again = .seconds(3600)
        watch.server.film("Low Tide")
        watch.server.hold(.list)
        let stamp = try await watch.jellyfin.remediaNewestStamp()
        let finding = watch.cards.heard(stamp, from: watch.jellyfin)
        await eventually("the newest titles are asked for") { watch.finds == 1 }

        watch.onScreen = false
        watch.server.release(.list)
        await finding?.value
        XCTAssertEqual(watch.shown, [], "the film has the screen")

        watch.onScreen = true
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"], "it is over: the card")
    }

    /// A card that was found and could not be shown, because a film started before its picture
    /// had come or a channel plays in the Guide's corner, is not lost: it waits, and has its
    /// turn at the next hearing with a page on screen.
    func test_aCardThatCouldNotBeShown_waits_andHasItsTurnAtTheNextHearing() async throws {
        let watch = try await Watch.started()
        let presenter = presenter()
        var page = false
        presenter.mayShow = { page }
        watch.cards.present = { presenter.show($0) }
        watch.server.film("Low Tide")

        try await watch.hear()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(presenter.window, "premise: nothing may be shown now")
        XCTAssertEqual(presenter.waiting.map(\.name), ["Low Tide"], "the card waits")

        page = true
        try await watch.hear()
        XCTAssertEqual(watch.finds, 1, "premise: nothing new was looked for")
        await eventually("the card comes at the hearing") { presenter.window?.card.name.text == "Low Tide" }
    }

    /// The app's own cards show on the app's own presenter, and forgetting takes them off it.
    func test_theAppsOwnCards_showOnTheAppsOwnPresenter_andForgettingTakesThemOffIt() async throws {
        let presenter = RemediaNewTitleCardPresenter.shared
        let may = presenter.mayShow
        presenter.mayShow = { false }
        addTeardownBlock { @MainActor in
            presenter.clear()
            presenter.mayShow = may
        }
        let cards = RemediaNewTitleCards(center: NotificationCenter())

        cards.present([card("Low Tide")])
        XCTAssertEqual(presenter.waiting.map(\.name), ["Low Tide"], "as the app comes, a card goes to the app's presenter")

        cards.forget()
        XCTAssertEqual(presenter.waiting, [], "and a switch of profile takes it off")
    }

    /// A switch of profile, and the app going to the background, drop what was known: what the
    /// server holds when the app next hears is not new, and a card on screen is taken away.
    func test_afterASwitchOfProfile_whatTheServerHoldsIsNotNew_andTheCardsOnScreenAreTakenAway() async throws {
        let watch = try await Watch.started()
        watch.server.film("Low Tide")

        watch.cards.forget()

        XCTAssertEqual(watch.cleared, 1, "what is on screen was the user before's")
        try await watch.hear()
        XCTAssertEqual(watch.shown, [], "added before the next user came in")
        watch.server.film("High Water")
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["High Water"])
    }

    /// Cards are for what is added while the app is open. A title added while the Apple TV slept,
    /// or while another app was in front, is on Home and on Top Shelf when he comes back.
    func test_whatWasAdded_whileTheAppWasInTheBackground_getsNoCard() async throws {
        let center = NotificationCenter()
        let watch = Watch(center: center)
        watch.server.film("Old Harbor")
        try await watch.hear()

        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        XCTAssertFalse(watch.cards.knows(watch.jellyfin))
        watch.server.film("Low Tide")
        try await watch.hear()

        XCTAssertEqual(watch.shown, [])
        XCTAssertEqual(watch.lines, [], "the hearing as he comes back is a first hearing: nothing is looked for")
        watch.server.film("High Water")
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["High Water"], "and what is added once he is back has its card")
    }

    /// A read of the rows that was on its way as the app left can end once it is in the
    /// background. Nothing is heard there: heard, it would be a first read, and what is added
    /// while the app is away would be new when it is back.
    func test_aHearingInTheBackground_isNotHeard() async throws {
        let watch = Watch()
        watch.server.film("Old Harbor")
        watch.inFront = false

        try await watch.hear()
        XCTAssertEqual(watch.server.requests(.list).count, 0, "nothing is asked")
        XCTAssertFalse(watch.cards.knows(watch.jellyfin), "and nothing is known")

        watch.server.film("Low Tide")
        watch.inFront = true
        try await watch.hear()
        XCTAssertEqual(watch.shown, [], "what was added while it was away is not new")
        XCTAssertTrue(watch.cards.knows(watch.jellyfin))
    }

    /// An answer that lands after a switch of profile is the user before's: nothing of it is shown.
    func test_anAnswerForTheUserBefore_isShownToNobody() async throws {
        let watch = try await Watch.started { $0.show("Pine Hollow", played: 3) }
        watch.server.episode(of: "Pine Hollow", 1, 8)
        watch.server.hold(.shows)
        let finding = watch.cards.heard(try await watch.jellyfin.remediaNewestStamp(), from: watch.jellyfin)
        await eventually("the show is asked about") { watch.server.requests(.shows).count == 1 }

        watch.cards.forget()
        watch.server.release(.shows)
        await finding?.value

        XCTAssertEqual(watch.shown, [])
        XCTAssertEqual(watch.times, [:], "and no quiet time is the next user's")
    }

    /// Two users of one server are two sign-ins. What one user's server held says nothing of
    /// what is new to the next, and a card on screen was the user before's.
    func test_whatOneSignInHeard_isNoMeasureForAnother() async throws {
        let watch = try await Watch.started()
        watch.server.film("Low Tide")
        let other = signIn(to: watch.server, as: "user-2")
        XCTAssertEqual(watch.cleared, 0, "premise")

        await watch.cards.heard(try await other.remediaNewestStamp(), from: other)?.value

        XCTAssertEqual(watch.shown, [])
        XCTAssertEqual(watch.lines, [], "a first hearing: nothing is looked for")
        XCTAssertEqual(watch.cleared, 1, "the cards on screen are taken away")
        XCTAssertTrue(watch.cards.knows(other))
        XCTAssertFalse(watch.cards.knows(watch.jellyfin))
    }

    /// The app makes its Jellyfin provider anew for the sign-in it has, each time the registry
    /// is brought in line (`MediaProviderRegistry.populateFromCurrentAuth`), which the root
    /// view's task does again when a film closes onto Home. It is the same user of the same
    /// server: what was added during the film is still new, and has its card. Seen in the walk:
    /// a film added while another played had no card when the player closed.
    func test_aProviderMadeAnewForTheSameSignIn_isTheSameSignIn_andWhatWasAddedHasItsCard() async throws {
        let watch = try await Watch.started()
        watch.server.film("Low Tide")
        let anew = signIn(to: watch.server)

        await watch.cards.heard(try await anew.remediaNewestStamp(), from: anew)?.value

        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])
        XCTAssertTrue(watch.cards.knows(watch.jellyfin), "and either provider is the sign-in the cards know")
    }

    /// As a film closes the rows are read twice, half a second apart: the second time by a
    /// provider made anew. An answer the first one was asked for is still this sign-in's.
    func test_anAnswerAskedBeforeTheProviderWasMadeAnew_isStillShown_andAskedForOnce() async throws {
        let watch = try await Watch.started()
        watch.server.film("Low Tide")
        watch.server.hold(.list)
        let finding = watch.cards.heard(try await watch.jellyfin.remediaNewestStamp(), from: watch.jellyfin)
        await eventually("the newest titles are asked for") { watch.finds == 1 }

        let anew = signIn(to: watch.server)
        watch.cards.heard(try await anew.remediaNewestStamp(), from: anew)
        watch.server.release(.list)
        await finding?.value

        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])
        XCTAssertEqual(watch.finds, 1)
    }

    /// An answer one sign-in was asked for, landing after another user of the server was heard,
    /// is the user before's: nothing of it is shown.
    func test_anAnswerForOneSignIn_thatLandsAfterAnotherWasHeard_isShownToNobody() async throws {
        let watch = try await Watch.started()
        watch.server.film("Low Tide")
        watch.server.hold(.list)
        let finding = watch.cards.heard(try await watch.jellyfin.remediaNewestStamp(), from: watch.jellyfin)
        await eventually("the newest titles are asked for") { watch.finds == 1 }

        let other = signIn(to: watch.server, as: "user-2")
        let first = watch.cards.heard(try await other.remediaNewestStamp(), from: other)
        watch.server.release(.list)
        await finding?.value
        await first?.value

        XCTAssertEqual(watch.shown, [])
        XCTAssertTrue(watch.cards.knows(other), "and the next user's first read is its own")
    }

    /// What was known is dropped when the app leaves the front, and it can be back a moment
    /// later, hearing its server again. An answer still on its way from before is from before:
    /// nothing of it is shown, though the sign-in is the same.
    func test_anAnswerFromBeforeWhatWasKnownWasDropped_isShownToNobody_thoughTheSameSignInWasHeardSince() async throws {
        let watch = try await Watch.started()
        watch.server.film("Low Tide")
        watch.seerrWaits = true
        let finding = watch.cards.heard(try await watch.jellyfin.remediaNewestStamp(), from: watch.jellyfin)
        await eventually("the newest titles are read and Seerr is asked") { watch.seerrAsks == 1 }

        watch.cards.forget()
        try await watch.hear()
        watch.seerrWaits = false
        await finding?.value

        XCTAssertEqual(watch.shown, [], "Low Tide was there when the app came back: it is not new")
    }

    /// A title can land between the look's answer and the list's. It is in the list, so it has
    /// its card with the others and is known from then on: the next hearing, which names it as
    /// the newest, finds nothing new.
    func test_aTitleThatLandsBetweenTheLooksAnswerAndTheLists_hasOneCard_notTwo() async throws {
        let watch = try await Watch.started()
        watch.server.film("Low Tide")
        let stamp = try await watch.jellyfin.remediaNewestStamp()
        watch.server.film("High Water")

        await watch.cards.heard(stamp, from: watch.jellyfin)?.value
        XCTAssertEqual(watch.shown.map(\.name), ["High Water", "Low Tide"])

        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["High Water", "Low Tide"], "High Water had its card")
    }

    /// A server that does not say what was added leaves what is known as it was: the title is
    /// found at the next hearing.
    func test_aServerThatDoesNotAnswer_isAskedAgainAtTheNextHearing() async throws {
        let watch = try await Watch.started()
        watch.server.film("Low Tide")
        watch.server.refuse(.list)
        try await watch.hear()
        XCTAssertEqual(watch.shown, [])

        watch.server.refuse(.list, false)
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])
    }

    /// When the server will not say whether he is watching a show, a film added with it still
    /// has its own card, and the show's episodes wait: the server is asked again at the next
    /// hearing, though the look hears nothing new, and the show has its card then.
    func test_aServerThatWillNotSayOfAShow_stillShowsAFilmsCard_andIsAskedAgainAtTheNextHearing() async throws {
        let watch = try await Watch.started { $0.show("Pine Hollow", played: 3) }
        watch.server.refuse(.shows)
        watch.server.episode(of: "Pine Hollow", 1, 8)
        watch.server.film("Low Tide")

        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide"])
        XCTAssertEqual(watch.lines, ["New title cards: added 1 (movies 1, episodes 0 of shows 0); shows that earn a card 0, "
            + "shows that had one lately 0; cards 1; waiting to hear of their show 1"])
        XCTAssertNil(watch.times["show-Pine Hollow"], "no quiet time begins for a show that had no card")

        watch.server.refuse(.shows, false)
        try await watch.hear()
        XCTAssertEqual(watch.shown.map(\.name), ["Low Tide", "Pine Hollow"], "the film once, and the show now")
        try await watch.hear()
        XCTAssertEqual(watch.finds, 2, "and nothing waits any longer")
    }

    /// A show nobody says of is not asked about for ever: its episodes wait `settle` at most,
    /// which is one more hearing, a minute on. After that they are not new, and have no card.
    func test_aShowNobodySaysOf_isAskedAboutOnceMore_andThenLetGo() async throws {
        let watch = try await Watch.started { $0.show("Pine Hollow", played: 3) }
        watch.server.refuse(.shows)
        watch.server.episode(of: "Pine Hollow", 1, 8)
        try await watch.hear()
        XCTAssertEqual(watch.server.requests(.shows).count, 1)

        watch.clock += 60
        try await watch.hear()
        XCTAssertEqual(watch.server.requests(.shows).count, 2, "asked once more")
        XCTAssertEqual(watch.shown, [])
        XCTAssertFalse(try XCTUnwrap(watch.lines.last).contains("waiting"), "\(watch.lines)")

        try await watch.hear()
        XCTAssertEqual(watch.finds, 2, "and then let go: nothing is read for its sake")
        XCTAssertEqual(watch.server.requests(.shows).count, 2)
    }

    /// A show he is not watching has a card when he asked Seerr for it. When Seerr does not say
    /// in time, the show's episodes wait as they do for the server, and Seerr is asked again at
    /// the next hearing.
    func test_aShowHeMayHaveAskedFor_waitsWhenSeerrDoesNotSay_andHasItsCardWhenItDoes() async throws {
        let watch = try await Watch.started { $0.show("Outpost Nine", played: 0, tmdb: "1399") }
        watch.asked = nil
        watch.server.episode(of: "Outpost Nine", 1, 1)

        try await watch.hear()
        XCTAssertEqual(watch.shown, [])
        XCTAssertEqual(watch.seerrAsks, 1)
        XCTAssertTrue(try XCTUnwrap(watch.lines.last).hasSuffix("; waiting to hear of their show 1"), "\(watch.lines)")

        watch.asked = RemediaNewTitleCard.Asked(films: [], shows: ["1399"], showsByTVDB: [])
        try await watch.hear()
        XCTAssertEqual(watch.seerrAsks, 2)
        XCTAssertEqual(watch.shown.map(\.name), ["Outpost Nine"])
    }

    /// The log says what a find came to, in counts: no title, no show's name, no id.
    func test_aFind_writesItsCountsToTheLog_andNoTitle() async throws {
        let watch = try await Watch.started { server in
            server.show("Pine Hollow", played: 3)
            server.show("Outpost Nine", played: 0)
        }
        watch.server.film("Low Tide")
        watch.server.episode(of: "Pine Hollow", 1, 7)
        watch.server.episode(of: "Pine Hollow", 1, 8)
        watch.server.episode(of: "Outpost Nine", 1, 5)

        try await watch.hear()

        XCTAssertEqual(watch.lines, ["New title cards: added 4 (movies 1, episodes 3 of shows 2); shows that earn a card 1, shows that had one lately 0; cards 2"])
        watch.server.refuse(.list)
        watch.server.film("High Water")
        try await watch.hear()
        XCTAssertEqual(watch.lines.count, 2)
        XCTAssertTrue(try XCTUnwrap(watch.lines.last).hasPrefix("New title cards: the server did not say what was added: "), "\(watch.lines)")
        for line in watch.lines {
            for word in ["Low Tide", "Pine Hollow", "Outpost", "High Water", "film-", "show-", "jf.local"] {
                XCTAssertFalse(line.contains(word), "the log names \(word): \(line)")
            }
        }
    }

    /// The shows that had a card are kept on the Apple TV for the user who is watching, so a
    /// season that keeps landing does not get a card at each start of the app.
    func test_theShowsThatHadACard_areKeptForTheUserWhoIsWatching() async throws {
        // Whoever is watching is a saved user who is not the first: what is kept is under that user's own key.
        let savedScope = UserDefaults.standard.string(forKey: RemediaProfiles.scopeKey)
        UserDefaults.standard.set("u2", forKey: RemediaProfiles.scopeKey)
        let key = RemediaNewTitleCards.shownKey + "_user_u2"
        addTeardownBlock {
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.set(savedScope, forKey: RemediaProfiles.scopeKey)
        }
        let watch = try await Watch.started { $0.show("Pine Hollow", played: 3) }
        let own = RemediaNewTitleCards(center: NotificationCenter())
        watch.cards.shown = own.shown
        watch.cards.keep = own.keep
        watch.server.episode(of: "Pine Hollow", 1, 8)

        try await watch.hear()

        let kept = try XCTUnwrap(UserDefaults.standard.dictionary(forKey: key) as? [String: Double], "kept under the user's own key")
        XCTAssertEqual(kept, ["show-Pine Hollow": watch.clock.timeIntervalSince1970])
        XCTAssertNil(UserDefaults.standard.object(forKey: RemediaNewTitleCards.shownKey), "and not under the first user's")

        watch.clock += 13 * 3600
        watch.server.show("Harbor Lights", played: 1)
        watch.server.episode(of: "Harbor Lights", 1, 2)
        try await watch.hear()
        let later = try XCTUnwrap(UserDefaults.standard.dictionary(forKey: key) as? [String: Double])
        XCTAssertEqual(Set(later.keys), ["show-Harbor Lights"], "a show whose quiet time is over is no longer kept")
    }

    /// And read from there. A show that had its card as the user who is watching is quiet for
    /// that user, and a show that had one as the first user is not: two users of one server
    /// have one id, and each has shows of their own.
    func test_theShowsThatHadACard_areReadForTheUserWhoIsWatching() async throws {
        let savedScope = UserDefaults.standard.string(forKey: RemediaProfiles.scopeKey)
        UserDefaults.standard.set("u2", forKey: RemediaProfiles.scopeKey)
        let key = RemediaNewTitleCards.shownKey + "_user_u2"
        addTeardownBlock {
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: RemediaNewTitleCards.shownKey)
            UserDefaults.standard.set(savedScope, forKey: RemediaProfiles.scopeKey)
        }
        let watch = try await Watch.started {
            $0.show("Pine Hollow", played: 3)
            $0.show("Harbor Lights", played: 1)
        }
        let own = RemediaNewTitleCards(center: NotificationCenter())
        watch.cards.shown = own.shown
        watch.cards.keep = own.keep
        let anHourAgo = watch.clock.timeIntervalSince1970 - 3600
        UserDefaults.standard.set(["show-Pine Hollow": anHourAgo], forKey: key)
        UserDefaults.standard.set(["show-Harbor Lights": anHourAgo], forKey: RemediaNewTitleCards.shownKey)

        watch.server.episode(of: "Pine Hollow", 1, 8)
        watch.server.episode(of: "Harbor Lights", 1, 2)
        try await watch.hear()

        XCTAssertEqual(watch.shown.map(\.name), ["Harbor Lights"],
                       "quiet for the show this user had a card for, and not for the one the first user had")
    }

    /// What is kept says what the viewer watches and has had a card for: a show's id on the server, and
    /// a film's TMDB and IMDb ids. A sent log's settings are every number and short text the app
    /// keeps under a key that holds none of its words, and the first user's key holds none.
    func test_aSentLogsSettings_holdNothingOfTheShowsAndFilmsThatHadACard() async throws {
        // The first user: what is kept is under the key itself.
        let savedScope = UserDefaults.standard.string(forKey: RemediaProfiles.scopeKey)
        UserDefaults.standard.removeObject(forKey: RemediaProfiles.scopeKey)
        addTeardownBlock {
            UserDefaults.standard.removeObject(forKey: RemediaNewTitleCards.shownKey)
            UserDefaults.standard.set(savedScope, forKey: RemediaProfiles.scopeKey)
        }
        let watch = try await Watch.started { $0.show("Pine Hollow", played: 3) }
        let own = RemediaNewTitleCards(center: NotificationCenter())
        watch.cards.shown = own.shown
        watch.cards.keep = own.keep
        watch.server.episode(of: "Pine Hollow", 1, 8)
        watch.server.film("Low Tide", tmdb: "low-tide-id")

        try await watch.hear()

        let kept = try XCTUnwrap(UserDefaults.standard.dictionary(forKey: RemediaNewTitleCards.shownKey) as? [String: Double],
                                 "premise: kept under the first user's key")
        XCTAssertEqual(Set(kept.keys), ["show-Pine Hollow", "tmdb|low-tide-id", "imdb|tt-Low Tide"])
        let settings = DiagnosticsReport.settingsSnapshot()
        XCTAssertNil(settings[RemediaNewTitleCards.shownKey])
        XCTAssertFalse(settings.contains { entry in ["Pine Hollow", "low-tide-id", "Low Tide"].contains { "\(entry.key) \(entry.value)".contains($0) } },
                       "a sent log's settings name a show or a film that had a card")
    }

    // MARK: - What Seerr is asked

    /// A stand-in Seerr for what the user asked for.
    private nonisolated final class AskedSeerr: @unchecked Sendable {
        private let lock = NSLock()
        private var asked: [URLRequest] = []
        private var held = false
        var requestsAnswer = #"{"pageInfo":{"pages":1,"pageSize":100,"results":0,"page":1},"results":[]}"#
        var status = 200

        var requests: [URLRequest] { lock.withLock { asked } }
        /// While it is held it answers nothing.
        func hold(_ holds: Bool) { lock.withLock { held = holds } }

        var transport: JellyfinClient.Transport {
            { [self] request in
                lock.withLock { asked.append(request) }
                while lock.withLock({ held }) { try await Task.sleep(for: .milliseconds(5)) }
                let path = request.url!.path
                let body = path.hasSuffix("auth/me") ? #"{"id":7,"displayName":"scott","jellyfinUsername":"scott","permissions":32}"# : requestsAnswer
                let code = path.hasSuffix("auth/me") ? 200 : status
                return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
            }
        }
    }

    private func client(of seerr: AskedSeerr) -> RemediaSeerrClient {
        RemediaSeerrClient(baseURL: URL(string: "http://seerr.local:5055")!, cookies: ["connect.sid": "live"],
                           jellyfin: RemediaSeerrJellyfin(userName: "scott", approve: { _ in }, quickConnectIsOn: { true }),
                           transport: seerr.transport)
    }

    /// What he asked Seerr for is his own requests, the hundred changed last: Seerr is asked who
    /// he is there, and then for that user's requests. An administrator is listed everyone's
    /// otherwise (measured on Seerr 3.5.2).
    func test_whatHeAskedSeerrFor_isHisOwnRequests_theHundredChangedLast() async throws {
        let seerr = AskedSeerr()
        seerr.requestsAnswer = #"""
        {"pageInfo":{"pages":1,"pageSize":100,"results":4,"page":1},"results":[
          {"id":4,"status":1,"type":"tv","media":{"mediaType":"tv","tmdbId":1396,"tvdbId":81189,"status":2},"requestedBy":{"id":7}},
          {"id":3,"status":1,"type":"movie","media":{"mediaType":"movie","tmdbId":27205,"tvdbId":null,"status":2},"requestedBy":{"id":7}},
          {"id":2,"status":2,"type":"tv","media":{"mediaType":"tv","tmdbId":1399,"status":3},"requestedBy":{"id":7}},
          {"id":1,"status":2,"type":"movie","media":null,"requestedBy":{"id":7}}
        ]}
        """#

        let asked = try await client(of: seerr).remediaAsked()

        XCTAssertEqual(asked, RemediaNewTitleCard.Asked(films: ["27205"], shows: ["1396", "1399"], showsByTVDB: ["81189"]))
        XCTAssertEqual(seerr.requests.map { $0.url!.path }, ["/api/v1/auth/me", "/api/v1/request"])
        let items = URLComponents(url: try XCTUnwrap(seerr.requests.last?.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        XCTAssertEqual(query, ["take": "100", "skip": "0", "sort": "modified", "requestedBy": "7"])
    }

    func test_aSeerrThatWillNotListHisRequests_saysNothing() async throws {
        let seerr = AskedSeerr()
        seerr.status = 500

        do {
            _ = try await client(of: seerr).remediaAsked()
            XCTFail("a Seerr that fails is no empty list")
        } catch {}
    }

    /// Seerr has as long as a picture has. One that takes longer says nothing for that find:
    /// a film's card comes without it, and a show he may have asked for waits for the next.
    func test_seerrIsWaitedFor_noLongerThanItsPatience() async throws {
        let seerr = AskedSeerr()
        seerr.requestsAnswer = #"""
        {"pageInfo":{"pages":1,"pageSize":100,"results":1,"page":1},"results":[
          {"id":3,"status":1,"type":"movie","media":{"mediaType":"movie","tmdbId":27205,"tvdbId":null,"status":2},"requestedBy":{"id":7}}
        ]}
        """#
        let atOnce = await RemediaNewTitleCards.askedOfSeerr(client(of: seerr), patience: .seconds(30))
        XCTAssertEqual(atOnce?.films, ["27205"])

        // Three seconds is longer than the wait once was: a Seerr that slow is still heard.
        seerr.hold(true)
        addTeardownBlock { seerr.hold(false) }
        Task {
            try? await Task.sleep(for: .seconds(3))
            seerr.hold(false)
        }
        let slow = await RemediaNewTitleCards.askedOfSeerr(client(of: seerr), patience: .seconds(60))
        XCTAssertEqual(slow?.films, ["27205"], "within its patience")

        seerr.hold(true)
        let late = await RemediaNewTitleCards.askedOfSeerr(client(of: seerr), patience: .milliseconds(50))
        XCTAssertNil(late, "past it: Seerr did not say")

        let none = await RemediaNewTitleCards.askedOfSeerr(nil, patience: .seconds(30))
        XCTAssertEqual(none, RemediaNewTitleCard.Asked(), "no Seerr, or one in its quiet time: nothing is asked of it, and nothing is his")
    }

    // MARK: - The look tells the cards

    /// The look that reads the rows again is what tells the cards: as the rows are read, and at
    /// each look it takes. A look that is not taken, or whose answer is let go, tells nothing.
    func test_theLook_tellsWhatTheServerHolds_asTheRowsAreRead_andAtEachLookItTakes() async throws {
        let server = TitleServer()
        server.film("Old Harbor")
        let jellyfin = signIn(to: server)
        let look = RemediaNewTitlesLook()
        var may = true
        look.server = { jellyfin }
        look.readAgain = {}
        look.mayLook = { may }
        var told: [String] = []
        look.tell = { stamp, from in
            XCTAssertTrue(from === jellyfin)
            told.append(stamp)
        }

        _ = await look.remember()
        let atFirst = try await jellyfin.remediaNewestStamp()
        XCTAssertEqual(told, [atFirst], "as the rows are read")

        server.film("Low Tide")
        let changed = await look.look()
        XCTAssertEqual(changed, .changed)
        XCTAssertEqual(told.count, 2)
        let later = try await jellyfin.remediaNewestStamp()
        XCTAssertNotEqual(later, atFirst, "premise")
        XCTAssertEqual(told.last, later, "at a look that found something")

        let same = await look.look()
        XCTAssertEqual(same, .same)
        XCTAssertEqual(told.count, 3, "and at one that found nothing: a card held back by a film is found by it")

        may = false
        _ = await look.look()
        XCTAssertEqual(told.count, 3, "a look that is not taken tells nothing")
    }

    /// The app's own store of its servers' libraries holds `libraries` for `jellyfin`'s server, as
    /// after a read of the servers, until the test is over. The app's own cards ask the libraries
    /// the sidebar shows, and a test has read no server: without this they have none to ask.
    private func theAppLists(_ libraries: [(id: String, kind: MediaLibrary.LibraryKind)] = [("lib", .mixed)],
                             of jellyfin: JellyfinProvider) async -> [MediaLibrary] {
        let listed = libraries.map { MediaLibrary(id: $0.id, providerID: jellyfin.id, title: $0.id, kind: $0.kind) }
        let stub = StubMediaProvider(id: jellyfin.id, kind: .jellyfin)
        stub.libraryList = listed
        addTeardownBlock { @MainActor in ServerDataStore.shared.remediaForget() }
        await ServerDataStore.shared.load(from: stub)
        return listed
    }

    /// The app's own cards ask the libraries the sidebar shows for their server, the ones that
    /// hold films or series. A library hidden from the sidebar is not asked, nor one of music:
    /// a card is for a title the app lists.
    func test_theAppsOwnCards_askTheFilmAndTVLibrariesTheSidebarShows() async throws {
        let server = TitleServer()
        let jellyfin = signIn(to: server)
        let listed = await theAppLists([("films", .movies), ("shows", .shows), ("songs", .music), ("attic", .movies)], of: jellyfin)
        let settings = LibrarySettingsManager.shared
        let hidden = settings.hiddenLibraryKeys
        addTeardownBlock { @MainActor in settings.hiddenLibraryKeys = hidden }
        settings.hiddenLibraryKeys.insert(try XCTUnwrap(listed.last).settingsKey)
        let cards = RemediaNewTitleCards.shared
        addTeardownBlock { @MainActor in cards.forget() }
        cards.forget()

        await cards.heard(try await jellyfin.remediaNewestStamp(), from: jellyfin)?.value

        XCTAssertEqual(server.librariesAsked, ["films", "shows"])
    }

    /// The app's own cards ask nothing more while the look may not be taken: a film, an episode
    /// or a channel has the screen, or Who's Watching. What was added then is found once a page
    /// is back.
    func test_theAppsOwnCards_askNothing_whileTheLookMayNotBeTaken() async throws {
        let server = TitleServer()
        server.film("Old Harbor")
        let jellyfin = signIn(to: server)
        _ = await theAppLists(of: jellyfin)
        let cards = RemediaNewTitleCards.shared
        let look = RemediaNewTitlesLook.shared
        let may = look.mayLook
        addTeardownBlock { @MainActor in
            look.mayLook = may
            cards.forget()
        }
        cards.forget()
        await cards.heard(try await jellyfin.remediaNewestStamp(), from: jellyfin)?.value
        XCTAssertEqual(server.reads(), 1, "premise: the first hearing reads the library")

        look.mayLook = { false }
        server.film("Low Tide")
        _ = cards.heard(try await jellyfin.remediaNewestStamp(), from: jellyfin)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(server.reads(), 1, "a film has the screen: nothing is asked")

        look.mayLook = { true }
        await cards.heard(try await jellyfin.remediaNewestStamp(), from: jellyfin)?.value
        XCTAssertEqual(server.reads(), 2, "a page is back")
    }

    /// The app's own look tells the app's own cards.
    func test_theAppsOwnLook_tellsTheAppsOwnCards() async throws {
        let server = TitleServer()
        server.film("Old Harbor")
        let jellyfin = signIn(to: server)
        _ = await theAppLists(of: jellyfin)
        let cards = RemediaNewTitleCards.shared
        addTeardownBlock { @MainActor in cards.forget() }
        cards.forget()
        XCTAssertFalse(cards.knows(jellyfin))

        RemediaNewTitlesLook.shared.tell(try await jellyfin.remediaNewestStamp(), jellyfin)

        await eventually("the app's own cards have read what the server holds") { cards.knows(jellyfin) }
    }

    /// A switch of profile empties what the app keeps by server and not by user: what the cards
    /// knew is the user before's.
    func test_aSwitchOfProfile_dropsWhatTheAppsOwnCardsKnew() async throws {
        let server = TitleServer()
        server.film("Old Harbor")
        let jellyfin = signIn(to: server)
        _ = await theAppLists(of: jellyfin)
        let cards = RemediaNewTitleCards.shared
        addTeardownBlock { @MainActor in cards.forget() }
        await cards.heard(try await jellyfin.remediaNewestStamp(), from: jellyfin)?.value
        XCTAssertTrue(cards.knows(jellyfin), "premise")

        RemediaProfileGate.emptyWhatTheUserLeft()

        XCTAssertFalse(cards.knows(jellyfin))
    }

    /// The look says when it drops what it remembered: once nobody is signed in, and when a
    /// switch of profile tells it to. A read of the rows drops nothing.
    func test_theLook_saysWhenItDropsWhatItRemembered_onceNobodyIsSignedIn_andAtASwitchOfProfile() async throws {
        let look = RemediaNewTitlesLook()
        var forgot = 0
        look.forgot = { forgot += 1 }

        look.follow(signedIn: true)
        XCTAssertEqual(forgot, 0, "a read of the rows drops nothing")

        look.follow(signedIn: false)
        XCTAssertEqual(forgot, 1, "nobody is signed in")

        look.forget()
        XCTAssertEqual(forgot, 2, "as a switch of profile tells it to")
    }

    /// Once nobody is signed in, nothing of whoever signed out is kept: the app's own cards know
    /// nothing of the server, so a card that was on its way is shown to nobody.
    func test_onceNobodyIsSignedIn_theAppsOwnCardsKnowNothing() async throws {
        let server = TitleServer()
        server.film("Old Harbor")
        let jellyfin = signIn(to: server)
        _ = await theAppLists(of: jellyfin)
        let cards = RemediaNewTitleCards.shared
        addTeardownBlock { @MainActor in cards.forget() }
        await cards.heard(try await jellyfin.remediaNewestStamp(), from: jellyfin)?.value
        XCTAssertTrue(cards.knows(jellyfin), "premise")

        RemediaNewTitlesLook.shared.follow(signedIn: false)

        XCTAssertFalse(cards.knows(jellyfin))
    }

    // MARK: - The card on screen

    private func card(_ name: String = "Low Tide", line: String = "Movie · 2026", picture: URL? = nil) -> RemediaNewTitleCard {
        RemediaNewTitleCard(kind: .film, name: name, line: line, picture: picture)
    }

    /// A presenter of its own, which may always show, and whose cards stay as long as a test says.
    private func presenter(stay: Duration = .seconds(60)) -> RemediaNewTitleCardPresenter {
        let presenter = RemediaNewTitleCardPresenter()
        presenter.mayShow = { true }
        presenter.stay = stay
        presenter.picture = { _ in nil }
        addTeardownBlock { @MainActor in presenter.clear() }
        return presenter
    }

    /// A small card at the top right: the title's picture, NEW, its name and one line, with
    /// nothing to press, so the remote stays where it is. The card is a window of
    /// its own over the app's page, at the top right, that can take neither focus nor a press,
    /// and it is under Who's Watching.
    func test_aCard_isASmallWindowAtTheTopRight_thatTakesNeitherFocusNorAPress() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let key = UIWindow(windowScene: scene)
        key.rootViewController = UIViewController()
        key.makeKeyAndVisible()
        addTeardownBlock { @MainActor in key.isHidden = true }
        XCTAssertTrue(key.isKeyWindow, "premise: a window has the remote")
        let presenter = presenter()

        presenter.show([card()])
        await eventually("the card is on screen") { presenter.window != nil }

        let window = try XCTUnwrap(presenter.window)
        XCTAssertFalse(window.isHidden)
        XCTAssertFalse(window.canBecomeKey, "it never takes focus from the page")
        XCTAssertFalse(window.isKeyWindow)
        XCTAssertFalse(window.isUserInteractionEnabled, "nor a press")
        XCTAssertTrue(key.isKeyWindow, "the window that had the remote keeps it")
        XCTAssertGreaterThan(window.windowLevel.rawValue, UIWindow.Level.normal.rawValue, "over the app's page")
        XCTAssertLessThan(window.windowLevel.rawValue, UIWindow.Level.normal.rawValue + 1, "and under Who's Watching")

        let view = window.card
        let screen = try XCTUnwrap(window.windowScene?.screen)
        let frame = view.convert(view.bounds, to: screen.coordinateSpace)
        XCTAssertEqual(frame.size, CGSize(width: 540, height: 132))
        XCTAssertEqual(frame.maxX, screen.bounds.maxX - 80, accuracy: 0.5, "on the page's own margin")
        XCTAssertEqual(frame.minY, 60, accuracy: 0.5)
        XCTAssertEqual(view.label.text, "NEW")
        XCTAssertEqual(view.name.text, "Low Tide")
        XCTAssertEqual(view.line.text, "Movie · 2026")
        XCTAssertEqual(view.name.numberOfLines, 1)
        XCTAssertEqual(view.line.numberOfLines, 1)
        XCTAssertTrue(view.picture.isHidden, "a card with no picture has no empty box")
        XCTAssertNil(view.picture.superview, "nor a hidden one that the words are laid out against")
        XCTAssertEqual(view.name.convert(view.name.bounds, to: view).minX, 24, accuracy: 0.5, "its words start at the card's own margin")
        XCTAssertFalse(view.name.hasAmbiguousLayout)
    }

    /// The card shows its title's picture, which is read before the card comes.
    /// A picture that does not come is waited for no longer than `patience`. The image cache can
    /// take a minute and a half over one picture, and a card that waited would hold up the ones
    /// behind it: the card comes without its picture. Ten seconds, because a server takes a
    /// while over a picture it makes for the first time (measured on 12.4.0: 3.2 seconds for a
    /// new film's wide picture while its rows were read), and a card is in no hurry.
    func test_aCardWhosePictureDoesNotCome_isShownWithoutIt_andTheNextIsNotHeldUp() async throws {
        let presenter = presenter(stay: .milliseconds(40))
        presenter.patience = .milliseconds(30)
        var reads = 0
        var neverComes = true
        presenter.picture = { _ in
            reads += 1
            while neverComes { await Task.yield() }
            return nil
        }
        addTeardownBlock { @MainActor in neverComes = false }
        let url = try XCTUnwrap(URL(string: "http://jf.local:8096/Items/film/Images/Backdrop"))

        presenter.show([card("Low Tide", picture: url), card("High Water", picture: url)])

        await eventually("the first card comes without its picture") { presenter.window?.card.name.text == "Low Tide" }
        XCTAssertTrue(try XCTUnwrap(presenter.window).card.picture.isHidden)
        await eventually("and the second has its turn") { presenter.window?.card.name.text == "High Water" }
        XCTAssertEqual(reads, 2)
        XCTAssertEqual(RemediaNewTitleCard.patience, .seconds(10))
        XCTAssertEqual(RemediaNewTitleCardPresenter().patience, RemediaNewTitleCard.patience, "as the app comes")
    }

    func test_aCard_showsItsTitlesPicture() async throws {
        let presenter = presenter()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 9)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 16, height: 9))
        }
        var asked: [URL] = []
        presenter.picture = { url in
            asked.append(url)
            return image
        }
        let url = try XCTUnwrap(URL(string: "http://jf.local:8096/Items/film/Images/Backdrop"))

        presenter.show([card(picture: url)])
        await eventually("the card is on screen") { presenter.window != nil }

        let view = try XCTUnwrap(presenter.window).card
        XCTAssertEqual(asked, [url])
        XCTAssertFalse(view.picture.isHidden)
        XCTAssertTrue(view.picture.image === image)
        XCTAssertEqual(view.picture.bounds.size, CGSize(width: 192, height: 108))
        XCTAssertEqual(view.picture.convert(view.picture.bounds, to: view).minX, 12, accuracy: 0.5)
        XCTAssertEqual(view.name.convert(view.name.bounds, to: view).minX, 12 + 192 + 22, accuracy: 0.5, "its words stand beside the picture")
    }

    /// A card stays six seconds. Then it goes, and the next card comes: one at a time.
    func test_cards_areShownOneAfterAnother_eachForItsStay() async throws {
        XCTAssertEqual(RemediaNewTitleCard.stay, .seconds(6))
        XCTAssertEqual(RemediaNewTitleCardPresenter().stay, .seconds(6), "as the app comes")
        let presenter = presenter(stay: .milliseconds(150))

        presenter.show([card("Low Tide"), card("High Water")])

        await eventually("the first card") { presenter.window?.card.name.text == "Low Tide" }
        XCTAssertEqual(presenter.waiting.map(\.name), ["High Water"])
        await eventually("then the second") { presenter.window?.card.name.text == "High Water" }
        await eventually("then none") { presenter.window == nil }
        XCTAssertEqual(presenter.waiting, [])
    }

    /// No more than three wait for their turn: with more, the oldest give way.
    func test_noMoreThanThreeCards_waitForTheirTurn() async throws {
        let presenter = presenter()
        presenter.show([card("One")])
        await eventually("the first card is on screen") { presenter.window != nil }

        presenter.show((1...5).map { card("Next \($0)") })

        XCTAssertEqual(presenter.waiting.map(\.name), ["Next 3", "Next 4", "Next 5"])
    }

    /// A film that starts, or Who's Watching, has the screen to itself: the card on screen goes
    /// at once, as it is, with no fade over the film. It was seen, and does not come back. The
    /// ones behind it had no turn: they wait, and come when the cards are next told to show, with
    /// a page back.
    func test_aCardOnScreen_goesAtOnce_whenAFilmOrWhosWatchingTakesTheScreen_andTheOnesBehindItWait() async throws {
        let presenter = presenter()
        var may = true
        presenter.mayShow = { may }
        presenter.show([card("Low Tide"), card("High Water")])
        await eventually("the first card is on screen") { presenter.window != nil }
        let window = try XCTUnwrap(presenter.window)

        may = false

        await eventually("it goes", within: 2) { presenter.window == nil }
        XCTAssertTrue(window.isHidden)
        XCTAssertEqual(window.card.content.alpha, 1, "it was faded away over the film")
        XCTAssertEqual(presenter.waiting.map(\.name), ["High Water"], "the one behind it waits")
        presenter.show([])
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(presenter.window, "and does not come while the film plays")

        may = true
        presenter.show([])
        await eventually("it comes when a page is back") { presenter.window?.card.name.text == "High Water" }
        XCTAssertEqual(presenter.waiting, [], "and the one that was on screen does not come again")
    }

    /// And none comes while one of them has the screen: it waits.
    func test_noCardComes_whileAFilmOrWhosWatchingHasTheScreen_andItWaits() async throws {
        let presenter = presenter()
        var may = false
        presenter.mayShow = { may }
        var pictures = 0
        presenter.picture = { _ in
            pictures += 1
            return nil
        }

        presenter.show([card(picture: try XCTUnwrap(URL(string: "http://jf.local:8096/Items/film/Images/Backdrop")))])
        try await Task.sleep(for: .milliseconds(200))

        XCTAssertNil(presenter.window)
        XCTAssertEqual(presenter.waiting.map(\.name), ["Low Tide"])
        XCTAssertEqual(pictures, 0, "and nothing is asked for it meanwhile: its picture is read when its turn comes")

        may = true
        presenter.show([])
        await eventually("it comes when a page is back") { presenter.window?.card.name.text == "Low Tide" }
        XCTAssertEqual(pictures, 1)
    }

    /// A film can start while a card's picture is being read. When the picture comes the film
    /// has the screen: the card does not come over it, and is not lost either. It waits, and
    /// comes when a page is back.
    func test_aFilmThatStartsWhileACardsPictureIsRead_hasNoCardOverIt_andTheCardWaits() async throws {
        let presenter = presenter()
        var may = true
        presenter.mayShow = { may }
        var comes = false
        var windows = 0
        presenter.picture = { _ in
            while !comes { await Task.yield() }
            return nil
        }
        presenter.scene = {
            windows += 1
            return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        }
        addTeardownBlock { @MainActor in comes = true }
        let url = try XCTUnwrap(URL(string: "http://jf.local:8096/Items/film/Images/Backdrop"))
        presenter.show([card("Low Tide", picture: url)])
        try await Task.sleep(for: .milliseconds(50))

        may = false
        comes = true
        try await Task.sleep(for: .milliseconds(200))

        XCTAssertNil(presenter.window)
        XCTAssertEqual(windows, 0, "a window was made for the card while the film had the screen")
        XCTAssertEqual(presenter.waiting.map(\.name), ["Low Tide"], "the card was let go: it waits")

        may = true
        presenter.show([])
        await eventually("it comes when a page is back") { presenter.window?.card.name.text == "Low Tide" }
    }

    /// Cards that are cleared while one's picture is being read are the user before's: none of
    /// them comes when the picture does.
    func test_cardsClearedWhileAPictureIsRead_areNotShown_whenThePictureComes() async throws {
        let presenter = presenter()
        var comes = false
        presenter.picture = { _ in
            while !comes { await Task.yield() }
            return nil
        }
        addTeardownBlock { @MainActor in comes = true }
        let url = try XCTUnwrap(URL(string: "http://jf.local:8096/Items/film/Images/Backdrop"))
        presenter.show([card("Low Tide", picture: url), card("High Water")])
        try await Task.sleep(for: .milliseconds(50))

        presenter.clear()
        comes = true
        try await Task.sleep(for: .milliseconds(200))

        XCTAssertNil(presenter.window)
        XCTAssertEqual(presenter.waiting, [])
    }

    /// A card that is cleared and found again at once, while its picture is still being read:
    /// the turn that was let go shows nothing when its picture comes. A card it showed would
    /// have nobody to take it away.
    func test_aCardFoundAgainRightAfterAClear_whileItsPictureIsRead_isShownOnce_andGoes() async throws {
        let presenter = presenter(stay: .milliseconds(150))
        var reads = 0
        var come = 0
        presenter.picture = { _ in
            reads += 1
            let mine = reads
            while come < mine { await Task.yield() }
            return nil
        }
        addTeardownBlock { @MainActor in come = .max }
        let url = try XCTUnwrap(URL(string: "http://jf.local:8096/Items/film/Images/Backdrop"))
        presenter.show([card("Low Tide", picture: url)])
        await eventually("the first turn reads its picture") { reads == 1 }

        presenter.clear()
        presenter.show([card("Low Tide", picture: url)])
        await eventually("and the second its own") { reads == 2 }
        // The picture of the turn that was let go comes first.
        come = 1
        try await Task.sleep(for: .milliseconds(100))
        come = 2

        await eventually("the card comes") { presenter.window != nil }
        await eventually("and goes when its time is up") { presenter.window == nil }
        XCTAssertEqual(presenter.waiting, [])
    }

    /// No more than three wait. A card that gave way to newer ones while its picture was read
    /// is not shown after all.
    func test_aCardThatGaveWay_whileItsPictureWasRead_isNotShown() async throws {
        let presenter = presenter()
        var comes = false
        presenter.picture = { _ in
            while !comes { await Task.yield() }
            return nil
        }
        addTeardownBlock { @MainActor in comes = true }
        let url = try XCTUnwrap(URL(string: "http://jf.local:8096/Items/film/Images/Backdrop"))
        presenter.show([card("Oldest", picture: url)])
        try await Task.sleep(for: .milliseconds(50))

        presenter.show((1...3).map { card("Next \($0)") })
        comes = true

        await eventually("a card comes") { presenter.window != nil }
        XCTAssertEqual(presenter.window?.card.name.text, "Next 1", "the three newest have their turns, and the oldest gave way")
    }

    /// As the app comes, a card may be on screen when the cards are switched on, a look may be
    /// taken (in front, nobody asked who is watching, no film), a Jellyfin server is signed in,
    /// and no channel plays in the Guide's corner, where the card would cover it.
    func test_theAppsOwnPresenter_showsACard_onlyOverAPageOfAJellyfinUsers_andNeverOverTheChannelInTheGuidesCorner() async throws {
        XCTAssertTrue(RemediaNewTitleCardPresenter.mayShow(switchedOn: true, mayLook: true, signedIn: true, cornerPlays: false))
        XCTAssertFalse(RemediaNewTitleCardPresenter.mayShow(switchedOn: false, mayLook: true, signedIn: true, cornerPlays: false))
        XCTAssertFalse(RemediaNewTitleCardPresenter.mayShow(switchedOn: true, mayLook: false, signedIn: true, cornerPlays: false))
        XCTAssertFalse(RemediaNewTitleCardPresenter.mayShow(switchedOn: true, mayLook: true, signedIn: false, cornerPlays: false))
        XCTAssertFalse(RemediaNewTitleCardPresenter.mayShow(switchedOn: true, mayLook: true, signedIn: true, cornerPlays: true))

        let look = RemediaNewTitlesLook.shared
        let (savedMay, savedServer) = (look.mayLook, look.server)
        addTeardownBlock { @MainActor in (look.mayLook, look.server) = (savedMay, savedServer) }
        let jellyfin = signIn(to: TitleServer())
        look.mayLook = { true }
        look.server = { jellyfin }
        let presenter = RemediaNewTitleCardPresenter()
        XCTAssertTrue(presenter.mayShow(), "premise: a page of a Jellyfin user's, with the cards on")

        look.mayLook = { false }
        XCTAssertFalse(presenter.mayShow(), "a film, Who's Watching, or the app not in front")
        look.mayLook = { true }

        look.server = { nil }
        XCTAssertFalse(presenter.mayShow(), "nobody is signed in to a Jellyfin server")
        look.server = { jellyfin }

        RemediaNewTitleCards.isSwitchedOn = false
        XCTAssertFalse(presenter.mayShow(), "switched off")
        RemediaNewTitleCards.isSwitchedOn = true

        let page = try XCTUnwrap(RemediaNewTitlesLook.appsPage(), "premise: the app's own page")
        let corner = LiveMiniPlayerView()
        page.view.addSubview(corner)
        addTeardownBlock { @MainActor in corner.removeFromSuperview() }
        XCTAssertFalse(presenter.mayShow(), "a channel plays in the Guide's corner")
        corner.isHidden = true
        XCTAssertTrue(presenter.mayShow(), "the Guide hides its corner picture when none does")
    }

    /// The Guide keeps the channel that was playing in its top right corner, where a card
    /// stands. Its picture is found while it is shown, and not once the Guide has hidden it or
    /// something over it is hidden.
    func test_aChannelInTheGuidesCorner_isFoundWhileItsPictureIsShown() async throws {
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        XCTAssertFalse(RemediaNewTitleCardPresenter.picturePlays(under: root))
        XCTAssertFalse(RemediaNewTitleCardPresenter.picturePlays(under: nil))
        let guide = UIView(frame: root.bounds)
        root.addSubview(UIView())
        root.addSubview(guide)
        let corner = LiveMiniPlayerView()
        guide.addSubview(corner)

        XCTAssertTrue(RemediaNewTitleCardPresenter.picturePlays(under: root))
        corner.isHidden = true
        XCTAssertFalse(RemediaNewTitleCardPresenter.picturePlays(under: root), "the Guide hides it when nothing plays there")
        corner.isHidden = false
        guide.isHidden = true
        XCTAssertFalse(RemediaNewTitleCardPresenter.picturePlays(under: root), "a Guide that is not shown shows no picture")
        guide.isHidden = false
        guide.alpha = 0
        XCTAssertFalse(RemediaNewTitleCardPresenter.picturePlays(under: root), "nor one that is clear")
        guide.alpha = 1
        XCTAssertTrue(RemediaNewTitleCardPresenter.picturePlays(under: root))
    }

    /// A card's own words fit the card in every language the app carries: the lines the app
    /// writes under a name, and the name of a card that counts. A title's own name is cut when
    /// it is long, as anywhere.
    func test_aCardsOwnWords_fitTheCard_inEveryLanguage() throws {
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 9)).image { _ in }
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(languages.count, 8, "premise: the app carries its languages: \(languages)")
        for language in languages {
            let bundle = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            // English is the catalog's key: the built app holds no entry for most of it.
            func said(_ key: String, _ numbers: CVarArg...) -> String {
                let format = bundle.localizedString(forKey: key, value: key, table: nil)
                return numbers.isEmpty ? format : String(format: format, arguments: numbers)
            }
            let lines = [said("In Recently Added"), said("You asked for it"), said("New episodes"), said("%lld new episodes", 100),
                         said("New episode") + " · " + said("S%lld, E%lld", 12, 24), said("Movie") + " · 2026"]
            let names = [said("%lld new movies", 100), said("%lld new titles", 100), said("New movies"), said("New titles")]
            for line in lines {
                let view = RemediaNewTitleCardView(RemediaNewTitleCard(kind: .film, name: "Low Tide", line: line, picture: nil), picture: picture)
                XCTAssertGreaterThanOrEqual(view.line.bounds.width, view.line.intrinsicContentSize.width - 0.5, "\(language): \(line)")
            }
            for name in names {
                let view = RemediaNewTitleCardView(RemediaNewTitleCard(kind: .several, name: name, line: "", picture: nil), picture: picture)
                XCTAssertGreaterThanOrEqual(view.name.bounds.width, view.name.intrinsicContentSize.width - 0.5, "\(language): \(name)")
            }
            let label = NSAttributedString(string: said("NEW"), attributes: [.kern: 2, .font: UIFont.systemFont(ofSize: 15, weight: .bold)])
            XCTAssertLessThanOrEqual(label.size().width, 294, "\(language): \(label.string)")
        }
    }

    /// Taking the cards away, at a switch of profile, takes the one on screen with them.
    func test_clearingTheCards_takesTheOneOnScreenAway_andTheOnesWaiting() async throws {
        let presenter = presenter()
        presenter.show([card("Low Tide"), card("High Water")])
        await eventually("the first card is on screen") { presenter.window != nil }

        presenter.clear()

        XCTAssertNil(presenter.window)
        XCTAssertEqual(presenter.waiting, [])
        presenter.show([card("Third")])
        await eventually("and the next card still comes") { presenter.window?.card.name.text == "Third" }
    }

    /// Anything Remedia animates takes its timing from `RemediaMotion`. The
    /// card comes and goes in its `settle`.
    func test_aCard_comesAndGoes_inRemediaMotionsTime() async throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled, "with Reduce Motion it is simply there, and then gone")
        let presenter = presenter()
        presenter.show([card()])
        await eventually("the card is on screen") { presenter.window != nil }
        let window = try XCTUnwrap(presenter.window)

        let coming = try XCTUnwrap(window.card.content.layer.animation(forKey: "opacity"), "it comes as a fade")
        XCTAssertEqual(coming.duration, RemediaMotion.settle, accuracy: 0.001)
        XCTAssertEqual(window.card.content.alpha, 1)

        window.card.content.layer.removeAllAnimations()
        var gone = false
        window.leave { gone = true }
        let going = try XCTUnwrap(window.card.content.layer.animation(forKey: "opacity"), "and goes as one")
        XCTAssertEqual(going.duration, RemediaMotion.settle, accuracy: 0.001)
        XCTAssertEqual(window.card.content.alpha, 0)
        await eventually("and says when it has gone") { gone }
    }

    // MARK: - The switch in Settings

    private func signedInToJellyfin() throws {
        let account = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "new-title-cards-test",
                                              serverName: "Den", userID: "u1", userName: "scott")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
    }

    /// The cards can be switched on and off in Settings.
    /// Settings, Appearance has the switch, right after Top Shelf. It is on unless switched off.
    func test_settingsAppearance_hasASwitchForTheCards_onUnlessSwitchedOff() throws {
        try signedInToJellyfin()

        let rows = SettingsContent.remediaRows(for: .appearance)

        let at = try XCTUnwrap(rows.firstIndex { $0.id == "newTitleCards" }, "Appearance lists the row: \(rows.map(\.id))")
        XCTAssertEqual(rows[at].title, "New Title Cards")
        XCTAssertEqual(rows[at - 1].id, "topShelfStyle", "after Top Shelf: \(rows.map(\.id))")
        guard case .toggle(let isOn, let set, _) = rows[at].kind else { return XCTFail("a switch") }
        XCTAssertTrue(isOn(), "on as the app comes")
        XCTAssertTrue(RemediaNewTitleCards(center: NotificationCenter()).isOn())

        set(false)

        XCTAssertFalse(isOn())
        XCTAssertFalse(RemediaNewTitleCards(center: NotificationCenter()).isOn(), "and the cards go by it")
        set(true)
        XCTAssertTrue(RemediaNewTitleCards(center: NotificationCenter()).isOn())
        let text = try XCTUnwrap(SettingsDescriptorStore.descriptor(for: "newTitleCards"), "the left panel says what it is")
        XCTAssertTrue(text.description.contains("corner"), text.description)
    }

    /// The left panel holds three lines of a description. The switch's is in every language the
    /// app carries, and fits there in each. (`test_everyDescriptionFitsThePanel` finds a description
    /// in another language only where the English shown is the catalog's key.)
    func test_theSwitchsDescription_isInEveryLanguage_andFitsThePanel() throws {
        let english = try XCTUnwrap(SettingsDescriptorStore.descriptor(for: "newTitleCards")).description
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(languages.count, 8, "premise: the app carries its languages: \(languages)")
        for language in languages {
            // English is the catalog's key: the built app holds no entry for it.
            var text = english
            if language != "en" {
                let bundle = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
                text = bundle.localizedString(forKey: english, value: "none", table: nil)
                XCTAssertNotEqual(text, "none", "\(language) has no text for it")
                XCTAssertNotEqual(text, english, "\(language) shows the English")
            }
            let label = UILabel()
            label.font = SettingsLeftPanelView.descriptionFont
            label.numberOfLines = 0
            label.text = text
            let height = label.sizeThatFits(CGSize(width: SettingsLeftPanelView.width, height: .greatestFiniteMagnitude)).height
            XCTAssertLessThanOrEqual(Int((height / label.font.lineHeight).rounded()), SettingsLeftPanelView.descriptionLines, "\(language): \(text)")
        }
    }

    /// The cards are a Jellyfin server's: with none signed in there is nothing for the row to set.
    func test_withNoJellyfinServer_settingsHasNoSwitchForTheCards() throws {
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)

        XCTAssertFalse(SettingsContent.remediaRows(for: .appearance).contains { $0.id == "newTitleCards" })
    }
}
