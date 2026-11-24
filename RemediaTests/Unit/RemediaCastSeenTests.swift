// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia

/// A person in a title's Cast & Crew row answers "Where have I seen them?" with one other
/// title the profile watching has watched them in.
@MainActor
final class RemediaCastSeenTests: XCTestCase {

    // MARK: - Which title, and what the server is asked

    private func provider(_ fake: FakeJellyfinServer) -> JellyfinProvider {
        JellyfinProvider(serverID: "fixture", displayName: "Fixture", userID: "viewer",
                         client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture", transport: fake.transport))
    }

    private func person(_ server: JellyfinProvider, id: String = "p") -> MediaPerson {
        MediaPerson(id: id, name: "Priya Vasan", role: "Wren", imageURL: nil, providerID: server.id)
    }

    private func here(_ server: JellyfinProvider, _ id: String = "here") -> MediaItemRef {
        MediaItemRef(providerID: server.id, itemID: id)
    }

    /// The person's titles, as `Items?personIds=` answers. Each entry is a JSON object's inside.
    /// The person's titles as the server lists them: films and shows to the one request, episodes to the
    /// other. Each title is also answered by itself (`Items/<id>`), as it is asked for its credits. Each
    /// entry is a JSON object's inside.
    private func titles(_ fake: FakeJellyfinServer, _ items: String...) {
        func list(_ entries: [String]) -> String { #"{"Items":["# + entries.map { "{\($0)}" }.joined(separator: ",") + "]}" }
        let episodes = items.filter { $0.contains(#""Type":"Episode""#) }
        fake.respond("/Items", query: ["personIds": "p", "includeItemTypes": "Movie,Series"],
                     body: list(items.filter { !episodes.contains($0) }))
        fake.respond("/Items", query: ["personIds": "p", "includeItemTypes": "Episode"], body: list(episodes))
        for item in items {
            guard let id = item.split(separator: #"""#).dropFirst(2).first else { continue }
            fake.respond("/Items/\(id)", body: "{\(item)}")
        }
    }

    private static func played(_ date: String) -> String { #""UserData":{"Played":true,"LastPlayedDate":"\#(date)"}"# }
    private static let actor = #""People":[{"Id":"p","Name":"Priya Vasan","Type":"Actor","Role":"Dr. Ines Hale"}]"#

    func test_aFilmOrShowComesBeforeAGuestEpisode() async throws {
        let fake = FakeJellyfinServer()
        titles(fake,
               #""Id":"e","Name":"Ep 2","Type":"Episode","SeriesId":"s9","SeriesName":"Harbor","# + Self.played("2026-10-01T10:00:00.0000000Z"),
               #""Id":"f","Name":"Signal","Type":"Movie","# + Self.played("2025-01-01T10:00:00.0000000Z") + "," + Self.actor)
        let server = provider(fake)
        let seen = try await server.remediaCastSeen(person(server), on: here(server), show: nil)
        XCTAssertEqual(seen?.title, "Signal")
        XCTAssertEqual(seen?.item.ref.itemID, "f")
    }

    func test_theNewestWatchWins_aShowDatedByItsNewestEpisode() async throws {
        let fake = FakeJellyfinServer()
        titles(fake,
               #""Id":"f","Name":"Signal","Type":"Movie","# + Self.played("2026-06-01T10:00:00.0000000Z"),
               #""Id":"s","Name":"Harbor","Type":"Series","UserData":{"Played":false,"PlayedPercentage":50}"#)
        fake.respond("/Items", query: ["parentId": "s"],
                     body: #"{"Items":[{"Id":"e1","Name":"Ep 1","Type":"Episode",\#(Self.played("2026-09-01T10:00:00.0000000Z"))}]}"#)
        let server = provider(fake)
        let seen = try await server.remediaCastSeen(person(server), on: here(server), show: nil)
        XCTAssertEqual(seen?.title, "Harbor")
    }

    func test_aFilmWatchedLater_beatsAShow() async throws {
        let fake = FakeJellyfinServer()
        titles(fake,
               #""Id":"s","Name":"Harbor","Type":"Series","UserData":{"PlayedPercentage":10}"#,
               #""Id":"f","Name":"Signal","Type":"Movie","# + Self.played("2026-11-01T10:00:00.0000000Z"))
        fake.respond("/Items", query: ["parentId": "s"],
                     body: #"{"Items":[{"Id":"e1","Type":"Episode",\#(Self.played("2026-01-01T10:00:00.0000000Z"))}]}"#)
        let server = provider(fake)
        let seen = try await server.remediaCastSeen(person(server), on: here(server), show: nil)
        XCTAssertEqual(seen?.title, "Signal")
    }

    func test_neverThisTitle_itsShow_orAnEpisodeOfItsShow() async throws {
        let fake = FakeJellyfinServer()
        titles(fake,
               #""Id":"here","Name":"This One","Type":"Movie","# + Self.played("2026-11-01T10:00:00.0000000Z"),
               #""Id":"show","Name":"Its Show","Type":"Series","UserData":{"Played":true}"#,
               #""Id":"e","Name":"Ep","Type":"Episode","SeriesId":"show","# + Self.played("2026-11-02T10:00:00.0000000Z"))
        let server = provider(fake)
        let seen = try await server.remediaCastSeen(person(server), on: here(server), show: "show")
        XCTAssertNil(seen)
        // The films and shows' request and the guest episodes' go out side by side and arrive in either order: the
        // first is the one that does not ask by the kind of credit.
        let queries = fake.requests.compactMap(\.url).map { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems ?? [] }
        let query = try XCTUnwrap(queries.first { asked in !asked.contains { $0.name == "personTypes" } })
        XCTAssertEqual(query.first { $0.name == "excludeItemIds" }?.value, "here,show")
    }

    func test_nothingWatched_isNoMatch() async throws {
        let fake = FakeJellyfinServer()
        titles(fake,
               #""Id":"f","Name":"Signal","Type":"Movie","UserData":{"Played":false}"#,
               #""Id":"s","Name":"Harbor","Type":"Series","UserData":{"Played":false,"PlayedPercentage":0}"#,
               #""Id":"e","Name":"Ep","Type":"Episode","SeriesId":"x","UserData":{"Played":false}"#)
        let server = provider(fake)
        let seen = try await server.remediaCastSeen(person(server), on: here(server), show: nil)
        XCTAssertNil(seen)
        XCTAssertEqual(fake.requests.count, 2, "films and shows, and guest episodes: nothing more")
    }

    func test_theRole_onlyForAnActorsCreditWithACharacter() async throws {
        let fake = FakeJellyfinServer()
        titles(fake, #""Id":"f","Name":"Signal","Type":"Movie","# + Self.played("2026-01-01T10:00:00.0000000Z") + "," + Self.actor)
        let server = provider(fake)
        let actorSeen = try await server.remediaCastSeen(person(server), on: here(server), show: nil)
        XCTAssertEqual(actorSeen?.role, "Dr. Ines Hale")

        fake.reset()
        titles(fake, #""Id":"f","Name":"Signal","Type":"Movie","# + Self.played("2026-01-01T10:00:00.0000000Z")
               + #","People":[{"Id":"p","Name":"Priya Vasan","Type":"Director","Role":"Director"},{"Id":"q","Name":"Other","Type":"Actor","Role":"Wren"}]"#)
        let directorSeen = try await server.remediaCastSeen(person(server), on: here(server), show: nil)
        XCTAssertEqual(directorSeen?.title, "Signal")
        XCTAssertNil(directorSeen?.role)

        fake.reset()
        titles(fake, #""Id":"f","Name":"Signal","Type":"Movie","# + Self.played("2026-01-01T10:00:00.0000000Z")
               + #","People":[{"Id":"p","Name":"Priya Vasan","Type":"GuestStar","Role":"  "}]"#)
        let blank = try await server.remediaCastSeen(person(server), on: here(server), show: nil)
        XCTAssertNil(blank?.role)
    }

    func test_theServerIsAsked_asTheUser_andOncePerWatchedShow_threeAtMost() async throws {
        let fake = FakeJellyfinServer()
        let shows = (1...5).map { #""Id":"s\#($0)","Name":"Show \#($0)","Type":"Series","UserData":{"PlayedPercentage":20}"# }
        titles(fake, shows[0], shows[1], shows[2], shows[3], shows[4])
        for n in 1...5 {
            fake.respond("/Items", query: ["parentId": "s\(n)"],
                         body: #"{"Items":[{"Id":"e\#(n)","Type":"Episode",\#(Self.played("2026-0\(n)-01T10:00:00.0000000Z"))}]}"#)
        }
        let server = provider(fake)
        let seen = try await server.remediaCastSeen(person(server), on: here(server), show: nil)
        XCTAssertEqual(seen?.title, "Show 3", "the newest of the three shows asked about")
        let asked = fake.requests.compactMap { $0.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) } }
        func value(_ name: String, in request: URLComponents) -> String? { request.queryItems?.first { $0.name == name }?.value }
        // Films and shows, guest episodes, three shows' newest episodes, and the one shown, for its credits.
        XCTAssertEqual(asked.count, 6)
        for request in asked { XCTAssertEqual(value("userId", in: request), "viewer") }
        let films = try XCTUnwrap(asked.first { value("includeItemTypes", in: $0) == "Movie,Series" })
        XCTAssertNil(value("fields", in: films), "no credits for every title of the person")
        let episodes = try XCTUnwrap(asked.first { value("personIds", in: $0) == "p" && value("includeItemTypes", in: $0) == "Episode" })
        XCTAssertEqual(value("personTypes", in: episodes), "Actor,GuestStar", "an episode only for a part in it")
        XCTAssertEqual(value("isPlayed", in: episodes), "true")
        XCTAssertEqual(value("sortBy", in: episodes), "DatePlayed")
        XCTAssertEqual(value("limit", in: episodes), String(RemediaCastSeen.episodesAsked))
        let dated = asked.filter { value("parentId", in: $0) != nil }
        XCTAssertEqual(dated.count, 3)
        for query in dated {
            XCTAssertEqual(value("isPlayed", in: query), "true")
            XCTAssertEqual(value("sortBy", in: query), "DatePlayed")
            XCTAssertEqual(value("limit", in: query), "1")
        }
        XCTAssertEqual(asked.filter { $0.path.hasSuffix("/Items/s3") }.count, 1, "the one shown is asked for its credits")
    }

    func test_aPersonOfAnotherServer_isAskedNothing() async throws {
        let fake = FakeJellyfinServer()
        let server = provider(fake)
        var stranger = person(server)
        stranger.providerID = nil
        let seen = try await server.remediaCastSeen(stranger, on: here(server), show: nil)
        XCTAssertNil(seen)
        XCTAssertTrue(fake.requests.isEmpty)
    }

    func test_anEpisodesMatch_showsItsShow() async throws {
        let fake = FakeJellyfinServer()
        titles(fake, #""Id":"e","Name":"Ep 2","Type":"Episode","SeriesId":"s9","SeriesName":"Harbor","# + Self.played("2026-10-01T10:00:00.0000000Z")
               + #","People":[{"Id":"p","Name":"Priya Vasan","Type":"GuestStar","Role":"Guest"}]"#)
        fake.respond("/Items/s9", body: #"{"Id":"s9","Name":"Harbor","Type":"Series","ImageTags":{"Primary":"tag"}}"#)
        let server = provider(fake)
        let seen = try await server.remediaCastSeen(person(server), on: here(server), show: nil)
        XCTAssertEqual(seen?.title, "Harbor")
        XCTAssertEqual(seen?.item.ref.itemID, "s9")
        XCTAssertEqual(seen?.role, "Guest")
    }

    // MARK: - The line beside "Cast & Crew"

    /// A clock the test moves by hand, and what the view asked.
    private final class Stage {
        var now: TimeInterval = 100
        var asked: [String] = []
        var answers: [String: RemediaCastSeen] = [:]
        var held: [String: CheckedContinuation<Void, Never>] = [:]
        var holds: Set<String> = []
        var fails = false
        var headers: [UICollectionReusableView] = []   // a view's superview is weak: the test keeps its heading
    }

    private func film(_ id: String, _ name: String, provider: String = "fixture") -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: provider, itemID: id), kind: .movie, title: name, sortTitle: nil,
                  overview: nil, year: nil, runtime: nil, parentRef: nil,
                  grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil)
    }

    private func cast(_ id: String, _ name: String = "Priya Vasan") -> MediaPerson {
        MediaPerson(id: id, name: name, role: nil, imageURL: nil, providerID: "fixture")
    }

    private func seen(_ title: String, role: String? = nil) -> RemediaCastSeen {
        RemediaCastSeen(item: film("t-" + title, title), title: title, role: role)
    }

    private func line(_ stage: Stage) -> RemediaCastSeenView {
        let header = UICollectionReusableView(frame: CGRect(x: 0, y: 0, width: 1760, height: 72))
        stage.headers.append(header)
        let view = RemediaCastSeenView.hang(on: header, title: film("here", "Quiet Engines"))!
        view.clock = { stage.now }
        view.picture = { _ in nil }
        view.ask = { person, _ in
            stage.asked.append(person.id)
            if stage.holds.contains(person.id) {
                await withCheckedContinuation { stage.held[person.id] = $0 }
            }
            if stage.fails { throw CancellationError() }
            return stage.answers[person.id]
        }
        return view
    }

    /// Lets the view's tasks run until `done`, two seconds at most, by the clock.
    private func until(_ done: () -> Bool) async {
        let end = Date().addingTimeInterval(2)
        while !done() && Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
    }

    func test_restingOnAPerson_showsTheLineAndCharacter() async {
        let stage = Stage()
        stage.answers["a"] = seen("Signal at the Edge", role: "Dr. Ines Hale")
        let view = line(stage)
        view.follow(cast("a"))
        await until { view.shown != nil }
        XCTAssertEqual(view.line.text, "You watched Priya Vasan in Signal at the Edge")
        XCTAssertEqual(view.role.text, "as Dr. Ines Hale")
        XCTAssertFalse(view.role.isHidden)
        XCTAssertEqual(showing(view.line), 1)
    }

    func test_aHeldArrow_asksNothingForAPersonPassed() async {
        let stage = Stage()
        for id in ["a", "b", "c"] { stage.answers[id] = seen("Title " + id) }
        let view = line(stage)
        // A held arrow: a step every 50 ms by the view's clock, with the main queue free between
        // steps, as it is between a remote's repeats.
        view.follow(cast("a"))          // a step from rest: asked at once
        try? await Task.sleep(for: .milliseconds(30))
        stage.now += 0.05; view.follow(cast("b"))
        try? await Task.sleep(for: .milliseconds(30))
        stage.now += 0.05; view.follow(cast("c"))
        await until { view.shown?.person.id == "c" }
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(view.shown?.person.id, "c")
        XCTAssertFalse(stage.asked.contains("b"), "a person focus only passed is asked for nothing")
        XCTAssertEqual(view.line.text, "You watched Priya Vasan in Title c")
    }

    func test_aLateAnswer_forAPersonFocusLeft_isDropped() async {
        let stage = Stage()
        stage.answers["a"] = seen("Old")
        stage.holds = ["a"]
        let view = line(stage)
        view.follow(cast("a"))
        await until { stage.held["a"] != nil }
        stage.now += 1; view.follow(cast("b"))
        stage.held["a"]?.resume()
        await until { stage.asked.contains("b") }
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(view.shown, "a's answer landed after focus had left a, and b was seen in nothing")
        XCTAssertEqual(showing(view.line), 0)
    }

    func test_focusLeavingTheRow_emptiesTheLine() async {
        let stage = Stage()
        stage.answers["a"] = seen("Signal")
        let view = line(stage)
        view.follow(cast("a"))
        await until { view.shown != nil }
        stage.now += 1; view.follow(nil)
        XCTAssertNil(view.shown)
        XCTAssertEqual(showing(view.line), 0)
    }

    func test_noMatch_leavesTheHeadingAsItIs() async {
        let stage = Stage()
        let view = line(stage)
        view.follow(cast("a"))
        await until { stage.asked == ["a"] }
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(view.shown)
        XCTAssertEqual(showing(view.line), 0)
    }

    func test_anAnswerItCouldNotGive_isAskedAgainNextTime() async {
        let stage = Stage()
        stage.answers["a"] = seen("Signal")
        stage.fails = true
        let view = line(stage)
        view.follow(cast("a"))
        await until { stage.asked == ["a"] }
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(view.shown)
        stage.fails = false
        stage.now += 1; view.follow(nil)
        stage.now += 1; view.follow(cast("a"))
        await until { view.shown != nil }
        XCTAssertEqual(stage.asked, ["a", "a"])
    }

    /// How much of `view` shows: its alpha, and every alpha above it.
    private func showing(_ view: UIView) -> CGFloat {
        sequence(first: view, next: \.superview).reduce(1) { $0 * ($1.isHidden ? 0 : $1.alpha) }
    }

    /// Cast & Crew is the first row of most films, and the page fades that row's heading in as it
    /// scrolls (`RemediaDetailOrder.fade`, which sets the alpha of every view of the heading). That
    /// must bring back neither an empty poster nor a line for someone focus has left.
    func test_theFirstRowsHeadingFadingIn_bringsBackNoEmptyPosterAndNoOldLine() async throws {
        let stage = Stage()
        stage.answers["a"] = seen("Signal")
        let view = line(stage)
        let header = try XCTUnwrap(view.superview as? UICollectionReusableView)
        let rows = UICollectionView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                    collectionViewLayout: UICollectionViewFlowLayout())
        rows.contentOffset.y = 1000   // well past where the first row's heading has faded in

        RemediaDetailOrder.fade(header, ofSection: 0, in: rows)
        XCTAssertEqual(showing(view.poster), 0, "no poster before anyone is seen")
        XCTAssertEqual(showing(view.line), 0)

        view.follow(cast("a"))
        await until { view.shown != nil }
        XCTAssertEqual(showing(view.line), 1)
        stage.now += 1; view.follow(nil)
        try? await Task.sleep(for: .milliseconds(300))
        RemediaDetailOrder.fade(header, ofSection: 0, in: rows)
        XCTAssertEqual(showing(view.line), 0, "the line of a person focus has left")
        XCTAssertEqual(showing(view.poster), 0)
    }

    func test_aHeaderHandedToAnotherRow_hasNoLine() {
        let header = UICollectionReusableView(frame: CGRect(x: 0, y: 0, width: 1760, height: 72))
        let first = RemediaCastSeenView.hang(on: header, title: film("here", "Quiet Engines"))
        XCTAssertNotNil(first)
        XCTAssertTrue(RemediaCastSeenView.hang(on: header, title: film("here", "Quiet Engines")) === first, "one view a header")
        RemediaCastSeenView.hang(on: header, title: nil)
        XCTAssertFalse(header.subviews.contains { $0 is RemediaCastSeenView })
    }

    func test_aCastCellInFocus_namesItsPerson() {
        let cell = UICollectionViewCell()
        let castCell = CastCell()
        cell.contentView.addSubview(castCell)
        castCell.configure(person: cast("a"))
        XCTAssertEqual(RemediaCastSeenView.person(in: cell)?.id, "a")
        castCell.configure(name: "Someone", subtitle: nil, imageURL: nil)
        XCTAssertNil(RemediaCastSeenView.person(in: cell))
    }

    func test_anAnswerForASignInThatLeft_isDropped() async throws {
        let registry = MediaProviderRegistry()
        let fake = FakeJellyfinServer()
        titles(fake, #""Id":"f","Name":"Signal","Type":"Movie","# + Self.played("2026-01-01T10:00:00.0000000Z"))
        let next = provider(FakeJellyfinServer())
        let leaving = JellyfinProvider(serverID: "fixture", displayName: "Fixture", userID: "viewer",
            client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture", transport: { request in
                await MainActor.run { registry.register(next) }   // another profile is entered meanwhile
                return try await fake.transport(request)
            }))
        registry.register(leaving)
        let title = film("here", "Here", provider: leaving.id)
        do {
            _ = try await RemediaCastSeenView.answer(for: person(leaving), on: title, registry: registry)
            XCTFail("an answer for a profile that left was given")
        } catch is CancellationError {}

        let stays = provider(fake)
        registry.register(stays)
        let kept = try await RemediaCastSeenView.answer(for: person(stays), on: title, registry: registry)
        XCTAssertEqual(kept?.title, "Signal")
    }
}
