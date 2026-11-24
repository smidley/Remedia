// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import TVUIKit
import XCTest
@testable import Remedia

/// A collection's tile stands on two slim edges of covers, and in focus fans them a little,
/// so slivers of its next films show. At rest the edges are darker copies of its own cover and nobody
/// is asked; once focus has rested its server is asked once for its films.
@MainActor
final class RemediaCollectionFanTests: XCTestCase {

    private var reduced: (() -> Bool)!

    /// The fan is motion: these tests say for themselves whether Reduce Motion is on.
    override func setUp() async throws {
        reduced = RemediaMotion.isReduced
        RemediaMotion.isReduced = { false }
    }

    override func tearDown() async throws {
        RemediaMotion.isReduced = reduced
    }

    // MARK: - Where the edges stand

    /// The four corners of an edge's card in `pose`, measured from the middle of the resting cover.
    private func corners(of edge: Int, in pose: RemediaCollectionFan.Pose) -> [CGPoint] {
        let art = MediaRowMetrics.poster.art
        let transform = RemediaCollectionFan.transform(of: edge, in: pose)
        return [CGPoint(x: -art.width / 2, y: -art.height / 2), CGPoint(x: art.width / 2, y: -art.height / 2),
                CGPoint(x: art.width / 2, y: art.height / 2), CGPoint(x: -art.width / 2, y: art.height / 2)]
            .map { $0.applying(transform) }
    }

    private func rightmost(_ edge: Int, _ pose: RemediaCollectionFan.Pose) -> CGFloat {
        corners(of: edge, in: pose).map(\.x).max() ?? 0
    }

    func test_atRest_twoSlimEdgesPeekPastTheCover_insideTheTilesOwnFrame() {
        let art = MediaRowMetrics.poster.art, frame = MediaRowMetrics.poster.frame
        XCTAssertEqual(RemediaCollectionFan.most, 2, "two edges, as the issue asks")
        for edge in 1...RemediaCollectionFan.most {
            for corner in corners(of: edge, in: .rest) {
                XCTAssertLessThanOrEqual(abs(corner.x), frame.width / 2 + 0.01, "edge \(edge) leaves the tile's frame sideways")
                XCTAssertLessThanOrEqual(abs(corner.y), frame.height / 2 + 0.01, "edge \(edge) leaves the tile's frame up or down")
                XCTAssertLessThanOrEqual(abs(corner.y), art.height / 2, "an edge is no taller than the cover in front of it")
            }
        }
        XCTAssertGreaterThan(rightmost(1, .rest), art.width / 2 + 1, "the first edge shows past the cover's side")
        XCTAssertGreaterThan(rightmost(2, .rest), rightmost(1, .rest) + 1, "the second shows past the first")
        XCTAssertLessThanOrEqual(rightmost(2, .rest) - art.width / 2, 12, "the edges are slim")
    }

    func test_inFocus_theEdgesFollowTheCoversGrowth_andTheFanLeansOnlyIntoTheGapBeforeTheNextTile() {
        let frame = MediaRowMetrics.poster.frame
        XCTAssertLessThan(RemediaCollectionFan.reach, MediaRowMetrics.poster.gap,
                          "the fan stays short of the next tile's frame: a view over a tile's frame takes focus from it")
        for pose in [RemediaCollectionFan.Pose.lifted, .fanned] {
            for edge in 1...RemediaCollectionFan.most {
                for corner in corners(of: edge, in: pose) {
                    XCTAssertLessThanOrEqual(corner.x, frame.width / 2 + RemediaCollectionFan.reach + 0.01, "\(pose), edge \(edge): too far right")
                    XCTAssertGreaterThanOrEqual(corner.x, -frame.width / 2 - 0.01, "\(pose), edge \(edge): past the cover's left side")
                    XCTAssertLessThanOrEqual(abs(corner.y), frame.height / 2 + 0.01, "\(pose), edge \(edge): above or below the grown cover")
                }
            }
            XCTAssertGreaterThan(rightmost(1, pose), frame.width / 2 + 1, "\(pose): the first edge shows past the grown cover")
            XCTAssertGreaterThan(rightmost(2, pose), rightmost(1, pose) + 1, "\(pose): the second shows past the first")
        }
        for edge in 1...RemediaCollectionFan.most {
            let lifted = corners(of: edge, in: .lifted), fanned = corners(of: edge, in: .fanned)
            XCTAssertEqual(lifted[1].x, lifted[2].x, accuracy: 0.01, "lifted, the stack is still straight")
            XCTAssertGreaterThan(fanned[1].x, fanned[2].x + 3, "fanned, edge \(edge) leans: wider at its top than at its foot")
            XCTAssertGreaterThan(fanned[2].x, frame.width / 2, "and its foot still shows")
        }
        let first = corners(of: 1, in: .fanned), second = corners(of: 2, in: .fanned)
        XCTAssertGreaterThan(second[1].x - second[2].x, first[1].x - first[2].x, "the card further back leans further")
    }

    // MARK: - Which films

    private func film(_ id: String, cover: URL? = nil) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: "jellyfin:srv", itemID: id), kind: .movie, title: id, sortTitle: nil,
                  overview: nil, year: nil, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil,
                  seasonNumber: nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: cover, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil)
    }

    /// A collection as a list hands it over. `size` is how many titles its list says it holds: nil when it did not say.
    private func boxSet(_ id: String = "set", cover: URL? = nil, size: Int? = nil) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: "jellyfin:srv", itemID: id), kind: .collection, title: "A Collection",
                  sortTitle: nil, overview: nil, year: nil, runtime: nil, parentRef: nil, grandparentRef: nil,
                  episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: cover, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil, collectionSize: size)
    }

    private func address(_ name: String) -> URL {
        URL(string: "remedia-test://pictures/fan-\(name)-\(UUID().uuidString).png")!
    }

    private func picture(_ colour: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 26, height: 39), format: format).image { context in
            colour.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 26, height: 39))
        }
    }

    func test_theSlivers_areTheFilmsAfterTheFirst_oneFilmNone_twoFilmsOne() {
        let two = address("two"), three = address("three")
        let films = [film("one", cover: address("one")), film("two", cover: two), film("three", cover: three), film("four", cover: address("four"))]
        XCTAssertEqual(RemediaCollectionFan.next(after: films), [two, three], "the cover in front stands for the first film: the slivers are the next two")
        XCTAssertEqual(RemediaCollectionFan.next(after: Array(films.prefix(2))), [two], "a collection of two films has one")
        XCTAssertEqual(RemediaCollectionFan.next(after: Array(films.prefix(1))), [], "a collection of one film has none")
        XCTAssertEqual(RemediaCollectionFan.next(after: []), [])
        XCTAssertEqual(RemediaCollectionFan.next(after: [film("one"), film("two"), film("three", cover: three)]), [nil, three],
                       "a film with no cover keeps its place: its edge stays plain")
    }

    // MARK: - The stack by itself

    /// What a test's stand-in server was asked, and when; and which covers were asked for.
    @MainActor private final class Asked {
        var refs: [MediaItemRef] = []
        var at: [Date] = []
        var covers: [URL] = []
    }

    /// Holds an answer back until the test lets it go.
    @MainActor private final class Gate {
        private var waiting: [CheckedContinuation<Void, Never>] = []
        func wait() async { await withCheckedContinuation { waiting.append($0) } }
        func open() {
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    private func until(_ what: String, within seconds: TimeInterval = 4, file: StaticString = #filePath, line: UInt = #line,
                       _ holds: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while !holds(), Date() < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(holds(), what, file: file, line: line)
    }

    /// Longer than focus has to rest for, and half a second more: nothing more is on its way after it.
    private func rest() async {
        try? await Task.sleep(for: .seconds(RemediaMotion.quick + 0.5))
    }

    /// Half a second by the clock, before a test says that something did not happen: what was on
    /// its way has landed by then.
    private func halfASecond() async {
        try? await Task.sleep(for: .milliseconds(500))
    }

    /// A stack for `collection` whose server lists `films`, and whose pictures are `covers`.
    private func stack(for collection: MediaItem, films: [MediaItem]?, covers: [URL: UIImage] = [:]) -> (fan: RemediaCollectionFan.View, asked: Asked) {
        let fan = RemediaCollectionFan.View()
        let asked = Asked()
        fan.ask = { ref in
            asked.refs.append(ref)
            asked.at.append(Date())
            return films
        }
        fan.picture = { covers[$0] }
        fan.show(collection)
        return (fan, asked)
    }

    private func isPlaced(_ fan: RemediaCollectionFan.View, file: StaticString = #filePath, line: UInt = #line) {
        for card in fan.cards {
            XCTAssertEqual(card.transform, RemediaCollectionFan.transform(of: card.depth, in: fan.pose),
                           "edge \(card.depth) does not stand where its pose says", file: file, line: line)
        }
    }

    func test_focusThatRests_opensTheFan_asksTheServerOnce_andShowsTheNextFilms() async {
        let two = address("two"), three = address("three")
        let red = picture(.red), blue = picture(.blue)
        let (fan, asked) = stack(for: boxSet(), films: [film("one", cover: address("one")), film("two", cover: two), film("three", cover: three)],
                                 covers: [two: red, three: blue])
        XCTAssertEqual(fan.pose, .rest)
        XCTAssertEqual(fan.shown, 2, "at rest, two edges")
        XCTAssertEqual(fan.cards.map(\.depth), [1, 2])
        isPlaced(fan)

        let came = Date()
        fan.focusChanged(true)
        XCTAssertEqual(fan.pose, .lifted, "as focus comes the stack follows the cover's own growth, and no more")
        isPlaced(fan)

        await until("the fan opens once focus has rested") { fan.pose == .fanned }
        isPlaced(fan)
        await until("the next films' covers are in the slivers") { fan.cards.allSatisfy(\.showsFilm) }
        XCTAssertEqual(asked.refs, [boxSet().ref], "the collection's server was asked for its films")
        // By the clock: half a second of waiting here would be longer than the rest itself.
        XCTAssertGreaterThanOrEqual(asked.at.first?.timeIntervalSince(came) ?? 0, RemediaMotion.quick - 0.02,
                                    "nobody is asked before focus has rested")
        XCTAssertTrue(fan.cards[0].image === red, "the first sliver is the second film")
        XCTAssertTrue(fan.cards[1].image === blue, "the second sliver is the third film")

        fan.focusChanged(false)
        XCTAssertEqual(fan.pose, .rest, "the fan closes as focus leaves")
        isPlaced(fan)
        XCTAssertFalse(fan.cards.contains(where: \.showsFilm), "at rest no film's cover is held: the edges are plain again")

        fan.focusChanged(true)
        await until("the fan opens again") { fan.pose == .fanned && fan.cards.allSatisfy(\.showsFilm) }
        XCTAssertEqual(asked.refs.count, 1, "the server is asked once: the tile knows its films from then on")
    }

    /// A sweep along a row: focus passes a tile before it has rested.
    func test_focusThatOnlyPasses_asksNobody_andOpensNoFan() async {
        let (fan, asked) = stack(for: boxSet(), films: [film("one"), film("two"), film("three")])
        fan.focusChanged(true)
        try? await Task.sleep(for: .seconds(RemediaMotion.quick / 3))
        fan.focusChanged(false)
        await rest()
        XCTAssertTrue(asked.refs.isEmpty, "a tile focus only passes asks nobody")
        XCTAssertEqual(fan.pose, .rest)
        isPlaced(fan)

        fan.focusChanged(true)
        await until("the same tile, once focus rests on it, does ask") { asked.refs.count == 1 }
        XCTAssertEqual(fan.pose, .fanned)
    }

    func test_anAnswerForATileFocusHasLeft_isDropped() async {
        let two = address("two")
        let fan = RemediaCollectionFan.View()
        let asked = Asked(), gate = Gate()
        let films = [film("one"), film("two", cover: two)]
        fan.ask = { ref in
            asked.refs.append(ref)
            await gate.wait()
            return films
        }
        fan.picture = { _ in self.picture(.red) }
        fan.show(boxSet())
        fan.focusChanged(true)
        await until("the server is asked once focus has rested") { asked.refs.count == 1 }
        await halfASecond()
        XCTAssertEqual(fan.pose, .lifted, "nothing leans before the server has said which films follow")
        fan.focusChanged(false)
        gate.open()
        await rest()
        XCTAssertNil(fan.following, "an answer that lands after focus has left is not kept")
        XCTAssertEqual(fan.shown, 2, "and changes nothing of the tile")
        XCTAssertFalse(fan.cards.contains(where: \.showsFilm))

        fan.focusChanged(true)
        await until("focus that rests there again asks again") { asked.refs.count == 2 }
        gate.open()
        await until("and its answer is taken") { fan.following?.count == 1 }
        XCTAssertEqual(fan.shown, 1)
    }

    func test_aCollectionOfOneFilm_hasNoEdges_andOfTwo_one() async {
        let (one, _) = stack(for: boxSet(), films: [film("one")])
        one.focusChanged(true)
        await until("a collection of one film has no edge behind its cover") { one.shown == 0 }
        await halfASecond()
        XCTAssertEqual(one.pose, .lifted, "and opens no fan")
        one.focusChanged(false)
        one.focusChanged(true)
        await rest()
        XCTAssertEqual(one.pose, .lifted, "nor when focus rests on it again")

        let (two, _) = stack(for: boxSet(), films: [film("one"), film("two")])
        two.focusChanged(true)
        await until("a collection of two films has one") { two.shown == 1 }
        XCTAssertEqual(two.pose, .fanned, "which leans")
        XCTAssertEqual(two.cards[0].alpha, 1, "the edge right behind the cover is the one that stays")
        two.focusChanged(false)
        XCTAssertEqual(two.shown, 1, "and it is known at rest from then on")

        let (silent, asked) = stack(for: boxSet(), films: nil)
        silent.focusChanged(true)
        await until("the server was asked") { asked.refs.count == 1 }
        await rest()
        XCTAssertEqual(silent.shown, 2, "a server that cannot say leaves the two plain edges")
        XCTAssertEqual(silent.pose, .fanned)
    }

    func test_aFilmWithNoCover_orOneThatDoesNotLoad_staysAPlainEdge() async {
        let three = address("three"), blue = picture(.blue)
        // The second film has no cover at all.
        let (fan, _) = stack(for: boxSet(), films: [film("one"), film("two"), film("three", cover: three)], covers: [three: blue])
        fan.focusChanged(true)
        await until("the film that has a cover shows it") { fan.cards[1].showsFilm }
        XCTAssertTrue(fan.cards[1].image === blue)
        await halfASecond()
        XCTAssertFalse(fan.cards[0].showsFilm, "a film with no cover is a plain edge")
        XCTAssertEqual(fan.shown, 2, "and still an edge")

        // Here it has one, which nobody can load.
        let (lost, asked) = stack(for: boxSet(), films: [film("one"), film("two", cover: address("two")), film("three", cover: three)], covers: [three: blue])
        lost.focusChanged(true)
        await until("asked") { asked.refs.count == 1 }
        await until("the cover that loads shows") { lost.cards[1].showsFilm }
        await halfASecond()
        XCTAssertFalse(lost.cards[0].showsFilm, "a cover that does not load is a plain edge")
    }

    func test_withReduceMotion_theStackStaysStacked_andStillShowsTheFilms() async {
        RemediaMotion.isReduced = { true }
        let two = address("two"), red = picture(.red)
        let (fan, asked) = stack(for: boxSet(), films: [film("one"), film("two", cover: two)], covers: [two: red])
        fan.focusChanged(true)
        await until("the film's cover is in its edge") { fan.cards[0].showsFilm }
        await rest()
        XCTAssertEqual(fan.pose, .lifted, "with Reduce Motion nothing fans: the stack stays stacked beside the cover")
        isPlaced(fan)
        XCTAssertEqual(asked.refs.count, 1)
    }

    func test_anotherCollection_orNone_forgetsTheOneBefore_andTheSameOneKeepsWhatItKnows() async {
        let two = address("two"), red = picture(.red)
        let (fan, asked) = stack(for: boxSet("a"), films: [film("one"), film("two", cover: two)], covers: [two: red])
        fan.focusChanged(true)
        await until("the first collection's film shows") { fan.cards[0].showsFilm }
        XCTAssertEqual(fan.shown, 1)

        fan.show(boxSet("a"), focused: true)
        XCTAssertEqual(fan.following?.count, 1, "the same collection given again keeps what it knows")
        XCTAssertTrue(fan.cards[0].showsFilm)
        XCTAssertEqual(fan.pose, .fanned)

        fan.show(boxSet("b"))
        XCTAssertNil(fan.following, "another collection knows nothing of the one before")
        XCTAssertEqual(fan.shown, 2)
        XCTAssertEqual(fan.pose, .rest)
        isPlaced(fan)
        XCTAssertFalse(fan.cards.contains { $0.image != nil }, "nor shows its covers")
        XCTAssertFalse(fan.isHidden)
        await rest()
        XCTAssertEqual(asked.refs.count, 1, "and, with no focus, asks nobody")

        fan.show(film("a film"))
        XCTAssertTrue(fan.isHidden, "a film's tile has no stack")
        fan.focusChanged(true)
        await rest()
        XCTAssertEqual(asked.refs.count, 1, "nor asks anybody when focus rests on it")
        fan.show(nil)
        XCTAssertTrue(fan.isHidden)
    }

    /// The tile is given another collection while the answer for the one before is out: a cell handed on.
    func test_anAnswerForTheCollectionBefore_doesNotLandOnTheTilesNextCollection() async {
        let fan = RemediaCollectionFan.View()
        let asked = Asked(), gate = Gate()
        let films = [film("one"), film("two", cover: address("two"))]
        let red = picture(.red)
        fan.ask = { ref in
            asked.refs.append(ref)
            await gate.wait()
            return films
        }
        fan.picture = { _ in red }
        fan.show(boxSet("a"))
        fan.focusChanged(true)
        await until("the first collection's server is asked") { asked.refs.count == 1 }

        fan.show(boxSet("b"))
        gate.open()
        await halfASecond()
        XCTAssertEqual(fan.collection, boxSet("b").ref)
        XCTAssertNil(fan.following, "the films of the collection before are not the next one's")
        XCTAssertEqual(fan.shown, 2, "nor do they say how many edges it has")
        XCTAssertFalse(fan.cards.contains(where: \.showsFilm), "nor are their covers on its edges")
        XCTAssertEqual(fan.pose, .rest, "and its tile, which has no focus, does not lean")
        isPlaced(fan)
        XCTAssertEqual(asked.refs, [boxSet("a").ref], "nobody is asked for a tile with no focus")
    }

    /// Focus leaves while a film's cover is on its way.
    func test_aCoverThatLandsAfterFocusHasLeft_isPutOnNoCard() async {
        let fan = RemediaCollectionFan.View()
        let asked = Asked(), gate = Gate()
        let films = [film("one"), film("two", cover: address("two"))]
        let red = picture(.red)
        fan.ask = { _ in films }
        fan.picture = { cover in
            asked.covers.append(cover)
            await gate.wait()
            return red
        }
        fan.show(boxSet())
        fan.focusChanged(true)
        await until("the second film's cover is asked for") { asked.covers.count == 1 }

        fan.focusChanged(false)
        gate.open()
        await halfASecond()
        XCTAssertFalse(fan.cards.contains(where: \.showsFilm), "a cover that lands after focus has left is put on no card")
        XCTAssertFalse(fan.cards.contains { $0.image != nil }, "the edges are as plain as they were")
        XCTAssertEqual(fan.pose, .rest)
    }

    // MARK: - How many edges, before anybody is asked

    /// A list says how many titles each of its collections holds, so a collection of one or two films
    /// wears its number of edges from the start. Once focus has rested, the server's own list of its
    /// films is what counts.
    func test_theListsSize_saysHowManyEdges_untilTheServersAnswerAfterARest() async {
        XCTAssertEqual(stack(for: boxSet(size: 1), films: nil).fan.shown, 0, "a collection of one film has no edge, with nobody asked")
        XCTAssertEqual(stack(for: boxSet(size: 2), films: nil).fan.shown, 1, "one of two films has one")
        XCTAssertEqual(stack(for: boxSet(size: 3), films: nil).fan.shown, 2)
        XCTAssertEqual(stack(for: boxSet(size: 40), films: nil).fan.shown, 2, "and never more than two")
        XCTAssertEqual(stack(for: boxSet(size: 0), films: nil).fan.shown, 0)
        XCTAssertEqual(stack(for: boxSet(), films: nil).fan.shown, 2, "a list that did not say leaves both")

        // The list said two films, and the server lists three.
        let (grown, _) = stack(for: boxSet(size: 2), films: [film("one"), film("two"), film("three")])
        XCTAssertEqual(grown.shown, 1)
        XCTAssertEqual(grown.cards[0].alpha, 1, "the edge right behind the cover is the one that shows")
        grown.focusChanged(true)
        await until("the server's three films make two edges") { grown.shown == 2 }
        await until("which lean") { grown.pose == .fanned }

        // The list said five, and the server lists one.
        let (shrunk, _) = stack(for: boxSet(size: 5), films: [film("one")])
        XCTAssertEqual(shrunk.shown, 2)
        shrunk.focusChanged(true)
        await until("the server's one film leaves no edge") { shrunk.shown == 0 }
        await halfASecond()
        XCTAssertEqual(shrunk.pose, .lifted, "and nothing leans")

        // The list said one, and the server cannot say.
        let (alone, asked) = stack(for: boxSet(size: 1), films: nil)
        alone.focusChanged(true)
        await until("its server is asked all the same") { asked.refs.count == 1 }
        await halfASecond()
        XCTAssertEqual(alone.shown, 0, "what the list said stands")
        XCTAssertEqual(alone.pose, .lifted, "and with no edge nothing leans")
    }

    /// Pins the line marked "Remedia:" in `JellyfinMediaMapper.item`.
    func test_theMapper_keepsABoxSetsSize_andNothingElses_andAShowsCountIsAsItWas() {
        func mapped(_ json: String) -> MediaItem {
            JellyfinMediaMapper.item(JellyfinFixtures.decode(json), providerID: "jellyfin:srv", baseURL: JellyfinFixtures.baseURL)
        }
        let set = mapped(#"{"Id":"set","Name":"A Collection","Type":"BoxSet","RecursiveItemCount":2}"#)
        XCTAssertEqual(set.kind, .collection)
        XCTAssertEqual(set.collectionSize, 2, "a box set's size, as its list says it")
        XCTAssertNil(set.childProgress, "and no count of watched titles: a poster draws a badge from that")
        XCTAssertNil(mapped(#"{"Id":"set","Name":"A Collection","Type":"BoxSet"}"#).collectionSize, "a list that did not say")
        XCTAssertNil(mapped(#"{"Id":"film","Name":"A Film","Type":"Movie","RecursiveItemCount":5}"#).collectionSize, "a film is no collection")
        let show = mapped(#"{"Id":"show","Name":"A Show","Type":"Series","RecursiveItemCount":10,"UserData":{"UnplayedItemCount":4}}"#)
        XCTAssertNil(show.collectionSize, "nor is a show")
        XCTAssertEqual(show.childProgress, ChildProgress(played: 6, total: 10), "a show's count of episodes is as it was")
    }

    /// Pins the line marked "Remedia:" in `MediaItem.withLogoIfMissing`, the one place an item is copied whole.
    func test_aCollectionCopiedWithALogo_keepsItsSize() {
        let logo = address("logo")
        let copy = boxSet(size: 2).withLogoIfMissing(logo)
        XCTAssertEqual(copy.artwork.logo, logo)
        XCTAssertEqual(copy.collectionSize, 2, "a collection keeps its size when it is copied")
    }

    // MARK: - The server

    private func provider(_ fake: FakeJellyfinServer) -> JellyfinProvider {
        JellyfinProvider(serverID: "fixture", displayName: "Fixture", userID: "viewer",
                         client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture", transport: fake.transport))
    }

    func test_theFilmsAreAskedOfTheCollectionsOwnServer_andAnAnswerForASignInThatLeft_isDropped() async {
        let registry = MediaProviderRegistry()
        let fake = FakeJellyfinServer()
        fake.respond("/Items", query: ["parentId": "set"],
                     body: #"{"Items":[{"Id":"a","Name":"One","Type":"Movie"},{"Id":"b","Name":"Two","Type":"Movie"}]}"#)
        let stays = provider(fake)
        registry.register(stays)
        let collection = MediaItemRef(providerID: stays.id, itemID: "set")
        let films = await RemediaCollectionFan.members(of: collection, registry: registry)
        XCTAssertEqual(films?.map(\.ref.itemID), ["a", "b"], "the collection's films, in its own order")
        XCTAssertEqual(fake.requests.count, 1, "in one request")
        XCTAssertEqual(fake.query(0).first { $0.name == "limit" }?.value, "3",
                       "the cover in front and the two edges are three films: the fan asks for no more, however long the list")
        _ = await stays.remediaMembers(of: collection)
        XCTAssertEqual(fake.requests.count, 2)
        XCTAssertNil(fake.query(1).first { $0.name == "limit" }, "anybody else is given the whole list, as before")

        let next = provider(FakeJellyfinServer())
        let leaving = JellyfinProvider(serverID: "fixture", displayName: "Fixture", userID: "viewer",
            client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture", transport: { request in
                await MainActor.run { registry.register(next) }   // another profile is entered meanwhile
                return try await fake.transport(request)
            }))
        registry.register(leaving)
        let dropped = await RemediaCollectionFan.members(of: collection, registry: registry)
        XCTAssertNil(dropped, "an answer for a profile that has left is nobody's to show")

        let nobody = await RemediaCollectionFan.members(of: MediaItemRef(providerID: "no-such-server", itemID: "set"), registry: registry)
        XCTAssertNil(nobody, "a collection whose server is not signed in is asked of nobody")
    }

    // MARK: - The tile

    /// A focus move as tvOS reports it to a view on its way.
    private final class FocusMove: UIFocusUpdateContext {
        private var from: UIView?
        private var to: UIView?

        static func make(from: UIView?, to: UIView?) -> FocusMove {
            let move = class_createInstance(FocusMove.self, 0) as! FocusMove
            move.from = from
            move.to = to
            return move
        }

        override var previouslyFocusedView: UIView? { from }
        override var nextFocusedView: UIView? { to }
    }

    private func tile() -> PosterCell {
        let cell = PosterCell(frame: CGRect(origin: .zero, size: MediaRowMetrics.poster.frame))
        addTeardownBlock { @MainActor in cell.prepareForReuse() }
        return cell
    }

    /// Puts a cover where the image cache keeps what it has downloaded for `url`: found on disk, asked of nobody.
    private func keepCover(for url: URL) throws {
        let folder = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent(ImageCacheManager.directoryName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(url.absoluteString.sha256Hash())
        try XCTUnwrap(picture(.orange).pngData()).write(to: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
    }

    /// Pins the line marked "Remedia:" in `PosterCell.configure(item:)`.
    func test_aCollectionsTile_hasAStackBehindItsCover_andAFilmsTileHasNone() throws {
        let cell = tile()
        cell.configure(item: film("a film"))
        XCTAssertNil(RemediaCollectionFan.view(in: cell.contentView), "a film's tile makes no stack at all")

        cell.configure(item: boxSet())
        let fan = try XCTUnwrap(RemediaCollectionFan.view(in: cell.contentView), "a collection's tile has no stack behind its cover")
        XCTAssertFalse(fan.isHidden)
        XCTAssertEqual(fan.shown, 2, "two plain edges, with nobody asked")
        XCTAssertEqual(fan.pose, .rest)
        XCTAssertFalse(fan.isUserInteractionEnabled, "the stack is never a stop for focus")
        let views = cell.contentView.subviews
        let behind = try XCTUnwrap(views.firstIndex { $0 === fan })
        let front = try XCTUnwrap(views.firstIndex { $0 is TVPosterView })
        XCTAssertLessThan(behind, front, "the stack stands behind the cover: the cover and its title stay whole")

        cell.configure(item: film("a film"))
        XCTAssertTrue(fan.isHidden, "the same tile given a film has no stack")
    }

    /// A browsed page of collections: each tile wears its own number of edges before any focus, and
    /// wears it again when its cell comes back.
    func test_aTile_wearsAsManyEdgesAsItsCollectionHasFilmsAfterTheFirst_beforeAnyFocus_andWhenItsCellComesBack() throws {
        let cell = tile()
        cell.configure(item: boxSet("one", size: 1))
        let fan = try XCTUnwrap(RemediaCollectionFan.view(in: cell.contentView), "a collection's tile has no stack behind its cover")
        XCTAssertFalse(fan.isHidden)
        XCTAssertEqual(fan.shown, 0, "a collection of one film has no edge, before any focus")

        cell.prepareForReuse()
        cell.configure(item: boxSet("two", size: 2))
        XCTAssertEqual(fan.shown, 1, "a collection of two films has one")
        cell.prepareForReuse()
        cell.configure(item: boxSet("unknown"))
        XCTAssertEqual(fan.shown, 2, "one whose list did not say its size has two")

        cell.prepareForReuse()
        cell.configure(item: boxSet("one", size: 1))
        XCTAssertEqual(fan.shown, 0, "a cell handed the same one-film collection again still shows none")
        cell.configure(item: boxSet("one", size: 2))
        XCTAssertEqual(fan.shown, 1, "and the same collection, a film longer in its list, has an edge")
    }

    /// The cards' places are worked out for a stack laid out on the cover as it rests. The tile is on
    /// screen, in a window of its own, since TVUIKit lays a poster's picture out there.
    func test_inATile_theStackIsLaidOutOnTheCoverAsItRests() async throws {
        let cell = tile()
        cell.configure(item: boxSet())
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = cell.frame
        window.addSubview(cell)
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }
        let fan = try XCTUnwrap(RemediaCollectionFan.view(in: cell.contentView), "a collection's tile has no stack behind its cover")
        let poster = try XCTUnwrap(cell.contentView.subviews.lazy.compactMap { $0 as? TVPosterView }.first)
        await until("the stack's frame is the cover's, once TVUIKit has laid the cover out") {
            cell.layoutIfNeeded()
            let art = poster.imageView.convert(poster.imageView.bounds, to: cell.contentView), stack = fan.frame
            return !art.isEmpty && abs(stack.minX - art.minX) < 0.01 && abs(stack.maxX - art.maxX) < 0.01
                && abs(stack.minY - art.minY) < 0.01 && abs(stack.maxY - art.maxY) < 0.01
        }
        XCTAssertEqual(fan.frame.width, MediaRowMetrics.poster.art.width, accuracy: 1, "the cover rests at the size the cards' places are worked out for")
        XCTAssertEqual(fan.frame.height, MediaRowMetrics.poster.art.height, accuracy: 1)
        for card in fan.cards {
            XCTAssertEqual(card.bounds.width, fan.bounds.width, accuracy: 0.01, "edge \(card.depth) is laid out on the whole of the stack")
            XCTAssertEqual(card.bounds.height, fan.bounds.height, accuracy: 0.01)
            XCTAssertEqual(card.center.x, fan.bounds.midX, accuracy: 0.01)
            XCTAssertEqual(card.center.y, fan.bounds.midY, accuracy: 0.01)
        }
    }

    /// Pins the line marked "Remedia:" in `PosterCell.didUpdateFocus`.
    func test_focusOnACollectionsTile_reachesItsStack() async throws {
        let cell = tile()
        cell.configure(item: boxSet())
        let fan = try XCTUnwrap(RemediaCollectionFan.view(in: cell.contentView), "a collection's tile has no stack behind its cover")
        let asked = Asked()
        let films = [film("one"), film("two"), film("three")]
        fan.ask = { ref in
            asked.refs.append(ref)
            return films
        }
        let elsewhere = UIView()
        cell.didUpdateFocus(in: FocusMove.make(from: elsewhere, to: cell), with: UIFocusAnimationCoordinator())
        await until("focus that rests on the tile asks for its films") { asked.refs.count == 1 }
        XCTAssertEqual(fan.pose, .fanned)

        cell.didUpdateFocus(in: FocusMove.make(from: cell, to: elsewhere), with: UIFocusAnimationCoordinator())
        XCTAssertEqual(fan.pose, .rest, "the fan closes as focus leaves the tile")
    }

    /// Pins the line marked "Remedia:" in `PosterCell.resetContent`.
    func test_aTileHandedOn_orEmptied_hasNoStack() async throws {
        let cell = tile()
        cell.configure(item: boxSet())
        let fan = try XCTUnwrap(RemediaCollectionFan.view(in: cell.contentView), "a collection's tile has no stack behind its cover")
        let films = [film("one"), film("two")]
        fan.ask = { _ in films }
        fan.focusChanged(true)
        await until("its films are known") { fan.following != nil }

        cell.prepareForReuse()
        XCTAssertTrue(fan.isHidden, "a tile handed on has no stack of the collection before")
        XCTAssertNil(fan.following, "and knows nothing of it")
        XCTAssertEqual(fan.pose, .rest)

        cell.configure(item: boxSet())
        XCTAssertFalse(fan.isHidden)
        cell.configurePlaceholder()
        XCTAssertTrue(fan.isHidden, "a slot emptied in place has no stack")
    }

    /// Pins the line marked "Remedia:" in `PosterCell.remediaFocusChanged`.
    func test_theEdges_areCopiesOfTheLeadCover_andPlainWithout() async throws {
        let cover = address("lead")
        try keepCover(for: cover)
        let cell = tile()
        cell.configure(item: boxSet(cover: cover))
        let fan = try XCTUnwrap(RemediaCollectionFan.view(in: cell.contentView), "a collection's tile has no stack behind its cover")
        XCTAssertFalse(fan.cards.contains { $0.image != nil }, "while the cover loads the edges are plain")
        await until("the cover is drawn") { cell.previewArtworkLoaded }
        XCTAssertTrue(fan.cards.allSatisfy { $0.image != nil }, "once the cover is there, the edges are darker copies of it")
        XCTAssertFalse(fan.cards.contains(where: \.showsFilm), "and no film's")

        cell.configure(item: boxSet("bare"))
        XCTAssertFalse(fan.cards.contains { $0.image != nil }, "a collection with no cover has plain edges")
    }

    /// A library slot that has not loaded is flipped to its collection in place while it has focus.
    /// Pins `focused:` on the line marked "Remedia:" in `PosterCell.configure(item:)`.
    func test_aSlotGivenACollectionWhileInFocus_opensItsFanOnceFocusHasRested() async throws {
        let cell = tile()
        cell.configurePlaceholder()
        cell.remediaFocusChanged(true)
        cell.configure(item: boxSet())
        let fan = try XCTUnwrap(RemediaCollectionFan.view(in: cell.contentView), "a collection's tile has no stack behind its cover")
        let asked = Asked()
        fan.ask = { ref in
            asked.refs.append(ref)
            return nil
        }
        await until("the slot still has focus: its collection is asked for") { asked.refs.count == 1 }
        XCTAssertEqual(fan.pose, .fanned)
    }
}
