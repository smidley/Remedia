// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCutsTests.swift
//  RemediaTests
//
//  A film kept in several named cuts: which versions count as cuts, the order they stand in, which
//  one a page starts on, whose resume point is whose, and what Play starts. The films are made up.
//  The server is a stand-in that answers as a Jellyfin 12.4.0 and a 10.11.11 were measured to.
//

import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaCutsTests: XCTestCase {
    private let pid = "jellyfin:fixture"

    // MARK: - Stand-ins

    /// A version: `name` is what the server calls it, `minutes` its own running time.
    private func source(_ id: String, _ name: String?, minutes: Double, height: Int = 1080) -> MediaSource {
        let video = VideoTrack(id: "v\(id)", codec: "hevc", profile: nil, level: nil, width: nil, height: height,
                               frameRate: nil, bitrate: nil, videoRange: .sdr, isDefault: true, scanType: nil)
        return MediaSource(id: id, container: "mkv", duration: minutes * 60, bitrate: nil, fileSize: 5_000_000_000,
                           fileName: name, versionName: name, videoResolution: height >= 2160 ? "4k" : "1080",
                           videoTracks: [video], audioTracks: [], subtitleTracks: [],
                           streamKind: .directPlay, streamURL: nil)
    }

    private func state(at minutes: Double, on day: Int = 1, played: Bool = false) -> MediaUserState {
        MediaUserState(isPlayed: played, viewOffset: minutes * 60, isFavorite: false,
                       lastViewedAt: Date(timeIntervalSince1970: TimeInterval(day) * 86_400))
    }

    /// "Lantern Tide" in three cuts, as the server ranks them: the film's own item is its first.
    private var lanternTide: [MediaSource] {
        [source("film", "Theatrical", minutes: 117), source("dc", "Director's Cut", minutes: 141),
         source("ext", "Extended", minutes: 153)]
    }

    // MARK: - Which versions are cuts

    func test_aCut_isAVersionsName_withoutItsWordsForQuality() {
        let cases: [(String?, String?)] = [
            ("Theatrical", "Theatrical"), ("Director's Cut", "Director's Cut"),
            ("Theatrical 1080p", "Theatrical"), ("Extended 2160p HDR", "Extended"),
            ("Extended-1080p", "Extended"), ("Final Cut Remux-2160p", "Final Cut"),
            ("2160p", nil), ("1080p", nil), ("4K", nil), ("4K Dolby Vision", nil),
            ("Bluray-1080p", nil), ("WEB-DL 1080p h265", nil), ("HEVC 10bit 5.1", nil),
            ("", nil), (nil, nil), ("  Unrated  ", "Unrated"), ("IMAX", "IMAX"),
            ("Theatrical - 1080p", "Theatrical"), ("-", nil), ("Extended · 4K", "Extended"),
        ]
        for (name, cut) in cases {
            XCTAssertEqual(RemediaCuts.cut(named: name), cut, "the cut of \(name ?? "no name")")
        }
    }

    func test_aFilmHasNamedCuts_whenTwoOfItsVersionsDifferInCut() {
        XCTAssertTrue(RemediaCuts.areNamed(lanternTide), "three cuts")
        XCTAssertTrue(RemediaCuts.areNamed([source("a", "Theatrical 1080p", minutes: 112),
                                            source("b", "Theatrical 2160p", minutes: 112, height: 2160),
                                            source("c", "Extended 1080p", minutes: 131)]), "two cuts, one of them in two files")
        XCTAssertTrue(RemediaCuts.areNamed([source("a", "theatrical", minutes: 104), source("b", "Extended Cut", minutes: 126)]))
        XCTAssertFalse(RemediaCuts.areNamed([source("a", "2160p", minutes: 98, height: 2160), source("b", "1080p", minutes: 98)]),
                       "files that differ only in quality are no cuts")
        XCTAssertFalse(RemediaCuts.areNamed([source("a", "Theatrical 1080p", minutes: 98),
                                             source("b", "THEATRICAL 2160p", minutes: 98, height: 2160)]), "one cut in two files")
        XCTAssertFalse(RemediaCuts.areNamed([source("a", "Theatrical", minutes: 98)]), "one version")
        XCTAssertFalse(RemediaCuts.areNamed([]))
        XCTAssertNil(RemediaCuts(ranked: [source("a", "2160p", minutes: 98, height: 2160), source("b", "1080p", minutes: 98)], states: nil),
                     "a film with no named cuts has no list of cuts")
    }

    // MARK: - The list, and the cut a page starts on

    func test_cutsStandByRunningTime_aCutsFilesBestFirst_andAnUnknownTimeLast() throws {
        let ranked = [source("e4", "Extended 2160p", minutes: 131, height: 2160), source("t4", "Theatrical 2160p", minutes: 112, height: 2160),
                      source("u", "Unrated", minutes: 0), source("t1", "Theatrical 1080p", minutes: 112), source("e1", "Extended 1080p", minutes: 131)]
        let cuts = try XCTUnwrap(RemediaCuts(ranked: ranked, states: nil))
        XCTAssertEqual(cuts.versions.map(\.id), ["t4", "t1", "e4", "e1", "u"])
        XCTAssertEqual(cuts.versions.map(\.name), ["Theatrical", "Theatrical", "Extended", "Extended", "Unrated"])
        let times: [TimeInterval?] = [6720, 6720, 7860, 7860, nil]
        XCTAssertEqual(cuts.versions.map(\.runtime), times, "each its own running time, and none where the server says none")
    }

    func test_thePageStartsOnTheBestFile_whileNoCutIsLeftPartWay() throws {
        let cuts = try XCTUnwrap(RemediaCuts(ranked: lanternTide, states: [:]))
        XCTAssertEqual(cuts.chosen.id, "film", "the file Play starts today")
        XCTAssertNil(cuts.chosen.resume)
        XCTAssertNil(try XCTUnwrap(RemediaCuts(ranked: lanternTide, states: nil)).chosen.resume)
    }

    func test_thePageStartsOnTheCutLeftPartWayLast() throws {
        let cuts = try XCTUnwrap(RemediaCuts(ranked: lanternTide, states: ["dc": state(at: 38, on: 2), "ext": state(at: 60, on: 5),
                                                                          "film": state(at: 0, on: 9)]))
        XCTAssertEqual(cuts.chosen.id, "ext", "the cut whose resume point is the newest, not the item played last")
        XCTAssertEqual(cuts.chosen.resume, 60 * 60)
        XCTAssertEqual(cuts.versions.first { $0.id == "dc" }?.resume, 38 * 60, "each cut keeps its own point")
        XCTAssertNil(cuts.versions.first { $0.id == "film" }?.resume)
    }

    /// A server stamps the film's own item with the day any of its versions was played. So when the film's
    /// own cut and another were both left part way and carry one date, the other is the one played last.
    func test_whenTheFilmsOwnCutAndAnotherCarryOneDate_thePageStartsOnTheOther() throws {
        let tied = ["film": state(at: 38, on: 5), "ext": state(at: 50, on: 5), "dc": state(at: 20, on: 2)]
        XCTAssertEqual(try XCTUnwrap(RemediaCuts(ranked: lanternTide, states: tied, own: "film")).chosen.id, "ext")
        let ownLast = ["film": state(at: 38, on: 6), "ext": state(at: 50, on: 5)]
        XCTAssertEqual(try XCTUnwrap(RemediaCuts(ranked: lanternTide, states: ownLast, own: "film")).chosen.id, "film",
                       "the film's own cut, played last, has the newest date alone")
    }

    func test_aPoint_isAResumePoint_byItsOwnCutsLength() throws {
        // 110 minutes is past nine tenths of the 117-minute cut, and well inside the 153-minute one.
        let cuts = try XCTUnwrap(RemediaCuts(ranked: lanternTide, states: ["film": state(at: 110), "ext": state(at: 110),
                                                                          "dc": state(at: 1)]))
        XCTAssertNil(cuts.versions.first { $0.id == "film" }?.resume, "over by its own length")
        XCTAssertEqual(cuts.versions.first { $0.id == "ext" }?.resume, 110 * 60)
        XCTAssertNil(cuts.versions.first { $0.id == "dc" }?.resume, "a minute in is not begun")
    }

    func test_choosingACut_changesTheChosenOne_andAnUnknownIdChangesNothing() throws {
        var cuts = try XCTUnwrap(RemediaCuts(ranked: lanternTide, states: nil))
        cuts.choose("dc")
        XCTAssertEqual(cuts.chosen.id, "dc")
        cuts.choose("nobody")
        XCTAssertEqual(cuts.chosen.id, "dc")
    }

    func test_onlyAServerFromTwelveOn_keepsAPointForEachVersion() {
        for version in ["12.0", "12.0.0", "12.4.0", "13.1"] { XCTAssertTrue(RemediaCuts.keepsPointsByVersion(version), version) }
        for version in ["10.10.7", "10.11.0", "10.11.11", "11.9", "", "twelve", "12.x"] {
            XCTAssertFalse(RemediaCuts.keepsPointsByVersion(version), version)
        }
        XCTAssertFalse(RemediaCuts.keepsPointsByVersion(nil), "a server that says no version is not trusted with it")
    }

    // MARK: - Whose point is whose, asked of the server

    private func sourceJSON(_ id: String, _ name: String, minutes: Int) -> String {
        """
        {"Id":"\(id)","Name":"\(name)","Container":"mkv","RunTimeTicks":\(minutes * 600_000_000),"Size":5000000000,
         "MediaStreams":[{"Index":0,"Type":"Video","Codec":"hevc","Height":1080,"Width":1920}]}
        """
    }

    /// An item of "Lantern Tide": the film's own (`film`) or a version's own, with its own point.
    private func itemJSON(_ id: String, minutes: Int, at position: Int = 0, playedOn day: Int? = nil,
                          sources: [(String, String, Int)]? = nil) -> String {
        let all = sources ?? [("film", "Theatrical", 117), ("dc", "Director's Cut", 141), ("ext", "Extended", 153)]
        // A version's own item lists itself first, as the server does.
        let listed = all.filter { $0.0 == id } + all.filter { $0.0 != id }
        let last = day.map { #","LastPlayedDate":"2026-09-0\#($0)T20:15:30.1234567Z""# } ?? ""
        return """
        {"Id":"\(id)","Name":"Lantern Tide","Type":"Movie","ProductionYear":2021,"RunTimeTicks":\(minutes * 600_000_000),
         "UserData":{"PlaybackPositionTicks":\(position * 600_000_000),"Played":false\(last)},
         "MediaSources":[\(listed.map { sourceJSON($0.0, $0.1, minutes: $0.2) }.joined(separator: ","))]}
        """
    }

    /// A server that says it is `version`, with "Lantern Tide": the Director's Cut left 38 minutes in,
    /// and on a server that keeps a point for the film alone, the film left there.
    /// `extended` is where the Extended cut was left, in minutes; nil is a server that does not answer for it.
    private func server(_ version: String, extended: Int? = 0) -> (JellyfinProvider, FakeJellyfinServer) {
        let fake = FakeJellyfinServer()
        let byVersion = RemediaCuts.keepsPointsByVersion(version)
        fake.respond("System/Info/Public", body: #"{"Id":"srv","Version":"\#(version)","ProductName":"Jellyfin Server"}"#)
        fake.respond("Items/film", body: itemJSON("film", minutes: 117, at: byVersion ? 0 : 38, playedOn: 3))
        fake.respond("Items/dc", body: itemJSON("dc", minutes: 141, at: byVersion ? 38 : 0, playedOn: byVersion ? 3 : nil))
        if let extended { fake.respond("Items/ext", body: itemJSON("ext", minutes: 153, at: extended, playedOn: extended > 0 ? 4 : nil)) }
        // A server id of the test's own: what a server keeps is remembered by its id.
        let provider = JellyfinProvider(serverID: "cuts-\(UUID().uuidString)", displayName: "Fixture", userID: "viewer",
                                        client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture", transport: fake.transport))
        return (provider, fake)
    }

    private func asked(_ fake: FakeJellyfinServer) -> [String] { fake.requests.compactMap { $0.url?.lastPathComponent } }

    func test_onAServerThatKeepsAPointForEachVersion_eachCutsPointIsItsOwnItems() async throws {
        let (jellyfin, fake) = server("12.4.0")
        let detail = try await jellyfin.fullDetail(for: MediaItemRef(providerID: jellyfin.id, itemID: "film"))
        let loaded = await RemediaCuts.load(detail, from: jellyfin)
        let cuts = try XCTUnwrap(loaded)

        XCTAssertEqual(cuts.versions.map(\.id), ["film", "dc", "ext"])
        XCTAssertEqual(cuts.versions.map(\.resume), [nil, 38 * 60, nil], "the point stands beside the cut that was begun")
        XCTAssertEqual(cuts.chosen.id, "dc", "and the page starts on that cut")
        XCTAssertEqual(asked(fake).filter { ["dc", "ext"].contains($0) }.sorted(), ["dc", "ext"], "each other version's own item is asked once")
        XCTAssertEqual(asked(fake).filter { $0 == "film" }.count, 1, "the film's own item is its first version's: not asked again")
    }

    func test_onAServerThatKeepsAPointForTheFilmAlone_noCutGetsThePoint_andNoVersionIsAsked() async throws {
        let (jellyfin, fake) = server("10.11.11")
        let detail = try await jellyfin.fullDetail(for: MediaItemRef(providerID: jellyfin.id, itemID: "film"))
        let loaded = await RemediaCuts.load(detail, from: jellyfin)
        let cuts = try XCTUnwrap(loaded)

        XCTAssertEqual(cuts.versions.map(\.resume), [nil, nil, nil], "a point that names only the film is given to no cut")
        XCTAssertFalse(cuts.keepsPoints)
        XCTAssertEqual(cuts.chosen.id, "film")
        XCTAssertTrue(asked(fake).allSatisfy { $0 == "film" || $0 == "Public" }, "asked: \(asked(fake))")
    }

    /// A cut whose own item could not be read has no known point, and a page must not say "Play" for a
    /// cut that was begun: the film is then shown as on a server that keeps one point, with no cut given it.
    func test_whenOneVersionsItemIsNotRead_noCutIsGivenAPoint() async throws {
        let (jellyfin, _) = server("12.4.0", extended: nil)
        let detail = try await jellyfin.fullDetail(for: MediaItemRef(providerID: jellyfin.id, itemID: "film"))
        let loaded = await RemediaCuts.load(detail, from: jellyfin)
        let cuts = try XCTUnwrap(loaded)
        XCTAssertFalse(cuts.keepsPoints)
        XCTAssertEqual(cuts.versions.map(\.resume), [nil, nil, nil])

        let start = await RemediaCuts.start(of: item(on: jellyfin), asked: "dc", fromBeginning: false, provider: jellyfin)
        XCTAssertEqual(start, RemediaCuts.Start(sourceID: "dc", fromBeginning: false, offset: nil), "and Play is left as it was asked")
    }

    func test_whatAServerKeeps_isAskedOnce() async throws {
        let (jellyfin, fake) = server("12.4.0")
        let detail = try await jellyfin.fullDetail(for: MediaItemRef(providerID: jellyfin.id, itemID: "film"))
        _ = await RemediaCuts.load(detail, from: jellyfin)
        _ = await RemediaCuts.load(detail, from: jellyfin)
        XCTAssertEqual(asked(fake).filter { $0 == "Public" }.count, 1)
    }

    func test_aProviderThatIsNoJellyfinServer_listsTheCuts_withNoPoints() async throws {
        let stub = StubMediaProvider(id: pid, kind: .jellyfin)
        let loaded = await RemediaCuts.load(detail(of: lanternTide), from: stub)
        let cuts = try XCTUnwrap(loaded)
        XCTAssertEqual(cuts.versions.map(\.name), ["Theatrical", "Director's Cut", "Extended"])
        XCTAssertFalse(cuts.keepsPoints)
    }

    private func film(_ id: String = "film", minutes: Double = 117, at offset: Double = 0, versions: Int? = 3) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: pid, itemID: id), kind: .movie, title: "Lantern Tide", sortTitle: nil,
                  overview: nil, year: 2021, runtime: minutes * 60, parentRef: nil, grandparentRef: nil,
                  episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: offset * 60, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil, versionCount: versions)
    }

    private func detail(of sources: [MediaSource], item: MediaItem? = nil) -> MediaItemDetail {
        MediaItemDetail(item: item ?? film(), tagline: nil, genres: [], studios: [], cast: [], directors: [], writers: [],
                        chapters: [], mediaSources: sources, trailerURL: nil, contentRating: nil, nextEpisode: nil, collections: [])
    }

    // MARK: - What Play starts

    private func item(on jellyfin: JellyfinProvider, _ id: String = "film", versions: Int? = 3, at minutes: Double = 0) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: jellyfin.id, itemID: id), kind: .movie, title: "Lantern Tide", sortTitle: nil,
                  overview: nil, year: 2021, runtime: 117 * 60, parentRef: nil, grandparentRef: nil,
                  episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: minutes * 60, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil, versionCount: versions)
    }

    func test_playWithNoCutNamed_startsTheCutThatWasBegun_fromItsOwnPoint() async {
        let (jellyfin, _) = server("12.4.0")
        let start = await RemediaCuts.start(of: item(on: jellyfin), asked: nil, fromBeginning: false, provider: jellyfin)
        XCTAssertEqual(start, RemediaCuts.Start(sourceID: "dc", fromBeginning: false, offset: 38 * 60),
                       "not the best file from the film's own point, which is nowhere")
    }

    func test_playOfANamedCut_startsThatCut_fromItsOwnPoint_orFromItsBeginning() async {
        let (jellyfin, _) = server("12.4.0")
        let begun = await RemediaCuts.start(of: item(on: jellyfin), asked: "dc", fromBeginning: false, provider: jellyfin)
        XCTAssertEqual(begun, RemediaCuts.Start(sourceID: "dc", fromBeginning: false, offset: 38 * 60))
        let fresh = await RemediaCuts.start(of: item(on: jellyfin), asked: "ext", fromBeginning: false, provider: jellyfin)
        XCTAssertEqual(fresh, RemediaCuts.Start(sourceID: "ext", fromBeginning: true, offset: nil),
                       "a cut nobody began starts at its beginning, whatever another cut's point is")
        // One minute into 153 is no resume point by the app's rule: the page says Play, and Play starts at the beginning.
        let (other, _) = server("12.4.0", extended: 1)
        let barely = await RemediaCuts.start(of: item(on: other), asked: "ext", fromBeginning: false, provider: other)
        XCTAssertEqual(barely, RemediaCuts.Start(sourceID: "ext", fromBeginning: true, offset: nil), "a point too small to resume starts the cut at its beginning")
        let again = await RemediaCuts.start(of: item(on: jellyfin), asked: "dc", fromBeginning: true, provider: jellyfin)
        XCTAssertEqual(again, RemediaCuts.Start(sourceID: "dc", fromBeginning: true, offset: nil), "from the beginning when that is asked")
    }

    func test_playLeavesEverythingElseAsItWas() async {
        let (old, oldFake) = server("10.11.11")
        let onOld = await RemediaCuts.start(of: item(on: old), asked: nil, fromBeginning: false, provider: old)
        XCTAssertEqual(onOld, RemediaCuts.Start(sourceID: nil, fromBeginning: false, offset: nil), "a server that keeps the film's point alone")
        XCTAssertEqual(asked(oldFake), ["Public"], "and is asked for nothing more than what it is")

        let (jellyfin, fake) = server("12.4.0")
        let single = await RemediaCuts.start(of: item(on: jellyfin, versions: 1), asked: nil, fromBeginning: false, provider: jellyfin)
        XCTAssertEqual(single, RemediaCuts.Start(sourceID: nil, fromBeginning: false, offset: nil), "a film in one version")
        var episode = item(on: jellyfin)
        episode = MediaItem(ref: episode.ref, kind: .episode, title: "Pilot", sortTitle: nil, overview: nil, year: nil, runtime: 1800,
                            parentRef: nil, grandparentRef: nil, episodeNumber: 1, seasonNumber: 1, childProgress: nil,
                            userState: episode.userState, artwork: episode.artwork, parentArtwork: nil, grandparentArtwork: nil,
                            versionCount: 3)
        let ofAnEpisode = await RemediaCuts.start(of: episode, asked: "dc", fromBeginning: false, provider: jellyfin)
        XCTAssertEqual(ofAnEpisode, RemediaCuts.Start(sourceID: "dc", fromBeginning: false, offset: nil), "an episode")
        XCTAssertTrue(asked(fake).isEmpty, "neither asks the server anything: \(asked(fake))")

        let quality = FakeJellyfinServer()
        quality.respond("System/Info/Public", body: #"{"Id":"srv","Version":"12.4.0"}"#)
        quality.respond("Items/film", body: itemJSON("film", minutes: 98, at: 20, sources: [("film", "2160p", 98), ("hd", "1080p", 98)]))
        let server = JellyfinProvider(serverID: "cuts-\(UUID().uuidString)", displayName: "Fixture", userID: "viewer",
                                      client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "fixture", transport: quality.transport))
        let picked = await RemediaCuts.start(of: item(on: server, versions: 2), asked: "hd", fromBeginning: false, provider: server)
        XCTAssertEqual(picked, RemediaCuts.Start(sourceID: "hd", fromBeginning: false, offset: nil),
                       "files that differ only in quality share the film's point, as before")
    }

    // MARK: - The page

    /// A page that sends focus where the film's page sends it: to Play, or to what the line asks for.
    private final class PageHost: UIViewController {
        weak var chrome: MediaDetailChromeView?
        override var preferredFocusEnvironments: [UIFocusEnvironment] {
            chrome?.playFocusable.map { [$0] } ?? super.preferredFocusEnvironments
        }
    }

    private func until(_ what: String, _ arrived: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(6))
        while !arrived(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(arrived(), what, file: file, line: line)
    }

    private func labels(in view: UIView) -> [String] {
        ((view as? UILabel)?.text.map { [$0] } ?? []) + view.subviews.flatMap(labels(in:))
    }

    /// A film's own page on screen, as an opened card has it, once its details have landed.
    private func page(of item: MediaItem) async throws -> (chrome: MediaDetailChromeView, host: PageHost) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene), host = PageHost()
        window.rootViewController = host
        let chrome = MediaDetailChromeView()
        chrome.translatesAutoresizingMaskIntoConstraints = false
        host.view.addSubview(chrome)
        host.chrome = chrome
        NSLayoutConstraint.activate([chrome.leadingAnchor.constraint(equalTo: host.view.leadingAnchor, constant: 80),
                                     chrome.topAnchor.constraint(equalTo: host.view.topAnchor, constant: 300),
                                     chrome.widthAnchor.constraint(equalToConstant: 1200)])
        chrome.mode = .expandedDetail
        chrome.item = item
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in window.isHidden = true; appWindow?.makeKey() }
        await until("the page's details have landed") { chrome.isContentReady }
        host.view.layoutIfNeeded()
        return (chrome, host)
    }

    /// A server that is no Jellyfin of the tests' own, with one film: its cuts are listed, and no point is any cut's.
    private func signedIn(with sources: [MediaSource], item: MediaItem? = nil) -> MediaItem {
        let stub = StubMediaProvider(id: pid, kind: .jellyfin)
        let film = item ?? film(versions: sources.count)
        stub.detailResult = detail(of: sources, item: film)
        MediaProviderRegistry.shared.register(stub)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: self.pid) }
        return film
    }

    /// "Lantern Tide" on a Jellyfin server that says it is `version`, signed in for the test.
    /// The film as a list hands it to its page: with the film's own point, which is the begun cut's only on a server
    /// that keeps one point for the film.
    private func signedIn(toJellyfin version: String) -> (item: MediaItem, fake: FakeJellyfinServer) {
        let (jellyfin, fake) = server(version)
        MediaProviderRegistry.shared.register(jellyfin)
        addTeardownBlock { @MainActor in MediaProviderRegistry.shared.unregister(providerID: jellyfin.id) }
        return (item(on: jellyfin, at: RemediaCuts.keepsPointsByVersion(version) ? 0 : 38), fake)
    }

    private func playSays(_ chrome: MediaDetailChromeView) -> String? { chrome.playButton.flatMap { labels(in: $0).first } }

    /// What the row's More lists, by name.
    private func more(_ chrome: MediaDetailChromeView) -> [String] { RemediaDetailRow.more(in: chrome.remediaRow).map(\.title) }

    func test_aFilmInNamedCuts_saysItsCutAndItsRunningTime_underPlay() async throws {
        let (chrome, _) = try await page(of: signedIn(with: lanternTide))
        let line = chrome.remediaCuts.button
        XCTAssertFalse(line.isHidden, "the line is there")
        XCTAssertEqual(labels(in: line), ["Theatrical \u{B7} 1h 57m"], "the cut Play starts, and that cut's own running time")
        let row = try XCTUnwrap(chrome.remediaRow.superview)
        XCTAssertGreaterThanOrEqual(line.convert(line.bounds, to: chrome).minY, row.convert(row.bounds, to: chrome).maxY, "under the row of buttons")
        XCTAssertEqual(line.convert(line.bounds, to: chrome).minX, row.convert(row.bounds, to: chrome).minX, accuracy: 0.5, "on Play's edge")
        XCTAssertTrue(line.canBecomeFocused)
        XCTAssertEqual(line.accessibilityValue, "Theatrical \u{B7} 1h 57m")
        XCTAssertFalse(more(chrome).contains("Play Version"), "the line is the way to the versions: the row has no second one")
    }

    func test_aFilmInOneVersion_andOneWhoseFilesDifferOnlyInQuality_lookAsTheyDid() async throws {
        let (single, _) = try await page(of: signedIn(with: [source("film", "Theatrical", minutes: 117)]))
        XCTAssertTrue(single.remediaCuts.button.isHidden, "one version: no line")
        XCTAssertFalse(single.remediaCuts.takesDown(), "and Down is the page's own")
        MediaProviderRegistry.shared.unregister(providerID: pid)

        let quality = [source("film", "2160p", minutes: 98, height: 2160), source("hd", "1080p", minutes: 98)]
        let (chrome, _) = try await page(of: signedIn(with: quality))
        XCTAssertTrue(chrome.remediaCuts.button.isHidden, "files that differ only in quality: no line")
        XCTAssertTrue(more(chrome).contains("Play Version"), "and the list of versions it always had: \(more(chrome))")
    }

    func test_aVersionWithNoRunningTime_isNamedWithoutOne() async throws {
        let (chrome, _) = try await page(of: signedIn(with: [source("film", "Unrated", minutes: 0), source("b", "Theatrical", minutes: 0)]))
        XCTAssertEqual(labels(in: chrome.remediaCuts.button), ["Unrated"])
    }

    func test_thePageStartsOnTheCutThatWasBegun_andPlayResumesThatCut() async throws {
        let (chrome, _) = try await page(of: signedIn(toJellyfin: "12.4.0").item)
        XCTAssertEqual(labels(in: chrome.remediaCuts.button), ["Director's Cut \u{B7} 2h 21m"])
        XCTAssertEqual(playSays(chrome), "Resume", "by the cut's own point: the film's own item has none")
        var played: [String] = [], plain = 0
        chrome.onPlayVersion = { played.append($0) }
        chrome.onPlay = { plain += 1 }
        chrome.playButton?.onPrimaryAction?()
        XCTAssertEqual(played, ["dc"], "Play starts exactly the cut the page shows")
        XCTAssertEqual(plain, 0)
    }

    func test_choosingAnotherCut_changesTheLine_whatPlaySays_theFactsLine_andWhatPlayStarts_andPlaysNothing() async throws {
        let (chrome, _) = try await page(of: signedIn(toJellyfin: "12.4.0").item)
        var played: [String] = []
        chrome.onPlayVersion = { played.append($0) }
        XCTAssertTrue(labels(in: chrome).contains { $0.contains("2h 21m") && $0.contains("2021") }, "the facts line has the cut's time: \(labels(in: chrome))")

        chrome.remediaCuts.choose("ext")
        XCTAssertEqual(labels(in: chrome.remediaCuts.button), ["Extended \u{B7} 2h 33m"])
        XCTAssertEqual(playSays(chrome), "Play", "a cut nobody began")
        XCTAssertTrue(labels(in: chrome).contains { $0.contains("2h 33m") && $0.contains("2021") }, "\(labels(in: chrome))")
        XCTAssertEqual(played, [], "choosing plays nothing")

        chrome.playButton?.onPrimaryAction?()
        XCTAssertEqual(played, ["ext"])
    }

    func test_onAServerThatKeepsTheFilmsPointAlone_playSaysResume_andNoCutIsGivenThePoint() async throws {
        let (chrome, _) = try await page(of: signedIn(toJellyfin: "10.11.11").item)
        XCTAssertEqual(labels(in: chrome.remediaCuts.button), ["Theatrical \u{B7} 1h 57m"], "the best file, as Play starts today")
        XCTAssertEqual(playSays(chrome), "Resume", "the film was begun, in whichever cut")
        XCTAssertFalse(chrome.remediaCuts.rows().contains { $0.detail?.contains("Resume") ?? false }, "and no cut says it was")
    }

    // MARK: - The list

    func test_theList_namesEachCutAndItsTimeFirst_withResumeBesideTheCutThatWasBegun_andOpensOnTheCutThePageShows() async throws {
        let (chrome, _) = try await page(of: signedIn(toJellyfin: "12.4.0").item)
        let rows = chrome.remediaCuts.rows()
        XCTAssertEqual(rows.map(\.title), ["Theatrical", "Director's Cut", "Extended"], "by running time")
        XCTAssertEqual(rows.map(\.aside), ["1h 57m", "2h 21m", "2h 33m"], "each cut's own time, in a column of its own")
        XCTAssertEqual(rows.map(\.focusNote), ["24m shorter", nil, "12m longer"],
                       "in focus, how far each cut is from the one the page shows, which says nothing of itself")
        XCTAssertEqual(rows.map { $0.detail?.hasPrefix("Resume \u{B7} 38m in \u{B7} 1080p") }, [false, true, false],
                       "the point stands beside its own cut, ahead of what tells two files apart: \(rows.map(\.detail))")
        XCTAssertTrue(rows.allSatisfy { $0.detail?.contains("HEVC") ?? false }, "each row keeps its file's details")
        XCTAssertEqual(rows.map(\.startsInFocus), [false, true, false])
        XCTAssertEqual(rows.map(\.systemImage), ["", "checkmark", ""], "the cut the page shows is ticked")

        rows[2].handler()
        XCTAssertEqual(labels(in: chrome.remediaCuts.button), ["Extended \u{B7} 2h 33m"], "a row chooses its cut")
        XCTAssertEqual(chrome.remediaCuts.rows().map(\.startsInFocus), [false, false, true])
    }

    func test_aCutsDifference_isSaidInWholeMinutes_andNothingWhereThereIsNone() {
        let say = RemediaCutLine.comparison
        XCTAssertEqual(say(134 * 60, 117 * 60), "17m longer", "a director's cut against the theatrical")
        XCTAssertEqual(say(117 * 60, 134 * 60), "17m shorter", "and the other way")
        XCTAssertEqual(say(177 * 60, 117 * 60), "1h longer", "an hour, on the hour")
        XCTAssertEqual(say(117 * 60, 192 * 60), "1h 15m shorter", "past the hour")
        XCTAssertEqual(say(59 * 60 + 40, 117 * 60 - 1), "57m shorter", "in the minutes the list shows: 59m against 1h 56m")
        XCTAssertNil(say(117 * 60 + 50, 117 * 60), "a difference the list's minutes do not show")
        XCTAssertNil(say(117 * 60, 117 * 60), "the reference itself")
        XCTAssertNil(say(nil, 117 * 60), "a cut with no running time")
        XCTAssertNil(say(117 * 60, nil), "a reference with no running time")
    }

    func test_aCutWithNoRunningTime_hasNoTimeAndNoDifference() async throws {
        let (chrome, _) = try await page(of: signedIn(with: [source("film", "Unrated", minutes: 0), source("b", "Theatrical", minutes: 98)]))
        let rows = chrome.remediaCuts.rows()
        XCTAssertEqual(rows.map(\.title), ["Theatrical", "Unrated"], "premise: a cut with no time stands last")
        XCTAssertEqual(rows.map(\.aside), ["1h 38m", nil])
        XCTAssertTrue(rows.allSatisfy { $0.focusNote == nil }, "no difference beside or against an unknown time: \(rows.map(\.focusNote))")
    }

    func test_aMenuRowsFocusNote_showsOnlyWhileTheRowHoldsFocus_besideItsAside() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in window.isHidden = true; appWindow?.makeKey() }
        var first = TileMenuAction(verbatim: "Theatrical", systemImage: "checkmark") {}
        first.aside = "1h 57m"
        first.startsInFocus = true
        var second = TileMenuAction(verbatim: "Director's Cut", systemImage: "") {}
        second.aside = "2h 14m"
        second.focusNote = "17m longer"
        let menu = TileMenuPopupViewController(sections: [[first, second]], sourceFrame: CGRect(x: 200, y: 600, width: 300, height: 44))
        window.rootViewController?.present(menu, animated: false)
        await until("the menu opens on the reference") { menu.rows.count == 2 && menu.rows[0].isFocused }

        func found(_ text: String, in row: UIView) -> [UILabel] {
            var out: [UILabel] = [], queue = [row]
            while let view = queue.popLast() {
                if let label = view as? UILabel, label.text == text { out.append(label) }
                queue += view.subviews
            }
            return out
        }
        let note = found("17m longer", in: menu.rows[1])
        XCTAssertFalse(note.isEmpty, "the row holds its note")
        await until("at rest the note is not seen") { note.allSatisfy { $0.alpha == 0 } }

        menu.remediaFocusMoved(to: menu.rows[1], from: menu.rows[0])
        await until("in focus the note shows") { note.allSatisfy { $0.alpha == 1 } }
        menu.remediaFocusMoved(to: menu.rows[0], from: menu.rows[1])
        await until("and goes with focus") { note.allSatisfy { $0.alpha == 0 } }

        let list = try XCTUnwrap(menu.rows[0].superview)
        list.layoutIfNeeded()
        func frame(_ label: UILabel?) throws -> CGRect { let label = try XCTUnwrap(label); return label.convert(label.bounds, to: list) }
        let asides = try [found("1h 57m", in: menu.rows[0]).first, found("2h 14m", in: menu.rows[1]).first].map(frame)
        XCTAssertEqual(asides[0].maxX, asides[1].maxX, accuracy: 0.5, "the running times end in one column")
        let noteFrame = try frame(note.first), title = try frame(found("Director's Cut", in: menu.rows[1]).first)
        XCTAssertLessThanOrEqual(noteFrame.maxX, asides[1].minX, "the note stands before the time")
        XCTAssertLessThanOrEqual(title.maxX, noteFrame.minX, "and after the name: nothing overlaps")
    }

    func test_aRowsSecondLine_isNotCutForTheNoteAndTheTimeBesideTheName() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in window.isHidden = true; appWindow?.makeKey() }
        var first = TileMenuAction(verbatim: "Theatrical", systemImage: "checkmark") {}
        first.aside = "1h 57m"
        first.startsInFocus = true
        var second = TileMenuAction(verbatim: "Director's Cut", systemImage: "") {}
        second.aside = "2h 21m"
        second.focusNote = "24m longer"
        // Longer than the room left beside the note and the time, shorter than the widest panel.
        let long = "Resume \u{B7} 38m in \u{B7} 1080p \u{B7} HDR10 \u{B7} HEVC"
        second.detail = long
        let menu = TileMenuPopupViewController(sections: [[first, second]], sourceFrame: CGRect(x: 200, y: 600, width: 300, height: 44))
        window.rootViewController?.present(menu, animated: false)
        await until("the menu opens") { menu.rows.count == 2 && menu.rows[0].isFocused }
        menu.rows[1].layoutIfNeeded()

        var lines: [UILabel] = [], queue: [UIView] = [menu.rows[1]]
        while let view = queue.popLast() {
            if let label = view as? UILabel, label.text == long { lines.append(label) }
            queue += view.subviews
        }
        XCTAssertFalse(lines.isEmpty, "the row holds its second line")
        for line in lines {
            XCTAssertLessThanOrEqual(line.intrinsicContentSize.width, line.bounds.width + 0.5,
                                     "the second line is whole: only the name stops before the note and the time")
        }
    }

    func test_aMenuRowWithASecondLine_showsIt_isTallerByIt_andTheMenuOpensOnTheRowThatStartsInFocus() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in window.isHidden = true; appWindow?.makeKey() }
        var first = TileMenuAction(verbatim: "Theatrical \u{B7} 1h 57m", systemImage: "") {}
        first.detail = "1080p \u{B7} HEVC"
        var second = TileMenuAction(verbatim: "Director's Cut \u{B7} 2h 21m", systemImage: "checkmark") {}
        second.detail = "Resume \u{B7} 38m in \u{B7} 1080p \u{B7} HEVC"
        second.startsInFocus = true
        let plain = TileMenuAction(verbatim: "Extended", systemImage: "") {}
        let menu = TileMenuPopupViewController(sections: [[first, second, plain]], sourceFrame: CGRect(x: 200, y: 600, width: 300, height: 44),
                                               header: TileMenuHeader(title: "Versions"))
        window.rootViewController?.present(menu, animated: false)
        await until("the menu opens on the row that starts in focus") { menu.rows.count == 3 && menu.rows[1].isFocused }

        let rows = menu.rows, list = try XCTUnwrap(rows[0].superview)
        list.layoutIfNeeded()
        XCTAssertEqual(rows[2].frame.height, 66, "a row of one line is as tall as it was")
        XCTAssertGreaterThanOrEqual(rows[1].frame.height, 90, "a second line makes a row taller")
        XCTAssertEqual(rows[0].frame.height, rows[1].frame.height)
        XCTAssertTrue(labels(in: rows[1]).contains("Resume \u{B7} 38m in \u{B7} 1080p \u{B7} HEVC"), "\(labels(in: rows[1]))")
        XCTAssertEqual(rows[1].ink.capsule(in: list), rows[1].frame.insetBy(dx: 0, dy: -RemediaMenuCapsule.overhang),
                       "the capsule covers both lines of the row in focus")
        let scroll = try XCTUnwrap(list.superview as? UIScrollView)
        scroll.layoutIfNeeded()
        XCTAssertLessThanOrEqual(scroll.contentSize.height, scroll.bounds.height + 1, "the panel is as tall as its rows: nothing scrolls")
    }

    // MARK: - Up and Down

    func test_downFromAButton_landsOnTheLine_downFromTheLine_isThePagesOwn_andUpGoesBackToPlay() async throws {
        let (chrome, host) = try await page(of: signedIn(with: lanternTide))
        let cuts = chrome.remediaCuts, play = try XCTUnwrap(chrome.playButton)
        host.setNeedsFocusUpdate()
        host.updateFocusIfNeeded()
        await until("premise: the page opens with focus on Play") { play.isFocused }
        XCTAssertFalse(cuts.takesUp(), "Up from the buttons is the page's own")

        XCTAssertTrue(cuts.takesDown(), "Down from a button is the line's")
        await until("and lands on it") { cuts.button.isFocused }
        XCTAssertTrue(cuts.takesDown(), "a press whose own move put focus there stays there")
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertFalse(cuts.takesDown(), "Down from the line at rest leads on to the rows")

        XCTAssertTrue(cuts.takesUp(), "Up from the line is the line's")
        await until("and goes back to Play") { play.isFocused }
        XCTAssertTrue(cuts.takesUp(), "a press whose own move left the line does nothing more")
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertFalse(cuts.takesUp())

        chrome.setActionRowFocusable(false)
        XCTAssertFalse(cuts.button.isUserInteractionEnabled, "under the rows, the line takes no focus, as the buttons take none")
        XCTAssertFalse(cuts.takesDown())
    }

    // MARK: - After a film was played

    func test_afterAFilmWasPlayed_thePointsAreReadAgain_andThePageStaysOnItsCut() async throws {
        let (item, fake) = signedIn(toJellyfin: "12.4.0")
        let (chrome, _) = try await page(of: item)
        XCTAssertEqual(playSays(chrome), "Resume")

        // The Director's Cut was finished, and the Extended cut left an hour in.
        fake.reset()
        fake.respond("Items/film", body: itemJSON("film", minutes: 117, playedOn: 5))
        fake.respond("Items/dc", body: itemJSON("dc", minutes: 141))
        fake.respond("Items/ext", body: itemJSON("ext", minutes: 153, at: 60, playedOn: 5))
        NotificationCenter.default.post(name: .watchStateChanged, object: nil)

        await until("the points are read again") { chrome.remediaCuts.rows().last?.detail?.hasPrefix("Resume \u{B7} 1h in") ?? false }
        XCTAssertEqual(labels(in: chrome.remediaCuts.button), ["Director's Cut \u{B7} 2h 21m"], "the page stays on the cut it shows")
        XCTAssertEqual(playSays(chrome), "Play", "which has no point now")
    }
}
