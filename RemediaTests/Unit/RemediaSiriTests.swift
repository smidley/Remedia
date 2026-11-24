// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSiriTests.swift
//  RemediaTests
//
//  What Siri and the system's remotes can ask of the Apple TV app, with a Jellyfin server alone
//  (`RemediaSiri`). A simulator has no Siri, so these pin the app's side of each request: what
//  tvOS is told the app can do, and what the app does once it is asked.
//

import AppIntents
import MediaPlayer
import XCTest
@testable import Remedia

@MainActor
final class RemediaSiriTests: XCTestCase {
    private let server = FakeJellyfinServer()
    private var jellyfin: JellyfinProvider!
    private var links: DeepLinkHandler!
    private var notes: [String] = []
    /// Whether the app is asking who is watching.
    private var asking = false
    /// The libraries of the server that the sidebar shows, where one is hidden.
    private var shown: [String]?
    /// How often the shell was told to show the Search tab.
    private var opened = 0

    override func setUp() async throws {
        try await super.setUp()
        jellyfin = signIn()
        links = DeepLinkHandler()
        links.provider = { [unowned self] id in id == self.jellyfin.id ? self.jellyfin : nil }
        links.isShellReady = true
        RemediaSiri.hooks = RemediaSiri.Hooks(
            servers: { [unowned self] in [self.jellyfin] },
            libraries: { [unowned self] _ in self.shown },
            isAsking: { [unowned self] in self.asking },
            isSignedIn: { true },
            links: { [unowned self] in self.links },
            // Not the app's own: its root view would follow, and stay on Search for every test after.
            showSearch: { [unowned self] in self.opened += 1 },
            note: { [unowned self] in self.notes.append($0) })
        RemediaSiri.forget()
    }

    override func tearDown() async throws {
        RemediaSiri.hooks = RemediaSiri.Hooks()
        RemediaSiri.forget()
        try await super.tearDown()
    }

    /// What happens while the server is asked: run before each request to it is answered.
    private var whileAsked: (() -> Void)?

    /// A sign-in to the stand-in Jellyfin server: each call is a sign-in of its own, as each
    /// saved user's is.
    private func signIn() -> JellyfinProvider {
        let answer = server.transport
        return JellyfinProvider(serverID: "srv", displayName: "NAS", userID: "user-1",
                                client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "tok") { [unowned self] request in
            await MainActor.run { self.whileAsked?() }
            return try await answer(request)
        })
    }

    /// What the server finds for a name: `titles` are its JSON items.
    private func serverFinds(_ titles: [String], for term: String) {
        server.respond("/Items", query: ["searchTerm": term],
                       body: #"{"Items":[\#(titles.joined(separator: ","))],"TotalRecordCount":\#(titles.count)}"#)
    }

    private func film(_ id: String, _ name: String, year: Int = 1995, poster: Bool = false) -> String {
        #"{"Id":"\#(id)","Name":"\#(name)","Type":"Movie","ProductionYear":\#(year)\#(poster ? #","ImageTags":{"Primary":"p"}"# : "")}"#
    }

    private func series(_ id: String, _ name: String) -> String {
        #"{"Id":"\#(id)","Name":"\#(name)","Type":"Series","ProductionYear":2002}"#
    }

    private func episode(_ id: String, _ name: String, of show: String = "The Wire") -> String {
        #"{"Id":"\#(id)","Name":"\#(name)","Type":"Episode","SeriesName":"\#(show)","SeriesId":"show1","IndexNumber":2,"ParentIndexNumber":1}"#
    }

    /// The searches the server was asked for, as their query items.
    private var searches: [[String: String]] {
        server.requests.compactMap { request -> [String: String]? in
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            guard items.contains(where: { $0.name == "searchTerm" }) else { return nil }
            return Dictionary(items.map { ($0.name, $0.value ?? "") }) { first, _ in first }
        }
    }

    /// Waits for what the server's answer brings about: until `done` says so, by the clock. A
    /// count of turns of the main queue is not enough on a busy Mac, where the answer's way back
    /// from another thread can take longer than any number of them (50 turns ran out once in five
    /// runs). With no `done`, lets `turns` turns pass, before a test says that nothing happened.
    private func settle(_ turns: Int = 200, until done: (() -> Bool)? = nil) async {
        guard let done else {
            for _ in 0..<turns { await Task.yield() }
            return
        }
        let deadline = ContinuousClock.now + .seconds(5)
        while !done(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(2)) }
    }

    // MARK: - The entity and its query

    /// An entity names its server and its item, so what plays it can ask the right server: a
    /// Jellyfin title's link names its provider, and a bare key names no server.
    func test_anEntityOfAJellyfinTitle_namesItsServerAndItsItem_andItsLinkNamesBoth() {
        let item = JellyfinFixtures.mediaItem("abc123")

        let entity = MediaItemEntity(item)

        XCTAssertEqual(entity.id, "jellyfin:srv/abc123")
        XCTAssertEqual(RemediaSiri.link(.play, to: entity.id), RemediaLink(.play, ratingKey: "abc123", server: "jellyfin:srv"))
        XCTAssertEqual(RemediaSiri.link(.detail, to: "184065"), RemediaLink(.detail, ratingKey: "184065"),
                       "a key with no server names no server")
    }

    /// What Siri shows of a title: what it is, and its poster. An episode says its season, its
    /// number and its show.
    func test_anEntityOfAJellyfinTitle_saysWhatItIs_andShowsItsPoster() async {
        serverFinds([film("m1", "Heat", poster: true), series("s1", "Heat Vision"), episode("e1", "Heat")], for: "heat")

        let found = await RemediaSiri.titles(matching: "heat").map(MediaItemEntity.init)

        XCTAssertEqual(found.map(\.title), ["Heat", "Heat", "Heat Vision"])
        XCTAssertEqual(found.map(\.subtitle), ["1995 \u{00B7} Movie", "S01E02 \u{00B7} The Wire", "2002 \u{00B7} TV Show"])
        XCTAssertEqual(found.map(\.mediaType), ["movie", "episode", "show"])
        XCTAssertEqual(found.first?.thumbURL?.absoluteString, "http://jf.local:8096/Items/m1/Images/Primary?tag=p")
        XCTAssertNil(found.last?.thumbURL, "a title with no picture")
    }

    /// With a Jellyfin server alone Siri found no title. The entity's own query asks
    /// every signed-in server through its provider, best match first.
    func test_siriFindsATitleByName_onTheSignedInJellyfinServer_withNoPlexAccount() async throws {
        serverFinds([film("m2", "Heat Wave"), film("m1", "Heat")], for: "heat")

        let found = try await MediaItemEntity.defaultQuery.entities(matching: "heat")

        XCTAssertEqual(found.map(\.id), ["jellyfin:srv/m1", "jellyfin:srv/m2"], "the whole name before a name that begins with it")
        XCTAssertEqual(searches.count, 1, "one request to the server")
        XCTAssertNil(searches.first?["parentId"], "every library, while none is hidden")
    }

    /// The system hands an entity's id back to find the title again. An item's id goes into a
    /// server path, so one that is not letters and digits is not asked for.
    func test_siriFindsATitleAgainByItsID_onTheServerItNames() async throws {
        server.respond("/Items/m1", body: film("m1", "Heat"))

        let again = try await MediaItemEntity.defaultQuery.entities(for: ["jellyfin:srv/m1", "jellyfin:gone/x", "not an id", "jellyfin:srv/m1?x"])

        XCTAssertEqual(again.map(\.title), ["Heat"], "a title of a server that is not signed in is not found")
        XCTAssertEqual(server.requests.map { $0.url?.path }, ["/Items/m1"], "an id that is not letters and digits reached the server")
        XCTAssertEqual(notes, ["tvOS asked for titles by id, 4 of them: 1 given"])
    }

    /// Before anything is said the system asks what to suggest: the titles in progress, the
    /// first five of Home's row, so a show once.
    func test_siriIsSuggested_whatIsInProgress_aShowOnce() async throws {
        let stub = StubMediaProvider(id: "jellyfin:srv", kind: .jellyfin)
        stub.continueWatchingItems = [JellyfinFixtures.mediaItem("cw1"),
                                      JellyfinFixtures.mediaItem("e1", kind: .episode, grandparent: "show1"),
                                      JellyfinFixtures.mediaItem("e2", kind: .episode, grandparent: "show1")]
            + (2...7).map { JellyfinFixtures.mediaItem("cw\($0)") }
        RemediaSiri.hooks.servers = { [stub] }

        let suggested = try await MediaItemEntity.defaultQuery.suggestedEntities()

        XCTAssertEqual(suggested.map(\.id), ["cw1", "e1", "cw2", "cw3", "cw4"].map { "jellyfin:srv/\($0)" })
        XCTAssertEqual(notes, ["tvOS asked what to suggest: 5 given"])
    }

    /// While the app asks who is watching, nothing of whoever watched last
    /// is shown. Siri draws an entity's name and poster, so the query answers nothing then, and
    /// the server is not asked.
    func test_whileTheAppAsksWhoIsWatching_siriIsAnsweredNothing_andTheServerIsNotAsked() async throws {
        serverFinds([film("m1", "Heat")], for: "heat")
        server.respond("/Items/m1", body: film("m1", "Heat"))
        asking = true

        let byName = try await MediaItemEntity.defaultQuery.entities(matching: "heat")
        let byID = try await MediaItemEntity.defaultQuery.entities(for: ["jellyfin:srv/m1"])
        let suggested = try await MediaItemEntity.defaultQuery.suggestedEntities()

        XCTAssertTrue(byName.isEmpty && byID.isEmpty && suggested.isEmpty)
        XCTAssertTrue(server.requests.isEmpty, "asked as whoever watched last: \(server.requests.count) request(s)")
        XCTAssertEqual(notes, [
            "tvOS asked for titles by name, 4 letters: none given, the app is asking who is watching",
            "tvOS asked for titles by id, 1 of them: none given, the app is asking who is watching",
            "tvOS asked what to suggest: none given, the app is asking who is watching",
        ])
    }

    /// An answer is whoever was watching when it was asked. One that comes back once the app
    /// asks who is watching is not given, and neither is one that comes back after another user
    /// of the server was entered: two users of one server have one provider id.
    func test_anAnswerThatComesBack_onceTheAppAsksWhoIsWatching_orAfterAnotherUserIsEntered_isNotGiven() async {
        serverFinds([film("m1", "Heat")], for: "heat")
        let asWatching = await RemediaSiri.titles(matching: "heat")
        XCTAssertEqual(asWatching.map(\.title), ["Heat"], "the stand-in answers")

        whileAsked = { [unowned self] in self.asking = true }   // Who's Watching comes up
        let underTheScreen = await RemediaSiri.titles(matching: "heat")
        XCTAssertTrue(underTheScreen.isEmpty, "given to Siri while the app asks who is watching")

        asking = false
        whileAsked = { [unowned self] in self.jellyfin = self.signIn() }   // another user of the server is entered
        let forTheUserBefore = await RemediaSiri.titles(matching: "heat")
        XCTAssertTrue(forTheUserBefore.isEmpty, "the user before's answer was given once another user was entered")

        whileAsked = nil
        let asTheNextUser = await RemediaSiri.titles(matching: "heat")
        XCTAssertEqual(asTheNextUser.map(\.title), ["Heat"], "the next user is answered")
    }

    /// The Search page leaves out a library the sidebar hides. So does a search by voice.
    func test_aLibraryHiddenFromTheSidebar_isNotSearchedByVoice() async {
        server.respond("/Items", query: ["searchTerm": "heat", "parentId": "films"],
                       body: #"{"Items":[\#(film("m1", "Heat"))],"TotalRecordCount":1}"#)
        shown = ["films"]

        let found = await RemediaSiri.titles(matching: "heat")

        XCTAssertEqual(found.map(\.title), ["Heat"])
        XCTAssertEqual(searches.compactMap { $0["parentId"] }, ["films"], "only the library the sidebar shows")
    }

    // MARK: - PlayMediaIntent and SearchMediaIntent

    /// The play intent said "Playing" and handed on a link that named no server,
    /// which the app dropped. The entity names its server, so the title opens in the player.
    func test_playingAnEntity_ofAJellyfinTitle_opensItInThePlayer() async throws {
        server.respond("/Items/m1", body: film("m1", "Heat"))
        var intent = PlayMediaIntent()
        intent.media = MediaItemEntity(JellyfinFixtures.mediaItem("m1"))

        _ = try await intent.perform()
        await settle { self.links.pendingProviderLink != nil }

        let link = try XCTUnwrap(links.pendingProviderLink, "the link was dropped")
        XCTAssertEqual(link.action, .play)
        XCTAssertEqual(link.item.ref, MediaItemRef(providerID: "jellyfin:srv", itemID: "m1"))
        XCTAssertEqual(notes, ["tvOS ran the Play Media intent"])
    }

    /// The search intent told a Jellyfin user to sign in. It answers with the
    /// server's titles.
    func test_theSearchMediaIntent_answersAJellyfinUser_withTheServersTitles() async throws {
        serverFinds([film("m1", "Heat")], for: "heat")
        var intent = SearchMediaIntent()
        intent.query = "heat"

        let answer = try await intent.perform()

        XCTAssertEqual(answer.value?.map(\.id), ["jellyfin:srv/m1"])
    }

    /// What that intent says: how many it found, that it found none, or that no server answered.
    /// With no server signed in the answer is the intent's own, which says to sign in.
    func test_whatTheSearchMediaIntentIsTold_foundNone_orNoServerAnswered_andNothingWhenSignedOut() async {
        serverFinds([film("m1", "Heat")], for: "heat")
        serverFinds([], for: "nothing")

        let found = await RemediaSiri.found("heat")
        let none = await RemediaSiri.found("nothing")
        let unreachable = await RemediaSiri.found("no such route")
        RemediaSiri.hooks.isSignedIn = { false }
        let signedOut = await RemediaSiri.found("heat")

        XCTAssertEqual(found?.said, .found(1))
        XCTAssertEqual(none?.said, .nothing)
        XCTAssertEqual(unreachable?.said, .unreachable)
        XCTAssertNil(signedOut, "signed out, the intent's own answer stands")
        XCTAssertEqual(notes, [
            "tvOS ran the Search Media intent, 4 letters: 1 given",
            "tvOS ran the Search Media intent, 7 letters: 0 given",
            "tvOS ran the Search Media intent, 13 letters: no server answered",
        ])
    }

    // MARK: - What tvOS is told the app can do

    /// tvOS reads what an app can be asked from the list Xcode writes into it at build time. The
    /// app says it shows search results for a term, and that it plays a video by name: the two
    /// system intents tvOS has for a video app. Both run in the app. The entity's query is the
    /// one that asks every server, and `PlayMediaIntent` and `SearchMediaIntent` are as they were.
    func test_theAppTellsTVOS_itSearchesForATerm_andPlaysAVideoByName() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "extract", withExtension: "actionsdata", subdirectory: "Metadata.appintents"),
                                "the app holds no list of its intents")
        let list = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let actions = try XCTUnwrap(list["actions"] as? [String: [String: Any]])
        let entity = try XCTUnwrap((list["entities"] as? [String: [String: Any]])?["MediaItemEntity"])

        XCTAssertEqual(actions["RemediaSearchIntent"]?["systemProtocols"] as? [String], ["com.apple.link.systemProtocol.ShowInAppStringSearchResults"],
                       "search in the app, of \(actions.keys.sorted())")
        XCTAssertEqual(actions["RemediaPlayIntent"]?["systemProtocols"] as? [String], ["com.apple.link.systemProtocol.PlayVideo"],
                       "play a video by name")
        XCTAssertEqual(actions["RemediaSearchIntent"]?["openAppWhenRun"] as? Bool, true)
        XCTAssertEqual(actions["RemediaPlayIntent"]?["openAppWhenRun"] as? Bool, true)
        XCTAssertEqual(entity["defaultQueryIdentifier"] as? String, "Remedia.RemediaSiriQuery", "the query Siri asks for a title")
        XCTAssertNotNil(actions["PlayMediaIntent"], "the app's own intents are still there")
        XCTAssertNotNil(actions["SearchMediaIntent"])
    }

    /// The two intents do no work of their own: each hands what was asked on and answers at once.
    func test_theSearchIntent_andThePlayIntent_handOnWhatWasAsked() async throws {
        links.isShellReady = false   // nothing is delivered: what was handed on stays to be read
        var search = RemediaSearchIntent()
        search.criteria = StringSearchCriteria(term: "heat")
        var play = RemediaPlayIntent()
        play.term = "The Wire"

        _ = try await search.perform()
        XCTAssertEqual(RemediaSiri.held, .search("heat"))
        _ = try await play.perform()
        XCTAssertEqual(RemediaSiri.held, .play("The Wire"), "the newer ask replaces the one that waited")
    }

    // MARK: - Asked to search

    /// "Search for Heat on Remedia": the Search tab opens with the words typed, as if he had
    /// typed them. The shell hears that it should show the tab, and the tab's page takes the words.
    func test_aSearchAskedByVoice_opensSearch_withItsWordsToType() {
        RemediaSiri.ask(.search("heat"))

        XCTAssertEqual(opened, 1, "the shell was not told to show the Search tab")
        XCTAssertEqual(RemediaSiri.takeWords(), "heat")
        XCTAssertNil(RemediaSiri.takeWords(), "typed once")
        XCTAssertNil(RemediaSiri.held)
        XCTAssertTrue(server.requests.isEmpty, "the Search page does the asking")
    }

    /// A link waits until the shell is ready: the app has started, and somebody is watching.
    /// So does what was asked by voice. It is opened when the shell says it is ready, which is
    /// also when Who's Watching has gone.
    func test_whatIsAskedByVoice_beforeTheShellIsReady_waits_andOpensWhenItIs() {
        links.isShellReady = false
        RemediaSiri.ask(.search("heat"))
        XCTAssertEqual(opened, 0, "opened under the launch or under Who's Watching")
        XCTAssertNil(RemediaSiri.takeWords())
        XCTAssertEqual(RemediaSiri.held, .search("heat"))

        DeepLinkHandler().isShellReady = true   // another handler's shell is not the app's
        XCTAssertEqual(opened, 0)

        links.isShellReady = true

        XCTAssertEqual(opened, 1, "it never opened")
        XCTAssertEqual(RemediaSiri.takeWords(), "heat")
    }

    /// With no server signed in there is nothing to wait for: an ask held then would open at
    /// the next sign-in, as a link would.
    func test_anAskByVoice_withNoServerSignedIn_isDropped() {
        RemediaSiri.hooks.isSignedIn = { false }
        links.isShellReady = false

        RemediaSiri.ask(.play("Heat"))
        links.isShellReady = true

        XCTAssertNil(RemediaSiri.held)
        XCTAssertEqual(opened, 0)
        XCTAssertTrue(server.requests.isEmpty)
        XCTAssertEqual(notes, ["tvOS asked for a title to play, 4 letters: no server is signed in, so nothing was done"])
    }

    /// A simulator has no Siri. A start can say what was asked, so the Search tab can be seen
    /// opening with words: it is opened when the shell is first ready, once.
    func test_aStartCanSayWhatWasAsked_forAWalkInASimulator() {
        XCTAssertEqual(RemediaSiri.asked(by: ["REMEDIA_VOICE": "search:heat"]), .search("heat"))
        XCTAssertEqual(RemediaSiri.asked(by: ["REMEDIA_VOICE": "play:The Wire"]), .play("The Wire"))
        XCTAssertNil(RemediaSiri.asked(by: ["REMEDIA_VOICE": "heat"]))
        XCTAssertNil(RemediaSiri.asked(by: ["REMEDIA_VOICE": "delete:heat"]))
        XCTAssertNil(RemediaSiri.asked(by: [:]))

        links.isShellReady = false
        RemediaSiri.hooks.environment = { ["REMEDIA_VOICE": "search:heat"] }
        links.isShellReady = true
        XCTAssertEqual(opened, 1, "the start's ask was not opened when the shell was ready")
        XCTAssertEqual(RemediaSiri.takeWords(), "heat")

        links.isShellReady = false
        links.isShellReady = true
        XCTAssertEqual(opened, 1, "opened again when the shell was next ready")
    }

    /// A start that asks for something does not wait behind the launch film, as a start by a
    /// link does not.
    func test_aStartThatAsksByVoice_playsNoLaunchFilm() {
        let armed = RemediaLaunchClip.current
        defer { RemediaLaunchClip.current = armed }
        let film = RemediaLaunchClip(sound: false)
        RemediaLaunchClip.current = film

        RemediaSiri.ask(.search("heat"))

        XCTAssertEqual(film.ended, .title, "the film would have played over the search")
    }

    // MARK: - Asked to play a title by name

    /// "Play Heat on Remedia". One title of that whole name: it plays, through the link a Top
    /// Shelf card uses, so a series plays the episode its own Play button means.
    func test_aTitleAskedForByItsWholeName_plays() async throws {
        serverFinds([film("m2", "Heat Wave"), film("m1", "Heat")], for: "heat")
        server.respond("/Items/m1", body: film("m1", "Heat"))

        RemediaSiri.ask(.play("heat"))
        await settle { self.links.pendingProviderLink != nil }

        let link = try XCTUnwrap(links.pendingProviderLink, "nothing was handed to the player")
        XCTAssertEqual(link.action, .play)
        XCTAssertEqual(link.item.ref.itemID, "m1")
        XCTAssertEqual(opened, 0, "the Search tab opened as well")
    }

    /// No title of that whole name, or several: the app does not guess. The Search tab opens
    /// with the words typed, where he picks one, and where a title to request is offered.
    func test_aNameThatIsNoTitlesWholeName_orIsSeveralTitles_opensSearchWithTheWords() async {
        serverFinds([film("m2", "Heat Wave"), film("m3", "Dead Heat")], for: "heat")
        serverFinds([film("d1", "Dune", year: 1984), film("d2", "Dune", year: 2021)], for: "dune")

        RemediaSiri.ask(.play("heat"))
        await settle { self.opened == 1 }
        XCTAssertEqual(opened, 1, "nothing happened")
        XCTAssertEqual(RemediaSiri.takeWords(), "heat")

        RemediaSiri.ask(.play("dune"))
        await settle { self.opened == 2 }
        XCTAssertEqual(RemediaSiri.takeWords(), "dune", "two films of one name: he picks")
        XCTAssertNil(links.pendingProviderLink, "a title was played on a guess")
    }

    /// Which title a name plays. Capitals, accents, punctuation and a leading article do not
    /// count. A film or a series comes before an episode of that name, and an episode plays
    /// only when it is the one title of the name.
    func test_whichTitleANamePlays() {
        func title(_ name: String, _ kind: MediaKind = .movie) -> MediaItem {
            MediaItem(ref: MediaItemRef(providerID: "jellyfin:srv", itemID: "\(kind.rawValue)-\(name)"), kind: kind, title: name,
                      sortTitle: nil, overview: nil, year: nil, runtime: nil, parentRef: nil, grandparentRef: nil,
                      episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                      userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                      artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                      parentArtwork: nil, grandparentArtwork: nil)
        }
        let wire = title("The Wire", .show), heat = title("Heat"), amelie = title("Amélie"), oceans = title("Ocean's Eleven")
        let pilot1 = title("Pilot", .episode), friends = title("Friends", .show), friendsEpisode = title("Friends", .episode)

        XCTAssertEqual(RemediaSiri.pick([title("Heat Wave"), heat], for: "heat"), heat)
        XCTAssertEqual(RemediaSiri.pick([wire], for: "wire"), wire, "a leading article")
        XCTAssertEqual(RemediaSiri.pick([amelie], for: "amelie"), amelie, "accents")
        XCTAssertEqual(RemediaSiri.pick([oceans], for: "oceans eleven"), oceans, "punctuation")
        XCTAssertEqual(RemediaSiri.pick([friendsEpisode, friends], for: "Friends"), friends, "the series before an episode of its name")
        XCTAssertEqual(RemediaSiri.pick([pilot1], for: "pilot"), pilot1, "the one title of that name")
        XCTAssertNil(RemediaSiri.pick([pilot1, title("Pilot", .episode)], for: "pilot"), "two episodes of one name")
        XCTAssertNil(RemediaSiri.pick([title("Dune"), title("Dune")], for: "dune"), "two films of one name")
        XCTAssertNil(RemediaSiri.pick([title("Heat Wave")], for: "heat"), "a name that only begins with the words")
        XCTAssertNil(RemediaSiri.pick([title("Season 1", .season)], for: "season 1"), "a season is not asked for by name")
        XCTAssertNil(RemediaSiri.pick([], for: "heat"))
    }

    /// Asked while the app asks who is watching: the server is asked once somebody is picked,
    /// as that user, and not before.
    func test_aTitleAskedForWhileTheAppAsksWhoIsWatching_isLookedForOnceSomebodyIsPicked() async {
        serverFinds([film("m1", "Heat")], for: "heat")
        server.respond("/Items/m1", body: film("m1", "Heat"))
        links.isShellReady = false
        asking = true

        RemediaSiri.ask(.play("heat"))
        await settle(50)
        XCTAssertTrue(server.requests.isEmpty, "the server was asked as whoever watched last")

        asking = false
        links.isShellReady = true
        await settle { self.links.pendingProviderLink != nil }

        XCTAssertEqual(links.pendingProviderLink?.item.ref.itemID, "m1")
    }

    /// Who's Watching comes up while the server is asked: what the user before was answered is
    /// not played, and the title is looked for again once somebody is picked, as that user.
    func test_aTitleFoundJustAsWhoIsWatchingComesUp_isNotPlayed_andIsLookedForAgain_forWhoeverIsPicked() async {
        serverFinds([film("m1", "Heat")], for: "heat")
        server.respond("/Items/m1", body: film("m1", "Heat"))
        whileAsked = { [unowned self] in self.links.isShellReady = false }   // the screen came up while the server answered

        RemediaSiri.ask(.play("heat"))
        await settle { RemediaSiri.held != nil }

        XCTAssertNil(links.heldLink, "the user before's title waits to be played")
        XCTAssertNil(links.pendingProviderLink)
        XCTAssertEqual(RemediaSiri.held, .play("heat"), "what was asked waits for a user")
        XCTAssertEqual(opened, 0)

        whileAsked = nil
        links.isShellReady = true
        await settle { self.links.pendingProviderLink != nil }

        XCTAssertEqual(links.pendingProviderLink?.item.ref.itemID, "m1", "it was not looked for again")
    }

    // MARK: - The log

    /// Only an Apple TV shows whether tvOS hands a request to the app at all, so each one is a
    /// line of the log, which Send Log carries. A line holds counts, and no word of what was asked.
    func test_whatIsAskedByVoice_isALineOfTheLog_thatHoldsNoWordOfIt() async throws {
        serverFinds([film("m2", "Zabriskie Point"), film("m1", "Zabriskie")], for: "zabriskie")
        server.respond("/Items/m1", body: film("m1", "Zabriskie"))

        RemediaSiri.ask(.search("zabriskie"))
        RemediaSiri.ask(.play("zabriskie"))
        await settle { self.links.pendingProviderLink != nil }
        _ = try await MediaItemEntity.defaultQuery.entities(matching: "zabriskie")

        XCTAssertEqual(notes, [
            "tvOS asked for a search, 9 letters: Search opens with the words typed",
            "tvOS asked for a title to play, 9 letters: 2 found, 1 by its whole name, which plays",
            "tvOS asked for titles by name, 9 letters: 2 given",
        ])
        XCTAssertFalse(notes.joined().localizedCaseInsensitiveContains("zabriskie"), "a line names what was asked for")
    }

    func test_anAskThatWaits_andOneThatOpensSearch_sayWhatBecameOfThem() async {
        serverFinds([film("m2", "Heat Wave")], for: "heat")
        links.isShellReady = false

        RemediaSiri.ask(.play("heat"))
        links.isShellReady = true
        await settle { self.opened == 1 }

        XCTAssertEqual(notes, [
            "tvOS asked for a title to play, 4 letters: waits until the app is ready",
            "tvOS asked for a title to play, 4 letters: 1 found, 0 by its whole name, so Search opens with the words typed",
        ])
    }
}

// MARK: - Subtitles by voice

/// "Turn on subtitles" and "Turn off subtitles" reach an app that draws its own captions as a
/// language-option command (`MPRemoteCommandCenter`). These pin what the app does with each
/// shape of it the headers describe. What tvOS really sends is not known: only an Apple TV shows it.
@MainActor
final class RemediaVoiceSubtitleTests: XCTestCase {
    private let audio = [
        MediaTrack(id: 1, name: "English", language: "English", languageCode: "eng", codec: "eac3", isDefault: true, channels: 6),
        MediaTrack(id: 2, name: "French", language: "French", languageCode: "fra", codec: "ac3", channels: 6),
    ]
    private let subtitles = [
        MediaTrack(id: 10, name: "English", language: "English", languageCode: "eng", codec: "subrip", isForced: true),
        MediaTrack(id: 11, name: "French", language: "French", languageCode: "fra", codec: "subrip"),
        MediaTrack(id: 12, name: "English", language: "English", languageCode: "eng", codec: "hdmv_pgs_subtitle"),
        MediaTrack(id: 13, name: "English", language: "English", languageCode: "eng", codec: "subrip", isHearingImpaired: true),
    ]
    private var picked: [String] = []
    private var notes: [String] = []

    override func setUp() async throws {
        try await super.setUp()
        RemediaSiri.hooks = RemediaSiri.Hooks(note: { [unowned self] in self.notes.append($0) })
    }

    override func tearDown() async throws {
        RemediaSiri.hooks = RemediaSiri.Hooks()
        try await super.tearDown()
    }

    /// The system's own option for "the best subtitles for this user", which names no track.
    /// Only the system makes a real one, so a test's stands in for it.
    private final class Automatic: MPNowPlayingInfoLanguageOption {
        override func isAutomaticLegibleLanguageOption() -> Bool { true }
    }

    /// An option with no language, which the header reads as "this option should be disabled".
    private final class NoLanguage: MPNowPlayingInfoLanguageOption {
        override var languageTag: String? { nil }
        override var identifier: String? { nil }
    }

    private var automatic: MPNowPlayingInfoLanguageOption {
        Automatic(type: .legible, languageTag: "", characteristics: nil, displayName: "", identifier: "")
    }

    private func option(_ type: MPNowPlayingInfoLanguageOptionType, tag: String, id: String = "") -> MPNowPlayingInfoLanguageOption {
        MPNowPlayingInfoLanguageOption(type: type, languageTag: tag, characteristics: nil, displayName: "", identifier: id)
    }

    /// What is playing: the sound track and, unless they are off, the subtitles.
    private func playing(sound: Int = 1, subtitles on: Int? = nil) -> [String: Any] {
        [MPNowPlayingInfoPropertyCurrentLanguageOptions:
            NowPlayingLanguageOptions.current(audio: audio, subtitles: subtitles, audioId: sound, subtitleId: on)]
    }

    private func answer(_ option: MPNowPlayingInfoLanguageOption, enable: Bool = true, playing: [String: Any]? = nil,
                        subtitles: [MediaTrack]? = nil, preferred: String? = nil,
                        setting: MPChangeLanguageOptionSetting = .nowPlayingItemOnly) -> MPRemoteCommandHandlerStatus? {
        RemediaSiri.answer(option, enable: enable, setting: setting, audio: audio, subtitles: subtitles ?? self.subtitles,
                           playing: playing ?? self.playing(), preferredLanguage: preferred) { [unowned self] type, id in
            self.picked.append("\(type == .legible ? "subtitles" : "sound") \(id.map(String.init) ?? "off")")
        }
    }

    /// "Turn on subtitles" names no track. The handler looked the option up by its id and
    /// its language, found neither, and answered that the command failed. It turns on the track
    /// a mute would turn on: full subtitles in the saved subtitle language, else in the language
    /// of the sound, text before pictures.
    func test_turnOnSubtitles_whichNamesNoTrack_turnsOnTheTrackAMuteWould() {
        XCTAssertNil(NowPlayingLanguageOptions.trackId(for: automatic, in: subtitles), "the options' own lookup finds no track for it")

        XCTAssertEqual(answer(automatic), .success)
        XCTAssertEqual(answer(automatic, playing: playing(sound: 2)), .success)
        XCTAssertEqual(answer(automatic, playing: playing(sound: 2), preferred: "eng"), .success)

        XCTAssertEqual(picked, ["subtitles 13", "subtitles 11", "subtitles 13"],
                       "English sound: English text. French sound: French. A saved subtitle language before the sound's.")
    }

    /// Full subtitles that are on stay as they are. Forced-only subtitles count as off, and a
    /// title with no full subtitle track says there is nothing to turn on.
    func test_turnOnSubtitles_leavesFullSubtitlesThatAreOn_andSaysSoWhereATitleHasNone() {
        XCTAssertEqual(answer(automatic, playing: playing(subtitles: 11)), .success)
        XCTAssertEqual(picked, [], "he had French subtitles on: they were changed")

        XCTAssertEqual(answer(automatic, playing: playing(subtitles: 10)), .success)
        XCTAssertEqual(picked, ["subtitles 13"], "forced-only subtitles are not what he asked for")

        XCTAssertEqual(answer(automatic, subtitles: [subtitles[0]]), .noSuchContent)
        XCTAssertEqual(answer(automatic, subtitles: []), .noSuchContent)
        XCTAssertEqual(picked.count, 1)
    }

    /// An option with no language means off, whichever of the two commands carries it.
    func test_anOptionWithNoLanguage_turnsSubtitlesOff() {
        let none = NoLanguage(type: .legible, languageTag: "", characteristics: nil, displayName: "", identifier: "")

        XCTAssertEqual(answer(none, playing: playing(subtitles: 11)), .success)

        XCTAssertEqual(picked, ["subtitles off"])
    }

    /// Everything else is left to the handler's own lookup, as it was: a track that is named, by
    /// its id or by its language, the command that turns subtitles off, and anything about the sound.
    func test_aCommandThatNamesATrack_orTurnsSubtitlesOff_orIsAboutTheSound_isTheHandlersToAnswer() {
        XCTAssertNil(answer(option(.legible, tag: "fr", id: "11")))
        XCTAssertNil(answer(option(.legible, tag: "fr")))
        XCTAssertNil(answer(automatic, enable: false), "turning subtitles off is the handler's, whatever option carries it")
        XCTAssertNil(answer(option(.audible, tag: "fr", id: "2")))
        XCTAssertNil(answer(option(.legible, tag: "de")), "a language the title has no subtitles in still fails, as it did")
        XCTAssertEqual(picked, [])
    }

    /// What tvOS sends for "Turn on subtitles" is not known, so each command is a line of the
    /// log: what it asked, how it named it, how far it reaches, and what the app did. No language.
    func test_eachLanguageCommand_isALineOfTheLog_thatNamesNoLanguage() {
        _ = answer(automatic, setting: .nowPlayingItemOnly)
        _ = answer(automatic, playing: playing(subtitles: 11), setting: .permanent)
        _ = answer(automatic, subtitles: [], setting: MPChangeLanguageOptionSetting.none)
        _ = answer(NoLanguage(type: .legible, languageTag: "", characteristics: nil, displayName: "", identifier: ""))
        _ = answer(option(.legible, tag: "fr", id: "11"))
        _ = answer(option(.legible, tag: "fr"), enable: false)
        _ = answer(option(.audible, tag: "fr", id: "2"))

        XCTAssertEqual(notes, [
            "Language command: subtitles on, no track named (the system's automatic choice), for this title: a full track turned on",
            "Language command: subtitles on, no track named (the system's automatic choice), for every title: full subtitles were on already",
            "Language command: subtitles on, no track named (the system's automatic choice), reach not said: the title has no full subtitle track",
            "Language command: subtitles on, no language, for this title: subtitles turned off",
            "Language command: subtitles on, a track named, for this title: the player's own answer",
            "Language command: subtitles off, a language named, for this title: the player's own answer",
            "Language command: sound on, a track named, for this title: the player's own answer",
        ])
    }

    /// The command reaches all of that through `NowPlayingService.handleLanguageOption`, on the
    /// service every player attaches to: a film's, an episode's and a Live TV channel's.
    func test_theSystemsTurnOnSubtitles_reachesThePlayer_throughNowPlayingsHandler() throws {
        let saved = TrackIntentStore.subtitleIntent
        TrackIntentStore.subtitleIntent = nil
        defer { TrackIntentStore.subtitleIntent = saved }
        let service = NowPlayingService.shared
        let input = PlaybackInputCoordinator()
        service.attachLive(inputCoordinator: input)
        defer { service.detachLive(inputCoordinator: input) }
        service.updateLiveTracks(audio: audio, subtitles: subtitles, audioId: 1, subtitleId: nil) { [unowned self] type, id in
            self.picked.append("\(type == .legible ? "subtitles" : "sound") \(id.map(String.init) ?? "off")")
        }
        // An event cannot be made by its initializer, which only the system may call.
        let event = unsafeDowncast(try XCTUnwrap(class_createInstance(Command.self, 0)) as AnyObject, to: Command.self)
        event.option = automatic

        let status = service.handleLanguageOption(event, enable: true)

        XCTAssertEqual(status, .success, "\"Turn on subtitles\" failed")
        XCTAssertEqual(picked, ["subtitles 13"])
    }

    private final class Command: MPChangeLanguageOptionCommandEvent {
        var option: MPNowPlayingInfoLanguageOption!
        override var languageOption: MPNowPlayingInfoLanguageOption { option }
        override var setting: MPChangeLanguageOptionSetting { .nowPlayingItemOnly }
    }
}
