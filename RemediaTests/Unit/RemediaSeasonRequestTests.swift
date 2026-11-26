// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeasonRequestTests.swift
//  RemediaTests
//
//  A request for some of a series' seasons. What Seerr says of each season, and which can be
//  asked for; the question's words; what goes to Seerr for every season and for chosen ones;
//  the card with Choose Seasons… under its two answers, and the list it opens; what the button
//  says afterwards; a request that failed, sent again with the same choice; a Seerr that takes
//  whole series only; and a show the library has in part, whose page offers its missing seasons
//  behind More. With a stand-in Seerr that answers from a script.
//

import UIKit
import XCTest
@testable import Remedia

/// A Seerr that answers from a script, and the Jellyfin that approves its sign-in. A route is a
/// method and a path. Its answers come in order, and the last one repeats. Whatever else is asked
/// finds nobody there.
private final class ScriptedSeerr: @unchecked Sendable {
    struct Answer: Sendable {
        var status = 200
        var body = "{}"
        var cookie: String?
    }

    private let lock = NSLock()
    private var routes: [String: [Answer]] = [:]
    private var bodies: [String: [Data]] = [:]

    func on(_ route: String, _ answers: Answer...) {
        lock.withLock { routes[route] = answers }
    }

    /// How many times `route` was asked.
    func asked(_ route: String) -> Int { lock.withLock { bodies[route]?.count ?? 0 } }

    /// The JSON body of the last request to `route`.
    func sent(to route: String) -> NSDictionary? {
        lock.withLock { bodies[route]?.last }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? NSDictionary }
    }

    var transport: JellyfinClient.Transport {
        { [self] request in
            let route = "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"
            let answer = lock.withLock { () -> Answer? in
                bodies[route, default: []].append(request.httpBody ?? Data())
                guard var answers = routes[route], let next = answers.first else { return nil }
                if answers.count > 1 {
                    answers.removeFirst()
                    routes[route] = answers
                }
                return next
            }
            guard let answer, let url = request.url else { throw URLError(.cannotConnectToHost) }
            let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: nil,
                                           headerFields: answer.cookie.map { ["Set-Cookie": $0] })!
            return (Data(answer.body.utf8), response)
        }
    }
}

@MainActor
final class RemediaSeasonRequestTests: XCTestCase {
    private typealias Season = RemediaSeerrSeason

    private static let jellyfin = "jellyfin:season-request-test"
    private static let request = "POST /api/v1/request"
    private static let series = "GET /api/v1/tv/1399"
    private static let settings = "GET /api/v1/settings/public"

    private var savedJellyfin: Data?
    private var savedSeerr: (record: Data?, cookies: String?) = (nil, nil)

    // Sign-ins already on the simulator are set aside, as `RemediaScopeTests` sets them aside.
    override func setUp() async throws {
        try await super.setUp()
        savedJellyfin = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        savedSeerr = (UserDefaults.standard.data(forKey: RemediaSeerr.accountKey), KeychainHelper.get(RemediaSeerr.cookiesKey))
        RemediaSeerr.forget()
        RemediaProfiles.forgetAll()
        RemediaSeerrLimits.shared.set(nil)
    }

    override func tearDown() async throws {
        if let savedJellyfin {
            UserDefaults.standard.set(savedJellyfin, forKey: JellyfinSession.accountKey)
        } else {
            UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        }
        RemediaSeerr.transport = nil
        RemediaSeerr.forget()
        RemediaProfiles.forgetAll()
        RemediaSeerrLimits.shared.set(nil)
        if let record = savedSeerr.record { UserDefaults.standard.set(record, forKey: RemediaSeerr.accountKey) }
        if let cookies = savedSeerr.cookies { KeychainHelper.set(cookies, forKey: RemediaSeerr.cookiesKey) }
        await CredentialRegistry.shared.clearToken(for: .server(providerID: Self.jellyfin))
        try await super.tearDown()
    }

    // MARK: - Stand-ins

    /// A made-up series the library lacks, as a row of Seerr's hands it to its page.
    private func missingSeries() -> MediaItem {
        RemediaSeerrRows.item(RemediaSeerrTitle(tmdb: 1399, isFilm: false, title: "The Greenhouse", released: "2019-05-06",
                                                overview: "A family runs a nursery.", posterPath: nil, backdropPath: nil,
                                                popularity: 50, rating: 8.5, status: nil, tvdb: nil, imdb: nil, votes: nil),
                              picture: { _, _ in nil })
    }

    /// The same series as the library holds it: a show of the Jellyfin server, known by its TMDB id.
    private func showInTheLibrary(tmdb: String? = "1399") -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: Self.jellyfin, itemID: "show-1"), kind: .show, title: "The Greenhouse", sortTitle: nil,
            overview: nil, year: 2019, runtime: nil, parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil,
            childProgress: nil, userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil, externalIDs: tmdb.map { ["tmdb": $0] })
    }

    /// The series as Seerr describes it at `tv/<id>`: `count` numbered seasons of ten episodes
    /// after its specials. `known` is Seerr's own word of a season (4 partly there, 5 there), and
    /// `asked` the seasons of one request that waits.
    private func seriesPage(seasons count: Int = 7, known: [Int: Int] = [:], asked: [Int] = [], status: Int? = nil) -> String {
        let listed = (0...count).map { #"{"seasonNumber":\#($0),"episodeCount":10}"# }.joined(separator: ",")
        let seasons = known.sorted { $0.key < $1.key }.map { #"{"seasonNumber":\#($0.key),"status":\#($0.value),"status4k":1}"# }
        let requests = asked.isEmpty ? "" : #"{"id":4,"status":1,"is4k":false,"seasons":["#
            + asked.map { #"{"seasonNumber":\#($0),"status":1}"# }.joined(separator: ",") + "]}"
        let info = known.isEmpty && asked.isEmpty && status == nil ? "" :
            #","mediaInfo":{"status":\#(status ?? 2),"seasons":[\#(seasons.joined(separator: ","))],"requests":[\#(requests)]}"#
        return #"{"id":1399,"name":"The Greenhouse","firstAirDate":"2019-05-06","numberOfSeasons":\#(count),"seasons":[\#(listed)]\#(info)}"#
    }

    private func details(_ page: String) throws -> RemediaSeerrDetails {
        try JSONDecoder().decode(RemediaSeerrDetails.self, from: Data(page.utf8))
    }

    /// Signed in to Jellyfin and connected to a Seerr that describes the series and takes a request
    /// for it, with the app's pages asking it about a title no server has. `TMDBMetadataSource` is
    /// put back afterwards.
    private func seerr(describing page: String? = nil, partial: Bool? = nil) async throws -> ScriptedSeerr {
        let account = JellyfinSession.Account(serverURL: URL(string: "http://jf.local:8096")!, serverID: "season-request-test",
                                              serverName: "Den", userID: "u1", userName: "sam")
        XCTAssertEqual(account.providerID, Self.jellyfin, "premise: the sign-in the test takes away again")
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        try await CredentialRegistry.shared.setToken("jf-token", for: .server(providerID: account.providerID))

        let seerr = ScriptedSeerr()
        let says = partial.map { #","partialRequestsEnabled":\#($0)"# } ?? ""
        seerr.on(Self.settings, .init(body: #"{"initialized":true,"mediaServerType":2,"cacheImages":true\#(says)}"#))
        seerr.on("POST /api/v1/auth/jellyfin/quickconnect/initiate", .init(body: #"{"code":"123456","secret":"s3cr3t"}"#))
        seerr.on("POST /QuickConnect/Authorize", .init(body: "true"))
        seerr.on("POST /api/v1/auth/jellyfin/quickconnect/authenticate",
                 .init(body: #"{"id":2,"displayName":"sam","jellyfinUsername":"sam"}"#, cookie: "connect.sid=live; Path=/; HttpOnly"))
        seerr.on("GET /api/v1/auth/me", .init(body: #"{"id":2}"#))
        seerr.on(Self.series, .init(body: page ?? seriesPage()))
        seerr.on(Self.request, .init(status: 201, body: #"{"id":5,"status":1}"#))
        RemediaSeerr.transport = seerr.transport
        _ = try await RemediaSeerr.connect(typed: "http://seerr.local:5055")
        RemediaSeerrSource.install()
        // What an earlier test's Seerr said of the series is not this one's.
        NotificationCenter.default.post(name: RemediaSeerr.changedNotification, object: nil)
        await Task.yield()
        addTeardownBlock { @MainActor in
            MetadataSourceRegistry.shared.register(TMDBMetadataSource(), id: TMDBMediaMapper.providerID)
        }
        return seerr
    }

    @MainActor
    private final class Shown {
        var cards: [RemediaRequest.Card] = []
        var lists: [RemediaRequest.Choice] = []
    }

    /// The cards and the lists of seasons the button shows, kept instead of drawn, so a test reads
    /// them and answers.
    private func shown() -> Shown {
        let shown = Shown()
        let card = RemediaRequest.show, list = RemediaRequest.list
        RemediaRequest.show = { card, _ in shown.cards.append(card) }
        RemediaRequest.list = { choice, _ in shown.lists.append(choice) }
        addTeardownBlock { @MainActor in
            RemediaRequest.show = card
            RemediaRequest.list = list
        }
        return shown
    }

    /// Every view under `view`, itself first.
    private func everything(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap { everything(in: $0) } }

    /// The words a view shows.
    private func words(in view: UIView) -> [String] {
        everything(in: view).compactMap { ($0 as? UILabel).flatMap { $0.text ?? $0.attributedText?.string } }.filter { !$0.isEmpty }
    }

    /// The row of buttons under a title.
    private func buttonRow(in page: UIView) throws -> UIStackView {
        try XCTUnwrap(everything(in: page).compactMap { $0 as? UIStackView }
            .first { $0.arrangedSubviews.contains { $0 is FocusableActionButton } })
    }

    /// The page of a title, and the first of its buttons.
    private func pageWithItsButton(_ item: MediaItem) throws -> (page: MediaDetailChromeView, pill: FocusableActionButton) {
        let page = MediaDetailChromeView()
        page.item = item
        let pill = try XCTUnwrap(try buttonRow(in: page).arrangedSubviews.first as? FocusableActionButton, "the page's first button")
        return (page, pill)
    }

    /// The page's Request button once Seerr has described the series: its question then names the seasons.
    private func requestButton(_ shown: Shown, saying message: String) async throws -> FocusableActionButton {
        let (_, pill) = try pageWithItsButton(missingSeries())
        await eventually {
            pill.onPrimaryAction?()
            return shown.cards.last?.message == message
        }
        XCTAssertEqual(shown.cards.last?.message, message)
        return pill
    }

    private func eventually(within seconds: TimeInterval = 3, _ arrived: () -> Bool) async {
        for _ in 0..<Int(seconds * 50) where !arrived() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// A view controller on screen, in a window of its own, for the focus engine to run in.
    private func onScreen() throws -> UIViewController {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene), host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            appWindow?.makeKey()
        }
        // UIKit can hand key back to the app's own window a moment later.
        DispatchQueue.main.async { window.makeKey() }
        return host
    }

    private func focused(in page: UIViewController) -> UIView? {
        page.view.window.flatMap { UIFocusSystem.focusSystem(for: $0)?.focusedItem as? UIView }
    }

    // MARK: - What Seerr says of each season

    /// Seerr's own rule for which seasons a request takes (read in 3.5.2's source, and measured):
    /// not the specials, not a season with no episode, not one it has any of, and not one a
    /// request holds unless that request was declined, is over, or is for the 4K copy.
    func test_eachSeason_isThere_partlyThere_askedFor_orOpen() throws {
        let page = #"{"id":1399,"name":"The Greenhouse","numberOfSeasons":7,"seasons":["#
            + (0...6).map { #"{"seasonNumber":\#($0),"episodeCount":8}"# }.joined(separator: ",") + #",{"seasonNumber":7,"episodeCount":0}],"#
            + #""mediaInfo":{"status":4,"seasons":[{"seasonNumber":1,"status":5},{"seasonNumber":2,"status":4},{"seasonNumber":6,"status":7}],"#
            + #""requests":[{"status":1,"is4k":false,"seasons":[{"seasonNumber":3}]},{"status":3,"is4k":false,"seasons":[{"seasonNumber":4}]},"#
            + #"{"status":2,"is4k":true,"seasons":[{"seasonNumber":5}]},{"status":5,"is4k":false,"seasons":[{"seasonNumber":6}]}]}}"#

        let told = try details(page)

        XCTAssertEqual(told.regularSeasons, [
            Season(number: 1, episodes: 8, state: .there), Season(number: 2, episodes: 8, state: .partly),
            Season(number: 3, episodes: 8, state: .requested), Season(number: 4, episodes: 8, state: .open),
            Season(number: 5, episodes: 8, state: .open), Season(number: 6, episodes: 8, state: .open),
        ], "no specials, and no season without an episode")
        XCTAssertEqual(told.seasons, 6, "the count the page says is the count of those seasons")
        XCTAssertEqual(told.regularSeasons?.open, [4, 5, 6])
    }

    func test_aSeriesWhoseSeasonsSeerrDoesNotList_hasNoneToChooseFrom() throws {
        let told = try details(#"{"id":1399,"name":"The Greenhouse","numberOfSeasons":3}"#)
        XCTAssertNil(told.regularSeasons)
        XCTAssertEqual(told.seasons, 3)

        var all = try details(seriesPage(seasons: 2))
        XCTAssertEqual(all.regularSeasons?.open, [1, 2], "a series Seerr knows nothing of: every season is open")
        all.asked([2])
        XCTAssertEqual(all.regularSeasons?.map(\.state), [.open, .requested])
        XCTAssertEqual(all.status, 2, "and the series reads as asked for, as Seerr's own lists would say")
        all.asked(nil)
        XCTAssertEqual(all.regularSeasons?.open, [], "asked for whole: nothing is left open")
    }

    // MARK: - The words

    func test_theQuestion_saysWhichSeasonsSeerrWillLookFor() throws {
        let item = missingSeries()
        func question(_ page: String) throws -> RemediaRequest.Card {
            RemediaRequest.question(for: item, regular: try XCTUnwrap(try details(page).regularSeasons))
        }

        let all = try question(seriesPage(seasons: 7))
        XCTAssertEqual(all.title, "Request The Greenhouse?")
        XCTAssertEqual(all.message, "Seerr will look for all 7 seasons.", "every season, as before")
        XCTAssertEqual(all.confirm, "Request")
        XCTAssertEqual(all.cancel, "Cancel")
        XCTAssertEqual(try question(seriesPage(seasons: 1)).message, "Seerr will look for its 1 season.")

        let rest = try question(seriesPage(seasons: 7, known: [1: 5], asked: [2]))
        XCTAssertEqual(rest.title, "Request more of The Greenhouse?")
        XCTAssertEqual(rest.message, "Seerr will look for the other 5 seasons.")
        let last = try question(seriesPage(seasons: 3, known: [1: 5, 2: 5]))
        XCTAssertEqual(last.title, "Request more of The Greenhouse?")
        XCTAssertEqual(last.message, "Seerr will look for season 3.")
    }

    func test_theWords_forWhatWasAskedFor_andForTheListsButton() {
        XCTAssertEqual(RemediaRequest.words(asked: [3], leavingSome: true), "Season 3 Requested")
        XCTAssertEqual(RemediaRequest.words(asked: [1, 2, 3], leavingSome: true), "3 Seasons Requested")
        XCTAssertEqual(RemediaRequest.words(asked: [1, 2, 3], leavingSome: false), "Requested", "nothing is left to ask for")

        XCTAssertEqual(RemediaRequest.confirm(choosing: [4]), "Request Season 4")
        XCTAssertEqual(RemediaRequest.confirm(choosing: [1, 4]), "Request 2 Seasons")
        XCTAssertEqual(RemediaRequest.confirm(choosing: []), "Request")
    }

    // MARK: - What goes to Seerr

    func test_onlyTheChosenSeasons_goToSeerr_andEverySeasonAsBefore() async throws {
        let seerr = try await seerr()
        let client = try XCTUnwrap(RemediaSeerr.client)

        let chosen = await RemediaRequest.send(for: missingSeries(), client: client, seasons: [4, 2])
        XCTAssertEqual(chosen, .requested)
        XCTAssertEqual(seerr.sent(to: Self.request), ["mediaType": "tv", "mediaId": 1399, "seasons": [2, 4]], "the numbers, in order")

        let whole = await RemediaRequest.send(for: missingSeries(), client: client)
        XCTAssertEqual(whole, .requested)
        XCTAssertEqual(seerr.sent(to: Self.request), ["mediaType": "tv", "mediaId": 1399, "seasons": "all"])

        let none = await RemediaRequest.send(for: missingSeries(), client: client, seasons: [0, -1])
        XCTAssertEqual(none, .failed, "the specials are no season to ask for, and nothing is no request")
        XCTAssertEqual(seerr.asked(Self.request), 2, "Seerr is not asked")
    }

    /// A user Seerr does not let ask for series asks for no season either, whatever led to the button.
    func test_aUserWhoMayNotAskForSeries_asksForNoSeason() async throws {
        let seerr = try await seerr()
        let client = try XCTUnwrap(RemediaSeerr.client)
        RemediaSeerrLimits.shared.set(.init(user: "u1", limits: .none, table: nil, films: true, series: false))

        let outcome = await RemediaRequest.send(for: missingSeries(), client: client, seasons: [1])

        XCTAssertEqual(outcome, .refused)
        XCTAssertEqual(seerr.asked(Self.request), 0, "nothing goes to Seerr")
    }

    // MARK: - The button, its card and its list

    func test_theCard_asksForEverySeason_andOffersChooseSeasonsUnderIt() async throws {
        let seerr = try await seerr()
        let shown = shown()
        let pill = try await requestButton(shown, saying: "Seerr will look for all 7 seasons.")

        let question = try XCTUnwrap(shown.cards.last)
        XCTAssertEqual(question.confirm, "Request")
        XCTAssertEqual(question.cancel, "Cancel")
        XCTAssertEqual(question.choose, "Choose Seasons…")
        XCTAssertEqual(seerr.asked(Self.request), 0, "nothing is asked of Seerr before an answer")

        question.onConfirm()
        await eventually { self.words(in: pill) == ["Requested"] }
        XCTAssertEqual(words(in: pill), ["Requested"])
        XCTAssertEqual(seerr.sent(to: Self.request), ["mediaType": "tv", "mediaId": 1399, "seasons": "all"], "every season by default")
        XCTAssertTrue(shown.lists.isEmpty)
    }

    func test_chooseSeasons_listsEachSeason_allThatCanBeAskedForTicked_andSendsTheChosen() async throws {
        let seerr = try await seerr(describing: seriesPage(seasons: 7, known: [1: 5], asked: [2]))
        let shown = shown()
        let pill = try await requestButton(shown, saying: "Seerr will look for the other 5 seasons.")
        XCTAssertEqual(words(in: pill), ["Request"], "a series with seasons left to ask for is not Requested")

        try XCTUnwrap(shown.cards.last).onChoose()
        let list = try XCTUnwrap(shown.lists.last)
        XCTAssertEqual(list.name, "The Greenhouse")
        XCTAssertEqual(list.seasons.map(\.state), [.there, .requested, .open, .open, .open, .open, .open])
        XCTAssertEqual(list.chosen, [3, 4, 5, 6, 7], "every season that can be asked for, to take away from")

        list.onChange([3, 4, 5])
        list.onRequest([3, 4, 5])
        await eventually { self.words(in: pill) == ["3 Seasons Requested"] }
        XCTAssertEqual(words(in: pill), ["3 Seasons Requested"], "the button says what was asked for")
        XCTAssertEqual(seerr.sent(to: Self.request), ["mediaType": "tv", "mediaId": 1399, "seasons": [3, 4, 5]])
        let mark = try XCTUnwrap(everything(in: pill).lazy.compactMap { $0 as? RemediaRequestMark }.first)
        XCTAssertEqual(mark.shows, .clock)
        XCTAssertEqual(pill.accessibilityLabel, "3 Seasons Requested")

        // Two seasons are left, and the button still asks.
        pill.onPrimaryAction?()
        let more = try XCTUnwrap(shown.cards.last)
        XCTAssertEqual(more.message, "Seerr will look for the other 2 seasons.")
        more.onChoose()
        XCTAssertEqual(shown.lists.last?.seasons.map(\.state), [.there, .requested, .requested, .requested, .requested, .open, .open])
        XCTAssertEqual(shown.lists.last?.chosen, [6, 7])

        // The page opened again knows, without asking Seerr.
        let asked = seerr.asked(Self.series)
        let again = try pageWithItsButton(missingSeries())
        await eventually {
            again.pill.onPrimaryAction?()
            return shown.cards.last?.message == "Seerr will look for the other 2 seasons." && shown.cards.count > 2
        }
        XCTAssertEqual(words(in: again.pill), ["Request"])
        XCTAssertEqual(seerr.asked(Self.series), asked)
    }

    /// Seerr takes a request for any season number, so the app sends only the numbers Seerr listed
    /// as still to ask for, whatever the list hands back.
    func test_aSeasonSeerrNoLongerTakesARequestFor_isNotSent_whateverWasTicked() async throws {
        let seerr = try await seerr(describing: seriesPage(seasons: 4, known: [1: 5], asked: [2]))
        let shown = shown(), (_, pill) = try pageWithItsButton(missingSeries())
        await eventually { seerr.asked(Self.series) == 1 }
        pill.onPrimaryAction?()
        try XCTUnwrap(shown.cards.last).onChoose()
        let list = try XCTUnwrap(shown.lists.last)
        XCTAssertEqual(list.chosen, [3, 4], "premise: the two that can be asked for")

        list.onRequest([1, 2, 3, 9])   // one that is there, one asked for, one to ask for, one Seerr never listed
        await eventually { seerr.asked(Self.request) == 1 }
        XCTAssertEqual(seerr.sent(to: Self.request), ["mediaType": "tv", "mediaId": 1399, "seasons": [3]])

        list.onRequest([1, 2])   // nothing of it can be asked for
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(seerr.asked(Self.request), 1, "and a request of nothing is not sent")
    }

    func test_aRequestThatFailed_isSentAgain_withTheSameSeasons_andTheChoiceIsKept() async throws {
        let seerr = try await seerr()
        seerr.on(Self.request, .init(status: 500, body: "{}"), .init(status: 201, body: #"{"id":5}"#))
        let shown = shown()
        let pill = try await requestButton(shown, saying: "Seerr will look for all 7 seasons.")

        try XCTUnwrap(shown.cards.last).onChoose()
        let list = try XCTUnwrap(shown.lists.last)
        list.onChange([2, 3])
        list.onRequest([2, 3])
        await eventually { shown.cards.last?.title == "The request did not go through" }
        let failed = try XCTUnwrap(shown.cards.last)
        XCTAssertEqual(failed.title, "The request did not go through")
        XCTAssertEqual(failed.confirm, "Try Again")
        XCTAssertEqual(failed.cancel, "Cancel")
        XCTAssertEqual(words(in: pill), ["Request"], "nothing is asked for")

        // The choice is still there, from the card.
        pill.onPrimaryAction?()
        try XCTUnwrap(shown.cards.last).onChoose()
        XCTAssertEqual(shown.lists.last?.chosen, [2, 3], "the list opens as it was left")

        failed.onConfirm()
        await eventually { self.words(in: pill) == ["2 Seasons Requested"] }
        XCTAssertEqual(words(in: pill), ["2 Seasons Requested"])
        XCTAssertEqual(seerr.asked(Self.request), 2)
        XCTAssertEqual(seerr.sent(to: Self.request), ["mediaType": "tv", "mediaId": 1399, "seasons": [2, 3]], "the same seasons again")
    }

    /// Seerr's Enable Partial Series Requests is its admin's word. Its server takes a request for
    /// some seasons all the same (measured on 3.5.2), so the app holds to the setting itself.
    func test_aSeerrThatTakesWholeSeriesOnly_offersNoChoice() async throws {
        _ = try await seerr(partial: false)
        let shown = shown()
        _ = try await requestButton(shown, saying: "Seerr will look for all 7 seasons.")
        XCTAssertNil(shown.cards.last?.choose)
    }

    func test_aSeriesOfOneSeason_andOneWithOneSeasonLeft_offerNoChoice() async throws {
        _ = try await seerr(describing: seriesPage(seasons: 1))
        let shown = shown()
        _ = try await requestButton(shown, saying: "Seerr will look for its 1 season.")
        XCTAssertNil(shown.cards.last?.choose, "one season is no choice")

        _ = try await seerr(describing: seriesPage(seasons: 3, known: [1: 5, 2: 4]))
        _ = try await requestButton(shown, saying: "Seerr will look for season 3.")
        XCTAssertNil(shown.cards.last?.choose)
    }

    func test_aSeriesWithEverySeasonThereOrAskedFor_readsRequested() async throws {
        let seerr = try await seerr(describing: seriesPage(seasons: 3, known: [1: 5], asked: [2, 3]))
        let shown = shown()
        let (_, pill) = try pageWithItsButton(missingSeries())
        await eventually { self.words(in: pill) == ["Requested"] }

        XCTAssertEqual(words(in: pill), ["Requested"])
        pill.onPrimaryAction?()
        XCTAssertTrue(shown.cards.isEmpty, "there is nothing more to ask")
        XCTAssertEqual(seerr.asked(Self.request), 0)
    }

    // MARK: - The card and the list, as drawn

    /// Pins the lines marked "Remedia:" in `ConfirmationPopupViewController` for the view under the buttons.
    func test_theCard_opensOnCancel_withChooseSeasonsUnderItsTwoAnswers() async throws {
        let host = try onScreen()
        var chose = 0, confirmed = 0
        var question = RemediaRequest.question(for: missingSeries(), seasons: 7)
        question.choose = "Choose Seasons…"
        question.onChoose = { chose += 1 }
        question.onConfirm = { confirmed += 1 }

        RemediaRequest.show(question, host.view)   // the app's own card
        await eventually { host.presentedViewController.flatMap { self.focused(in: $0) } != nil }
        let card = try XCTUnwrap(host.presentedViewController as? ConfirmationPopupViewController)
        XCTAssertEqual(focused(in: card).map(words(in:)), ["Cancel"], "the question opens on Cancel")

        let pills = everything(in: card.view).compactMap { $0 as? PopupPillButton }
        XCTAssertEqual(pills.map { words(in: $0).first }, ["Cancel", "Request", "Choose Seasons…"])
        let frames = pills.map { $0.convert($0.bounds, to: card.view) }
        XCTAssertGreaterThan(frames[2].minY, frames[0].maxY, "Choose Seasons… stands under the two answers")
        let answers = try XCTUnwrap(pills[0].superview)   // the row of the two; Cancel is larger in focus, so its own frame is no measure
        XCTAssertTrue(answers === pills[1].superview && answers.superview === pills[2].superview)
        XCTAssertEqual(pills[2].frame.minX, answers.frame.minX, accuracy: 1, "as wide as both")
        XCTAssertEqual(pills[2].frame.maxX, answers.frame.maxX, accuracy: 1)

        let press = try XCTUnwrap(pills[2].gestureRecognizers?.first as? UITapGestureRecognizer)
        XCTAssertEqual(press.allowedPressTypes, [NSNumber(value: UIPress.PressType.select.rawValue)])
        pills[2].perform(NSSelectorFromString("pressed"))
        await eventually { chose == 1 }
        XCTAssertEqual(chose, 1, "Select on it closes the card and opens the list")
        XCTAssertEqual(confirmed, 0, "and asks for nothing")
        XCTAssertNil(host.presentedViewController)
    }

    func test_theList_ticksAndUnticksASeasonThatCanBeAskedFor_andAsksForTheTicked() async throws {
        let host = try onScreen()
        let seasons = try XCTUnwrap(try details(seriesPage(seasons: 4, known: [1: 5], asked: [2])).regularSeasons)
        var kept: Set<Int> = [], requested: [[Int]] = []
        let list = RemediaSeasonChoiceViewController(choice: .init(name: "The Greenhouse", seasons: seasons, chosen: [3, 4],
                                                                   onChange: { kept = $0 }, onRequest: { requested.append($0) }))
        host.present(list, animated: false)
        await eventually { self.focused(in: list) != nil }

        XCTAssertEqual(list.rows.map { self.words(in: $0) },
                       [["Season 1", "In your library"], ["Season 2", "Requested"], ["Season 3", "10 episodes"], ["Season 4", "10 episodes"]])
        XCTAssertTrue(focused(in: list) === list.rows[2], "it opens on the first season that can be asked for")
        XCTAssertEqual(list.rows.map(\.isOn), [false, false, true, true])
        XCTAssertEqual(words(in: list.requestButton), ["Request 2 Seasons"])

        list.rows[0].press()
        list.rows[1].press()
        XCTAssertEqual(list.rows.map(\.isOn), [false, false, true, true], "a season that is there or asked for is not to tick")
        list.rows[3].press()
        XCTAssertEqual(list.rows.map(\.isOn), [false, false, true, false])
        XCTAssertEqual(kept, [3], "each change is told, so the choice outlives the list")
        XCTAssertEqual(words(in: list.requestButton), ["Request Season 3"])
        XCTAssertTrue(list.rows[2].accessibilityTraits.contains(.selected))
        XCTAssertTrue(list.rows[0].accessibilityTraits.contains(.notEnabled))

        list.rows[2].press()
        XCTAssertEqual(words(in: list.requestButton), ["Request"])
        XCTAssertFalse(list.requestButton.isUserInteractionEnabled, "with no season ticked there is nothing to ask for")
        list.rows[3].press()
        XCTAssertTrue(list.requestButton.isUserInteractionEnabled)

        list.requestButton.perform(NSSelectorFromString("pressed"))
        await eventually { !requested.isEmpty }
        XCTAssertEqual(requested, [[4]])
        XCTAssertNil(host.presentedViewController, "the list has closed")
    }

    /// The list's button names what is ticked, which is a long word in most languages. Cancel
    /// is narrower than it for that.
    func test_theListsButton_holdsItsWords_inEveryLanguage() async throws {
        let host = try onScreen()
        let seasons = try XCTUnwrap(try details(seriesPage(seasons: 12)).regularSeasons)
        let list = RemediaSeasonChoiceViewController(choice: .init(name: "The Greenhouse", seasons: seasons, chosen: []))
        host.present(list, animated: false)
        await eventually { self.focused(in: list) != nil }
        func fits(_ words: String) throws -> Bool {
            list.requestButton.setTitle(NSAttributedString(string: words))
            list.view.layoutIfNeeded()
            let label = try XCTUnwrap(everything(in: list.requestButton).compactMap { $0 as? UILabel }.first)
            return label.bounds.width >= label.intrinsicContentSize.width
        }
        XCTAssertFalse(try fits(String(repeating: "Request 12 Seasons ", count: 3)), "premise: words the button has no room for are found cut")

        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(languages.count, 8, "premise: the app carries its languages: \(languages)")
        for language in languages {
            // English is the catalog's key: the built app holds no entry for it.
            let bundle = language == "en" ? nil : try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            for key in ["Request %lld Seasons", "Request Season %lld"] {
                let format = bundle?.localizedString(forKey: key, value: key, table: nil) ?? key
                XCTAssertTrue(language == "en" || format != key, "\(language) shows the English of \(key)")
                let words = String(format: format, 12)
                XCTAssertTrue(try fits(words), "\(language): \"\(words)\" is cut")
            }
        }
    }

    // MARK: - A show the library has in part

    private func moreSeasonsButton(on page: MediaDetailChromeView) throws -> FocusableActionButton? {
        try buttonRow(in: page).arrangedSubviews.first { $0.accessibilityIdentifier == RemediaRequest.moreSeasonsID } as? FocusableActionButton
    }

    /// Pins the line marked "Remedia:" in `MediaDetailChromeView.rebuildActionButtons`.
    func test_aShowTheLibraryHasInPart_offersItsMissingSeasons_behindMore() async throws {
        let seerr = try await seerr(describing: seriesPage(seasons: 3, known: [1: 5], status: 4))
        let shown = shown()
        let page = MediaDetailChromeView()
        page.item = showInTheLibrary()
        await eventually { (try? self.moreSeasonsButton(on: page)) != nil }

        let button = try XCTUnwrap(try moreSeasonsButton(on: page), "a button for its missing seasons")
        XCTAssertTrue(button.isHidden, "which the row lists behind More")
        XCTAssertTrue(RemediaDetailRow.more(in: try buttonRow(in: page)).map(\.title).contains("Request More Seasons…"))

        button.onPrimaryAction?()
        let question = try XCTUnwrap(shown.cards.last)
        XCTAssertEqual(question.title, "Request more of The Greenhouse?")
        XCTAssertEqual(question.message, "Seerr will look for the other 2 seasons.")
        XCTAssertEqual(question.choose, "Choose Seasons…")

        question.onConfirm()
        await eventually { shown.cards.count == 2 }
        XCTAssertEqual(seerr.sent(to: Self.request), ["mediaType": "tv", "mediaId": 1399, "seasons": "all"])
        let said = try XCTUnwrap(shown.cards.last)
        XCTAssertEqual(said.title, "Requested", "the page has no Request button to say so")
        XCTAssertEqual(said.message, "The Greenhouse")
        XCTAssertNil(said.cancel)
        XCTAssertNil(try moreSeasonsButton(on: page), "with nothing left to ask for, the line is gone")
    }

    func test_aShowTheLibraryHas_offersNothing_whereThereIsNothingToAskFor_orNobodyToAsk() async throws {
        func offered(_ item: MediaItem) async throws -> Bool {
            let page = MediaDetailChromeView()
            page.item = item
            await eventually(within: 0.5) { (try? self.moreSeasonsButton(on: page)) != nil }
            return try moreSeasonsButton(on: page) != nil
        }

        let whole = try await seerr(describing: seriesPage(seasons: 2, known: [1: 5, 2: 5], status: 5))
        let complete = try await offered(showInTheLibrary())
        XCTAssertFalse(complete, "every season is there")
        XCTAssertEqual(whole.asked(Self.series), 1, "premise: Seerr was asked")

        let partly = try await seerr(describing: seriesPage(seasons: 3, known: [1: 5], status: 4))
        let unknown = try await offered(showInTheLibrary(tmdb: nil))
        XCTAssertFalse(unknown, "a show with no TMDB id is no title Seerr knows")
        XCTAssertEqual(partly.asked(Self.series), 0)

        // A user Seerr does not let ask for series.
        var account = try XCTUnwrap(RemediaSeerr.account)
        account.permissions = 262_144   // films only
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: RemediaSeerr.accountKey)
        XCTAssertFalse(RemediaSeerr.mayRequest(films: false), "premise")
        let barred = try await offered(showInTheLibrary())
        XCTAssertFalse(barred)
        XCTAssertEqual(partly.asked(Self.series), 0, "and Seerr is not asked about it")

        RemediaSeerr.forget()
        let alone = try await offered(showInTheLibrary())
        XCTAssertFalse(alone, "with no Seerr there is nobody to ask")
    }

    /// A profile held to limits: a show of the library whose rating Seerr gives as over the limit,
    /// or does not give, is offered no season, and none is sent for it.
    func test_aShowOverAProfilesLimit_offersNoSeason_andNoneIsSent() async throws {
        let ratings = [("TV-G", 0), ("TV-PG", 10), ("TV-MA", 17)]
            .map { #"{"Name":"\#($0.0)","Value":\#($0.1),"RatingScore":{"score":\#($0.1),"subScore":0}}"# }.joined(separator: ",")
        let table = try RemediaRatingTable(parentalRatings: Data("[\(ratings)]".utf8))
        func rated(_ rating: String) -> String {
            String(seriesPage(seasons: 3, known: [1: 5], status: 4).dropLast())
                + #","contentRatings":{"results":[{"iso_3166_1":"US","rating":"\#(rating)"}]}}"#
        }
        func offered() async throws -> Bool {
            let page = MediaDetailChromeView()
            page.item = showInTheLibrary()
            await eventually(within: 0.5) { (try? self.moreSeasonsButton(on: page)) != nil }
            return try moreSeasonsButton(on: page) != nil
        }

        let held = RemediaSeerrLimits.Rule(user: "kid", limits: RemediaProfileLimits(maxScore: 10), table: table, films: true, series: true)
        addTeardownBlock { RemediaSeerrLimits.shared.set(nil) }
        let over = try await seerr(describing: rated("TV-MA"))
        RemediaSeerrLimits.shared.set(held)
        let offeredOver = try await offered()
        XCTAssertFalse(offeredOver, "a show over the limit offers no season")
        XCTAssertEqual(over.asked(Self.series), 1, "premise: Seerr was asked, and its rating judged")
        let client = try XCTUnwrap(RemediaSeerr.client)
        let sent = await RemediaRequest.send(for: missingSeries(), client: client, seasons: [2])
        XCTAssertEqual(sent, .refused)
        XCTAssertEqual(over.asked(Self.request), 0, "and nothing is sent to Seerr for it")

        _ = try await seerr(describing: rated("TV-PG"))
        RemediaSeerrLimits.shared.set(nil)   // a new rule, so no verdict is kept from the show over the limit
        RemediaSeerrLimits.shared.set(held)
        let offeredInside = try await offered()
        XCTAssertTrue(offeredInside, "a show inside the limit offers its missing seasons")
    }
}
