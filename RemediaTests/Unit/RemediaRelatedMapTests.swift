// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import UIKit
import XCTest
@testable import Remedia

/// The related map: which six stand round a title and why, what the server is
/// asked, the page, its Home button, and the way in.
@MainActor
final class RemediaRelatedMapTests: XCTestCase {
    private typealias Map = RemediaRelatedMap
    private typealias Facts = RemediaRelatedMetadata
    private let providerID = "jellyfin:srv"

    // MARK: - Stand-ins

    private func title(_ id: String, kind: MediaKind = .movie, year: Int? = nil, runtime: TimeInterval? = nil,
                       genres: [String]? = nil, rating: String? = nil, overview: String? = nil,
                       provider: String? = nil) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: provider ?? providerID, itemID: id), kind: kind, title: id, sortTitle: nil,
                  overview: overview, year: year, contentRating: rating, runtime: runtime, parentRef: nil,
                  grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil, genres: genres)
    }

    private func person(_ id: String, _ name: String) -> MediaPerson {
        MediaPerson(id: id, name: name, role: nil, imageURL: nil, providerID: providerID)
    }

    /// The middle title: directed by Anna Voss, with Idris Calloway, of Lantern Field, a drama.
    private func middle(_ item: MediaItem? = nil) -> MediaItemDetail {
        MediaItemDetail(item: item ?? title("middle"), tagline: nil, genres: ["Drama"], studios: ["Lantern Field"],
                        cast: [person("a", "Idris Calloway")], directors: [person("d", "Anna Voss")], writers: [],
                        chapters: [], mediaSources: [], trailerURL: nil, contentRating: nil, nextEpisode: nil, collections: [])
    }

    private let byDirector = Facts(directors: [.init(id: "d", name: "Anna Voss")])
    private let byCast = Facts(cast: [.init(id: "a", name: "Idris Calloway")])
    private let byStudio = Facts(studios: ["Lantern Field"])
    private let byGenre = Facts(genres: ["Drama"])
    private let byNothing = Facts()

    private func related(_ entries: [(String, Facts)], kinds: [String: MediaKind] = [:]) -> RelatedContent {
        let items = entries.map { title($0.0, kind: kinds[$0.0] ?? .movie) }
        return RelatedContent(items: items, collection: nil,
                              remediaMetadata: Dictionary(zip(items.map(\.ref), entries.map(\.1)), uniquingKeysWith: { first, _ in first }))
    }

    private func held(_ name: String, _ ids: [String], kinds: [String: MediaKind] = [:]) -> Map.Held {
        (collection: title(name, kind: .collection), members: ids.map { title($0, kind: kinds[$0] ?? .movie) })
    }

    private func ids(_ neighbours: [Map.Neighbour]) -> [String] { neighbours.map(\.item.ref.itemID) }

    // MARK: - Which six, and why

    func test_theCollectionsNextFilm_leads_andTheFilmBefore_whenTheTitleIsItsLast() {
        let next = Map.collectionNeighbour(of: title("middle"), in: [held("Saga", ["first", "middle", "third"])])
        XCTAssertEqual(next?.item.ref.itemID, "third")
        XCTAssertEqual(next?.why, .collection("Saga"))
        let before = Map.collectionNeighbour(of: title("middle"), in: [held("Saga", ["first", "second", "middle"])])
        XCTAssertEqual(before?.item.ref.itemID, "second")
        let placed = Map.neighbours(of: middle(), related: related([("one", byDirector)]),
                                    collections: [held("Saga", ["first", "middle", "third"])])
        XCTAssertEqual(ids(placed), ["third", "one"])
    }

    func test_theSmallestCollectionWithAnotherFilm_isTheOneTaken_andASeriesIsPassedOver() {
        let found = Map.collectionNeighbour(of: title("middle"), in: [
            held("Everything", ["a", "b", "middle", "c", "d"]),
            held("Alone", ["middle"]),
            held("With a series", ["middle", "series"], kinds: ["series": .show]),
            held("Saga", ["middle", "sequel", "series"], kinds: ["series": .show]),
            held("Other", ["x", "y"])
        ])
        XCTAssertEqual(found?.item.ref.itemID, "sequel")
        XCTAssertEqual(found?.why, .collection("Saga"))
        XCTAssertNil(Map.collectionNeighbour(of: title("middle"), in: [held("Alone", ["middle"]), held("Other", ["x", "y"])]))
    }

    func test_aShow_hasNoCollectionNeighbour() {
        XCTAssertNil(Map.collectionNeighbour(of: title("middle", kind: .show), in: [held("Saga", ["middle", "next"])]))
    }

    func test_reasonsGoByTurns_eachKindInTheServersOrder() {
        let placed = Map.neighbours(of: middle(), related: related([
            ("genre1", byGenre), ("genre2", byGenre), ("director1", byDirector), ("none1", byNothing),
            ("cast1", byCast), ("director2", byDirector), ("studio1", byStudio), ("genre3", byGenre)
        ]), collections: [])
        XCTAssertEqual(ids(placed), ["director1", "cast1", "studio1", "genre1", "none1", "director2"])
        XCTAssertEqual(placed.map(\.why), [
            .shared(.director("Anna Voss")), .shared(.cast("Idris Calloway")), .shared(.studio("Lantern Field")),
            .shared(.genre("Drama")), .similar, .shared(.director("Anna Voss"))
        ])
    }

    func test_sixAtMost_andNeverTheMiddle_aCollection_anEpisode_orATitleTwice() {
        let placed = Map.neighbours(of: middle(), related: related([
            ("middle", byDirector), ("next", byDirector), ("box", byGenre), ("episode", byGenre), ("one", byGenre),
            ("one", byGenre), ("two", byGenre), ("three", byGenre), ("four", byGenre), ("five", byGenre), ("six", byGenre)
        ], kinds: ["box": .collection, "episode": .episode]), collections: [held("Saga", ["middle", "next"])])
        XCTAssertEqual(ids(placed), ["next", "one", "two", "three", "four", "five"])
        XCTAssertEqual(placed.first?.why, .collection("Saga"))
    }

    func test_fewerThanSix_whenTheServerHasFewer_andATitleOfAnotherServerIsLeftOut() {
        var content = related([("one", byGenre), ("two", byNothing)])
        let elsewhere = title("elsewhere", provider: "jellyfin:other")
        content = RelatedContent(items: content.items + [elsewhere], collection: nil, remediaMetadata: content.remediaMetadata)
        XCTAssertEqual(ids(Map.neighbours(of: middle(), related: content, collections: [])), ["one", "two"])
        XCTAssertTrue(Map.neighbours(of: middle(), related: related([]), collections: []).isEmpty)
    }

    func test_aShowInTheMiddle_hasItsSimilarShows() {
        let placed = Map.neighbours(of: middle(title("middle", kind: .show)),
                                    related: related([("show", byCast)], kinds: ["show": .show]), collections: [])
        XCTAssertEqual(placed.map(\.why), [.shared(.cast("Idris Calloway"))])
    }

    func test_theWordOnALine_andTheWholeReason() {
        XCTAssertEqual(Map.Why.collection("Saga").word, "Collection")
        XCTAssertEqual(Map.Why.collection("Saga").sentence, "Same collection: Saga")
        XCTAssertEqual(Map.Why.shared(.director("Anna Voss")).word, "Director")
        XCTAssertEqual(Map.Why.shared(.director("Anna Voss")).sentence, "Same director: Anna Voss")
        XCTAssertEqual(Map.Why.shared(.cast("Idris Calloway")).word, "Cast")
        XCTAssertEqual(Map.Why.shared(.studio("Lantern Field")).word, "Studio")
        XCTAssertEqual(Map.Why.shared(.genre("Drama")).word, "Genre")
        XCTAssertEqual(Map.Why.similar.word, "Similar")
        XCTAssertEqual(Map.Why.similar.sentence, "Similar")
    }

    func test_theFactsLine_leavesOutWhatATitleLacks() {
        XCTAssertEqual(Map.facts(of: title("a", year: 2021, runtime: 128 * 60, genres: ["Science Fiction", "Drama"], rating: "PG-13")),
                       "2021 · Science Fiction · PG-13 · 2h 8m")
        XCTAssertEqual(Map.facts(of: title("a", kind: .show, year: 2019, genres: [], rating: " ")), "2019")
        XCTAssertEqual(Map.facts(of: title("a")), "")
    }

    // MARK: - What the server is asked

    private func provider(_ fake: FakeJellyfinServer) -> JellyfinProvider {
        JellyfinProvider(serverID: "fixture", displayName: "Fixture", userID: "viewer",
                         client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture", transport: fake.transport))
    }

    func test_theServerIsAsked_forATitlesDetails_itsSimilarTitlesAsTheUser_andFourOfItsCollectionsAtMost() async throws {
        let fake = FakeJellyfinServer()
        fake.respond("/Items/m", body: #"{"Id":"m","Name":"Middle","Type":"Movie","Genres":["Drama"],"People":[{"Id":"d","Name":"Anna Voss","Type":"Director"}]}"#)
        fake.respond("/Items/m/Similar", body: #"{"Items":[{"Id":"s2","Name":"Two","Type":"Movie","Genres":["Drama"]},{"Id":"s1","Name":"One","Type":"Movie","People":[{"Id":"d","Name":"Anna Voss","Type":"Director"}]}]}"#)
        fake.respond("/Items/m/Collections", body: #"{"Items":[{"Id":"c1","Name":"C1","Type":"BoxSet"},{"Id":"c2","Name":"C2","Type":"BoxSet"},{"Id":"c3","Name":"C3","Type":"BoxSet"},{"Id":"c4","Name":"C4","Type":"BoxSet"},{"Id":"c5","Name":"C5","Type":"BoxSet"}]}"#)
        let three = #"{"Items":[{"Id":"m","Name":"Middle","Type":"Movie"},{"Id":"x","Name":"X","Type":"Movie"},{"Id":"y","Name":"Y","Type":"Movie"}]}"#
        for set in ["c1", "c3", "c4", "c5"] { fake.respond("/Items", query: ["parentId": set], body: three) }
        fake.respond("/Items", query: ["parentId": "c2"], body: #"{"Items":[{"Id":"m","Name":"Middle","Type":"Movie"},{"Id":"n","Name":"Next","Type":"Movie"}]}"#)
        let server = provider(fake)

        let loaded = try await Map.load(around: title("m", provider: server.id), from: server)

        XCTAssertEqual(loaded.detail.item.title, "Middle")
        XCTAssertEqual(ids(loaded.neighbours), ["n", "s1", "s2"])
        XCTAssertEqual(loaded.neighbours.map(\.why), [.collection("C2"), .shared(.director("Anna Voss")), .shared(.genre("Drama"))])
        let asked = fake.requests.compactMap { $0.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) } }
        let members = asked.filter { $0.path.hasSuffix("/Items") }.compactMap { $0.queryItems?.first { $0.name == "parentId" }?.value }
        XCTAssertEqual(members.sorted(), ["c1", "c2", "c3", "c4"])
        let similar = try XCTUnwrap(asked.first { $0.path.hasSuffix("/Similar") })
        XCTAssertEqual(similar.queryItems?.first { $0.name == "userId" }?.value, "viewer")
        XCTAssertEqual(asked.count, 7)
    }

    func test_aServerThatCannotSaySimilarTitles_isAFailedLoad() async {
        let fake = FakeJellyfinServer()
        fake.respond("/Items/m", body: #"{"Id":"m","Name":"Middle","Type":"Movie"}"#)
        fake.respond("/Items/m/Similar", status: 500)
        fake.respond("/Items/m/Collections", body: #"{"Items":[]}"#)
        let server = provider(fake)
        do {
            _ = try await Map.load(around: title("m", provider: server.id), from: server)
            XCTFail("a load with no similar titles answered")
        } catch {}
    }

    // MARK: - The page

    /// What a page's `load` answers, and what it was asked. A title named in `holds` waits until it is released.
    @MainActor
    private final class Loads {
        var answers: [String: Result<RemediaRelatedMap.Loaded, Error>] = [:]
        private(set) var asked: [String] = []
        var holds: Set<String> = []
        private var held: [String: CheckedContinuation<Void, Never>] = [:]

        func load(_ item: MediaItem) async throws -> RemediaRelatedMap.Loaded {
            let id = item.ref.itemID
            asked.append(id)
            if holds.contains(id) { await withCheckedContinuation { held[id] = $0 } }
            guard let answer = answers[id] else { throw MediaProviderError.notFound }
            return try answer.get()
        }

        func release(_ id: String) {
            holds.remove(id)
            held.removeValue(forKey: id)?.resume()
        }
    }

    /// A test's window, which can send focus where a test says: tvOS takes a focus request only from
    /// what holds focus already, and a window holds whatever is in focus on its page. With no target
    /// it is a plain window.
    private final class PageWindow: UIWindow {
        var target: UIView?
        override var preferredFocusEnvironments: [UIFocusEnvironment] {
            if let target { return [target] }
            return super.preferredFocusEnvironments
        }
    }

    private struct Opened {
        let host: UIViewController
        let map: RemediaRelatedMapViewController
        let loads: Loads
        let window: PageWindow
    }

    private var signedIn = true

    private func neighbour(_ id: String, _ why: Map.Why, kind: MediaKind = .movie) -> Map.Neighbour {
        Map.Neighbour(item: title(id, kind: kind, year: 2024, genres: ["Drama"], overview: "The plot of \(id)."), why: why)
    }

    /// Six related titles, as `neighbours` would place them.
    private var six: [Map.Neighbour] {
        [neighbour("saga2", .collection("Saga")), neighbour("director1", .shared(.director("Anna Voss"))),
         neighbour("cast1", .shared(.cast("Idris Calloway"))), neighbour("studio1", .shared(.studio("Lantern Field"))),
         neighbour("genre1", .shared(.genre("Drama"))), neighbour("none1", .similar)]
    }

    /// A map on screen, presented by a page of the test's own, with `start` in the middle.
    private func opened(_ start: MediaItem? = nil, returnsToPage: Bool = true, holding: Set<String> = [],
                        answers: [String: Result<Map.Loaded, Error>]? = nil) async throws -> Opened {
        let start = start ?? title("middle", year: 2021, runtime: 128 * 60, genres: ["Drama"], rating: "PG-13", overview: "A plot.")
        let loads = Loads()
        loads.answers = answers ?? [start.ref.itemID: .success(Map.Loaded(detail: middle(start), neighbours: six))]
        loads.holds = holding
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = PageWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        let map = RemediaRelatedMapViewController(start: start, returnsToPage: returnsToPage, load: { try await loads.load($0) },
                                                  isCurrentUser: { [unowned self] in self.signedIn })
        host.present(map, animated: false)
        addTeardownBlock { @MainActor in
            host.dismiss(animated: false)
            window.isHidden = true
            window.rootViewController = nil
            appWindow?.makeKey()
        }
        // A test acts only once UIKit has told the map that it appeared: the map asks then whose it is.
        await eventually { map.didAppear }
        XCTAssertTrue(map.didAppear, "the map never appeared")
        return Opened(host: host, map: map, loads: loads, window: window)
    }

    private func eventually(_ arrived: () -> Bool) async {
        for _ in 0..<150 where !arrived() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func place(_ tile: UIView) -> CGRect { CGRect(origin: CGPoint(x: tile.center.x - tile.bounds.width / 2, y: tile.center.y - tile.bounds.height / 2), size: tile.bounds.size) }

    func test_theMap_showsItsTitleInTheMiddle_andSixRelatedTitles_eachOnALineWithItsWord() async throws {
        let page = try await opened()
        await eventually { page.map.around.count == 6 }

        XCTAssertEqual(place(page.map.middle), RemediaRelatedMapViewController.middleFrame)
        XCTAssertEqual(page.map.around.map { $0.tile.item.ref.itemID }, ["saga2", "director1", "cast1", "studio1", "genre1", "none1"])
        XCTAssertEqual(page.map.around.map { place($0.tile) }, RemediaRelatedMapViewController.slots.map(\.frame))
        XCTAssertEqual(page.map.around.map(\.link.text), ["Collection", "Director", "Cast", "Studio", "Genre", "Similar"])
        XCTAssertTrue(page.map.around.allSatisfy { $0.tile.alpha == 1 && $0.link.alpha == 1 && $0.tile.superview === page.map.view })
        XCTAssertEqual(page.map.words.overText, "EXPLORE")
        XCTAssertEqual(page.map.words.nameText, "middle")
        XCTAssertEqual(page.map.words.factsText, "2021 · Drama · PG-13 · 2h 8m")
        XCTAssertEqual(page.map.words.plotText, "A plot.")
        XCTAssertNil(page.map.words.noteText)
        XCTAssertEqual(page.loads.asked, ["middle"])
        // No poster stands under another, the words or a line's word: a view over a poster keeps focus from it.
        page.map.view.layoutIfNeeded()
        let frames = page.map.around.map { place($0.tile) } + [place(page.map.middle)]
        for (index, frame) in frames.enumerated() {
            XCTAssertTrue(frames[(index + 1)...].allSatisfy { !$0.intersects(frame) }, "posters overlap")
            XCTAssertFalse(page.map.words.frame.intersects(frame.insetBy(dx: -16, dy: 0)), "the words run under a poster")
            XCTAssertTrue(CGRect(x: 0, y: 0, width: 1920, height: 1080).contains(frame.insetBy(dx: -12, dy: -12)), "a poster in focus leaves the screen")
        }
    }

    func test_focusStartsOnTheMiddle() async throws {
        let page = try await opened()
        await eventually {
            if !page.window.isKeyWindow { page.window.makeKey() }
            return UIFocusSystem.focusSystem(for: page.map.view)?.focusedItem === page.map.middle
        }
        XCTAssertTrue(UIFocusSystem.focusSystem(for: page.map.view)?.focusedItem === page.map.middle)
    }

    func test_theWordsOnTheLeft_areTheTitlesInFocus_andItsLineIsLit() async throws {
        let page = try await opened()
        await eventually { page.map.around.count == 6 }

        page.map.focused(page.map.around[1].tile)
        XCTAssertEqual(page.map.words.overText, "SAME DIRECTOR: ANNA VOSS")
        XCTAssertEqual(page.map.words.nameText, "director1")
        XCTAssertEqual(page.map.words.plotText, "The plot of director1.")
        XCTAssertEqual(page.map.around.map(\.link.isLit), [false, true, false, false, false, false])

        page.map.focused(page.map.around[5].tile)
        XCTAssertEqual(page.map.words.overText, "SIMILAR")
        XCTAssertEqual(page.map.around.map(\.link.isLit), [false, false, false, false, false, true])

        page.map.focused(page.map.middle)
        XCTAssertEqual(page.map.words.overText, "EXPLORE")
        XCTAssertEqual(page.map.words.nameText, "middle")
        XCTAssertEqual(page.map.around.map(\.link.isLit), [Bool](repeating: false, count: 6))
    }

    /// A light runs once from the middle, through the word, to the poster in focus, and only
    /// on the line of the poster in focus now. The steady highlight stays after it.
    func test_aLightRunsOnce_fromTheMiddleToThePosterInFocus_andOnlyOnItsLine() async throws {
        let page = try await opened()
        await eventually { page.map.around.count == 6 }
        // Right after the app starts, tvOS holds focus back for a moment: the map's window is key and
        // nothing holds focus. When it lets go, focus lands on the map's middle, and the map rightly takes
        // the light off a line that was lit by hand (seen 30 and 49 ms into this test's last wait, when
        // this class was the first on a simulator). So no line is lit before tvOS's focus is on the map.
        await eventually {
            if !page.window.isKeyWindow { page.window.makeKey() }
            return inFocus(page.map) === page.map.middle
        }
        XCTAssertTrue(inFocus(page.map) === page.map.middle, "premise: tvOS's focus is on the map")
        let links = page.map.around.map(\.link)
        XCTAssertTrue(links.allSatisfy { $0.tracing == nil }, "nothing runs before focus is on a related title")

        page.map.focused(page.map.around[1].tile)
        let run = try XCTUnwrap(links[1].tracing, "a light runs on the line of the poster in focus")
        XCTAssertEqual(run.duration, RemediaMotion.settle)
        XCTAssertEqual((run as? CAAnimationGroup)?.animations?.map(\.duration), [RemediaMotion.settle, RemediaMotion.settle])
        XCTAssertTrue(run.isRemovedOnCompletion, "it runs once and is gone")
        // From the middle's edge to the poster's, which is the other way round from the line itself.
        let middle = RemediaRelatedMapViewController.middleFrame, slot = RemediaRelatedMapViewController.slots[1].frame
        XCTAssertEqual(links[1].traced.from.x, middle.maxX, accuracy: 0.5)
        XCTAssertEqual(links[1].traced.to.x, slot.minX, accuracy: 0.5)
        // Lighting the line it is on again does not start it over.
        page.map.focused(page.map.around[1].tile)
        XCTAssertTrue(links[1].tracing === run)

        // Focus moves on before it has finished: only the new line's light runs.
        page.map.focused(page.map.around[4].tile)
        XCTAssertNil(links[1].tracing, "the light on a line focus has left stops")
        XCTAssertNotNil(links[4].tracing)
        XCTAssertEqual(links.map { $0.tracing != nil }, [false, false, false, false, true, false])

        // Select while it runs: the poster is the middle at once.
        page.map.chose(page.map.around[4].tile)
        XCTAssertEqual(page.map.middle.item.ref.itemID, "genre1")

        // Once it has run, the steady highlight is what stays.
        page.map.back()
        page.map.focused(page.map.around[2].tile)
        try await Task.sleep(for: .milliseconds(Int(RemediaMotion.settle * 1000) + 300))
        XCTAssertNil(page.map.around[2].link.tracing)
        XCTAssertTrue(page.map.around[2].link.isLit)
        XCTAssertEqual(page.map.around[2].link.traceEnd, 0, "the light is not left on the line")
    }

    /// tvOS's own move from the middle is to the upper title, which stands nearer (seen in a walk).
    func test_leftAndRightFromTheMiddle_leadToTheTitleBesideIt_andOnlyFromTheMiddle() async throws {
        let page = try await opened()
        await eventually { page.map.around.count == 6 }
        page.map.view.layoutIfNeeded()
        page.map.focused(page.map.middle)
        let middle = RemediaRelatedMapViewController.middleFrame
        for (index, guide) in page.map.beside.enumerated() {
            XCTAssertTrue(guide.isEnabled)
            XCTAssertTrue(guide.preferredFocusEnvironments.first === page.map.around[index].tile)
            XCTAssertEqual(place(page.map.around[index].tile).midY, middle.midY, accuracy: 1, "the title beside the middle")
            XCTAssertEqual(guide.layoutFrame.minY, middle.minY)
            XCTAssertEqual(guide.layoutFrame.height, middle.height)
            XCTAssertFalse(guide.layoutFrame.intersects(middle))
            XCTAssertTrue(page.map.around.allSatisfy { !guide.layoutFrame.intersects(place($0.tile).insetBy(dx: -12, dy: -12)) })
        }
        XCTAssertLessThan(page.map.beside[0].layoutFrame.maxX, middle.minX)
        XCTAssertGreaterThan(page.map.beside[1].layoutFrame.minX, middle.maxX)
        page.map.focused(page.map.around[2].tile)
        XCTAssertTrue(page.map.beside.allSatisfy { !$0.isEnabled }, "a move towards the middle reaches the middle")
    }

    func test_choosingARelatedTitle_makesItsPosterTheMiddle_andMenuGoesBackWithNoNewRequest() async throws {
        let page = try await opened(holding: ["cast1"])
        page.loads.answers["cast1"] = .success(Map.Loaded(detail: middle(title("cast1")), neighbours: [
            neighbour("middle", .shared(.cast("Idris Calloway"))), neighbour("other", .similar)
        ]))
        await eventually { page.map.around.count == 6 }
        let chosen = page.map.around[2].tile
        let first = page.map.middle
        let others = page.map.around.map(\.tile).filter { $0 !== chosen }

        page.map.chose(chosen)

        XCTAssertTrue(page.map.middle === chosen, "the poster that was chosen is the one in the middle")
        XCTAssertEqual(place(chosen), RemediaRelatedMapViewController.middleFrame, "and it is on its way there")
        XCTAssertTrue(chosen.isUserInteractionEnabled)
        XCTAssertTrue(page.map.around.isEmpty, "what stood round the old middle has left")
        XCTAssertTrue((others + [first]).allSatisfy { !$0.isUserInteractionEnabled && $0.alpha == 0 })
        XCTAssertEqual(page.map.trail.map(\.ref.itemID), ["middle", "cast1"])
        // A poster that is leaving takes no press.
        page.map.chose(others[0])
        XCTAssertEqual(page.map.trail.map(\.ref.itemID), ["middle", "cast1"])

        page.loads.release("cast1")
        await eventually { page.map.around.count == 2 }
        XCTAssertEqual(page.map.around.map { $0.tile.item.ref.itemID }, ["middle", "other"])
        XCTAssertEqual(page.map.around.map { place($0.tile) }, RemediaRelatedMapViewController.slots.prefix(2).map(\.frame))
        await eventually { first.superview == nil }
        XCTAssertTrue((others + [first]).allSatisfy { $0.superview == nil }, "the posters that left are gone from the page")

        // Menu: the title before, by the poster that is on the page, with what the server said of it kept.
        let back = page.map.around[0].tile
        page.map.back()
        XCTAssertTrue(page.map.middle === back)
        XCTAssertEqual(page.map.trail.map(\.ref.itemID), ["middle"])
        XCTAssertEqual(page.map.around.map { $0.tile.item.ref.itemID }, ["saga2", "director1", "cast1", "studio1", "genre1", "none1"])
        // And the same title again asks nothing.
        page.map.chose(page.map.around[2].tile)
        await eventually { page.map.around.count == 2 }
        XCTAssertEqual(page.loads.asked, ["middle", "cast1"])
    }

    func test_menuOnTheFirstTitle_closesTheMap() async throws {
        let page = try await opened()
        await eventually { page.map.around.count == 6 }
        page.map.back()
        await eventually { page.host.presentedViewController == nil }
        XCTAssertNil(page.host.presentedViewController)
    }

    func test_selectOnTheMiddle_closesAMapOpenedFromThatTitlesPage_andOpensThePageOfAnyOtherTitle() async throws {
        let page = try await opened()
        page.loads.answers["genre1"] = .success(Map.Loaded(detail: middle(title("genre1")), neighbours: []))
        await eventually { page.map.around.count == 6 }
        page.map.chose(page.map.around[4].tile)
        page.map.chose(page.map.middle)
        await eventually { page.map.presentedViewController is PreviewCarouselViewController }
        XCTAssertTrue(page.map.presentedViewController is PreviewCarouselViewController, "another title's page opens over the map")
        page.map.dismiss(animated: false)
        await eventually { page.map.presentedViewController == nil }

        page.map.back()
        page.map.chose(page.map.middle)
        await eventually { page.host.presentedViewController == nil }
        XCTAssertNil(page.host.presentedViewController, "the map closes back onto the page it was opened from")
    }

    func test_aMapNotOpenedFromItsTitlesPage_opensThatPage() async throws {
        let page = try await opened(returnsToPage: false)
        await eventually { page.map.around.count == 6 }
        page.map.chose(page.map.middle)
        await eventually { page.map.presentedViewController is PreviewCarouselViewController }
        XCTAssertTrue(page.map.presentedViewController is PreviewCarouselViewController)
    }

    func test_aTitleWithNothingRelated_saysSo_andALoadThatFails_saysThat() async throws {
        let empty = try await opened(answers: ["middle": .success(Map.Loaded(detail: middle(), neighbours: []))])
        await eventually { empty.map.words.noteText != nil }
        XCTAssertEqual(empty.map.words.noteText, "Nothing related yet.")
        XCTAssertTrue(empty.map.around.isEmpty)
        empty.host.dismiss(animated: false)
        await eventually { empty.host.presentedViewController == nil }

        let failed = try await opened(answers: [:])
        await eventually { failed.map.words.noteText != nil }
        XCTAssertEqual(failed.map.words.noteText, "Couldn't load related titles.")
        XCTAssertTrue(failed.map.around.isEmpty)
        XCTAssertEqual(failed.map.words.nameText, "middle", "the title is still there to select")
    }

    /// The titles are what the server lists for whoever opened the map.
    func test_anAnswerThatLandsAfterASwitchOfProfile_isNotDrawn_andTheMapLeaves() async throws {
        let page = try await opened(holding: ["middle"])
        await eventually { page.loads.asked == ["middle"] }
        signedIn = false
        page.loads.release("middle")
        await eventually { page.host.presentedViewController == nil }
        XCTAssertNil(page.host.presentedViewController, "the map leaves")
        XCTAssertTrue(page.map.around.isEmpty, "and nothing of the user before is drawn")
    }

    func test_aMapWhoseSignInHasGone_takesNoPress() async throws {
        let page = try await opened()
        await eventually { page.map.around.count == 6 }
        signedIn = false
        page.map.chose(page.map.around[0].tile)
        XCTAssertEqual(page.map.trail.map(\.ref.itemID), ["middle"], "the press is not taken")
        // A request begins a turn of the main queue after it is made: wait before saying none was.
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(page.loads.asked, ["middle"], "nothing is asked as a sign-in that is no longer the app's")
        await eventually { page.host.presentedViewController == nil }
        XCTAssertNil(page.host.presentedViewController)
    }

    func test_menu_asASignInThatHasGone_goesNowhere_andTheMapLeaves() async throws {
        let page = try await opened()
        page.loads.answers["cast1"] = .success(Map.Loaded(detail: middle(title("cast1")), neighbours: [neighbour("other", .similar)]))
        await eventually { page.map.around.count == 6 }
        page.map.chose(page.map.around[2].tile)
        await eventually { page.map.around.count == 1 }
        signedIn = false
        page.map.back()
        XCTAssertEqual(page.map.trail.map(\.ref.itemID), ["middle", "cast1"], "Menu does not go back to what the user before saw")
        XCTAssertTrue(page.map.around.isEmpty)
        await eventually { page.host.presentedViewController == nil }
        XCTAssertNil(page.host.presentedViewController)
    }

    /// Asked to dismiss, a page with another over it dismisses only that one.
    func test_aMapWithATitlesPageOverIt_leavesWhole_whenAnAnswerLandsForASignInThatHasGone() async throws {
        let page = try await opened(holding: ["genre1"])
        page.loads.answers["genre1"] = .success(Map.Loaded(detail: middle(title("genre1")), neighbours: [neighbour("late", .similar)]))
        await eventually { page.map.around.count == 6 }
        page.map.chose(page.map.around[4].tile)
        page.map.chose(page.map.middle)
        await eventually { page.map.presentedViewController is PreviewCarouselViewController }
        XCTAssertTrue(page.map.presentedViewController is PreviewCarouselViewController)
        signedIn = false
        page.loads.release("genre1")
        await eventually { page.host.presentedViewController == nil }
        XCTAssertNil(page.host.presentedViewController, "the map leaves, with the page over it")
        XCTAssertTrue(page.map.around.isEmpty)
    }

    func test_selectOnTheTitleTheMapWasOpenedFrom_closesTheMap_howeverFarTheTrailHasGone() async throws {
        let page = try await opened()
        page.loads.answers["cast1"] = .success(Map.Loaded(detail: middle(title("cast1")), neighbours: [neighbour("middle", .similar)]))
        await eventually { page.map.around.count == 6 }
        page.map.chose(page.map.around[2].tile)
        await eventually { page.map.around.count == 1 }
        page.map.chose(page.map.around[0].tile)
        await eventually { page.map.around.count == 6 }
        XCTAssertEqual(page.map.trail.map(\.ref.itemID), ["middle", "cast1", "middle"])
        page.map.chose(page.map.middle)
        await eventually { page.host.presentedViewController == nil }
        XCTAssertNil(page.host.presentedViewController)
    }

    /// Coming back from the player, focus is where it was.
    func test_focusComesBack_toTheTitleItWasOn_whileThatTitleIsStillOnThePage() async throws {
        let page = try await opened(holding: ["studio1"])
        await eventually { page.map.around.count == 6 }
        let tile = page.map.around[3].tile
        page.map.focused(tile)
        XCTAssertTrue(page.map.preferredFocusEnvironments.first === tile)
        page.map.focused(page.map.middle)
        XCTAssertTrue(page.map.preferredFocusEnvironments.first === page.map.middle)
        page.map.focused(page.map.around[0].tile)
        let leaving = page.map.around[0].tile
        page.map.chose(tile)
        XCTAssertTrue(page.map.preferredFocusEnvironments.first === tile, "the chosen poster is the middle")
        XCTAssertFalse(page.map.preferredFocusEnvironments.first === leaving, "a poster that is leaving is not preferred")
    }

    func test_anAnswerForATitleThatIsNoLongerTheMiddle_isDropped() async throws {
        let page = try await opened(holding: ["director1"])
        page.loads.answers["director1"] = .success(Map.Loaded(detail: middle(title("director1")), neighbours: [neighbour("late", .similar)]))
        await eventually { page.map.around.count == 6 }
        page.map.chose(page.map.around[1].tile)
        page.map.back()
        XCTAssertEqual(page.map.around.count, 6)
        page.loads.release("director1")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(page.map.around.map { $0.tile.item.ref.itemID }, ["saga2", "director1", "cast1", "studio1", "genre1", "none1"])
        XCTAssertEqual(page.map.middle.item.ref.itemID, "middle")
    }

    func test_aLongNameAndPlot_stayOnTheLeft_andOnTheScreen() async throws {
        let long = title(String(repeating: "Donaudampfschifffahrtsgesellschaft ", count: 4), year: 2021, runtime: 7000,
                         genres: ["Dokumentarfilm über Binnenschifffahrt"], rating: "FSK 12",
                         overview: String(repeating: "Eine sehr lange Beschreibung der Handlung. ", count: 30))
        let page = try await opened(long, answers: [long.ref.itemID: .success(Map.Loaded(detail: middle(long), neighbours: six))])
        await eventually { page.map.around.count == 6 }
        page.map.view.layoutIfNeeded()
        let words = page.map.words.frame
        XCTAssertGreaterThan(words.height, 200)
        XCTAssertTrue(CGRect(x: 80, y: 60, width: 380, height: 960).contains(words), "the words are \(words)")
    }

    // MARK: - Home

    /// The word on a pill.
    private func word(on pill: UIView) -> String? { descendants(of: pill).compactMap { ($0 as? UILabel)?.text }.first }

    /// Select on a pill, as its own recognizer sends it.
    private func press(_ pill: PopupPillButton, file: StaticString = #filePath, line: UInt = #line) throws {
        let pressed = NSSelectorFromString("pressed")
        _ = try XCTUnwrap(pill.responds(to: pressed) ? pressed : nil, "the button is pressed another way now", file: file, line: line)
        pill.perform(pressed)
    }

    private func inFocus(_ map: RemediaRelatedMapViewController) -> UIFocusItem? {
        UIFocusSystem.focusSystem(for: map.view)?.focusedItem
    }

    /// Puts focus on `view` through the page's window, which sends it there: the map prefers its middle or
    /// a related title, never its button, and tvOS takes no request from a view that does not hold focus.
    private func focus(_ view: UIView, on page: Opened) async {
        guard view.window === page.window else { return }
        page.window.target = view
        defer { page.window.target = nil }
        await eventually {
            if !page.window.isKeyWindow { page.window.makeKey() }
            if inFocus(page.map) !== view {
                page.window.setNeedsFocusUpdate()
                page.window.updateFocusIfNeeded()
            }
            return inFocus(page.map) === view
        }
    }

    private func shell(under controller: UIViewController) -> RootShellViewController? {
        (controller as? RootShellViewController) ?? controller.children.lazy.compactMap { self.shell(under: $0) }.first
    }

    /// A page the map is opened over, presented as a title's page is, or full screen as the Time Machine
    /// is. It says when UIKit has told it that it has gone: a title's page puts back the posters of the
    /// row it was opened from only then.
    private final class Under: UIViewController {
        private(set) var gone = false

        init(_ style: UIModalPresentationStyle = .overFullScreen) {
            super.init(nibName: nil, bundle: nil)
            modalPresentationStyle = style
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            gone = true
        }
    }

    /// The app's own shell, in the app's own window, past the first screen and ready as it is with a
    /// Jellyfin server signed in. Home is asked of the app's root view, and a window of the test's has none.
    /// The app's shell is every test's, so it is put back on Home afterwards.
    private func appsShell() async throws -> (root: UIViewController, shell: RootShellViewController) {
        let defaults = UserDefaults.standard, wasSetUp = defaults.object(forKey: "setupComplete")
        let links = DeepLinkHandler.shared, wasReady = links.isShellReady
        addTeardownBlock { @MainActor in
            UserDefaults.standard.set(wasSetUp, forKey: "setupComplete")
            links.isShellReady = wasReady
            RemediaSiri.forget()
        }
        defaults.set(true, forKey: "setupComplete")   // past the first screen
        links.isShellReady = true                      // what a sign-in to a Jellyfin server says of the shell
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let root = try XCTUnwrap(scene.windows.compactMap(\.rootViewController).first { String(describing: type(of: $0)).contains("ContentView") },
                                 "the app's own root view")
        root.viewIfLoaded?.window?.makeKey()   // the root view closes what is open over the key window's root
        await eventually { self.shell(under: root) != nil }
        let shell = try XCTUnwrap(self.shell(under: root), "the app's shell")
        addTeardownBlock { @MainActor in
            root.dismiss(animated: false)
            shell.onTabChange?(.home)
            await self.eventually { shell.currentTab == .home }
        }
        if shell.currentTab != .home {   // where an earlier test left it
            shell.onTabChange?(.home)
            await eventually { shell.currentTab == .home }
        }
        XCTAssertEqual(shell.currentTab, .home, "premise: the app opens on Home")
        return (root, shell)
    }

    private func eventually(within seconds: Double, _ arrived: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !arrived(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// A Jellyfin server signed in as the store has it, with a film library whose newest films are a row
    /// of Home: the app's own Home then has something that takes focus. No real server is asked anything.
    /// The library's tab in the side menu.
    private func signedInWithARowOnHome() async throws -> SidebarTab {
        let links = DeepLinkHandler.shared, wasReady = links.isShellReady
        let server = StubMediaProvider(id: "jellyfin:scope-test", kind: .jellyfin)   // the server the account below names
        let films = (0..<3).map { title("film-\($0)", year: 2025, runtime: 6000, provider: server.id) }
        server.libraryList = [MediaLibrary(id: "films", providerID: server.id, title: "Films", kind: .movies)]
        server.hubsByLibrary = ["films": [MediaHub(id: "films.recentlyAdded", providerID: server.id,
                                                   title: "Recently Added in Films", style: .shelf, items: films)]]
        MediaProviderRegistry.shared.register(server)
        let account = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "scope-test",
                                              serverName: "Den", userID: "u1", userName: "viewer")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        addTeardownBlock { @MainActor in
            MediaProviderRegistry.shared.unregister(providerID: server.id)
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
            ServerDataStore.shared.reload()
            links.isShellReady = wasReady   // a sign-in says that the shell is ready
        }
        let store = ServerDataStore.shared
        store.reload()
        await eventually { !store.isLoading && !store.homeRows.isEmpty }
        XCTAssertFalse(store.homeRows.isEmpty, "premise: the server's row is Home's")
        return .providerLibrary(providerID: server.id, libraryID: "films")
    }

    /// What holds focus, as a view: the app's own Home is hosted by SwiftUI, whose focus items are no views.
    private func focusedView(in window: UIWindow) -> UIView? {
        var item: UIFocusEnvironment? = UIFocusSystem.focusSystem(for: window)?.focusedItem
        while let current = item {
            if let view = current as? UIView { return view }
            if let controller = current as? UIViewController { return controller.viewIfLoaded }
            item = current.parentFocusEnvironment
        }
        return nil
    }

    /// The app's own shell with its side menu, its window, and the strip at the screen's left edge that
    /// opens the side menu: Left from a page lands on it, and the shell hides it while the page has not held focus.
    private struct AppsShell {
        let root: UIViewController
        let shell: RootShellViewController
        let sidebar: ShellSidebarViewController
        let window: UIWindow
        let wayBack: UIView
        let films: SidebarTab   // the signed-in server's film library, as a tab
    }

    /// Whether focus is in the page the shell shows: inside the shell, and neither in its side menu nor on
    /// the strip that opens it. A window that took key from the app's own is made to give it back first.
    private func focusIsInThePage(of app: AppsShell) -> Bool {
        if !app.window.isKeyWindow {
            app.window.makeKey()
            UIFocusSystem.focusSystem(for: app.window)?.updateFocusIfNeeded()   // at once, as when UIKit hands key back
        }
        guard let view = focusedView(in: app.window) else { return false }
        return view.isDescendant(of: app.shell.view) && !view.isDescendant(of: app.sidebar.view) && view !== app.wayBack
    }

    private func whatHoldsFocus(in app: AppsShell) -> String {
        guard let view = focusedView(in: app.window) else { return "nothing" }
        let place = view.isDescendant(of: app.sidebar.view) ? "in the side menu" : view === app.wayBack ? "the strip at the left edge"
            : view.isDescendant(of: app.shell.view) ? "in the page" : "outside the shell"
        return "\(type(of: view)) \(place)"
    }

    /// The app's own shell on Home, signed in, with focus in Home's page.
    private func appsShellWithFocusInHome() async throws -> AppsShell {
        let films = try await signedInWithARowOnHome()
        let (root, shell) = try await appsShell()
        let window = try XCTUnwrap(root.viewIfLoaded?.window, "the app's own window")
        let sidebar = try XCTUnwrap(shell.children.compactMap { $0 as? ShellSidebarViewController }.first, "the shell's side menu")
        let wayBack = try XCTUnwrap(shell.view.subviews.first { String(describing: type(of: $0)) == "EdgeCatcherView" },
                                    "the strip at the left edge that opens the side menu")
        let app = AppsShell(root: root, shell: shell, sidebar: sidebar, window: window, wayBack: wayBack, films: films)
        addTeardownBlock { @MainActor in if sidebar.isExpanded { sidebar.onCollapseRequested?() } }
        await eventually(within: 8) { self.focusIsInThePage(of: app) }
        XCTAssertTrue(focusIsInThePage(of: app), "premise: focus is in Home's page, and it is on: \(whatHoldsFocus(in: app))")
        return app
    }

    /// A title's page over `presenter`, and the map over that.
    private func mapOverATitlesPage(over presenter: UIViewController) async throws -> (titlePage: Under, map: RemediaRelatedMapViewController) {
        let titlePage = Under()
        presenter.present(titlePage, animated: false)
        await eventually { titlePage.viewIfLoaded?.window != nil }
        let start = title("middle"), loads = Loads()
        loads.answers = ["middle": .success(Map.Loaded(detail: middle(start), neighbours: six))]
        let map = RemediaRelatedMapViewController(start: start, returnsToPage: true, load: { try await loads.load($0) },
                                                  isCurrentUser: { [unowned self] in self.signedIn })
        titlePage.present(map, animated: false)
        await eventually { map.didAppear }
        XCTAssertTrue(map.didAppear, "the map never appeared")
        return (titlePage, map)
    }

    /// The map has a button that returns to Home. It stands under the middle, inside the
    /// middle's width: Down from the middle is then tvOS's own move, and the middle stays the nearer of
    /// the two from a lower poster. It lies over no poster: a view over a poster's frame keeps focus from it.
    func test_theMapHasAHomeButton_underTheMiddle_andOverNoPoster() async throws {
        let page = try await opened()
        await eventually { page.map.around.count == 6 }
        page.map.view.layoutIfNeeded()
        let home = page.map.home, middle = RemediaRelatedMapViewController.middleFrame

        XCTAssertTrue(home.superview === page.map.view, "the button is not on the map")
        XCTAssertEqual(word(on: home), "Home")
        XCTAssertEqual(home.accessibilityLabel, "Home")
        XCTAssertTrue(home.accessibilityTraits.contains(.button))
        XCTAssertTrue(home.canBecomeFocused)
        XCTAssertEqual(home.frame.midX, middle.midX, accuracy: 1)
        XCTAssertGreaterThan(home.frame.minX, middle.minX)
        XCTAssertLessThan(home.frame.maxX, middle.maxX)
        XCTAssertGreaterThan(home.frame.minY, middle.maxY + 12, "clear of the middle in focus")
        XCTAssertTrue(CGRect(x: 80, y: 60, width: 1760, height: 960).contains(home.frame), "the button is at \(home.frame)")
        let posters = page.map.around.map { place($0.tile) } + [middle]
        XCTAssertTrue(posters.allSatisfy { !$0.insetBy(dx: -12, dy: -12).intersects(home.frame.insetBy(dx: -6, dy: -6)) },
                      "the button lies over a poster")
        XCTAssertFalse(page.map.words.frame.intersects(home.frame), "the button lies over the words")
        XCTAssertTrue(page.map.beside.allSatisfy { !$0.layoutFrame.intersects(home.frame) })
    }

    /// Focus starts on the middle, as before, and the button takes it when it is sent there: nothing lies
    /// over it. With focus on it the words stay the middle's, and Menu still goes back one title. No test
    /// has tvOS's own moves: that Down from the middle lands on the button is for a walk.
    func test_theHomeButton_takesFocusOnlyWhenSentThere_andMenuStillGoesBackOneTitleFromIt() async throws {
        let page = try await opened()
        page.loads.answers["cast1"] = .success(Map.Loaded(detail: middle(title("cast1")), neighbours: [neighbour("other", .similar)]))
        await eventually { page.map.around.count == 6 }
        await eventually {
            if !page.window.isKeyWindow { page.window.makeKey() }
            return inFocus(page.map) === page.map.middle
        }
        XCTAssertTrue(inFocus(page.map) === page.map.middle, "focus starts on the middle")
        XCTAssertTrue(page.map.preferredFocusEnvironments.first === page.map.middle)

        page.map.chose(page.map.around[2].tile)
        await eventually { page.map.around.count == 1 }
        XCTAssertEqual(page.map.trail.map(\.ref.itemID), ["middle", "cast1"])
        XCTAssertTrue(page.map.preferredFocusEnvironments.first === page.map.middle, "nor is the button preferred after a choice")

        let home = page.map.home
        await focus(home, on: page)
        XCTAssertTrue(inFocus(page.map) === home, "the button cannot take focus")
        XCTAssertEqual(page.map.words.overText, "EXPLORE")
        XCTAssertEqual(page.map.words.nameText, "cast1", "the words stay the middle's")
        XCTAssertTrue(page.map.around.allSatisfy { !$0.link.isLit })

        XCTAssertTrue(page.map.handleMenuBack(), "Menu is the map's with focus on its button")
        XCTAssertEqual(page.map.trail.map(\.ref.itemID), ["middle"], "and goes back one title")
        XCTAssertTrue(page.host.presentedViewController === page.map, "the map stays")
        await eventually {
            if !page.window.isKeyWindow { page.window.makeKey() }
            return inFocus(page.map) === page.map.middle
        }
        XCTAssertTrue(inFocus(page.map) === page.map.middle, "focus is on the title Menu went back to")
    }

    /// Nothing stands under the foot of a column for tvOS to find, so a guide there leads Down to Home,
    /// while a related title is in focus. From the middle the button is tvOS's own move. No test has tvOS's
    /// own moves: this pins where each guide lies, where it points and when it is on.
    func test_downFromTheFootOfEachColumn_leadsToHome_whileARelatedTitleIsInFocus() async throws {
        let page = try await opened()
        await eventually { page.map.around.count == 6 }
        page.map.view.layoutIfNeeded()
        let home = page.map.home, slots = RemediaRelatedMapViewController.slots.map(\.frame)
        XCTAssertEqual(page.map.below.count, 2)

        page.map.focused(page.map.around[4].tile)
        for (index, guide) in page.map.below.enumerated() {
            let lower = slots[4 + index], level = slots[index]
            XCTAssertTrue(guide.owningView === page.map.view, "the guide is not on the map")
            XCTAssertTrue(guide.isEnabled)
            XCTAssertTrue(guide.preferredFocusEnvironments?.first === home, "the guide does not lead to Home")
            XCTAssertEqual(guide.layoutFrame.minX, lower.minX)
            XCTAssertEqual(guide.layoutFrame.width, lower.width)
            XCTAssertGreaterThanOrEqual(guide.layoutFrame.minY, lower.maxY + 12, "clear of the lower poster in focus")
            XCTAssertGreaterThan(guide.layoutFrame.height, 0)
            XCTAssertLessThanOrEqual(guide.layoutFrame.maxY, 1080)
            // With no lower poster, the title beside the middle is the one over the guide.
            XCTAssertTrue(guide.layoutFrame.minX < level.maxX && guide.layoutFrame.maxX > level.minX)
            XCTAssertFalse(guide.layoutFrame.intersects(home.frame))
            XCTAssertTrue(page.map.around.allSatisfy { !guide.layoutFrame.intersects(place($0.tile).insetBy(dx: -12, dy: -12)) })
        }
        page.map.focused(page.map.middle)
        XCTAssertTrue(page.map.below.allSatisfy { !$0.isEnabled }, "from the middle the button is tvOS's own move")
        XCTAssertTrue(page.map.beside.allSatisfy(\.isEnabled), "the guides beside the middle are as they were")
        page.map.focused(nil)   // as with the button itself in focus
        XCTAssertTrue(page.map.below.allSatisfy { !$0.isEnabled })
        XCTAssertTrue(page.map.beside.allSatisfy { !$0.isEnabled })
    }

    /// The titles are what the server lists for whoever opened the map. As a sign-in that has gone the
    /// press asks for no Home, and the map leaves as it does at any other press. Nor does a map on its
    /// way out ask.
    func test_home_asASignInThatHasGone_orFromAMapOnItsWayOut_asksForNothing() async throws {
        // The last part really asks, and the app's own root view hears it too. With its shell ready (an
        // earlier class can leave it so) it would close what is open over the key window's root, which is
        // this test's own map, and choose Home, perhaps after this test is over.
        let links = DeepLinkHandler.shared, wasReady = links.isShellReady
        links.isShellReady = false
        addTeardownBlock { @MainActor in links.isShellReady = wasReady }
        var asked = 0
        let hears = RemediaRelatedMapViewController.homeAsked.sink { _ in asked += 1 }
        defer { hears.cancel() }

        let gone = try await opened()
        await eventually { gone.map.around.count == 6 }
        signedIn = false
        gone.map.goHome()
        XCTAssertEqual(asked, 0, "Home is not asked for as a sign-in that is no longer the app's")
        await eventually { gone.host.presentedViewController == nil }
        XCTAssertNil(gone.host.presentedViewController, "the map leaves")
        XCTAssertTrue(gone.map.around.isEmpty, "and nothing of the user before stays drawn")
        signedIn = true

        let leaving = try await opened()
        await eventually { leaving.map.around.count == 6 }
        leaving.map.back()   // Menu on the first title: the map is on its way out
        leaving.map.goHome()
        XCTAssertEqual(asked, 0, "a map on its way out asks for nothing")
        await eventually { leaving.host.presentedViewController == nil }

        // The premise of both: the same press on a map that stays asks, once.
        let staying = try await opened()
        await eventually { staying.map.around.count == 6 }
        staying.map.goHome()
        XCTAssertEqual(asked, 1)
    }

    /// After a few titles, one press of Home leaves the map and everything it was
    /// opened over, and the app's shell shows its Home tab. In the app's own shell: its root view is what
    /// closes what is open and chooses the tab.
    func test_home_afterTwoTitlesWereChosen_leavesTheMapAndWhatItWasOpenedOver_andTheShellShowsHome() async throws {
        let (root, shell) = try await appsShell()
        // A library's page is up, and over it a title's page with the map over that.
        let library = SidebarTab.providerLibrary(providerID: providerID, libraryID: "films")
        shell.onTabChange?(library)
        await eventually { shell.currentTab == library }
        XCTAssertEqual(shell.currentTab, library, "premise: another tab's page is up")
        let titlePage = Under()
        root.present(titlePage, animated: false)
        await eventually { titlePage.viewIfLoaded?.window != nil }
        let start = title("middle"), loads = Loads()
        loads.answers = [
            "middle": .success(Map.Loaded(detail: middle(start), neighbours: six)),
            "cast1": .success(Map.Loaded(detail: middle(title("cast1")), neighbours: [neighbour("other", .similar)])),
            "other": .success(Map.Loaded(detail: middle(title("other")), neighbours: []))
        ]
        let map = RemediaRelatedMapViewController(start: start, returnsToPage: true, load: { try await loads.load($0) },
                                                  isCurrentUser: { [unowned self] in self.signedIn })
        titlePage.present(map, animated: false)
        await eventually { map.didAppear }
        XCTAssertTrue(map.didAppear, "the map never appeared")
        await eventually { map.around.count == 6 }
        map.chose(map.around[2].tile)
        await eventually { map.around.count == 1 }
        map.chose(map.around[0].tile)
        await eventually { map.words.noteText != nil }
        XCTAssertEqual(map.trail.map(\.ref.itemID), ["middle", "cast1", "other"], "premise: two titles were chosen")
        XCTAssertTrue(root.presentedViewController === titlePage && titlePage.presentedViewController === map,
                      "premise: the map is over a title's page, which is over the shell")
        // The root view chooses Home by itself when the libraries change under a library's tab: the
        // press is what this test is about, so the tab is still the library's right before it.
        XCTAssertEqual(shell.currentTab, library, "premise: the shell is still on the library's tab")

        try press(map.home)

        await eventually { root.presentedViewController == nil && shell.currentTab == .home && titlePage.gone }
        XCTAssertNil(root.presentedViewController, "something is still open over the shell")
        XCTAssertNil(map.viewIfLoaded?.window, "the map is still on screen")
        XCTAssertEqual(shell.currentTab, .home, "the shell does not show Home")
        XCTAssertTrue(titlePage.gone, "the page under the map was not told that it has gone")
    }

    /// One press of Home on a map opened as from a film of the Time Machine: the side menu presents the
    /// Time Machine full screen over itself while it is open, the film's page is over that, and the map
    /// over the film's page. Afterwards nothing is open, the shell shows Home with the side menu closed,
    /// focus is in Home's page, and every page the shell kept is still its own. `tab` is the tab whose page
    /// is under the open side menu.
    private func homeFromAMapOverTheOpenSideMenu(_ app: AppsShell, on tab: SidebarTab) async throws {
        XCTAssertTrue(app.shell.handleMenuBack(), "premise: Menu on a page opens the side menu")
        await eventually { app.sidebar.isExpanded && self.focusedView(in: app.window)?.isDescendant(of: app.sidebar.view) == true }
        XCTAssertTrue(app.sidebar.isExpanded, "premise: the side menu is open")
        XCTAssertTrue(focusedView(in: app.window)?.isDescendant(of: app.sidebar.view) == true,
                      "premise: focus is in the side menu, and it is on: \(whatHoldsFocus(in: app))")
        let machine = Under(.fullScreen)
        app.sidebar.present(machine, animated: false)
        await eventually { machine.viewIfLoaded?.window != nil }
        let (titlePage, map) = try await mapOverATitlesPage(over: machine)
        XCTAssertTrue(app.root.presentedViewController === machine && machine.presentedViewController === titlePage
                        && titlePage.presentedViewController === map,
                      "premise: the map is over a title's page, which is over a page the side menu presented full screen")
        XCTAssertTrue(app.sidebar.isExpanded, "premise: the side menu is still open under them")
        XCTAssertTrue(app.window.isKeyWindow, "premise: the app's own window is key")
        // The root view chooses Home by itself when the libraries change under a library's tab, and Home
        // would then not be mounted under the open side menu by the press: so the tab is still the one the
        // test chose, right before the press.
        XCTAssertEqual(app.shell.currentTab, tab, "premise: the tab under the open side menu is still the one the test chose")
        let kept = app.shell.children

        try press(map.home)

        await eventually { app.root.presentedViewController == nil && app.shell.currentTab == .home && !app.sidebar.isExpanded }
        XCTAssertNil(app.root.presentedViewController, "something is still open over the shell")
        XCTAssertEqual(app.shell.currentTab, .home, "the shell does not show Home")
        XCTAssertFalse(app.sidebar.isExpanded, "the side menu is still open over Home's page, where the next Menu leaves the app")
        await eventually(within: 6) { self.focusIsInThePage(of: app) }
        XCTAssertTrue(focusIsInThePage(of: app), "focus is not in Home's page: it is on \(whatHoldsFocus(in: app))")
        try? await Task.sleep(for: .milliseconds(500))   // and once things have settled
        XCTAssertFalse(app.sidebar.isExpanded, "the side menu came back")
        XCTAssertTrue(focusIsInThePage(of: app), "focus did not stay in Home's page: it is on \(whatHoldsFocus(in: app))")
        XCTAssertTrue(kept.allSatisfy { $0.parent === app.shell }, "a page the shell kept was thrown away")
    }

    /// Seen in a walk: Home on a map opened from a film of the Time Machine left Home's page under the
    /// open side menu, with focus on the side menu's Time Machine row. Menu there closes the side menu
    /// and leaves the app. So Home closes the side menu too.
    func test_home_fromAMapOpenedOverTheOpenSideMenu_closesTheSideMenu_andFocusIsInHomesPage() async throws {
        try await homeFromAMapOverTheOpenSideMenu(try await appsShellWithFocusInHome(), on: .home)
    }

    /// The same with a library's page under the open side menu: Home's page is then mounted under the
    /// open side menu, which is when the shell does not send focus into a page. The library's page stays
    /// the shell's: nothing is thrown away to close the side menu.
    func test_home_fromAMapOpenedOverTheOpenSideMenu_onALibrarysTab_closesTheSideMenu_andKeepsTheLibrarysPage() async throws {
        let app = try await appsShellWithFocusInHome()
        app.shell.onTabChange?(app.films)
        await eventually { app.shell.currentTab == app.films }
        XCTAssertEqual(app.shell.currentTab, app.films, "premise: the library's page is up")
        try await homeFromAMapOverTheOpenSideMenu(app, on: app.films)
    }

    /// The side menu closed before the press: nothing of the shell's way back to it changes. The shell
    /// puts the strip at the left edge away until a page has held focus, and a close that started the
    /// page over would put it away under a page that already holds focus, until focus next moved there.
    func test_home_withTheSideMenuClosed_leavesTheWayBackToTheSideMenu() async throws {
        let app = try await appsShellWithFocusInHome()
        XCTAssertFalse(app.sidebar.isExpanded, "premise: the side menu is closed")
        XCTAssertFalse(app.wayBack.isHidden, "premise: with focus in Home's page, Left from it leads to the side menu")
        let (titlePage, map) = try await mapOverATitlesPage(over: app.root)
        XCTAssertTrue(app.root.presentedViewController === titlePage, "premise: a title's page is over the shell")
        XCTAssertTrue(app.window.isKeyWindow, "premise: the app's own window is key")

        try press(map.home)

        await eventually { app.root.presentedViewController == nil && titlePage.gone }
        XCTAssertNil(app.root.presentedViewController, "something is still open over the shell")
        try? await Task.sleep(for: .milliseconds(500))   // a close asked for with the press has landed by now
        XCTAssertEqual(app.shell.currentTab, .home, "the shell does not show Home")
        XCTAssertFalse(app.sidebar.isExpanded, "the side menu opened")
        XCTAssertFalse(app.wayBack.isHidden, "Left from Home's page no longer leads to the side menu")
        await eventually(within: 6) { self.focusIsInThePage(of: app) }
        XCTAssertTrue(focusIsInThePage(of: app), "focus is not in Home's page: it is on \(whatHoldsFocus(in: app))")
    }

    // MARK: - The way in

    private func addJellyfinServer() -> StubMediaProvider {
        let jellyfin = StubMediaProvider(id: providerID, kind: .jellyfin)
        jellyfin.favoritesSupported = true
        MediaProviderRegistry.shared.register(jellyfin)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: jellyfin.id) }
        return jellyfin
    }

    private func descendants(of view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants(of: $0) } }

    private func buttonRow(in view: UIView) throws -> UIStackView {
        try XCTUnwrap(descendants(of: view).compactMap { $0 as? UIStackView }
            .first { $0.arrangedSubviews.contains { $0 is FocusableActionButton } })
    }

    func test_aFilmsPage_listsExploreRelatedBehindMore_andItsLineOpensTheMap() async throws {
        let server = addJellyfinServer()
        let film = title("film")
        server.detailResult = middle(film)
        server.relatedContent = related([("one", byDirector)])
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            host.dismiss(animated: false)
            window.isHidden = true
            window.rootViewController = nil
            appWindow?.makeKey()
        }
        let page = MediaDetailChromeView()
        host.view.addSubview(page)
        page.item = film

        let lines = RemediaDetailRow.more(in: try buttonRow(in: page))
        XCTAssertEqual(lines.map(\.title).last, "Explore Related")
        XCTAssertNotNil(UIImage(systemName: RemediaRelatedMapViewController.glyph), "the line's glyph is a symbol tvOS has")

        lines.last?.handler()
        await eventually { host.presentedViewController is RemediaRelatedMapViewController }
        let map = try XCTUnwrap(host.presentedViewController as? RemediaRelatedMapViewController, "the line opens the map")
        await eventually { map.around.count == 1 }
        XCTAssertEqual(map.middle.item.ref, film.ref)
        XCTAssertEqual(map.around.map(\.link.text), ["Director"])
        XCTAssertEqual(server.relatedKinds, [.movie])
    }

    func test_onlyAFilmOrAShowOfAJellyfinServer_hasAMap() throws {
        _ = addJellyfinServer()
        XCTAssertTrue(RemediaRelatedMapViewController.isOffered(for: title("film")))
        XCTAssertTrue(RemediaRelatedMapViewController.isOffered(for: title("show", kind: .show)))
        for kind in [MediaKind.episode, .season, .collection] {
            XCTAssertFalse(RemediaRelatedMapViewController.isOffered(for: title("other", kind: kind)), "\(kind)")
        }
        let elsewhere = title("film", provider: "nowhere")
        XCTAssertFalse(RemediaRelatedMapViewController.isOffered(for: elsewhere))
        let page = MediaDetailChromeView()
        page.item = elsewhere
        XCTAssertFalse(RemediaDetailRow.more(in: try buttonRow(in: page)).map(\.title).contains("Explore Related"))
        page.item = title("season", kind: .season)
        XCTAssertFalse(RemediaDetailRow.more(in: try buttonRow(in: page)).map(\.title).contains("Explore Related"))
    }
}
